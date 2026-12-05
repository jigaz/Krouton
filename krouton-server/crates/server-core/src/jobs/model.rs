//! A job as the manager keeps it, the shared state behind the manager's lock, and how a job is
//! saved to (and loaded from) `<spool>/<job>/job.json`.

use super::events::Subscriber;
use super::uploads::UploadSlot;
use super::{JOB_FILE, JobManager, MASTERED_FILE};
use crate::backend::DriveProbe;
use crate::store::IMAGE_FILE;
use krsp::control::{BurnOptions, JobState, UploadContent};
use krsp::json::{self, Value};
use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Weak};
use std::time::Instant;

#[derive(Clone, Debug)]
pub struct Job {
    pub id: String,
    pub owner: String,
    pub drive: String,
    pub label: String,
    pub content: UploadContent,
    pub options: BurnOptions,
    pub state: JobState,
    pub fraction: Option<f64>,
    pub message: String,
    pub created_at: u64,
    pub updated_at: u64,
    pub image_bytes: u64,
    pub(super) queue_order: u64,
}

#[derive(Debug, Default)]
pub(super) struct State {
    pub(super) jobs: HashMap<String, Job>,
    pub(super) cancels: HashMap<String, Arc<AtomicBool>>,
    /// The last probe of each drive, and when it was taken.
    pub(super) media: HashMap<String, (DriveProbe, Instant)>,
    pub(super) subscribers: Vec<Subscriber>,
    /// Job directories being opened by `begin_upload` or deleted by `prune`, by lowercased id,
    /// with the owner of the job: no other submission may touch that directory meanwhile.
    pub(super) busy_dirs: HashMap<String, String>,
    /// The connection holding each job directory's upload, by lowercased id (`jobs/uploads.rs`).
    pub(super) uploads: HashMap<String, Weak<UploadSlot>>,
    pub(super) shutting_down: bool,
}

/// Holds a job directory in `State::busy_dirs` and releases it when dropped.
pub(super) struct DirReservation<'m> {
    pub(super) manager: &'m JobManager,
    pub(super) key: String,
}

impl Drop for DirReservation<'_> {
    fn drop(&mut self) {
        self.manager.lock().busy_dirs.remove(&self.key);
    }
}

/// The key two job ids share when they name one directory on a case-insensitive file system
/// (APFS and NTFS by default). Identifiers are ASCII (`is_safe_identifier`), so ASCII folding is
/// exact.
pub(super) fn dir_key(job_id: &str) -> String {
    job_id.to_ascii_lowercase()
}

impl JobManager {
    pub(super) fn save_job(&self, job: &Job) {
        let value = Value::object([
            ("id", job.id.as_str().into()),
            ("owner", job.owner.as_str().into()),
            ("drive", job.drive.as_str().into()),
            ("label", job.label.as_str().into()),
            ("content", job.content.wire_name().into()),
            ("speed", job.options.speed.into()),
            ("verify", job.options.verify.into()),
            ("simulate", job.options.simulate.into()),
            ("eject", job.options.eject.into()),
            ("state", job.state.wire_name().into()),
            ("message", job.message.as_str().into()),
            ("created", job.created_at.into()),
            ("updated", job.updated_at.into()),
            ("imageBytes", job.image_bytes.into()),
            ("seq", job.queue_order.into()),
        ]);
        let dir = self.job_dir(&job.id);
        if dir.exists() {
            let _ = crate::store::write_atomically(&dir.join(JOB_FILE), value.to_json().as_bytes());
        }
    }

    pub(super) fn load_jobs(&self) {
        let Ok(entries) = std::fs::read_dir(&self.config.spool_dir) else { return };
        let mut max_queue_order = 0;
        let mut state = self.lock();
        for entry in entries.flatten() {
            let Some(job) = std::fs::read(entry.path().join(JOB_FILE))
                .ok()
                .and_then(|b| json::parse(&b).ok())
                .and_then(|v| parse_job(&v))
            else {
                continue;
            };
            max_queue_order = max_queue_order.max(job.queue_order);
            let mut job = job;
            if matches!(job.state, JobState::Burning | JobState::Verifying) {
                job.state = JobState::Failed;
                job.fraction = None;
                job.message = "The server restarted during this burn; check the disc".into();
            }
            let needs = match job.state {
                JobState::Mastering => Some(IMAGE_FILE),
                JobState::Queued => Some(Self::burn_file(job.content)),
                _ => None,
            };
            if needs.is_some_and(|file| !entry.path().join(file).exists()) {
                job.state = JobState::Failed;
                job.message = "The staged image is missing".into();
            }
            state.jobs.insert(job.id.clone(), job);
        }
        self.next_queue_order.store(max_queue_order + 1, Ordering::SeqCst);
        let changed: Vec<Job> = state.jobs.values().filter(|j| j.state == JobState::Failed).cloned().collect();
        drop(state);
        for job in changed {
            self.save_job(&job);
        }
    }

    /// The file a job's burn reads.
    pub(super) fn burn_file(content: UploadContent) -> &'static str {
        match content {
            UploadContent::Image => IMAGE_FILE,
            UploadContent::Files => MASTERED_FILE,
        }
    }
}

fn parse_job(v: &Value) -> Option<Job> {
    let s = |k: &str| v.get(k).and_then(Value::as_str).map(str::to_owned);
    let n = |k: &str| v.get(k).and_then(Value::as_u64);
    let b = |k: &str| v.get(k).and_then(Value::as_bool);
    let id = s("id")?;
    if !krsp::control::is_safe_identifier(&id) {
        return None;
    }
    Some(Job {
        id,
        owner: s("owner")?,
        drive: s("drive")?,
        label: s("label")?,
        content: s("content").map_or(Some(UploadContent::Image), |c| UploadContent::from_wire(&c))?,
        options: BurnOptions {
            speed: u32::try_from(n("speed")?).ok()?,
            verify: b("verify")?,
            simulate: b("simulate")?,
            eject: b("eject")?,
        },
        state: JobState::from_wire(&s("state")?)?,
        fraction: None,
        message: s("message")?,
        created_at: n("created")?,
        updated_at: n("updated")?,
        image_bytes: n("imageBytes")?,
        queue_order: n("seq")?,
    })
}
