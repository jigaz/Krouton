// MARK: - control.rs

//! KRSP v1 control channel: `Control` (kind 8) frames carry one UTF-8 JSON object whose `"type"`
//! field names the message. `Telemetry` (kind 7) frames carry a `SpoolTelemetryPacket` object.
//! Field names are camelCase so Swift's default `Codable` maps them without `CodingKeys`.
//!
//! A session is:
//!
//! ```text
//! TLS 1.3, both sides present P-256 certificates and check each other's key pin
//! S→C Auth{identityKey, signature}       C→S Auth{identityKey, signature}   (Ed25519 over the TLS exporter)
//! C→S Hello{app, deviceName}             S→C Welcome{…drives…}
//! C→S Submit{job, drive, …} + ManifestOffer(kind 10)   S→C Accepted{job}
//!     BitmapQuery/ExtentData…  ⇄  BitmapReply/Credit/ExtentAck…   (resumable; see pipeline.rs)
//! S→C Job{state: queued…burning…done}, Telemetry frames while burning
//! C→S Watch / Cancel / ListJobs / Eject / Ping at any time
//! ```
//!
//! Pairing runs on a connection whose client certificate is not yet pinned, and only while the
//! operator has opened a pairing window on the server (`krouton-server pair`):
//!
//! ```text
//! C→S PairStart{deviceName}   S→C PairCommit{commitment}
//! C→S PairHello{hello}   S→C PairHello{hello, signature}   (signature: the server's identity over
//!     the transcript hash, which covers the TLS exporter; see pairing.rs)
//! both show the 6-digit code; C→S PairConfirm{accepted, signature}; operator confirms on the server
//! S→C PairResult{accepted, nodeId, serverName}
//! ```
//!
//! A peer that sends no signature (or a wrong one) fails the identity check, so a mismatched build
//! is refused at that step.

use crate::frame::{Frame, FrameHeader, FrameKind};
use crate::json::{self, JsonError, Value};
use crate::pairing::PairingHello;
use crate::{hex, unhex};

// MARK: - Shared Types

/// Lifecycle of one burn job on the server. Wire names are lowercase.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum JobState {
    /// Waiting for (or receiving) the upload.
    Receiving,
    /// A folder upload is being unpacked and built into a disc image on the server.
    Mastering,
    /// Upload complete and verified against the manifest root; waiting for the drive.
    Queued,
    Burning,
    Verifying,
    Done,
    Failed,
    Cancelled,
}

impl JobState {
    pub const ALL: [Self; 8] = [
        Self::Receiving,
        Self::Mastering,
        Self::Queued,
        Self::Burning,
        Self::Verifying,
        Self::Done,
        Self::Failed,
        Self::Cancelled,
    ];

    #[must_use]
    pub fn wire_name(self) -> &'static str {
        match self {
            Self::Receiving => "receiving",
            Self::Mastering => "mastering",
            Self::Queued => "queued",
            Self::Burning => "burning",
            Self::Verifying => "verifying",
            Self::Done => "done",
            Self::Failed => "failed",
            Self::Cancelled => "cancelled",
        }
    }

    #[must_use]
    pub fn from_wire(name: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|s| s.wire_name() == name)
    }

    #[must_use]
    pub fn is_terminal(self) -> bool {
        matches!(self, Self::Done | Self::Failed | Self::Cancelled)
    }
}

/// What the drive reports about the disc in the tray.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum MediaState {
    #[default]
    Unknown,
    NoDisc,
    Blank,
    Appendable,
    Complete,
}

