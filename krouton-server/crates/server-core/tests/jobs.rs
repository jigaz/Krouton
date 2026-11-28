//! The job manager on its own, with the simulated backend and no workers running.
#![allow(clippy::unwrap_used, clippy::indexing_slicing, clippy::cast_possible_truncation)]

use krsp::control::{BurnOptions, Content, JobState};
use krsp::manifest::TransferManifest;
use server_core::config::{BackendKind, Config};
use server_core::jobs::{JobManager, Submission, SubmitError};
use server_core::testutil::TempDir;

/// A cancel that lands while the last extent is being written (the upload's session commits it,
/// then calls `finish_upload`) must not be undone by queuing the burn.
#[test]
fn finishing_an_upload_does_not_revive_a_cancelled_job() {
    let tmp = TempDir::new("jobs-cancel");
    let mut config = Config::defaults(tmp.path());
    config.backend = BackendKind::Simulate;
    config.simulate_drives = 1;
    config.min_free_bytes = 0;
    let backend = server_core::backend::from_config(&config);
    let jobs = JobManager::new(config, backend).unwrap();

    let image: Vec<u8> = (0..32usize * 2048).map(|i| (i * 31) as u8).collect();
    let manifest = TransferManifest::from_image(&image, 2048, 8).unwrap();
    let options = BurnOptions { speed: 0, verify: false, simulate: false, eject: false };
    let submission =
        Submission { owner: "mac", job: "j1", drive: "sim-1", label: "L", content: Content::Image, options: &options };
    let mut staged = jobs.begin_upload(&submission, &manifest).unwrap();
    for i in 0..manifest.extent_count() {
        let r = manifest.byte_range(i);
        staged.commit(i, &image[r.start as usize..r.end as usize]).unwrap();
    }
    assert!(jobs.cancel("mac", "j1"));
    jobs.finish_upload("j1", &mut staged).unwrap();
    assert_eq!(jobs.job_info("mac", "j1").unwrap().state, JobState::Cancelled);
}

// MARK: - Job directories

fn manager(tag: &str, min_free_bytes: u64) -> (TempDir, std::sync::Arc<JobManager>) {
    let tmp = TempDir::new(tag);
    let mut config = Config::defaults(tmp.path());
    config.backend = BackendKind::Simulate;
    config.simulate_drives = 1;
    config.min_free_bytes = min_free_bytes;
    let backend = server_core::backend::from_config(&config);
    let jobs = JobManager::new(config, backend).unwrap();
    (tmp, jobs)
}

fn small_image() -> (Vec<u8>, TransferManifest) {
    let image: Vec<u8> = (0..16usize * 2048).map(|i| (i * 13) as u8).collect();
    let manifest = TransferManifest::from_image(&image, 2048, 4).unwrap();
    (image, manifest)
}

const OPTIONS: BurnOptions = BurnOptions { speed: 0, verify: false, simulate: false, eject: false };

fn submission<'a>(owner: &'a str, job: &'a str) -> Submission<'a> {
    Submission { owner, job, drive: "sim-1", label: "L", content: Content::Image, options: &OPTIONS }
}

/// On APFS and NTFS `ABC` and `abc` are one directory: another Mac that knows a job id must not
/// be able to open (and so discard) that job's staged files by changing its case.
#[test]
fn a_job_id_differing_only_in_case_is_refused() {
    let (tmp, jobs) = manager("jobs-case", 0);
    let (image, manifest) = small_image();
    let mut staged = jobs.begin_upload(&submission("mac-a", "Job-1"), &manifest).unwrap();
    let r = manifest.byte_range(0);
    staged.commit(0, &image[r.start as usize..r.end as usize]).unwrap();
    drop(staged);

    let mut other = image.clone();
    other[0] ^= 1;
    let other_manifest = TransferManifest::from_image(&other, 2048, 4).unwrap();
    for id in ["job-1", "JOB-1"] {
        // Someone else's job: refused as if it did not exist.
        assert_eq!(jobs.begin_upload(&submission("mac-b", id), &other_manifest).err(), Some(SubmitError::UnknownJob));
        // The owner's own job under another spelling: refused, not opened as a second job.
        assert_eq!(
            jobs.begin_upload(&submission("mac-a", id), &other_manifest).err(),
            Some(SubmitError::AlreadySubmitted)
        );
    }
    assert!(jobs.job_info("mac-b", "job-1").is_none());
    // Mac A's upload is intact and resumes where it was.
    assert_eq!(server_core::store::committed_extents(&tmp.path().join("spool/Job-1"), &manifest), 1);
    let resumed = jobs.begin_upload(&submission("mac-a", "Job-1"), &manifest).unwrap();
    assert_eq!(resumed.committed().committed_count(), 1);
}

/// A submission refused for lack of space must leave the disk as it was: no job directory, no
/// `image.part` sized to the whole image.
#[test]
fn a_submission_without_space_creates_nothing() {
    let (tmp, jobs) = manager("jobs-space", u64::MAX / 2);
    let (_, manifest) = small_image();
    let result = jobs.begin_upload(&submission("mac", "j1"), &manifest);
    assert!(matches!(result, Err(SubmitError::NoSpace { .. })), "{result:?}");
    assert!(!tmp.path().join("spool/j1").exists(), "the refused job left files behind");
    assert!(jobs.job_info("mac", "j1").is_none());
}
