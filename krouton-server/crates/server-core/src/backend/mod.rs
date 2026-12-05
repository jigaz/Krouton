// MARK: - backend/mod.rs

//! Burn backends: one per platform, each driving the burn tool the OS already ships or that a
//! package manager installs in one line. Using the native tools (rather than raw SCSI) keeps the
//! server free of `unsafe` and drivers, and they handle the per-drive quirks.
//!
//! | Backend | Tool | Progress | Verify |
//! |---|---|---|---|
//! | macOS 12+ | `hdiutil burn -puppetstrings` | percent | `hdiutil -verifyburn` |
//! | Linux (Debian, Raspberry Pi OS, Proxmox, Synology…) | `xorriso -as cdrecord` | percent, FIFO, buffer, speed | read-back compare |
//! | Windows 10/11 | IMAPI2 via PowerShell | indeterminate | read-back compare |
//! | Simulate | none | percent | simulated |
//!
//! Building a disc image from a folder (`files` jobs, [`Backend::master`]):
//!
//! | Backend | Writer | File systems |
//! |---|---|---|
//! | Linux | built in (`crate::disc`) | ISO 9660 + Joliet + UDF 2.01; UDF only if a file is 4 GiB or larger |
//! | macOS | `hdiutil makehybrid` (no progress output) | ISO 9660 + Joliet + UDF; UDF only if a file is 4 GiB or larger |
//! | Windows | IMAPI2FS (`windows.rs`) | ISO 9660 + Joliet + UDF 2.50; UDF only if a file is 4 GiB or larger |
//! | Simulate | none | a placeholder image of the right size |
//!
//! On every platform a folder with `VIDEO_TS` or `BDMV` at the top goes to the built-in writer,
//! which lays DVD-Video out in player order on UDF 1.02 and Blu-ray on UDF 2.50 (see `disc`).

pub mod linux;
pub mod macos;
#[cfg(test)]
mod master_tests;
pub mod probe;
pub mod simulate;
pub mod tool;
pub mod verify;
pub mod windows;

pub use crate::disc::{FileSystem, MasterRequest};
pub use probe::DriveProbe;
pub use tool::{run_captured, run_streaming};
pub use verify::verify_readback;

use crate::config::{BackendKind, Config};
use krsp::control::{BurnOptions, MediaState};
use std::path::Path;
use std::sync::atomic::AtomicBool;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Drive {
    /// Stable, file-name-safe identifier sent to clients (`sr0`, `mac-1`, `D`, `sim-1`).
    pub id: String,
    /// Human-readable vendor and model.
    pub name: String,
    /// What the burn tool is given (`/dev/sr0`, an IOService path, `D:`).
    pub device: String,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Stage {
    Preparing,
    Writing,
    Verifying,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Progress {
    pub stage: Stage,
    /// 0…1 within the whole job (writing then verifying), `None` when the tool cannot say.
    pub fraction: Option<f64>,
    pub speed_x: f64,
    pub fifo_fill: f64,
    pub drive_buffer_fill: f64,
    pub message: String,
}

impl Progress {
    #[must_use]
    pub fn new(stage: Stage, fraction: Option<f64>, message: impl Into<String>) -> Self {
        Self { stage, fraction, speed_x: 0.0, fifo_fill: 0.0, drive_buffer_fill: 0.0, message: message.into() }
    }
}

/// Everything a burn needs to know.
#[derive(Debug)]
pub struct BurnRequest<'a> {
    pub drive: &'a Drive,
    pub image: &'a Path,
    pub image_bytes: u64,
    pub options: &'a BurnOptions,
    pub cancel: &'a AtomicBool,
}

pub trait Backend: Send + Sync + std::fmt::Debug {
    fn kind(&self) -> BackendKind;
    fn discover(&self) -> Vec<Drive>;
    fn media(&self, drive: &Drive) -> MediaState;
    /// What the drive writes and what is in its tray. Backends whose tools say more than the
    /// media state override this; the rest report only that.
    fn probe(&self, drive: &Drive) -> DriveProbe {
        DriveProbe::media_only(self.media(drive))
    }
    /// Blocks until the burn (and verification, if requested) ends. `Err` carries a message for
    /// the user. Must return promptly once `cancel` is set.
    fn burn(&self, request: &BurnRequest<'_>, progress: &mut dyn FnMut(Progress)) -> Result<(), String>;
    fn eject(&self, drive: &Drive) -> Result<(), String>;
    /// File systems [`Backend::master`] builds (see the mastering table above), or empty when the tool it
    /// needs is missing. Called once at startup.
    fn file_systems(&self) -> Vec<FileSystem>;
    /// Builds a disc image from a folder for a `files` job. `progress` gets 0…1 (or `None` when
    /// the tool cannot say). Returns the file systems written. Must return promptly once
    /// `request.cancel` is set.
    fn master(
        &self,
        request: &MasterRequest<'_>,
        progress: &mut dyn FnMut(Option<f64>),
    ) -> Result<Vec<FileSystem>, String>;
    /// Problems that would stop a burn (missing tool, no permission), for `krouton-server check`.
    fn diagnose(&self) -> Vec<String>;
}

/// Builds the backend the configuration asks for.
#[must_use]
pub fn from_config(config: &Config) -> Box<dyn Backend> {
    match config.backend.resolved() {
        BackendKind::Simulate => {
            Box::new(simulate::SimulatedBackend::new(config.simulate_drives, config.simulate_seconds))
        }
        BackendKind::MacOs => Box::new(macos::MacBackend::new(config.hdiutil.clone(), config.drives.clone())),
        BackendKind::Windows => Box::new(windows::WindowsBackend::new(
            config.powershell.clone(),
            config.state_dir.clone(),
            config.drives.clone(),
        )),
        BackendKind::Linux | BackendKind::Auto => {
            Box::new(linux::LinuxBackend::new(config.xorriso.clone(), config.drives.clone()))
        }
    }
}