impl MediaState {
    #[must_use]
    pub fn wire_name(self) -> &'static str {
        match self {
            Self::Unknown => "unknown",
            Self::NoDisc => "noDisc",
            Self::Blank => "blank",
            Self::Appendable => "appendable",
            Self::Complete => "complete",
        }
    }

    #[must_use]
    pub fn from_wire(name: &str) -> Self {
        [Self::NoDisc, Self::Blank, Self::Appendable, Self::Complete]
            .into_iter()
            .find(|s| s.wire_name() == name)
            .unwrap_or(Self::Unknown)
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct DriveInfo {
    pub id: String,
    pub name: String,
    pub media: MediaState,
    /// Jobs queued or burning on this drive (wire key `queue`).
    pub queued_jobs: u32,
    pub busy: bool,
    /// The disc families the drive writes, as `identity::caps::WRITES_*` bits; `None` (no key on
    /// the wire) when the server cannot tell.
    pub writes: Option<u32>,
    /// The disc in the tray, such as `DVD+R` or `BD-R`; `None` when there is none or it is unknown.
    pub disc: Option<String>,
    /// Free space on that disc; `None` when unknown. Not the spool's free space, which is
    /// [`Control::Welcome`]'s `spool_free_bytes` (both are `freeBytes` on the wire).
    pub free_bytes: Option<u64>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct JobInfo {
    pub job: String,
    pub drive: String,
    pub label: String,
    pub state: JobState,
    /// 0…1, or `None` when the backend cannot report progress (indeterminate).
    pub fraction: Option<f64>,
    /// Jobs that burn on the same drive before this one.
    pub queue_ahead: u32,
    pub message: String,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct BurnOptions {
    /// Write speed multiplier; 0 = the drive's maximum.
    pub speed: u32,
    pub verify: bool,
    /// Laser-off test write where the backend supports it.
    pub simulate: bool,
    pub eject: bool,
}

impl Default for BurnOptions {
    fn default() -> Self {
        Self { speed: 0, verify: true, simulate: false, eject: true }
    }
}

/// What a `submit` uploads.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum UploadContent {
    /// A finished 2048-byte-sector disc image (ISO/UDF), burned as is.
    #[default]
    Image,
    /// A KRSP bundle (`bundle.rs`) of a folder, which the server masters into an image first.
    Files,
}

impl UploadContent {
    #[must_use]
    pub fn wire_name(self) -> &'static str {
        match self {
            Self::Image => "image",
            Self::Files => "files",
        }
    }

    #[must_use]
    pub fn from_wire(name: &str) -> Option<Self> {
        [Self::Image, Self::Files].into_iter().find(|c| c.wire_name() == name)
    }
}

/// Stable error codes (camelCase on the wire) so the app can localize them.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ErrorCode {
    BadRequest,
    NotAuthenticated,
    UnknownDrive,
    UnknownJob,
    NoSpace,
    TooLarge,
    ManifestRejected,
    DriveBusy,
    PairingClosed,
    PairingRejected,
    Internal,
}

impl ErrorCode {
    const ALL: [Self; 11] = [
        Self::BadRequest,
        Self::NotAuthenticated,
        Self::UnknownDrive,
        Self::UnknownJob,
        Self::NoSpace,
        Self::TooLarge,
        Self::ManifestRejected,
        Self::DriveBusy,
        Self::PairingClosed,
        Self::PairingRejected,
        Self::Internal,
    ];

    #[must_use]
    pub fn wire_name(self) -> &'static str {
        match self {
            Self::BadRequest => "badRequest",
            Self::NotAuthenticated => "notAuthenticated",
            Self::UnknownDrive => "unknownDrive",
            Self::UnknownJob => "unknownJob",
            Self::NoSpace => "noSpace",
            Self::TooLarge => "tooLarge",
            Self::ManifestRejected => "manifestRejected",
            Self::DriveBusy => "driveBusy",
            Self::PairingClosed => "pairingClosed",
            Self::PairingRejected => "pairingRejected",
            Self::Internal => "internal",
        }
    }

    #[must_use]
    pub fn from_wire(name: &str) -> Self {
        Self::ALL.into_iter().find(|c| c.wire_name() == name).unwrap_or(Self::Internal)
    }
}

// MARK: - Messages

