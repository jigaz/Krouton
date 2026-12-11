//! Jobs, queues and drive workers.
//!
//! * One worker thread per drive takes that drive's queued jobs in submission order.
//! * Job metadata lives in `<spool>/<job>/job.json`, so queued jobs and half-finished uploads
//!   survive a restart (a burn interrupted by a restart is marked failed: the disc is unknown).
//! * Events go only to connections of the Mac that owns the job; other Macs cannot see or touch it.
//! * `files` jobs (a folder rather than an image) pass through one mastering worker
//!   (`jobs/mastering.rs`) between the upload and the drive queue.
//! * One connection at a time writes a job's upload; a newer connection of the same Mac that
//!   resumes it takes it over (`jobs/uploads.rs`).
//! * Finished images are deleted right away; failed, canceled and abandoned ones are kept for
//!   `keep_incomplete_hours` so the app can retry or resume without uploading again.

use crate::backend::{Backend, Drive};
use crate::config::Config;
use crate::disc::FileSystem;
use crate::time::unix_now;
use krsp::control::JobState;
use std::path::PathBuf;
use std::sync::atomic::AtomicU64;
use std::sync::{Arc, Condvar, Mutex, MutexGuard};
use std::time::Duration;

mod burning;
mod client_actions;
mod drives;
mod events;
mod mastering;
mod model;
mod submission;
mod uploads;

pub use events::{Event, Save, Waker};
pub use model::Job;
use model::{DirReservation, State, dir_key};
pub use submission::{Submission, SubmitError};
use uploads::UploadSlot;
pub use uploads::{UploadError, UploadHandle};

const JOB_FILE: &str = "job.json";
/// The image a `files` job burns, built from the uploaded bundle (`store::IMAGE_FILE`).
pub const MASTERED_FILE: &str = "disc.iso";
const MASTER_TEMP: &str = "mastering.iso";
const TREE_DIR: &str = "tree";
const MEDIA_CACHE: Duration = Duration::from_secs(10);
const TELEMETRY_INTERVAL: Duration = Duration::from_millis(250);

/// Events queued for one connection that has not taken them yet. Telemetry comes 4 times a second
/// per burn, so this is minutes of backlog; a connection that far behind is stuck on a send and
/// will time out, and later events are dropped for it rather than kept in memory.
const EVENT_BACKLOG: usize = 1024;

#[derive(Debug)]
pub struct JobManager {
    pub config: Config,
    backend: Box<dyn Backend>,
    drives: Vec<Drive>,
    file_systems: Vec<FileSystem>,
    state: Mutex<State>,
    wake: Condvar,
    next_queue_order: AtomicU64,
    next_subscriber: AtomicU64,
}

impl JobManager {
    /// Discovers drives, reloads jobs from the spool directory and returns the manager. Call
    /// [`JobManager::start_workers`] to begin burning.
    pub fn new(config: Config, backend: Box<dyn Backend>) -> std::io::Result<Arc<Self>> {
        std::fs::create_dir_all(&config.spool_dir)?;
        let drives = backend.discover();
        let file_systems = backend.file_systems();
        let manager = Arc::new(Self {
            config,
            backend,
            drives,
            file_systems,
            state: Mutex::new(State::default()),
            wake: Condvar::new(),
            next_queue_order: AtomicU64::new(1),
            next_subscriber: AtomicU64::new(1),
        });
        manager.load_jobs();
        Ok(manager)
    }

    fn lock(&self) -> MutexGuard<'_, State> {
        self.state.lock().unwrap_or_else(std::sync::PoisonError::into_inner)
    }

    #[must_use]
    pub fn drives(&self) -> &[Drive] {
        &self.drives
    }

    /// What this server can build from folders (empty: `files` jobs are refused).
    #[must_use]
    pub fn file_systems(&self) -> &[FileSystem] {
        &self.file_systems
    }

    #[must_use]
    pub fn backend(&self) -> &dyn Backend {
        self.backend.as_ref()
    }

    fn job_dir(&self, job: &str) -> PathBuf {
        self.config.spool_dir.join(job)
    }

    // MARK: Workers

    /// Spawns one worker per drive, the mastering worker for `files` jobs, and a janitor that
    /// prunes old uploads hourly.
    pub fn start_workers(self: &Arc<Self>) {
        for drive in self.drives.clone() {
            let me = Arc::clone(self);
            let name = format!("drive-{}", drive.id);
            if let Err(e) = std::thread::Builder::new().name(name).spawn(move || me.drive_loop(&drive)) {
                crate::log(&format!("could not start a drive worker: {e}"));
            }
        }
        let me = Arc::clone(self);
        if let Err(e) = std::thread::Builder::new().name("mastering".into()).spawn(move || me.mastering_loop()) {
            crate::log(&format!("could not start the mastering worker: {e}"));
        }
        let me = Arc::clone(self);
        std::thread::Builder::new()
            .name("janitor".into())
            .spawn(move || {
                loop {
                    me.prune();
                    let guard = me.lock();
                    if guard.shutting_down {
                        break;
                    }
                    drop(me.wake.wait_timeout(guard, Duration::from_secs(3600)));
                }
            })
            .ok();
    }

    pub fn shutdown(&self) {
        self.lock().shutting_down = true;
        self.wake.notify_all();
    }

    /// Deletes finished jobs' directories after a day, and incomplete or failed uploads after
    /// `keep_incomplete_hours`.
    pub fn prune(&self) {
        let now = unix_now();
        let keep = self.config.keep_incomplete_hours.saturating_mul(3600);
        let doomed: Vec<(String, DirReservation<'_>)> = {
            let mut state = self.lock();
            let ids: Vec<(String, String)> = state
                .jobs
                .values()
                .filter(|j| match j.state {
                    JobState::Done => now.saturating_sub(j.updated_at) > 24 * 3600,
                    JobState::Failed | JobState::Canceled | JobState::Receiving => {
                        now.saturating_sub(j.updated_at) > keep
                    }
                    _ => false,
                })
                .filter(|j| !state.busy_dirs.contains_key(&dir_key(&j.id)))
                .filter(|j| state.uploads.get(&dir_key(&j.id)).is_none_or(|w| w.strong_count() == 0))
                .map(|j| (j.id.clone(), j.owner.clone()))
                .collect();
            // Reserved while they are deleted, so a resubmission cannot open them half-gone.
            ids.into_iter()
                .map(|(id, owner)| {
                    let key = dir_key(&id);
                    state.busy_dirs.insert(key.clone(), owner);
                    (id, DirReservation { manager: self, key })
                })
                .collect()
        };
        for (id, reservation) in doomed {
            let _ = std::fs::remove_dir_all(self.job_dir(&id));
            self.lock().jobs.remove(&id);
            drop(reservation);
        }
    }
}

#[cfg(test)]
mod tests;
