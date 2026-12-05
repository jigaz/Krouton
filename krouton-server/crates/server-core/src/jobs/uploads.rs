// MARK: - jobs/uploads.rs

//! Who may write a job's staging files: one connection at a time, and the newest one wins.
//!
//! `begin_upload` hands the connection an [`UploadHandle`]. The staged files live in a shared
//! slot (`Mutex<Option<StagedImage>>`) that the job manager also remembers (weakly) per job
//! directory. When another connection of the same Mac submits the same job while the first still
//! holds it (say, the app reconnected after a drop the server has not noticed yet), the new
//! `begin_upload` empties the old slot under its lock before it opens the files itself:
//!
//! * an extent the old connection is writing at that moment finishes first (it is verified and
//!   durable, so the new connection resumes with it);
//! * the old connection's file handles are closed, and every later write, bitmap query or
//!   `finish_upload` through its handle is refused with [`UploadError::TakenOver`];
//! * only then does the new connection open the directory, so a different manifest discards files
//!   nobody else holds open, and nothing the old connection sends lands under the new one.
//!
//! Lock order is slot, then manager state: `finish_upload` changes the job's state while it holds
//! the slot, and `begin_upload` never waits for a slot while holding the state lock.

use super::{JobManager, dir_key};
use crate::store::StagedImage;
use krsp::manifest::ExtentBitmap;
use std::sync::{Arc, Mutex, MutexGuard, Weak};

/// The staged files of one upload, shared between the connection writing them and the job
/// manager (which can empty it to hand the upload to a newer connection).
#[derive(Debug)]
pub(super) struct UploadSlot {
    staged: Mutex<Option<StagedImage>>,
}

impl UploadSlot {
    pub(super) fn lock(&self) -> MutexGuard<'_, Option<StagedImage>> {
        self.staged.lock().unwrap_or_else(std::sync::PoisonError::into_inner)
    }
}

/// Why a write through an [`UploadHandle`] was refused.
#[derive(Debug)]
pub enum UploadError {
    /// A newer connection of the same Mac took the upload over; this handle writes nothing more.
    TakenOver,
    Io(std::io::Error),
}

impl std::fmt::Display for UploadError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::TakenOver => f.write_str("the upload continued on a newer connection"),
            Self::Io(e) => e.fmt(f),
        }
    }
}

impl From<std::io::Error> for UploadError {
    fn from(e: std::io::Error) -> Self {
        Self::Io(e)
    }
}

/// One connection's right to write one job's staging files, until a newer connection of the same
/// Mac takes it over or the upload finishes.
#[derive(Debug)]
pub struct UploadHandle {
    job: String,
    slot: Arc<UploadSlot>,
}

impl UploadHandle {
    pub(super) fn new(job: &str, staged: StagedImage) -> Self {
        Self { job: job.to_owned(), slot: Arc::new(UploadSlot { staged: Mutex::new(Some(staged)) }) }
    }

    pub(super) fn slot(&self) -> &Arc<UploadSlot> {
        &self.slot
    }

    #[must_use]
    pub fn job(&self) -> &str {
        &self.job
    }

    /// Whether this handle still holds the upload (it was neither taken over nor finished).
    #[must_use]
    pub fn is_held(&self) -> bool {
        self.slot.lock().is_some()
    }

    /// The extents already durable, or `None` once the handle no longer holds the upload.
    #[must_use]
    pub fn committed(&self) -> Option<ExtentBitmap> {
        self.slot.lock().as_ref().map(|s| s.committed().clone())
    }

    #[must_use]
    pub fn is_complete(&self) -> bool {
        self.slot.lock().as_ref().is_some_and(StagedImage::is_complete)
    }

    /// Makes one verified extent durable (see [`StagedImage::commit`]); refused once taken over.
    pub fn commit(&self, index: usize, bytes: &[u8]) -> Result<(), UploadError> {
        let mut slot = self.slot.lock();
        let staged = slot.as_mut().ok_or(UploadError::TakenOver)?;
        staged.commit(index, bytes)?;
        Ok(())
    }
}

impl JobManager {
    /// Empties the slot of whichever connection holds `job_id` now, if any, waiting for a write in
    /// progress to finish. Call with the job directory reserved and without the state lock.
    pub(super) fn take_over_upload(&self, previous: Option<Weak<UploadSlot>>, job_id: &str) {
        let Some(slot) = previous.and_then(|weak| weak.upgrade()) else { return };
        if slot.lock().take().is_some() {
            crate::log(&format!("upload {job_id}: taken over by a newer connection"));
        }
    }

    /// Remembers `handle` as the connection that holds its job's upload. Call with the job
    /// directory reserved.
    pub(super) fn register_upload(&self, handle: &UploadHandle) {
        let mut state = self.lock();
        state.uploads.retain(|_, weak| weak.strong_count() > 0);
        state.uploads.insert(dir_key(handle.job()), Arc::downgrade(handle.slot()));
    }

    /// Whether some connection still holds the upload of `job_id`.
    #[must_use]
    pub fn has_active_uploader(&self, job_id: &str) -> bool {
        let slot = self.lock().uploads.get(&dir_key(job_id)).and_then(Weak::upgrade);
        slot.is_some_and(|s| s.lock().is_some())
    }
}
