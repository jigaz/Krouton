//! The per-drive worker: takes the drive's queued jobs in order and burns them.

use super::{Event, Job, JobManager, MASTERED_FILE, Save, TELEMETRY_INTERVAL, unix_now};
use crate::backend::{BurnRequest, Drive, Progress, Stage};
use crate::store::IMAGE_FILE;
use krsp::control::JobState;
use krsp::telemetry::{TelemetryPhase, TelemetrySample};
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Instant;

impl JobManager {
    fn next_job_for(&self, drive: &str) -> Option<Job> {
        let mut state = self.lock();
        loop {
            if state.shutting_down {
                return None;
            }
            let next = state
                .jobs
                .values()
                .filter(|j| j.drive == drive && j.state == JobState::Queued)
                .min_by_key(|j| j.queue_order)
                .map(|j| j.id.clone());
            if let Some(id) = next {
                let job = state.jobs.get_mut(&id)?;
                job.state = JobState::Burning;
                job.fraction = Some(0.0);
                job.message = "Starting".into();
                job.updated_at = unix_now();
                let snapshot = job.clone();
                state.cancels.insert(id, Arc::new(AtomicBool::new(false)));
                drop(state);
                self.save_job(&snapshot);
                self.resend_queue_positions(drive);
                return Some(snapshot);
            }
            state = self.wake.wait(state).unwrap_or_else(std::sync::PoisonError::into_inner);
        }
    }

    pub(super) fn drive_loop(&self, drive: &Drive) {
        while let Some(job) = self.next_job_for(&drive.id) {
            self.run_job(drive, &job);
        }
    }

    fn run_job(&self, drive: &Drive, job: &Job) {
        let cancel = self.lock().cancels.get(&job.id).cloned().unwrap_or_default();
        let image = self.job_dir(&job.id).join(Self::burn_file(job.content));
        let total_lba = job.image_bytes / 2048;
        let mut last_sent = Instant::now().checked_sub(TELEMETRY_INTERVAL).unwrap_or_else(Instant::now);
        let mut last_stage = Stage::Preparing;
        let mut on_progress = |p: Progress| {
            let state = if p.stage == Stage::Verifying { JobState::Verifying } else { JobState::Burning };
            let stage_changed = p.stage != last_stage;
            last_stage = p.stage;
            self.update(
                &job.id,
                |j| {
                    j.state = state;
                    if p.fraction.is_some() || stage_changed {
                        j.fraction = p.fraction;
                    }
                    if !p.message.is_empty() {
                        j.message.clone_from(&p.message);
                    }
                },
                Save::when(stage_changed),
            );
            if last_sent.elapsed() >= TELEMETRY_INTERVAL || stage_changed {
                last_sent = Instant::now();
                let fraction = p.fraction.unwrap_or(0.0);
                #[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss, clippy::cast_precision_loss)]
                let current = (fraction * total_lba as f64) as u64;
                let sample = TelemetrySample {
                    drive_id: drive.id.clone(),
                    phase: match p.stage {
                        Stage::Preparing => TelemetryPhase::Preheating,
                        Stage::Writing => TelemetryPhase::BurningProgress,
                        Stage::Verifying => TelemetryPhase::VerifyingSectors,
                    },
                    fraction,
                    current_lba: current.min(total_lba),
                    total_lba,
                    effective_speed_x: p.speed_x,
                    fifo_fill: p.fifo_fill,
                    drive_buffer_fill: p.drive_buffer_fill,
                };
                self.send_to_owner(&job.owner, &Event::Telemetry { job: job.id.clone(), sample });
            }
        };
        let request =
            BurnRequest { drive, image: &image, image_bytes: job.image_bytes, options: &job.options, cancel: &cancel };
        crate::log(&format!("burn {} on {}: started ({} bytes)", job.id, drive.id, job.image_bytes));
        // A fresh look at the drive first: an image that cannot go on it is refused before the
        // laser starts, with a reason, instead of failing somewhere inside the burn tool.
        let fresh = self.backend.probe(drive);
        self.lock().media.insert(drive.id.clone(), (fresh.clone(), Instant::now()));
        let outcome = match fresh.refusal(job.image_bytes) {
            Some(reason) => Err(reason),
            None => self.backend.burn(&request, &mut on_progress),
        };
        let canceled = cancel.load(Ordering::SeqCst);
        let (state, fraction, message, phase) = match &outcome {
            Ok(()) => (JobState::Done, Some(1.0), "Done".to_owned(), TelemetryPhase::BurnCompleted),
            Err(_) if canceled => (JobState::Canceled, None, "Canceled".to_owned(), TelemetryPhase::Canceled),
            Err(e) => (JobState::Failed, None, e.clone(), TelemetryPhase::BurnFailed),
        };
        crate::log(&format!("burn {} on {}: {}", job.id, drive.id, message));
        let sample = TelemetrySample {
            drive_id: drive.id.clone(),
            phase,
            fraction: fraction.unwrap_or(0.0),
            current_lba: if state == JobState::Done { total_lba } else { 0 },
            total_lba,
            effective_speed_x: 0.0,
            fifo_fill: 0.0,
            drive_buffer_fill: 0.0,
        };
        self.send_to_owner(&job.owner, &Event::Telemetry { job: job.id.clone(), sample });
        self.update(
            &job.id,
            |j| {
                j.state = state;
                j.fraction = fraction;
                j.message = message;
            },
            Save::Yes,
        );
        self.lock().cancels.remove(&job.id);
        self.lock().media.remove(&drive.id);
        if state == JobState::Done {
            // The disc is the deliverable; the staged copies can go.
            let _ = std::fs::remove_file(self.job_dir(&job.id).join(IMAGE_FILE));
            let _ = std::fs::remove_file(self.job_dir(&job.id).join(MASTERED_FILE));
        }
        self.resend_queue_positions(&drive.id);
    }
}
