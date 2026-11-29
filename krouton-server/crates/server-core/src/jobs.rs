// MARK: - jobs.rs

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
//! * Finished images are deleted right away; failed, cancelled and abandoned ones are kept for
//!   `keep_incomplete_hours` so the app can retry or resume without uploading again.

use crate::backend::{Backend, BurnRequest, Drive, DriveProbe, Progress, Stage};
use crate::config::Config;
use crate::pairing_window::unix_now;
use crate::store::{IMAGE_FILE, StagedImage};
use krsp::control::{BurnOptions, Content, DriveInfo, JobInfo, JobState, MediaState};
use krsp::json::{self, Value};
use krsp::telemetry::{TelemetryPhase, TelemetrySample};
use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::mpsc::{Receiver, SyncSender, TrySendError, sync_channel};
use std::sync::{Arc, Condvar, Mutex, MutexGuard, Weak};
use std::time::{Duration, Instant};

mod mastering;
mod uploads;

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
struct Subscriber {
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

#[derive(Clone, Debug)]
pub struct Job {
    pub id: String,
    pub owner: String,
    pub drive: String,
    pub label: String,
    pub content: Content,
    pub options: BurnOptions,
    pub state: JobState,
    pub fraction: Option<f64>,
    pub message: String,
    pub created: u64,
    pub updated: u64,
    pub image_bytes: u64,
    seq: u64,
}

#[derive(Debug, Default)]
struct State {
    jobs: HashMap<String, Job>,
    cancels: HashMap<String, Arc<AtomicBool>>,
    /// The last probe of each drive, and when it was taken.
    media: HashMap<String, (DriveProbe, Instant)>,
    subscribers: Vec<Subscriber>,
    /// Job directories being opened by `begin_upload` or deleted by `prune`, by lowercased id,
    /// with the owner of the job: no other submission may touch that directory meanwhile.
    busy_dirs: HashMap<String, String>,
    /// The connection holding each job directory's upload, by lowercased id (`jobs/uploads.rs`).
    uploads: HashMap<String, Weak<UploadSlot>>,
    shutting_down: bool,
}

/// Holds a job directory in `State::busy_dirs` and releases it when dropped.
struct DirReservation<'m> {
    manager: &'m JobManager,
    key: String,
}

impl Drop for DirReservation<'_> {
    fn drop(&mut self) {
        self.manager.lock().busy_dirs.remove(&self.key);
    }
}

/// The key two job ids share when they name one directory on a case-insensitive file system
/// (APFS and NTFS by default). Identifiers are ASCII (`is_safe_identifier`), so ASCII folding is
/// exact.
fn dir_key(job_id: &str) -> String {
    job_id.to_ascii_lowercase()
}

#[derive(Debug)]
pub struct JobManager {
    pub config: Config,
    backend: Box<dyn Backend>,
    drives: Vec<Drive>,
    file_systems: Vec<String>,
    state: Mutex<State>,
    wake: Condvar,
    seq: AtomicU64,
    next_subscriber: AtomicU64,
}

/// A client's `submit`, as `begin_upload` takes it.
#[derive(Clone, Copy, Debug)]
pub struct Submission<'a> {
    pub owner: &'a str,
    pub job: &'a str,
    pub drive: &'a str,
    pub label: &'a str,
    pub content: Content,
    pub options: &'a BurnOptions,
}

/// Why a submission was refused, mapped to a protocol error code by the session.
#[derive(Debug, PartialEq, Eq)]
pub enum SubmitError {
    UnknownDrive,
    UnknownJob,
    AlreadySubmitted,
    TooLarge,
    NoSpace {
        free: u64,
        needed: u64,
    },
    UnsupportedSectorSize(u32),
    /// A `files` job on a server whose backend cannot build images (no xorriso).
    MasteringUnavailable,
    Io(String),
}

