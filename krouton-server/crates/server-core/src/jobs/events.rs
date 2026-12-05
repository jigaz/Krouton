//! What a job manager tells connections: events for one owner's jobs, and who receives them.

use super::{EVENT_BACKLOG, Job, JobManager, State, unix_now};
use krsp::control::{JobInfo, JobState};
use krsp::telemetry::TelemetrySample;
use std::sync::atomic::Ordering;
use std::sync::mpsc::{Receiver, SyncSender, TrySendError, sync_channel};

/// Wakes a connection's thread when an event is queued for it (see `Inbox::notifier`).
pub struct Notify(Box<dyn Fn() + Send + Sync>);

impl Notify {
    pub fn new(wake: impl Fn() + Send + Sync + 'static) -> Self {
        Self(Box::new(wake))
    }

    fn wake(&self) {
        (self.0)();
    }
}

impl std::fmt::Debug for Notify {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("Notify")
    }
}

#[derive(Debug)]
pub(super) struct Subscriber {
    id: u64,
    owner: String,
    tx: SyncSender<Event>,
    notify: Option<Notify>,
}

/// What a connection receives about its owner's jobs.
#[derive(Clone, Debug, PartialEq)]
pub enum Event {
    Job(JobInfo),
    Telemetry { job: String, sample: TelemetrySample },
}

impl JobManager {
    /// Registers a connection for `owner`'s events; `notify` is called after each one is queued.
    /// Drop the receiver (or call [`JobManager::unsubscribe`]) to unsubscribe.
    pub fn subscribe(&self, owner: &str, notify: Option<Notify>) -> (u64, Receiver<Event>) {
        let (tx, rx) = sync_channel(EVENT_BACKLOG);
        let id = self.next_subscriber.fetch_add(1, Ordering::SeqCst);
        self.lock().subscribers.push(Subscriber { id, owner: owner.to_owned(), tx, notify });
        (id, rx)
    }

    pub fn unsubscribe(&self, id: u64) {
        self.lock().subscribers.retain(|s| s.id != id);
    }

    pub(super) fn emit(&self, owner: &str, event: &Event) {
        self.lock().subscribers.retain(|s| {
            if s.owner != owner {
                return true;
            }
            match s.tx.try_send(event.clone()) {
                Ok(()) => {
                    if let Some(notify) = &s.notify {
                        notify.wake();
                    }
                    true
                }
                Err(TrySendError::Full(_)) => true,
                Err(TrySendError::Disconnected(_)) => false,
            }
        });
    }

    pub(super) fn info(state: &State, job: &Job) -> JobInfo {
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
                        || (job.state == JobState::Queued && o.seq < job.seq)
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

    pub(super) fn update(&self, job_id: &str, change: impl FnOnce(&mut Job), persist: bool) {
        let (snapshot, info) = {
            let mut state = self.lock();
            let Some(job) = state.jobs.get_mut(job_id) else { return };
            change(job);
            job.updated = unix_now();
            let snapshot = job.clone();
            let info = Self::info(&state, &snapshot);
            (snapshot, info)
        };
        if persist {
            self.persist(&snapshot);
        }
        self.emit(&snapshot.owner, &Event::Job(info));
    }

    /// Re-sends job info to every owner with a job on `drive`, since their queue positions moved.
    pub(super) fn publish_queue(&self, drive: &str) {
        let infos: Vec<(String, JobInfo)> = {
            let state = self.lock();
            state
                .jobs
                .values()
                .filter(|j| {
                    j.drive == drive && matches!(j.state, JobState::Receiving | JobState::Mastering | JobState::Queued)
                })
                .map(|j| (j.owner.clone(), Self::info(&state, j)))
                .collect()
        };
        for (owner, info) in infos {
            self.emit(&owner, &Event::Job(info));
        }
    }
}
