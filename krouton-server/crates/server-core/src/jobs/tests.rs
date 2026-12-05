#![allow(clippy::unwrap_used, clippy::indexing_slicing, clippy::cast_possible_truncation)]

use super::*;
use crate::config::BackendKind;
use crate::testutil::TempDir;
use krsp::control::{BurnOptions, UploadContent};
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
        let s = Submission { owner, job, drive: "sim-1", label: "L", content: UploadContent::Image, options: &options };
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