#[derive(Clone, Debug, PartialEq)]
pub enum Control {
    // Both directions
    Auth {
        identity_key: [u8; 32],
        signature: [u8; 64],
    },
    Ping {
        n: u64,
    },
    Pong {
        n: u64,
    },
    Error {
        code: ErrorCode,
        message: String,
        job: Option<String>,
    },

    // Client → server
    Hello {
        app: String,
        device_name: String,
    },
    ListDrives,
    Submit {
        job: String,
        drive: String,
        label: String,
        content: UploadContent,
        options: BurnOptions,
    },
    Watch {
        job: String,
    },
    Cancel {
        job: String,
    },
    ListJobs,
    Eject {
        drive: String,
    },
    PairStart {
        device_name: String,
    },
    /// Also server → client: the server's reveal carries its transcript signature.
    PairHello {
        hello: [u8; PairingHello::LEN],
        /// Ed25519 over `pairing::transcript_signature_message` (the server's; the app's hello has none,
        /// because it is sent before the transcript is complete).
        signature: Option<[u8; 64]>,
    },
    PairConfirm {
        accepted: bool,
        /// The app's Ed25519 identity over the transcript (required when `accepted`).
        signature: Option<[u8; 64]>,
    },

    // Server → client
    Welcome {
        server_name: String,
        node_id: String,
        version: String,
        max_image_bytes: u64,
        /// Free space in the server's spool for uploads (wire key `freeBytes`).
        spool_free_bytes: u64,
        /// File systems this server builds for `files` jobs (`iso9660`, `joliet`, `rockridge`,
        /// `udf`); empty when it cannot master folders.
        file_systems: Vec<String>,
        drives: Vec<DriveInfo>,
    },
    Drives {
        drives: Vec<DriveInfo>,
    },
    Accepted {
        job: String,
    },
    Job(JobInfo),
    Jobs {
        jobs: Vec<JobInfo>,
    },
    PairCommit {
        commitment: [u8; 32],
    },
    PairResult {
        accepted: bool,
        node_id: String,
        server_name: String,
    },
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ControlError {
    NotControl,
    Json(JsonError),
    UnknownType(String),
    MissingField(&'static str),
}

impl std::fmt::Display for ControlError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::NotControl => write!(f, "not a control frame"),
            Self::Json(e) => write!(f, "{e}"),
            Self::UnknownType(t) => write!(f, "unknown control message type {t:?}"),
            Self::MissingField(name) => write!(f, "control message is missing or has an invalid {name:?}"),
        }
    }
}

impl std::error::Error for ControlError {}

// MARK: - Encode

