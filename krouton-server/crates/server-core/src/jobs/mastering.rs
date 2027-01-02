//! The mastering worker: one thread that turns uploaded folders (`files` jobs) into disc images,
//! one job at a time, then hands them to their drive's queue.
//!
//! `image.iso` (the uploaded bundle) → `tree/` (unpacked, `extract.rs`) → `mastering.iso`
//! (built by the backend's tool) → renamed to `disc.iso` once complete. The bundle is kept until
//! the job is done, so a retry after a failed burn neither uploads nor masters again; `tree/` is
//! deleted as soon as the image exists.

use super::{Event, Job, JobManager, MASTER_TEMP, MASTERED_FILE, Save, TREE_DIR, unix_now};
use crate::disc::{FileSystem, MasterRequest};
use crate::extract::extract_bundle;
use crate::store::IMAGE_FILE;
use krsp::control::JobState;
use std::path::Path;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

/// Share of the mastering progress bar spent unpacking.
const UNPACK_SHARE: f64 = 0.3;
const UPDATE_INTERVAL: Duration = Duration::from_millis(500);

impl JobManager {
    pub(super) fn mastering_loop(&self) {
        while let Some(job) = self.next_mastering_job() {
            self.master_job(&job);
        }
    }

    fn next_mastering_job(&self) -> Option<Job> {
        let mut state = self.lock();
        loop {
            if state.shutting_down {
                return None;
            }
            let next = state
                .jobs
                .values()
                .filter(|j| j.state == JobState::Mastering && !state.cancels.contains_key(&j.id))
                .min_by_key(|j| j.queue_order)
                .map(|j| j.id.clone());
            if let Some(id) = next {
                // The cancel flag doubles as "the worker has this job" (see `cancel`).
                state.cancels.insert(id.clone(), Arc::new(AtomicBool::new(false)));
                return state.jobs.get(&id).cloned();
            }
            state = self.wake.wait(state).unwrap_or_else(std::sync::PoisonError::into_inner);
        }
    }

    fn master_job(&self, job: &Job) {
        let dir = self.job_dir(&job.id);
        let cancel = self.lock().cancels.get(&job.id).cloned().unwrap_or_default();
        let disc = dir.join(MASTERED_FILE);
        crate::log(&format!("master {}: started", job.id));
        let outcome = if disc.exists() { Ok(Vec::new()) } else { self.build(job, &dir, &cancel) };
        let _ = std::fs::remove_dir_all(dir.join(TREE_DIR));
        let _ = std::fs::remove_file(dir.join(MASTER_TEMP));
        let bytes = if outcome.is_ok() { std::fs::metadata(&disc).map_or(0, |m| m.len()) } else { 0 };
        let transition = {
            let mut state = self.lock();
            let flag = state.cancels.remove(&job.id);
            let canceled = flag.is_some_and(|f| f.load(Ordering::SeqCst)) || cancel.load(Ordering::SeqCst);
            let Some(j) = state.jobs.get_mut(&job.id) else {
                drop(state);
                let _ = std::fs::remove_file(&disc);
                return;
            };
            if j.state != JobState::Mastering {
                // Canceled before the worker saw the flag.
                drop(state);
                let _ = std::fs::remove_file(&disc);
                return;
            }
            let (queued, log_line) = if canceled {
                j.state = JobState::Canceled;
                j.fraction = None;
                j.message = "Canceled".into();
                (false, format!("master {}: Canceled", job.id))
            } else {
                match outcome {
                    Ok(systems) => {
                        let built = if systems.is_empty() {
                            String::new()
                        } else {
                            format!(" ({})", FileSystem::summary(&systems))
                        };
                        j.state = JobState::Queued;
                        j.fraction = None;
                        j.image_bytes = bytes;
                        j.message = format!("Disc built{built}; waiting for the drive");
                        j.queue_order = self.next_queue_order.fetch_add(1, Ordering::SeqCst);
                        (true, format!("master {}: built {bytes} bytes{built}", job.id))
                    }
                    Err(message) => {
                        let log_line = format!("master {}: {message}", job.id);
                        j.state = JobState::Failed;
                        j.fraction = None;
                        j.message = message;
                        (false, log_line)
                    }
                }
            };
            j.updated_at = unix_now();
            let snapshot = j.clone();
            let info = Self::job_info_in(&state, &snapshot);
            (canceled, queued, log_line, snapshot, info)
        };
        let (canceled, queued, log_line, snapshot, info) = transition;
        if canceled {
            let _ = std::fs::remove_file(&disc);
        }
        crate::log(&log_line);
        self.save_job(&snapshot);
        self.send_to_owner(&snapshot.owner, &Event::Job(info));
        if queued {
            self.wake.notify_all();
        }
        self.resend_queue_positions(&job.drive);
    }

    fn build(&self, job: &Job, dir: &Path, cancel: &AtomicBool) -> Result<Vec<FileSystem>, String> {
        let tree = dir.join(TREE_DIR);
        let mut last = Instant::now().checked_sub(UPDATE_INTERVAL).unwrap_or_else(Instant::now);
        let extracted = extract_bundle(&dir.join(IMAGE_FILE), &tree, cancel, &mut |fraction, so_far| {
            if last.elapsed() >= UPDATE_INTERVAL {
                last = Instant::now();
                let message = format!("Unpacking: {} files", so_far.files);
                self.update(&job.id, |j| (j.fraction, j.message) = (Some(fraction * UNPACK_SHARE), message), Save::No);
            }
        })?;
        self.update(
            &job.id,
            |j| {
                (j.fraction, j.message) =
                    (Some(UNPACK_SHARE), format!("Building the disc from {} files", extracted.files))
            },
            Save::Yes,
        );
        let temp = dir.join(MASTER_TEMP);
        let request = MasterRequest {
            tree: &tree,
            output: &temp,
            label: &job.label,
            largest_file: extracted.largest_file,
            cancel,
        };
        let systems = self.backend.master(&request, &mut |p| {
            if last.elapsed() >= UPDATE_INTERVAL {
                last = Instant::now();
                self.update(&job.id, |j| j.fraction = p.map(|p| UNPACK_SHARE + (1.0 - UNPACK_SHARE) * p), Save::No);
            }
        })?;
        std::fs::rename(&temp, dir.join(MASTERED_FILE)).map_err(|e| format!("Could not keep the built image: {e}"))?;
        Ok(systems)
    }
}
