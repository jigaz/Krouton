//! What a job manager tells connections: events for one owner's jobs, and who receives them.

use super::{EVENT_BACKLOG, Job, JobManager, State, unix_now};
use krsp::control::{JobInfo, JobState};
use krsp::telemetry::TelemetrySample;
use std::sync::atomic::Ordering;
use std::sync::mpsc::{Receiver, SyncSender, TrySendError, sync_channel};

/// Wakes a connection's thread when an event is queued for it (see `Inbox::waker`).
pub struct Waker(Box<dyn Fn() + Send + Sync>);

impl Waker {
    pub fn new(wake: impl Fn() + Send + Sync + 'static) -> Self {
        Self(Box::new(wake))
    }

    fn wake(&self) {
        (self.0)();
    }
}

impl std::fmt::Debug for Waker {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("Waker")
    }
}

#[derive(Debug)]
pub(super) struct Subscriber {
    id: u64,
    owner: String,
    tx: SyncSender<Event>,
    waker: Option<Waker>,
}

/// What a connection receives about its owner's jobs.
/// Whether a job update also rewrites the job's `job.json`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Save {
    /// Write it: the update changes something a restart must remember.
    Yes,
    /// Only tell the owner: progress is not stored, and the file is written rarely.
    No,
}

impl Save {
    #[must_use]
    pub fn when(save: bool) -> Self {
        if save { Self::Yes } else { Self::No }
    }
}

#[derive(Clone, Debug, PartialEq)]
pub enum Event {
    Job(JobInfo),
    Telemetry { job: String, sample: TelemetrySample },
}

impl JobManager {
    /// Registers a connection for `owner`'s events; `waker` is called after each one is queued.
    /// Drop the receiver (or call [`JobManager::unsubscribe`]) to unsubscribe.
    pub fn subscribe(&self, owner: &str, waker: Option<Waker>) -> (u64, Receiver<Event>) {
        let (tx, rx) = sync_channel(EVENT_BACKLOG);
        let id = self.next_subscriber.fetch_add(1, Ordering::SeqCst);
        self.lock().subscribers.push(Subscriber { id, owner: owner.to_owned(), tx, waker });
        (id, rx)
    }

    pub fn unsubscribe(&self, id: u64) {
        self.lock().subscribers.retain(|s| s.id != id);
    }

    pub(super) fn send_to_owner(&self, owner: &str, event: &Event) {
        self.lock().subscribers.retain(|s| {
            if s.owner != owner {
                return true;
            }
            match s.tx.try_send(event.clone()) {
                Ok(()) => {
                    if let Some(waker) = &s.waker {
                        waker.wake();
                    }
                    true
                }
                Err(TrySendError::Full(_)) => true,
                Err(TrySendError::Disconnected(_)) => false,
            }
        });
    }

    pub(super) fn job_info_in(state: &State, job: &Job) -> JobInfo {
        let ahead = state
            .jobs
            .values()
            .filter(|o| o.drive == job.drive && o.id != job.id)
            .filter(|o| match o.state {
                JobState::Burning | JobState::Verifying => {
                    !matches!(job.state, JobState::Burning | JobState::Verifying)
                }
                JobState::Queued => {
                    matches!(job.state, JobState::Receiving | JobState::Mastering)
                        || (job.state == JobState::Queued && o.queue_order < job.queue_order)
                }
                _ => false,
            })
            .count();
        JobInfo {
            job: job.id.clone(),
            drive: job.drive.clone(),
            label: job.label.clone(),
            state: job.state,
            fraction: job.fraction,
            queue_ahead: if job.state.is_terminal() { 0 } else { u32::try_from(ahead).unwrap_or(u32::MAX) },
            message: job.message.clone(),
        }
    }

    /// Applies `change` to a job, stamps `updated_at`, tells the owner, and writes `job.json` when
    /// `save` is [`Save::Yes`].
    pub(super) fn update(&self, job_id: &str, change: impl FnOnce(&mut Job), save: Save) {
        let (snapshot, info) = {
            let mut state = self.lock();
            let Some(job) = state.jobs.get_mut(job_id) else { return };
            change(job);
            job.updated_at = unix_now();
            let snapshot = job.clone();
            let info = Self::job_info_in(&state, &snapshot);
            (snapshot, info)
        };
        if save == Save::Yes {
            self.save_job(&snapshot);
        }
        self.send_to_owner(&snapshot.owner, &Event::Job(info));
    }

    /// Re-sends job info to every owner with a job on `drive`, since their queue positions moved.
    pub(super) fn resend_queue_positions(&self, drive: &str) {
        let infos: Vec<(String, JobInfo)> = {
            let state = self.lock();
            state
                .jobs
                .values()
                .filter(|j| {
                    j.drive == drive && matches!(j.state, JobState::Receiving | JobState::Mastering | JobState::Queued)
                })
                .map(|j| (j.owner.clone(), Self::job_info_in(&state, j)))
                .collect()
        };
        for (owner, info) in infos {
            self.send_to_owner(&owner, &Event::Job(info));
        }
    }
}