impl Control {
    #[must_use]
    pub fn wire_name(&self) -> &'static str {
        match self {
            Self::Auth { .. } => "auth",
            Self::Ping { .. } => "ping",
            Self::Pong { .. } => "pong",
            Self::Error { .. } => "error",
            Self::Hello { .. } => "hello",
            Self::ListDrives => "listDrives",
            Self::Submit { .. } => "submit",
            Self::Watch { .. } => "watch",
            Self::Cancel { .. } => "cancel",
            Self::ListJobs => "listJobs",
            Self::Eject { .. } => "eject",
            Self::PairStart { .. } => "pairStart",
            Self::PairHello { .. } => "pairHello",
            Self::PairConfirm { .. } => "pairConfirm",
            Self::Welcome { .. } => "welcome",
            Self::Drives { .. } => "drives",
            Self::Accepted { .. } => "accepted",
            Self::Job(_) => "job",
            Self::Jobs { .. } => "jobs",
            Self::PairCommit { .. } => "pairCommit",
            Self::PairResult { .. } => "pairResult",
        }
    }

    #[must_use]
    pub fn to_value(&self) -> Value {
        let mut fields: Vec<(String, Value)> = vec![("type".into(), self.wire_name().into())];
        let mut put = |k: &str, v: Value| fields.push((k.to_owned(), v));
        match self {
            Self::Auth { identity_key, signature } => {
                put("identityKey", hex(identity_key).into());
                put("signature", hex(signature).into());
            }
            Self::Ping { n } | Self::Pong { n } => put("n", (*n).into()),
            Self::Error { code, message, job } => {
                put("code", code.wire_name().into());
                put("message", message.as_str().into());
                put("job", job.clone().into());
            }
            Self::Hello { app, device_name } => {
                put("app", app.as_str().into());
                put("deviceName", device_name.as_str().into());
            }
            Self::ListDrives | Self::ListJobs => {}
            Self::Submit { job, drive, label, content, options } => {
                put("job", job.as_str().into());
                put("drive", drive.as_str().into());
                put("label", label.as_str().into());
                put("content", content.wire_name().into());
                put("speed", options.speed.into());
                put("verify", options.verify.into());
                put("simulate", options.simulate.into());
                put("eject", options.eject.into());
            }
            Self::Watch { job } | Self::Cancel { job } | Self::Accepted { job } => put("job", job.as_str().into()),
            Self::Eject { drive } => put("drive", drive.as_str().into()),
            Self::PairStart { device_name } => put("deviceName", device_name.as_str().into()),
            Self::PairHello { hello, signature } => {
                put("hello", hex(hello).into());
                if let Some(signature) = signature {
                    put("signature", hex(signature).into());
                }
            }
            Self::PairConfirm { accepted, signature } => {
                put("accepted", (*accepted).into());
                if let Some(signature) = signature {
                    put("signature", hex(signature).into());
                }
            }
            Self::Welcome {
                server_name,
                node_id,
                version,
                max_image_bytes,
                spool_free_bytes,
                file_systems,
                drives,
            } => {
                put("serverName", server_name.as_str().into());
                put("nodeId", node_id.as_str().into());
                put("version", version.as_str().into());
                put("maxImageBytes", (*max_image_bytes).into());
                put("freeBytes", (*spool_free_bytes).into());
                put("fileSystems", file_systems.iter().map(|f| Value::from(f.as_str())).collect::<Vec<_>>().into());
                put("drives", drives.iter().map(drive_value).collect::<Vec<_>>().into());
            }
            Self::Drives { drives } => put("drives", drives.iter().map(drive_value).collect::<Vec<_>>().into()),
            Self::Job(info) => {
                if let Value::Object(job) = job_value(info) {
                    fields.extend(job);
                }
            }
            Self::Jobs { jobs } => put("jobs", jobs.iter().map(job_value).collect::<Vec<_>>().into()),
            Self::PairCommit { commitment } => put("commitment", hex(commitment).into()),
            Self::PairResult { accepted, node_id, server_name } => {
                put("accepted", (*accepted).into());
                put("nodeId", node_id.as_str().into());
                put("serverName", server_name.as_str().into());
            }
        }
        Value::Object(fields)
    }

    #[must_use]
    pub fn to_frame(&self) -> Frame {
        Frame::new(FrameHeader::new(FrameKind::Control), self.to_value().to_json().into_bytes())
    }
}

fn drive_value(d: &DriveInfo) -> Value {
    let mut fields: Vec<(String, Value)> = vec![
        ("id".into(), d.id.as_str().into()),
        ("name".into(), d.name.as_str().into()),
        ("media".into(), d.media.wire_name().into()),
        ("queue".into(), d.queued_jobs.into()),
        ("busy".into(), d.busy.into()),
    ];
    // Only what the server knows goes on the wire; a missing key means "unknown".
    if let Some(writes) = d.writes {
        fields.push(("writes".into(), writes.into()));
    }
    if let Some(disc) = &d.disc {
        fields.push(("disc".into(), disc.as_str().into()));
    }
    if let Some(free) = d.free_bytes {
        fields.push(("freeBytes".into(), free.into()));
    }
    Value::Object(fields)
}