impl JobManager {
    /// Discovers drives, reloads jobs from the spool directory and returns the manager. Call
    /// [`JobManager::start_workers`] to begin burning.
    pub fn new(config: Config, backend: Box<dyn Backend>) -> std::io::Result<Arc<Self>> {
        std::fs::create_dir_all(&config.spool_dir)?;
        let drives = backend.discover();
        let file_systems = backend.file_systems().into_iter().map(str::to_owned).collect();
        let manager = Arc::new(Self {
            config,
            backend,
            drives,
            file_systems,
            state: Mutex::new(State::default()),
            wake: Condvar::new(),
            seq: AtomicU64::new(1),
            next_subscriber: AtomicU64::new(1),
        });
        manager.reload();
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
    pub fn file_systems(&self) -> &[String] {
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

    /// Spawns one worker per drive plus a janitor that prunes old uploads hourly.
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
                .min_by_key(|j| j.seq)
                .map(|j| j.id.clone());
            if let Some(id) = next {
                let job = state.jobs.get_mut(&id)?;
                job.state = JobState::Burning;
                job.fraction = Some(0.0);
                job.message = "Starting".into();
                job.updated = unix_now();
                let snapshot = job.clone();
                state.cancels.insert(id, Arc::new(AtomicBool::new(false)));
                drop(state);
                self.persist(&snapshot);
                self.publish_queue(drive);
                return Some(snapshot);
            }
            state = self.wake.wait(state).unwrap_or_else(std::sync::PoisonError::into_inner);
        }
    }

    fn drive_loop(&self, drive: &Drive) {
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
                stage_changed,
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
                    fifo_fill: p.fifo,
                    drive_buffer_fill: p.buffer,
                };
                self.emit(&job.owner, &Event::Telemetry { job: job.id.clone(), sample });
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
        let cancelled = cancel.load(Ordering::SeqCst);
        let (state, fraction, message, phase) = match &outcome {
            Ok(()) => (JobState::Done, Some(1.0), "Done".to_owned(), TelemetryPhase::BurnCompleted),
            Err(_) if cancelled => (JobState::Cancelled, None, "Cancelled".to_owned(), TelemetryPhase::Cancelled),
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
        self.emit(&job.owner, &Event::Telemetry { job: job.id.clone(), sample });
        self.update(
            &job.id,
            |j| {
                j.state = state;
                j.fraction = fraction;
                j.message = message;
            },
            true,
        );
        self.lock().cancels.remove(&job.id);
        self.lock().media.remove(&drive.id);
        if state == JobState::Done {
            // The disc is the deliverable; the staged copies can go.
            let _ = std::fs::remove_file(self.job_dir(&job.id).join(IMAGE_FILE));
            let _ = std::fs::remove_file(self.job_dir(&job.id).join(MASTERED_FILE));
        }
        self.publish_queue(&drive.id);
    }

    // MARK: Submission and uploads

    /// Validates a submission and opens (or resumes) its staging directory. If another connection
    /// of the same Mac holds this job's upload, this one takes it over: the other connection's
    /// handle is emptied (after any extent it is writing is durable) before the files are opened.
    pub fn begin_upload(
        &self,
        submission: &Submission<'_>,
        manifest: &krsp::manifest::TransferManifest,
    ) -> Result<UploadHandle, SubmitError> {
        let Submission { owner, job: job_id, drive, label, content, options } = *submission;
        if !self.drives.iter().any(|d| d.id == drive) {
            return Err(SubmitError::UnknownDrive);
        }
        if content == Content::Files && self.file_systems.is_empty() {
            return Err(SubmitError::MasteringUnavailable);
        }
        if manifest.sector_size != 2048 {
            return Err(SubmitError::UnsupportedSectorSize(manifest.sector_size));
        }
        let bytes = manifest.image_bytes();
        if bytes > self.config.max_image_bytes {
            return Err(SubmitError::TooLarge);
        }
        // One guarded step from here to the job's insertion: the directory is reserved under the
        // lock, so a second submission of the same id (in any letter case) cannot open, discard
        // or prune the staging files while this one is opening them.
        let (_reservation, previous) = self.reserve_dir(owner, job_id)?;
        // Newest connection wins. Once the old slot is empty the old connection can neither write
        // nor finish, so the job's state read next is the one this submission works from.
        self.take_over_upload(previous, job_id);
        let moved_on = self
            .lock()
            .jobs
            .get(job_id)
            .is_some_and(|j| !matches!(j.state, JobState::Receiving | JobState::Failed | JobState::Cancelled));
        if moved_on {
            // The old connection finished the upload just before it was taken over.
            return Err(SubmitError::AlreadySubmitted);
        }
        let dir = self.job_dir(job_id);
        // How much is already staged, read without creating or truncating anything, so a
        // submission refused for lack of space leaves the disk as it was.
        let already = u64::try_from(crate::store::committed_extents(&dir, manifest))
            .unwrap_or(0)
            .saturating_mul(manifest.extent_bytes());
        // A folder needs room for the upload, the unpacked files and the image built from them.
        let copies = if content == Content::Files { 3 } else { 1 };
        let needed = bytes.saturating_mul(copies).saturating_sub(already).saturating_add(self.config.min_free_bytes);
        let free = crate::fsutil::free_bytes(&self.config.spool_dir).unwrap_or(0);
        if free < needed {
            return Err(SubmitError::NoSpace { free, needed });
        }
        let staged = StagedImage::open(&dir, manifest).map_err(|e| SubmitError::Io(e.to_string()))?;
        let handle = UploadHandle::new(job_id, staged);
        let now = unix_now();
        let job = Job {
            id: job_id.to_owned(),
            owner: owner.to_owned(),
            drive: drive.to_owned(),
            label: label.to_owned(),
            content,
            options: options.clone(),
            state: JobState::Receiving,
            fraction: Some(0.0),
            message: "Uploading".into(),
            created: now,
            updated: now,
            image_bytes: bytes,
            seq: self.seq.fetch_add(1, Ordering::SeqCst),
        };
        self.persist(&job);
        self.lock().jobs.insert(job_id.to_owned(), job);
        self.register_upload(&handle);
        self.publish_queue(drive);
        Ok(handle)
    }

