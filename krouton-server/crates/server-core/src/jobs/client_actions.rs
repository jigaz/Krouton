//! What a client may ask about its own jobs: their state, the list, and canceling one.

use super::{Event, Job, JobManager, unix_now};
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
        let mut state = self.lock();
        let Some(job_state) = state.jobs.get(job_id).filter(|j| j.owner == owner).map(|j| j.state) else {
            return false;
        };
        if let (JobState::Mastering, Some(flag)) = (job_state, state.cancels.get(job_id)) {
            // The mastering worker has it: it stops and marks the job canceled.
            flag.store(true, Ordering::SeqCst);
            return true;
        }
        match job_state {
            JobState::Burning | JobState::Verifying => {
                if let Some(flag) = state.cancels.get(job_id) {
                    flag.store(true, Ordering::SeqCst);
                }
                true
            }
            JobState::Receiving | JobState::Mastering | JobState::Queued => {
                let Some(job) = state.jobs.get_mut(job_id) else { return false };
                job.state = JobState::Canceled;
                job.fraction = None;
                job.message = "Canceled".into();
                job.updated_at = unix_now();
                let snapshot = job.clone();
                let info = Self::job_info_in(&state, &snapshot);
                drop(state);
                self.save_job(&snapshot);
                self.send_to_owner(&snapshot.owner, &Event::Job(info));
                self.resend_queue_positions(&snapshot.drive);
                true
            }
            _ => true,
        }
    }
}
