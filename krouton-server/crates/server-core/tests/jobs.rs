//! The job manager on its own, with the simulated backend and no workers running.
#![allow(clippy::unwrap_used, clippy::indexing_slicing, clippy::cast_possible_truncation, clippy::panic)]

use krsp::control::{BurnOptions, JobState, UploadContent};
use krsp::manifest::TransferManifest;
use server_core::config::{BackendKind, Config};
use server_core::jobs::{JobManager, Submission, SubmitError, UploadError};
use server_core::testutil::TempDir;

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
    Submission { owner, job, drive: "sim-1", label: "L", content: UploadContent::Image, options: &OPTIONS }
}

/// On APFS and NTFS `ABC` and `abc` are one directory: another Mac that knows a job id must not
/// be able to open (and so discard) that job's staged files by changing its case.
#[test]
fn a_job_id_differing_only_in_case_is_refused() {
    let (tmp, jobs) = manager("jobs-case", 0);
    let (image, manifest) = small_image();
    let staged = jobs.begin_upload(&submission("mac-a", "Job-1"), &manifest).unwrap();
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
    assert_eq!(server_core::store::committed_extent_count(&tmp.path().join("spool/Job-1"), &manifest), 1);
    let resumed = jobs.begin_upload(&submission("mac-a", "Job-1"), &manifest).unwrap();
    assert_eq!(resumed.committed().unwrap().committed_count(), 1);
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

// MARK: - Finishing an upload

/// A cancel that lands while the last extent is being written (the upload's session commits it,
/// then calls `finish_upload`) must not be undone by queuing the burn.
#[test]
fn finishing_an_upload_does_not_revive_a_canceled_job() {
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
    let submission = Submission {
        owner: "mac",
        job: "j1",
        drive: "sim-1",
        label: "L",
        content: UploadContent::Image,
        options: &options,
    };
    let staged = jobs.begin_upload(&submission, &manifest).unwrap();
    for i in 0..manifest.extent_count() {
        let r = manifest.byte_range(i);
        staged.commit(i, &image[r.start as usize..r.end as usize]).unwrap();
    }
    assert!(jobs.cancel("mac", "j1"));
    jobs.finish_upload(&staged).unwrap();
    assert_eq!(jobs.job_info("mac", "j1").unwrap().state, JobState::Canceled);
}

// MARK: - Upload takeover (newest connection wins)

fn extent(image: &[u8], manifest: &TransferManifest, i: usize) -> Vec<u8> {
    let r = manifest.byte_range(i);
    image[r.start as usize..r.end as usize].to_vec()
}

/// A second connection of the same Mac resuming a job another connection is still uploading
/// takes it over: it resumes from the extents already durable, and the first connection's
/// handle refuses every later write and the finish, so nothing it sends lands in the new upload.
#[test]
fn a_newer_connection_takes_over_an_upload_mid_way() {
    let (tmp, jobs) = manager("jobs-takeover", 0);
    let (image, manifest) = small_image();
    let old = jobs.begin_upload(&submission("mac", "j1"), &manifest).unwrap();
    for i in [0, 1] {
        old.commit(i, &extent(&image, &manifest, i)).unwrap();
    }

    let new = jobs.begin_upload(&submission("mac", "j1"), &manifest).unwrap();
    assert_eq!(new.committed().unwrap().committed_count(), 2, "resumes from the verified extents");
    assert!(!old.is_held());
    assert!(old.committed().is_none());
    assert!(matches!(old.commit(2, &extent(&image, &manifest, 2)), Err(UploadError::TakenOver)));
    assert!(matches!(jobs.finish_upload(&old), Err(UploadError::TakenOver)));
    assert_eq!(jobs.job_info("mac", "j1").unwrap().state, JobState::Receiving);
    assert_eq!(server_core::store::committed_extent_count(&tmp.path().join("spool/j1"), &manifest), 2);

    for i in 2..manifest.extent_count() {
        new.commit(i, &extent(&image, &manifest, i)).unwrap();
    }
    jobs.finish_upload(&new).unwrap();
    assert_eq!(jobs.job_info("mac", "j1").unwrap().state, JobState::Queued);
    assert_eq!(std::fs::read(tmp.path().join("spool/j1/image.iso")).unwrap(), image);
    assert_eq!(jobs.jobs_of("mac").len(), 1);
}

/// Another Mac that knows the job id cannot take the upload over: it is told the job does not
/// exist, and the owner's connection keeps writing.
#[test]
fn another_mac_cannot_take_over_an_upload() {
    let (_tmp, jobs) = manager("jobs-takeover-other", 0);
    let (image, manifest) = small_image();
    let held = jobs.begin_upload(&submission("mac-a", "j1"), &manifest).unwrap();
    held.commit(0, &extent(&image, &manifest, 0)).unwrap();
    for id in ["j1", "J1"] {
        assert_eq!(jobs.begin_upload(&submission("mac-b", id), &manifest).err(), Some(SubmitError::UnknownJob));
    }
    assert!(held.is_held());
    for i in 1..manifest.extent_count() {
        held.commit(i, &extent(&image, &manifest, i)).unwrap();
    }
    jobs.finish_upload(&held).unwrap();
    assert_eq!(jobs.job_info("mac-a", "j1").unwrap().state, JobState::Queued);
}

/// A takeover with a different manifest (the app rebuilt the image) starts the upload again, and
/// only after the old connection's files are closed: the new image is never mixed with the old.
#[test]
fn a_takeover_with_a_different_manifest_starts_again() {
    let (tmp, jobs) = manager("jobs-takeover-manifest", 0);
    let (image, manifest) = small_image();
    let old = jobs.begin_upload(&submission("mac", "j1"), &manifest).unwrap();
    for i in [0, 1, 2] {
        old.commit(i, &extent(&image, &manifest, i)).unwrap();
    }
    let mut other = image.clone();
    other[5] ^= 0xFF;
    let other_manifest = TransferManifest::from_image(&other, 2048, 4).unwrap();
    let new = jobs.begin_upload(&submission("mac", "j1"), &other_manifest).unwrap();
    assert_eq!(new.committed().unwrap().committed_count(), 0);
    assert!(matches!(old.commit(3, &extent(&image, &manifest, 3)), Err(UploadError::TakenOver)));
    let dir = tmp.path().join("spool/j1");
    assert_eq!(server_core::store::load_manifest(&dir).unwrap(), other_manifest);
    assert_eq!(server_core::store::committed_extent_count(&dir, &manifest), 0);
    for i in 0..other_manifest.extent_count() {
        new.commit(i, &extent(&other, &other_manifest, i)).unwrap();
    }
    jobs.finish_upload(&new).unwrap();
    assert_eq!(std::fs::read(dir.join("image.iso")).unwrap(), other);
}

/// The old connection keeps writing from its own thread while the takeover happens: every write
/// either lands before the takeover (and the new connection sees it) or is refused after it.
#[test]
fn a_takeover_racing_the_old_connection_loses_nothing() {
    let (tmp, jobs) = manager("jobs-takeover-race", 0);
    let image: Vec<u8> = (0..256usize * 2048).map(|i| (i * 7 + 3) as u8).collect();
    let manifest = TransferManifest::from_image(&image, 2048, 1).unwrap();
    let old = jobs.begin_upload(&submission("mac", "j1"), &manifest).unwrap();
    let (data, m) = (image.clone(), manifest.clone());
    let writer = std::thread::spawn(move || {
        let mut accepted = Vec::new();
        for i in 0..m.extent_count() {
            match old.commit(i, &extent(&data, &m, i)) {
                Ok(()) => accepted.push(i),
                Err(UploadError::TakenOver) => return (accepted, Some(i), old),
                Err(UploadError::Io(e)) => panic!("{e}"),
            }
        }
        (accepted, None, old)
    });
    std::thread::sleep(std::time::Duration::from_millis(5));
    let new = jobs.begin_upload(&submission("mac", "j1"), &manifest).unwrap();
    let (accepted, refused_at, old) = writer.join().unwrap();
    let resumed = new.committed().unwrap();
    for i in 0..manifest.extent_count() {
        assert_eq!(resumed.contains(i), accepted.contains(&i), "extent {i}");
    }
    if let Some(i) = refused_at {
        assert!(matches!(old.commit(i, &extent(&image, &manifest, i)), Err(UploadError::TakenOver)));
    }
    for i in resumed.missing() {
        new.commit(i, &extent(&image, &manifest, i)).unwrap();
    }
    // The old handle may have finished every extent before the takeover; it still cannot finish.
    assert!(matches!(jobs.finish_upload(&old), Err(UploadError::TakenOver)));
    jobs.finish_upload(&new).unwrap();
    assert_eq!(std::fs::read(tmp.path().join("spool/j1/image.iso")).unwrap(), image);
}

/// An upload that finished just before a newer connection asked for it is not reopened: the
/// newer submission is told it was already submitted (the session then answers it as settled).
#[test]
fn a_finished_upload_is_not_taken_over() {
    let (_tmp, jobs) = manager("jobs-takeover-finished", 0);
    let (image, manifest) = small_image();
    let old = jobs.begin_upload(&submission("mac", "j1"), &manifest).unwrap();
    for i in 0..manifest.extent_count() {
        old.commit(i, &extent(&image, &manifest, i)).unwrap();
    }
    jobs.finish_upload(&old).unwrap();
    assert_eq!(jobs.begin_upload(&submission("mac", "j1"), &manifest).err(), Some(SubmitError::AlreadySubmitted));
    assert!(jobs.has_complete_upload("mac", "j1", &manifest));
}

// MARK: - Canceling during mastering (CONC-01)

fn small_folder_bundle() -> (Vec<u8>, TransferManifest) {
    let mut writer = krsp::bundle::BundleWriter::new(Vec::new());
    writer.file("README.txt", 12, 1_767_225_601, &mut &b"hello world\n"[..]).unwrap();
    let bytes = writer.finish().unwrap();
    let manifest = TransferManifest::from_image(&bytes, 2048, 4).unwrap();
    (bytes, manifest)
}

#[derive(Debug)]
struct MasteringCancelBackend {
    burns: std::sync::Arc<std::sync::atomic::AtomicUsize>,
    master_entered: std::sync::Mutex<Option<std::sync::mpsc::SyncSender<()>>>,
    master_release: std::sync::Mutex<Option<std::sync::mpsc::Receiver<()>>>,
    burn_gate: std::sync::Mutex<Option<std::sync::mpsc::Receiver<()>>>,
}

impl server_core::backend::Backend for MasteringCancelBackend {
    fn kind(&self) -> BackendKind {
        BackendKind::Simulate
    }

    fn discover(&self) -> Vec<server_core::backend::Drive> {
        vec![server_core::backend::Drive {
            id: "sim-1".into(),
            name: "Simulated Drive 1".into(),
            device: "sim:1".into(),
        }]
    }

    fn media(&self, _drive: &server_core::backend::Drive) -> krsp::control::MediaState {
        krsp::control::MediaState::Blank
    }

    fn burn(
        &self,
        request: &server_core::backend::BurnRequest<'_>,
        _progress: &mut dyn FnMut(server_core::backend::Progress),
    ) -> Result<(), String> {
        if let Some(gate) = self.burn_gate.lock().unwrap().take() {
            let _ = gate.recv();
        }
        if request.cancel.load(std::sync::atomic::Ordering::SeqCst) {
            return Err("Canceled".into());
        }
        self.burns.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
        Ok(())
    }

    fn eject(&self, _drive: &server_core::backend::Drive) -> Result<(), String> {
        Ok(())
    }

    fn file_systems(&self) -> Vec<server_core::backend::FileSystem> {
        vec![server_core::backend::FileSystem::Iso9660]
    }

    fn master(
        &self,
        request: &server_core::backend::MasterRequest<'_>,
        _progress: &mut dyn FnMut(Option<f64>),
    ) -> Result<Vec<server_core::backend::FileSystem>, String> {
        std::fs::write(request.output, vec![0u8; 4096]).map_err(|e| e.to_string())?;
        if let Some(tx) = self.master_entered.lock().unwrap().take() {
            let _ = tx.send(());
        }
        if let Some(rx) = self.master_release.lock().unwrap().take() {
            let _ = rx.recv();
        }
        // Returns Ok even though `request.cancel` was set, as happens when cancel lands while
        // syncing or renaming the finished image.
        Ok(vec![server_core::backend::FileSystem::Iso9660])
    }

    fn diagnose(&self) -> Vec<String> {
        Vec::new()
    }
}

fn upload_folder(jobs: &JobManager, job: &str) {
    let (bundle, manifest) = small_folder_bundle();
    let sub =
        Submission { owner: "mac", job, drive: "sim-1", label: "L", content: UploadContent::Files, options: &OPTIONS };
    let staged = jobs.begin_upload(&sub, &manifest).unwrap();
    for i in 0..manifest.extent_count() {
        staged.commit(i, &extent(&bundle, &manifest, i)).unwrap();
    }
    jobs.finish_upload(&staged).unwrap();
}

fn wait_terminal(rx: &std::sync::mpsc::Receiver<server_core::jobs::Event>, job_id: &str) -> JobState {
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(5);
    loop {
        let remaining = deadline.saturating_duration_since(std::time::Instant::now());
        assert!(!remaining.is_zero(), "timed out waiting for {job_id} to reach a terminal state");
        match rx.recv_timeout(remaining).unwrap() {
            server_core::jobs::Event::Job(info) if info.job == job_id && info.state.is_terminal() => {
                return info.state;
            }
            _ => {}
        }
    }
}

/// Canceling a folder job while `master()` is running (even if `master()` still returns `Ok`,
/// e.g. cancel arrived during sync/rename) must end `Canceled`, delete `disc.iso`, and never burn.
#[test]
fn canceling_during_mastering_does_not_burn_the_job() {
    let tmp = TempDir::new("jobs-cancel-mastering");
    let mut config = Config::defaults(tmp.path());
    config.backend = BackendKind::Simulate;
    config.min_free_bytes = 0;

    let burns = std::sync::Arc::new(std::sync::atomic::AtomicUsize::new(0));
    let (entered_tx, entered_rx) = std::sync::mpsc::sync_channel(1);
    let (release_tx, release_rx) = std::sync::mpsc::sync_channel(1);
    let backend = Box::new(MasteringCancelBackend {
        burns: std::sync::Arc::clone(&burns),
        master_entered: std::sync::Mutex::new(Some(entered_tx)),
        master_release: std::sync::Mutex::new(Some(release_rx)),
        burn_gate: std::sync::Mutex::new(None),
    });
    let jobs = JobManager::new(config, backend).unwrap();
    let (_sub_id, rx) = jobs.subscribe("mac", None);
    jobs.start_workers();

    upload_folder(&jobs, "folder-cancel");
    entered_rx.recv_timeout(std::time::Duration::from_secs(5)).unwrap();
    assert!(jobs.cancel("mac", "folder-cancel"));
    release_tx.send(()).unwrap();

    let final_state = wait_terminal(&rx, "folder-cancel");
    jobs.shutdown();

    assert_eq!(final_state, JobState::Canceled);
    assert_eq!(burns.load(std::sync::atomic::Ordering::SeqCst), 0, "canceled folder job was burned");
    assert!(!tmp.path().join("spool/folder-cancel/disc.iso").exists(), "finished disc.iso was left behind");
}

/// Canceling right as mastering finishes (racing the transition from `Mastering` to `Queued`)
/// must never burn the canceled job.
#[test]
fn canceling_as_mastering_finishes_does_not_burn_the_job() {
    for round in 0..20 {
        let tmp = TempDir::new(&format!("jobs-cancel-mastering-race-{round}"));
        let mut config = Config::defaults(tmp.path());
        config.backend = BackendKind::Simulate;
        config.min_free_bytes = 0;

        let burns = std::sync::Arc::new(std::sync::atomic::AtomicUsize::new(0));
        let (entered_tx, entered_rx) = std::sync::mpsc::sync_channel(1);
        let (burn_gate_tx, burn_gate_rx) = std::sync::mpsc::sync_channel(1);
        let backend = Box::new(MasteringCancelBackend {
            burns: std::sync::Arc::clone(&burns),
            master_entered: std::sync::Mutex::new(Some(entered_tx)),
            master_release: std::sync::Mutex::new(None),
            burn_gate: std::sync::Mutex::new(Some(burn_gate_rx)),
        });
        let jobs = JobManager::new(config, backend).unwrap();
        let (_sub_id, rx) = jobs.subscribe("mac", None);
        jobs.start_workers();

        // Hold the drive worker busy with an unrelated image job while the folder job masters.
        let (image, manifest) = small_image();
        let blocker = jobs.begin_upload(&submission("mac", "blocker"), &manifest).unwrap();
        for i in 0..manifest.extent_count() {
            blocker.commit(i, &extent(&image, &manifest, i)).unwrap();
        }
        jobs.finish_upload(&blocker).unwrap();

        upload_folder(&jobs, "folder-race");
        entered_rx.recv_timeout(std::time::Duration::from_secs(5)).unwrap();
        // Cancel immediately after `master()` signals, racing cleanup and state transition.
        assert!(jobs.cancel("mac", "folder-race"));

        let final_state = wait_terminal(&rx, "folder-race");
        let _ = burn_gate_tx.send(());
        let blocker_state = wait_terminal(&rx, "blocker");
        jobs.shutdown();

        assert_eq!(blocker_state, JobState::Done);
        assert_eq!(final_state, JobState::Canceled, "round {round}");
        assert_eq!(burns.load(std::sync::atomic::Ordering::SeqCst), 1, "round {round}: canceled job was burned");
    }
}
