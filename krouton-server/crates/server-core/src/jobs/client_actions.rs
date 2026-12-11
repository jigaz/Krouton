//! What a client may ask about its own jobs: their state, the list, and canceling one.

use super::{Job, JobManager, Save};
use krsp::control::{JobInfo, JobState};
use std::sync::atomic::Ordering;

impl JobManager {
    #[must_use]
    pub fn job_info(&self, owner: &str, job_id: &str) -> Option<JobInfo> {
        let state = self.lock();
        let job = state.jobs.get(job_id).filter(|j| j.owner == owner)?;
        Some(Self::job_info_in(&state, job))
    }

    #[must_use]
    pub fn jobs_of(&self, owner: &str) -> Vec<JobInfo> {
        let state = self.lock();
        let mut jobs: Vec<&Job> = state.jobs.values().filter(|j| j.owner == owner).collect();
        jobs.sort_by_key(|j| j.queue_order);
        jobs.into_iter().map(|j| Self::job_info_in(&state, j)).collect()
    }

    /// Cancels a job of `owner`. Returns false if there is no such job (or it belongs to someone else).
    pub fn cancel(&self, owner: &str, job_id: &str) -> bool {
        let state = self.lock();
        let Some(job) = state.jobs.get(job_id).filter(|j| j.owner == owner) else { return false };
        if let (JobState::Mastering, Some(flag)) = (job.state, state.cancels.get(job_id)) {
            // The mastering worker has it: it stops and marks the job canceled.
            flag.store(true, Ordering::SeqCst);
            return true;
        }
        match job.state {
            JobState::Burning | JobState::Verifying => {
                if let Some(flag) = state.cancels.get(job_id) {
                    flag.store(true, Ordering::SeqCst);
                }
                true
            }
            JobState::Receiving | JobState::Mastering | JobState::Queued => {
                let drive = job.drive.clone();
                drop(state);
                self.update(
                    job_id,
                    |j| {
                        j.state = JobState::Canceled;
                        j.fraction = None;
                        j.message = "Canceled".into();
                    },
                    Save::Yes,
                );
                self.resend_queue_positions(&drive);
                true
            }
            _ => true,
        }
    }
}