    /// Checks that `owner` may stage `job_id` and reserves its directory until the returned
    /// guard drops. A job whose id matches another only case-insensitively is refused: on APFS
    /// and NTFS both would share one directory, so one owner could discard another's upload.
    /// Also returns the slot of the connection holding the job's upload now, for a takeover.
    fn reserve_dir(
        &self,
        owner: &str,
        job_id: &str,
    ) -> Result<(DirReservation<'_>, Option<Weak<UploadSlot>>), SubmitError> {
        let key = dir_key(job_id);
        let mut state = self.lock();
        let holder = state
            .jobs
            .values()
            .find(|j| j.id.eq_ignore_ascii_case(job_id))
            .map(|j| (j.owner.as_str(), j.id == job_id, j.state))
            .or_else(|| state.busy_dirs.get(&key).map(|o| (o.as_str(), false, JobState::Receiving)));
        if let Some((holder, same_id, job_state)) = holder {
            if holder != owner {
                // Never reveal that someone else's job exists.
                return Err(SubmitError::UnknownJob);
            }
            let retryable = matches!(job_state, JobState::Receiving | JobState::Failed | JobState::Cancelled);
            if !same_id || !retryable || state.busy_dirs.contains_key(&key) {
                return Err(SubmitError::AlreadySubmitted);
            }
        }
        state.busy_dirs.insert(key.clone(), owner.to_owned());
        // Only the owner's own job gets here (another Mac's was refused above).
        let previous = state.uploads.remove(&key);
        Ok((DirReservation { manager: self, key }, previous))
    }

    /// Whether `owner`'s job `job_id` already has every extent of `manifest` and has moved on
    /// (mastering, queued, burning or done), so a resubmission of it needs no upload. The stored
    /// manifest must match, root and all: the client proves it is sending the same image.
    #[must_use]
    pub fn holds_upload(&self, owner: &str, job_id: &str, manifest: &krsp::manifest::TransferManifest) -> bool {
        let moved_on = self.lock().jobs.get(job_id).is_some_and(|j| {
            j.owner == owner && !matches!(j.state, JobState::Receiving | JobState::Failed | JobState::Cancelled)
        });
        moved_on && crate::store::load_manifest(&self.job_dir(job_id)).is_ok_and(|stored| stored == *manifest)
    }

    /// Reports upload progress (throttled by the caller) to the owner's connections, and writes
    /// `job.json` when `persist` (the caller does that rarely: the file holds no progress).
    pub fn upload_progress(&self, job_id: &str, committed: usize, total: usize, persist: bool) {
        #[allow(clippy::cast_precision_loss)]
        let f = committed as f64 / total.max(1) as f64;
        self.update(job_id, |j| j.fraction = Some(f), persist);
    }