fn job_value(j: &JobInfo) -> Value {
    Value::object([
        ("job", j.job.as_str().into()),
        ("drive", j.drive.as_str().into()),
        ("label", j.label.as_str().into()),
        ("state", j.state.wire_name().into()),
        ("fraction", j.fraction.into()),
        ("queueAhead", j.queue_ahead.into()),
        ("message", j.message.as_str().into()),
    ])
}

// MARK: - Decode

/// Longest string field accepted from a peer (names, labels, messages).
pub const MAX_TEXT: usize = 256;

fn string_field(v: &Value, key: &'static str) -> Result<String, ControlError> {
    v.get(key)
        .and_then(Value::as_str)
        .filter(|s| s.chars().count() <= MAX_TEXT)
        .map(str::to_owned)
        .ok_or(ControlError::MissingField(key))
}

/// Job and drive identifiers: 1…64 chars of `[A-Za-z0-9._-]`, so they are safe as file names on
/// every server platform. A leading or trailing dot is refused (Windows drops a trailing one, so
/// `a.` and `a` would be one directory), and so are Windows device names (`CON`, `NUL`, `COM1`,
/// `LPT1`…), with or without an extension and in any case: `NUL.iso` opens the null device there.
///
/// Identifiers are compared exactly, but two that differ only in case name one directory on
/// APFS and NTFS: the job manager refuses a job id that matches another case-insensitively.
#[must_use]
pub fn is_safe_identifier(s: &str) -> bool {
    !s.is_empty()
        && s.len() <= 64
        && !s.starts_with('.')
        && !s.ends_with('.')
        && s.bytes().all(|b| b.is_ascii_alphanumeric() || b"._-".contains(&b))
        && !is_windows_device_name(s)
}

/// Whether `name`'s stem (the part before the first dot) is a Windows reserved device name.
fn is_windows_device_name(name: &str) -> bool {
    let stem = name.split('.').next().unwrap_or_default().to_ascii_uppercase();
    match stem.as_bytes() {
        [a, b, c] => matches!(&[*a, *b, *c], b"CON" | b"PRN" | b"AUX" | b"NUL"),
        [a, b, c, digit] => matches!(&[*a, *b, *c], b"COM" | b"LPT") && digit.is_ascii_digit(),
        _ => false,
    }
}

fn identifier_field(v: &Value, key: &'static str) -> Result<String, ControlError> {
    let s = string_field(v, key)?;
    if is_safe_identifier(&s) { Ok(s) } else { Err(ControlError::MissingField(key)) }
}

fn bool_field(v: &Value, key: &'static str) -> Result<bool, ControlError> {
    v.get(key).and_then(Value::as_bool).ok_or(ControlError::MissingField(key))
}

fn u64_field(v: &Value, key: &'static str) -> Result<u64, ControlError> {
    v.get(key).and_then(Value::as_u64).ok_or(ControlError::MissingField(key))
}

fn u32_field(v: &Value, key: &'static str) -> Result<u32, ControlError> {
    u32::try_from(u64_field(v, key)?).map_err(|_| ControlError::MissingField(key))
}

fn hex_field<const N: usize>(v: &Value, key: &'static str) -> Result<[u8; N], ControlError> {
    v.get(key)
        .and_then(Value::as_str)
        .and_then(unhex)
        .and_then(|b| <[u8; N]>::try_from(b).ok())
        .ok_or(ControlError::MissingField(key))
}

