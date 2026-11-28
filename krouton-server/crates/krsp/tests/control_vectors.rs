//! `Vectors/krsp-control-v1.txt`: one canonical JSON control message per line, shared with the
//! Swift app (`krouton-verify` Suite 27 decodes and re-encodes each one). Here every line must
//! decode and re-encode to exactly the same bytes. Regenerate with
//! `KRSP_WRITE_CONTROL_VECTORS=1 cargo test -p krsp --test control_vectors`.
#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use krsp::control::{BurnOptions, Content, Control, DriveInfo, ErrorCode, JobInfo, JobState, MediaState};
use krsp::json;

const PATH: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/../../../Vectors/krsp-control-v1.txt");

fn canonical() -> Vec<(&'static str, Control)> {
    let drive = DriveInfo {
        id: "sr0".into(),
        name: "PIONEER BD-RW BDR-XD08".into(),
        media: MediaState::Blank,
        queue: 1,
        busy: true,
        writes: Some(krsp::identity::caps::WRITES_ANY),
        disc: Some("BD-R".into()),
        free_bytes: Some(25_025_314_816),
    };
    // As a server from before drive capabilities sends it: no writes, disc or freeBytes.
    let older = DriveInfo {
        id: "sr1".into(),
        name: "ASUS DRW-24D5MT".into(),
        media: MediaState::NoDisc,
        queue: 0,
        busy: false,
        writes: None,
        disc: None,
        free_bytes: None,
    };
    let job = JobInfo {
        job: "0C5E1B2A-7F11-4C51-9C5E-2F6C9B1D0E77".into(),
        drive: "sr0".into(),
        label: "Holiday \"2026\" / Ünïcode".into(),
        state: JobState::Verifying,
        fraction: Some(0.875),
        queue_ahead: 0,
        message: "Verifying".into(),
    };
    vec![
        ("auth", Control::Auth { identity_key: [0x11; 32], signature: [0x22; 64] }),
        ("ping", Control::Ping { n: 9_007_199_254_740_991 }),
        (
            "error",
            Control::Error { code: ErrorCode::NoSpace, message: "Not enough space".into(), job: Some("J1".into()) },
        ),
        ("error_no_job", Control::Error { code: ErrorCode::NotAuthenticated, message: "Pair first".into(), job: None }),
        ("hello", Control::Hello { app: "Krouton".into(), device_name: "Studio Mac".into() }),
        (
            "submit",
            Control::Submit {
                job: "0C5E1B2A-7F11-4C51-9C5E-2F6C9B1D0E77".into(),
                drive: "sr0".into(),
                label: "Holiday".into(),
                content: Content::Image,
                options: BurnOptions { speed: 8, verify: true, simulate: false, eject: true },
            },
        ),
        (
            "submit_files",
            Control::Submit {
                job: "J2".into(),
                drive: "sr0".into(),
                label: "Photos".into(),
                content: Content::Files,
                options: BurnOptions { speed: 0, verify: true, simulate: false, eject: false },
            },
        ),
        ("watch", Control::Watch { job: "J1".into() }),
        ("cancel", Control::Cancel { job: "J1".into() }),
        ("eject", Control::Eject { drive: "sr0".into() }),
        ("list_drives", Control::ListDrives),
        ("list_jobs", Control::ListJobs),
        ("pair_start", Control::PairStart { device_name: "Studio Mac".into(), version: Some("1.1".into()) }),
        // What an app that only speaks pairing v1 sends; the server decodes it to refuse it.
        ("pair_start_v1", Control::PairStart { device_name: "Studio Mac".into(), version: None }),
        ("pair_hello", Control::PairHello { hello: [0x33; 80], signature: None }),
        ("pair_confirm", Control::PairConfirm { accepted: true, signature: Some([0x55; 64]) }),
        ("pair_confirm_declined", Control::PairConfirm { accepted: false, signature: None }),
        (
            "welcome",
            Control::Welcome {
                server_name: "Basement Burner".into(),
                node_id: "cms3qugcq4mrn2xcapyo7q6ita".into(),
                version: "0.2.0".into(),
                max_image_bytes: 137_438_953_472,
                free_bytes: 500_000_000_000,
                file_systems: vec!["iso9660".into(), "joliet".into(), "udf".into()],
                drives: vec![drive.clone()],
            },
        ),
        ("drives", Control::Drives { drives: vec![drive, older] }),
        ("accepted", Control::Accepted { job: "J1".into() }),
        ("job", Control::Job(job.clone())),
        (
            "job_mastering",
            Control::Job(JobInfo {
                state: JobState::Mastering,
                fraction: Some(0.5),
                message: "Building the disc".into(),
                ..job.clone()
            }),
        ),
        (
            "jobs",
            Control::Jobs {
                jobs: vec![job.clone(), JobInfo { fraction: None, state: JobState::Queued, queue_ahead: 2, ..job }],
            },
        ),
        ("pair_commit", Control::PairCommit { commitment: [0x44; 32], version: Some("1.1".into()) }),
        ("pair_reveal", Control::PairHello { hello: [0x66; 80], signature: Some([0x77; 64]) }),
        (
            "pair_result",
            Control::PairResult {
                accepted: true,
                node_id: "cms3qugcq4mrn2xcapyo7q6ita".into(),
                server_name: "Basement Burner".into(),
            },
        ),
    ]
}

#[test]
fn control_vectors_round_trip_exactly() {
    let expected: String =
        canonical().iter().map(|(name, c)| format!("{name} = {}\n", c.to_value().to_json())).collect::<String>();
    let header =
        "# KRSP v1 control messages (kind-8 JSON). Generated by krsp/tests/control_vectors.rs; do not edit by hand.\n";
    if std::env::var_os("KRSP_WRITE_CONTROL_VECTORS").is_some() {
        std::fs::write(PATH, format!("{header}{expected}")).unwrap();
    }
    let file = std::fs::read_to_string(PATH).expect("Vectors/krsp-control-v1.txt is missing").replace("\r\n", "\n");
    let mut seen = 0;
    for line in file.lines().filter(|l| !l.starts_with('#') && !l.trim().is_empty()) {
        let (name, text) = line.split_once(" = ").unwrap();
        let value = json::parse(text.as_bytes()).unwrap_or_else(|e| panic!("{name}: {e}"));
        let control = Control::from_value(&value).unwrap_or_else(|e| panic!("{name}: {e}"));
        assert_eq!(control.to_value().to_json(), text, "{name} must re-encode byte for byte");
        seen += 1;
    }
    assert_eq!(seen, canonical().len());
    assert_eq!(file.trim_start_matches(header), expected);
}