    /// Called once the last extent is durable: seals the upload and queues the burn (or, for a
    /// folder, the mastering step). Only a job still receiving moves on: one cancelled while its
    /// last extent was being written stays cancelled, and one already queued is not queued again.
    /// Refused with [`UploadError::TakenOver`] if a newer connection holds the upload. The handle
    /// holds nothing afterwards.
    pub fn finish_upload(&self, handle: &UploadHandle) -> Result<(), UploadError> {
        // Held to the end: a takeover waits until the job has moved on, then sees that it has.
        let mut slot = handle.slot().lock();
        let staged = slot.as_mut().ok_or(UploadError::TakenOver)?;
        staged.seal()?;
        let job_id = handle.job();
        *slot = None;
        let drive = {
            let state = self.lock();
            match state.jobs.get(job_id) {
                Some(j) if j.state == JobState::Receiving => j.drive.clone(),
                _ => return Ok(()),
            }
        };
        self.update(
            job_id,
            |j| {
                if j.state != JobState::Receiving {
                    return;
                }
                if j.content == Content::Files {
                    j.state = JobState::Mastering;
                    j.fraction = Some(0.0);
                    j.message = "Waiting to build the disc".into();
                } else {
                    j.state = JobState::Queued;
                    j.fraction = None;
                    j.message = "Waiting for the drive".into();
                }
                j.seq = self.seq.fetch_add(1, Ordering::SeqCst);
            },
            true,
        );
        self.wake.notify_all();
        self.publish_queue(&drive);
        drop(slot);
        Ok(())
    }

    // MARK: Client actions

    #[must_use]
    pub fn job_info(&self, owner: &str, job_id: &str) -> Option<JobInfo> {
        let state = self.lock();
        let job = state.jobs.get(job_id).filter(|j| j.owner == owner)?;
        Some(Self::info(&state, job))
    }

    #[must_use]
    pub fn jobs_of(&self, owner: &str) -> Vec<JobInfo> {
        let state = self.lock();
        let mut jobs: Vec<&Job> = state.jobs.values().filter(|j| j.owner == owner).collect();
        jobs.sort_by_key(|j| j.seq);
        jobs.into_iter().map(|j| Self::info(&state, j)).collect()
    }

