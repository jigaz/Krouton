//! The server's drives as clients see them: what each holds and writes, its queue, and eject.

use super::{Job, JobManager, MEDIA_CACHE};
use crate::backend::{Drive, DriveProbe};
use krsp::control::{DriveInfo, JobState, MediaState};
use std::time::Instant;

impl JobManager {
    pub fn eject(&self, drive: &str) -> Result<(), String> {
        let d = self.drives.iter().find(|d| d.id == drive).ok_or("Unknown drive")?;
        let busy = self
            .lock()
            .jobs
            .values()
            .any(|j| j.drive == drive && matches!(j.state, JobState::Burning | JobState::Verifying));
        if busy {
            return Err("The drive is burning".into());
        }
        self.lock().media.remove(drive);
        self.backend.eject(d)
    }

    /// The disc families the server's drives write together, for the Bonjour hint: a drive whose
    /// backend cannot tell counts as writing every family.
    #[must_use]
    pub fn writable_families(&self) -> u32 {
        self.drive_infos().iter().fold(0, |writes, d| writes | d.writes.unwrap_or(krsp::identity::caps::WRITES_ANY))
    }

    #[must_use]
    pub fn drive_infos(&self) -> Vec<DriveInfo> {
        self.drives
            .iter()
            .map(|d| {
                let (queue, busy) = {
                    let state = self.lock();
                    let active = |j: &&Job| {
                        j.drive == d.id
                            && matches!(
                                j.state,
                                JobState::Mastering | JobState::Queued | JobState::Burning | JobState::Verifying
                            )
                    };
                    let queue = state.jobs.values().filter(active).count();
                    let busy = state
                        .jobs
                        .values()
                        .any(|j| j.drive == d.id && matches!(j.state, JobState::Burning | JobState::Verifying));
                    (u32::try_from(queue).unwrap_or(u32::MAX), busy)
                };
                let probe = self.cached_probe(d, busy);
                DriveInfo {
                    id: d.id.clone(),
                    name: d.name.clone(),
                    media: probe.media,
                    queued_jobs: queue,
                    busy,
                    writes: probe.writes,
                    disc: probe.disc,
                    free_bytes: probe.disc_free_bytes,
                }
            })
            .collect()
    }

    /// What the drive writes and holds, from a probe at most `MEDIA_CACHE` old. A drive that is
    /// burning is never queried: it keeps what was last known of it, with its disc as blank.
    fn cached_probe(&self, drive: &Drive, busy: bool) -> DriveProbe {
        let cached = self.lock().media.get(&drive.id).cloned();
        if busy {
            let mut known = cached.map(|(probe, _)| probe).unwrap_or_default();
            known.media = MediaState::Blank;
            return known;
        }
        if let Some((probe, at)) = cached
            && at.elapsed() < MEDIA_CACHE
        {
            return probe;
        }
        let probe = self.backend.probe(drive);
        self.lock().media.insert(drive.id.clone(), (probe.clone(), Instant::now()));
        probe
    }
}
