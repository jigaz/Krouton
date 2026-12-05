//! A client's submission: validating it, opening (or resuming) its staging directory, and
//! moving the job on once its upload is complete.

use super::{DirReservation, Job, JobManager, Save, UploadError, UploadHandle, UploadSlot, dir_key, unix_now};
use crate::store::StagedImage;
use krsp::control::{BurnOptions, JobState, UploadContent};
use std::sync::Weak;
use std::sync::atomic::Ordering;

/// A client's `submit`, as `begin_upload` takes it.
#[derive(Clone, Copy, Debug)]
pub struct Submission<'a> {
    pub owner: &'a str,
    pub job: &'a str,
    pub drive: &'a str,
    pub label: &'a str,
    pub content: UploadContent,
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
        if content == UploadContent::Files && self.file_systems.is_empty() {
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
            .is_some_and(|j| !matches!(j.state, JobState::Receiving | JobState::Failed | JobState::Canceled));
        if moved_on {
            // The old connection finished the upload just before it was taken over.
            return Err(SubmitError::AlreadySubmitted);
        }
        let dir = self.job_dir(job_id);
        // How much is already staged, read without creating or truncating anything, so a
        // submission refused for lack of space leaves the disk as it was.
        let already = u64::try_from(crate::store::committed_extent_count(&dir, manifest))
            .unwrap_or(0)
            .saturating_mul(manifest.extent_bytes());
        // A folder needs room for the upload, the unpacked files and the image built from them.
        let copies = if content == UploadContent::Files { 3 } else { 1 };
        let needed = bytes.saturating_mul(copies).saturating_sub(already).saturating_add(self.config.min_free_bytes);
        let free = crate::fsutil::available_bytes(&self.config.spool_dir).unwrap_or(0);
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
            created_at: now,
            updated_at: now,
            image_bytes: bytes,
            queue_order: self.next_queue_order.fetch_add(1, Ordering::SeqCst),
        };
        self.save_job(&job);
        self.lock().jobs.insert(job_id.to_owned(), job);
        self.register_upload(&handle);
        self.resend_queue_positions(drive);
        Ok(handle)
    }

    /// Checks that `owner` may stage `job_id` and reserves its directory until the returned
    /// guard drops. A job whose id matches another only case-insensitively is refused: on APFS
    /// and NTFS both would share one directory, so one owner could discard another's upload.
    /// Also returns the slot of the connection holding the job's upload now, for a takeover.
    pub(super) fn reserve_dir(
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
            let retryable = matches!(job_state, JobState::Receiving | JobState::Failed | JobState::Canceled);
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
    pub fn has_complete_upload(&self, owner: &str, job_id: &str, manifest: &krsp::manifest::TransferManifest) -> bool {
        let moved_on = self.lock().jobs.get(job_id).is_some_and(|j| {
            j.owner == owner && !matches!(j.state, JobState::Receiving | JobState::Failed | JobState::Canceled)
        });
        moved_on && crate::store::load_manifest(&self.job_dir(job_id)).is_ok_and(|stored| stored == *manifest)
    }

    /// Reports upload progress (throttled by the caller) to the owner's connections, and writes
    /// `job.json` when `save` is [`Save::Yes`] (the caller does that rarely: the file holds no progress).
    pub fn upload_progress(&self, job_id: &str, committed: usize, total: usize, save: Save) {
        #[allow(clippy::cast_precision_loss)]
        let f = committed as f64 / total.max(1) as f64;
        self.update(job_id, |j| j.fraction = Some(f), save);
    }

    /// Called once the last extent is durable: seals the upload and queues the burn (or, for a
    /// folder, the mastering step). Only a job still receiving moves on: one canceled while its
    /// last extent was being written stays canceled, and one already queued is not queued again.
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
                if j.content == UploadContent::Files {
                    j.state = JobState::Mastering;
                    j.fraction = Some(0.0);
                    j.message = "Waiting to build the disc".into();
                } else {
                    j.state = JobState::Queued;
                    j.fraction = None;
                    j.message = "Waiting for the drive".into();
                }
                j.queue_order = self.next_queue_order.fetch_add(1, Ordering::SeqCst);
            },
            Save::Yes,
        );
        self.wake.notify_all();
        self.resend_queue_positions(&drive);
        drop(slot);
        Ok(())
    }
}