/// An optional field: absent is `None`, present but invalid is an error.
fn optional_field<T>(
    v: &Value,
    key: &'static str,
    read: fn(&Value, &'static str) -> Result<T, ControlError>,
) -> Result<Option<T>, ControlError> {
    if v.get(key).is_none() { Ok(None) } else { read(v, key).map(Some) }
}

fn drive_from(v: &Value) -> Result<DriveInfo, ControlError> {
    Ok(DriveInfo {
        id: identifier_field(v, "id")?,
        name: string_field(v, "name")?,
        media: MediaState::from_wire(&string_field(v, "media")?),
        queued_jobs: u32_field(v, "queue")?,
        busy: bool_field(v, "busy")?,
        writes: v
            .get("writes")
            .and_then(Value::as_u64)
            .and_then(|w| u32::try_from(w).ok())
            .map(|w| w & crate::identity::caps::WRITES_ANY),
        disc: v.get("disc").and_then(Value::as_str).filter(|s| s.chars().count() <= MAX_TEXT).map(str::to_owned),
        free_bytes: v.get("freeBytes").and_then(Value::as_u64),
    })
}

fn job_from(v: &Value) -> Result<JobInfo, ControlError> {
    Ok(JobInfo {
        job: identifier_field(v, "job")?,
        drive: identifier_field(v, "drive")?,
        label: string_field(v, "label")?,
        state: JobState::from_wire(&string_field(v, "state")?).ok_or(ControlError::MissingField("state"))?,
        fraction: v.get("fraction").and_then(Value::as_f64).filter(|f| f.is_finite()).map(|f| f.clamp(0.0, 1.0)),
        queue_ahead: u32_field(v, "queueAhead")?,
        message: string_field(v, "message")?,
    })
}

fn list_field<T>(
    v: &Value,
    key: &'static str,
    each: fn(&Value) -> Result<T, ControlError>,
) -> Result<Vec<T>, ControlError> {
    v.get(key).and_then(Value::as_array).ok_or(ControlError::MissingField(key))?.iter().map(each).collect()
}

impl Control {
    pub fn from_value(v: &Value) -> Result<Self, ControlError> {
        let kind = v.get("type").and_then(Value::as_str).ok_or(ControlError::MissingField("type"))?;
        Ok(match kind {
            "auth" => Self::Auth { identity_key: hex_field(v, "identityKey")?, signature: hex_field(v, "signature")? },
            "ping" => Self::Ping { n: u64_field(v, "n")? },
            "pong" => Self::Pong { n: u64_field(v, "n")? },
            "error" => Self::Error {
                code: ErrorCode::from_wire(&string_field(v, "code")?),
                message: string_field(v, "message")?,
                job: v.get("job").and_then(Value::as_str).filter(|s| is_safe_identifier(s)).map(str::to_owned),
            },
            "hello" => Self::Hello { app: string_field(v, "app")?, device_name: string_field(v, "deviceName")? },
            "listDrives" => Self::ListDrives,
            "submit" => Self::Submit {
                job: identifier_field(v, "job")?,
                drive: identifier_field(v, "drive")?,
                label: string_field(v, "label")?,
                content: v
                    .get("content")
                    .and_then(Value::as_str)
                    .and_then(UploadContent::from_wire)
                    .ok_or(ControlError::MissingField("content"))?,
                options: BurnOptions {
                    speed: u32_field(v, "speed")?,
                    verify: bool_field(v, "verify")?,
                    simulate: bool_field(v, "simulate")?,
                    eject: bool_field(v, "eject")?,
                },
            },
            "watch" => Self::Watch { job: identifier_field(v, "job")? },
            "cancel" => Self::Cancel { job: identifier_field(v, "job")? },
            "listJobs" => Self::ListJobs,
            "eject" => Self::Eject { drive: identifier_field(v, "drive")? },
            "pairStart" => Self::PairStart { device_name: string_field(v, "deviceName")? },
            "pairHello" => {
                Self::PairHello { hello: hex_field(v, "hello")?, signature: optional_field(v, "signature", hex_field)? }
            }
            "pairConfirm" => Self::PairConfirm {
                accepted: bool_field(v, "accepted")?,
                signature: optional_field(v, "signature", hex_field)?,
            },
            "welcome" => Self::Welcome {
                server_name: string_field(v, "serverName")?,
                node_id: string_field(v, "nodeId")?,
                version: string_field(v, "version")?,
                max_image_bytes: u64_field(v, "maxImageBytes")?,
                spool_free_bytes: u64_field(v, "freeBytes")?,
                file_systems: list_field(v, "fileSystems", |f| {
                    f.as_str()
                        .filter(|s| is_safe_identifier(s))
                        .map(str::to_owned)
                        .ok_or(ControlError::MissingField("fileSystems"))
                })?,
                drives: list_field(v, "drives", drive_from)?,
            },
            "drives" => Self::Drives { drives: list_field(v, "drives", drive_from)? },
            "accepted" => Self::Accepted { job: identifier_field(v, "job")? },
            "job" => Self::Job(job_from(v)?),
            "jobs" => Self::Jobs { jobs: list_field(v, "jobs", job_from)? },
            "pairCommit" => Self::PairCommit { commitment: hex_field(v, "commitment")? },
            "pairResult" => Self::PairResult {
                accepted: bool_field(v, "accepted")?,
                node_id: string_field(v, "nodeId")?,
                server_name: string_field(v, "serverName")?,
            },
            other => return Err(ControlError::UnknownType(other.chars().take(32).collect())),
        })
    }

    pub fn from_frame(frame: &Frame) -> Result<Self, ControlError> {
        if frame.header.kind != FrameKind::Control {
            return Err(ControlError::NotControl);
        }
        Self::from_value(&json::parse(&frame.payload).map_err(ControlError::Json)?)
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
mod tests {
    use super::*;

    fn samples() -> Vec<Control> {
        let drive = DriveInfo {
            id: "drive-1".into(),
            name: "PIONEER BDR-XD08".into(),
            media: MediaState::Blank,
            queued_jobs: 2,
            busy: true,
            writes: Some(crate::identity::caps::WRITES_CD | crate::identity::caps::WRITES_DVD),
            disc: Some("DVD+R".into()),
            free_bytes: Some(4_700_372_992),
        };
        let job = JobInfo {
            job: "0C5E1B2A-7F11-4C51-9C5E-2F6C9B1D0E77".into(),
            drive: "drive-1".into(),
            label: "Holiday 2026".into(),
            state: JobState::Burning,
            fraction: Some(0.25),
            queue_ahead: 0,
            message: "Writing track 1".into(),
        };
        vec![
            Control::Auth { identity_key: [7; 32], signature: [9; 64] },
            Control::Ping { n: 3 },
            Control::Pong { n: 3 },
            Control::Error { code: ErrorCode::NoSpace, message: "low".into(), job: Some("j1".into()) },
            Control::Error { code: ErrorCode::BadRequest, message: "x".into(), job: None },
            Control::Hello { app: "Krouton 1.0.1".into(), device_name: "Studio Mac".into() },
            Control::ListDrives,
            Control::Submit {
                job: "j1".into(),
                drive: "drive-1".into(),
                label: "L".into(),
                content: UploadContent::Files,
                options: BurnOptions::default(),
            },
            Control::Watch { job: "j1".into() },
            Control::Cancel { job: "j1".into() },
            Control::ListJobs,
            Control::Eject { drive: "drive-1".into() },
            Control::PairStart { device_name: "Studio Mac".into() },
            Control::PairHello { hello: [1; PairingHello::LEN], signature: None },
            Control::PairHello { hello: [1; PairingHello::LEN], signature: Some([5; 64]) },
            Control::PairConfirm { accepted: true, signature: Some([6; 64]) },
            Control::PairConfirm { accepted: false, signature: None },
            Control::Welcome {
                server_name: "basement".into(),
                node_id: "cms3qugcq4mrn2xcapyo7q6ita".into(),
                version: "0.2.0".into(),
                max_image_bytes: 100_000_000_000,
                spool_free_bytes: 5,
                file_systems: vec!["iso9660".into(), "joliet".into()],
                drives: vec![drive.clone()],
            },
            Control::Drives { drives: vec![drive] },
            Control::Accepted { job: "j1".into() },
            Control::Job(job.clone()),
            Control::Jobs { jobs: vec![job.clone(), JobInfo { fraction: None, ..job }] },
            Control::PairCommit { commitment: [4; 32] },
            Control::PairResult { accepted: true, node_id: "n".into(), server_name: "s".into() },
        ]
    }

    #[test]
    fn every_message_round_trips_through_a_frame() {
        for message in samples() {
            let frame = message.to_frame();
            assert_eq!(frame.header.kind, FrameKind::Control);
            assert_eq!(Control::from_frame(&frame).unwrap(), message, "{}", message.wire_name());
        }
    }

    #[test]
    fn wire_shape_is_stable() {
        let text = Control::Submit {
            job: "j1".into(),
            drive: "d".into(),
            label: "L".into(),
            content: UploadContent::Image,
            options: BurnOptions::default(),
        }
        .to_value()
        .to_json();
        assert_eq!(
            text,
            r#"{"type":"submit","job":"j1","drive":"d","label":"L","content":"image","speed":0,"verify":true,"simulate":false,"eject":true}"#
        );
    }

    #[test]
    fn submit_needs_its_content_and_welcome_its_file_systems() {
        let v = json::parse(br#"{"type":"submit","job":"j","drive":"d","label":"L","speed":0,"verify":true,"simulate":false,"eject":true}"#).unwrap();
        assert_eq!(Control::from_value(&v), Err(ControlError::MissingField("content")));
        let v = json::parse(br#"{"type":"submit","job":"j","drive":"d","label":"L","content":"tarball","speed":0,"verify":true,"simulate":false,"eject":true}"#).unwrap();
        assert_eq!(Control::from_value(&v), Err(ControlError::MissingField("content")));
        let v = json::parse(br#"{"type":"welcome","serverName":"s","nodeId":"n","version":"1","maxImageBytes":1,"freeBytes":1,"drives":[]}"#).unwrap();
        assert_eq!(Control::from_value(&v), Err(ControlError::MissingField("fileSystems")));
        let v = json::parse(br#"{"type":"welcome","serverName":"s","nodeId":"n","version":"1","maxImageBytes":1,"freeBytes":1,"fileSystems":[],"drives":[]}"#).unwrap();
        assert!(
            matches!(Control::from_value(&v).unwrap(), Control::Welcome { file_systems, .. } if file_systems.is_empty())
        );
    }

    #[test]
    fn rejects_unsafe_identifiers_and_oversized_text() {
        for job in ["../etc/passwd", "", ".hidden", "a/b", "a b", &"x".repeat(65)] {
            let v = Value::object([("type", "watch".into()), ("job", job.into())]);
            assert!(Control::from_value(&v).is_err(), "accepted {job:?}");
        }
        // Windows device names, in any case and with an extension, and a trailing dot.
        for job in ["CON", "con", "Nul", "aux.iso", "PRN.tar.gz", "COM1", "com9.part", "LPT1", "lpt0", "job."] {
            assert!(!is_safe_identifier(job), "accepted {job:?}");
        }
        for job in ["CONSOLE", "con-1", "COM10", "LPT", "nul_", "x.CON", "A1B2C3D4-0000-4000-8000-000000000000"] {
            assert!(is_safe_identifier(job), "refused {job:?}");
        }
        let v = Value::object([
            ("type", "hello".into()),
            ("app", "x".repeat(MAX_TEXT + 1).into()),
            ("deviceName", "d".into()),
        ]);
        assert!(Control::from_value(&v).is_err());
        let v = Value::object([("type", "nope".into())]);
        assert_eq!(Control::from_value(&v), Err(ControlError::UnknownType("nope".into())));
        let v = Value::object([("type", "auth".into()), ("identityKey", "00".into()), ("signature", "00".into())]);
        assert!(Control::from_value(&v).is_err());
    }
}