    /// Cancels a job of `owner`. Returns false if there is no such job (or it belongs to someone else).
    pub fn cancel(&self, owner: &str, job_id: &str) -> bool {
        let state = self.lock();
        let Some(job) = state.jobs.get(job_id).filter(|j| j.owner == owner) else { return false };
        if let (JobState::Mastering, Some(flag)) = (job.state, state.cancels.get(job_id)) {
            // The mastering worker has it: it stops and marks the job cancelled.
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
                        j.state = JobState::Cancelled;
                        j.fraction = None;
                        j.message = "Cancelled".into();
                    },
                    true,
                );
                self.publish_queue(&drive);
                true
            }
            _ => true,
        }
    }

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
    pub fn advertised_writes(&self) -> u32 {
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
                let probe = self.probe(d, busy);
                DriveInfo {
                    id: d.id.clone(),
                    name: d.name.clone(),
                    media: probe.media,
                    queue,
                    busy,
                    writes: probe.writes,
                    disc: probe.disc,
                    free_bytes: probe.free_bytes,
                }
            })
            .collect()
    }

    /// What the drive writes and holds, from a probe at most `MEDIA_CACHE` old. A drive that is
    /// burning is never queried: it keeps what was last known of it, with its disc as blank.
    fn probe(&self, drive: &Drive, busy: bool) -> DriveProbe {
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

    // MARK: Subscriptions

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

    fn emit(&self, owner: &str, event: &Event) {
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

    // MARK: Internals

    fn info(state: &State, job: &Job) -> JobInfo {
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

    fn update(&self, job_id: &str, change: impl FnOnce(&mut Job), persist: bool) {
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
    fn publish_queue(&self, drive: &str) {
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

    fn persist(&self, job: &Job) {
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
            ("created", job.created.into()),
            ("updated", job.updated.into()),
            ("imageBytes", job.image_bytes.into()),
            ("seq", job.seq.into()),
        ]);
        let dir = self.job_dir(&job.id);
        if dir.exists() {
            let _ = crate::store::write_atomically(&dir.join(JOB_FILE), value.to_json().as_bytes());
        }
    }

    fn reload(&self) {
        let Ok(entries) = std::fs::read_dir(&self.config.spool_dir) else { return };
        let mut max_seq = 0;
        let mut state = self.lock();
        for entry in entries.flatten() {
            let Some(job) = std::fs::read(entry.path().join(JOB_FILE))
                .ok()
                .and_then(|b| json::parse(&b).ok())
                .and_then(|v| parse_job(&v))
            else {
                continue;
            };
            max_seq = max_seq.max(job.seq);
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
        self.seq.store(max_seq + 1, Ordering::SeqCst);
        let changed: Vec<Job> = state.jobs.values().filter(|j| j.state == JobState::Failed).cloned().collect();
        drop(state);
        for job in changed {
            self.persist(&job);
        }
    }

    /// The file a job's burn reads.
    fn burn_file(content: Content) -> &'static str {
        match content {
            Content::Image => IMAGE_FILE,
            Content::Files => MASTERED_FILE,
        }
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
                    JobState::Done => now.saturating_sub(j.updated) > 24 * 3600,
                    JobState::Failed | JobState::Cancelled | JobState::Receiving => {
                        now.saturating_sub(j.updated) > keep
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
        content: s("content").map_or(Some(Content::Image), |c| Content::from_wire(&c))?,
        options: BurnOptions {
            speed: u32::try_from(n("speed")?).ok()?,
            verify: b("verify")?,
            simulate: b("simulate")?,
            eject: b("eject")?,
        },
        state: JobState::from_wire(&s("state")?)?,
        fraction: None,
        message: s("message")?,
        created: n("created")?,
        updated: n("updated")?,
        image_bytes: n("imageBytes")?,
        seq: n("seq")?,
    })
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::indexing_slicing, clippy::cast_possible_truncation)]
mod tests {
    use super::*;
    use crate::config::BackendKind;
    use crate::testutil::TempDir;
    use krsp::manifest::TransferManifest;

    fn manager(tmp: &TempDir) -> Arc<JobManager> {
        let mut config = Config::defaults(tmp.path());
        config.backend = BackendKind::Simulate;
        config.simulate_drives = 1;
        config.min_free_bytes = 0;
        let backend = crate::backend::from_config(&config);
        JobManager::new(config, backend).unwrap()
    }

    /// While one submission is between its checks and registering the job (or `prune` is
    /// deleting the directory), a second submission of the same id, in any case, is refused
    /// without touching the staging files.
    #[test]
    fn a_job_directory_being_opened_cannot_be_opened_again() {
        let tmp = TempDir::new("jobs-reserve");
        let jobs = manager(&tmp);
        let image: Vec<u8> = (0..16usize * 2048).map(|i| (i * 13) as u8).collect();
        let manifest = TransferManifest::from_image(&image, 2048, 4).unwrap();
        let mut other = image.clone();
        other[0] ^= 1;
        let other_manifest = TransferManifest::from_image(&other, 2048, 4).unwrap();
        let options = BurnOptions { speed: 0, verify: false, simulate: false, eject: false };
        let submit = |owner, job, m| {
            let s = Submission { owner, job, drive: "sim-1", label: "L", content: Content::Image, options: &options };
            jobs.begin_upload(&s, m).map(|_| ())
        };

        let (reservation, _) = jobs.reserve_dir("mac", "Race").unwrap();
        assert_eq!(submit("mac", "Race", &other_manifest), Err(SubmitError::AlreadySubmitted));
        assert_eq!(submit("mac", "race", &other_manifest), Err(SubmitError::AlreadySubmitted));
        assert_eq!(submit("other", "RACE", &other_manifest), Err(SubmitError::UnknownJob));
        assert!(!jobs.job_dir("Race").exists());
        drop(reservation);
        assert_eq!(submit("mac", "Race", &manifest), Ok(()));
        assert_eq!(jobs.jobs_of("mac").len(), 1);
    }
}
