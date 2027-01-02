//! macOS backend (macOS 12 Monterey or later, Intel or Apple Silicon): `hdiutil burn` with
//! `-puppetstrings` for machine-readable progress, `drutil` for discovery, media status and eject.
//! Both ship with macOS. DiscRecording needs a logged-in user session, so the installer sets the
//! server up as a LaunchAgent of the auto-login user rather than a system daemon.

use super::probe::DriveProbe;
use super::tool::{ToolOutput, check_tool_result};
use super::{Backend, BurnRequest, Drive, Progress, Stage, run_captured, run_streaming};
use crate::config::BackendKind;
use crate::disc::{FileSystem, ISO_FILE_LIMIT, MasterRequest, iso_volume_name, unicode_volume_name};
use krsp::control::MediaState;
use std::fs;
use std::process::Command;
use std::sync::atomic::Ordering;

const DRUTIL: &str = "/usr/bin/drutil";

#[derive(Debug)]
pub struct MacBackend {
    hdiutil: String,
    only_drives: Vec<String>,
}

impl MacBackend {
    #[must_use]
    pub fn new(hdiutil: String, only_drives: Vec<String>) -> Self {
        Self { hdiutil, only_drives }
    }

    fn burn_device_paths(&self) -> Vec<String> {
        let mut cmd = Command::new(&self.hdiutil);
        cmd.args(["burn", "-list"]);
        run_captured(cmd).map(|(_, text)| parse_hdiutil_list(&text)).unwrap_or_default()
    }

    fn drive_index(drive: &Drive) -> &str {
        drive.id.strip_prefix("mac-").unwrap_or("1")
    }
}

impl Backend for MacBackend {
    fn kind(&self) -> BackendKind {
        BackendKind::MacOs
    }

    fn discover(&self) -> Vec<Drive> {
        let mut cmd = Command::new(DRUTIL);
        cmd.arg("list");
        let listed = run_captured(cmd).map(|(_, text)| parse_drutil_list(&text)).unwrap_or_default();
        // hdiutil only needs `-device` when there is more than one burner; fetch paths whenever
        // there are multiple burners or `drive =` filtering is configured so matching by IOService
        // path works with one or more drives.
        let burn_paths =
            if listed.len() > 1 || !self.only_drives.is_empty() { self.burn_device_paths() } else { Vec::new() };
        pair_and_filter_drives(listed, &burn_paths, &self.only_drives)
    }

    fn media(&self, drive: &Drive) -> MediaState {
        let mut cmd = Command::new(DRUTIL);
        cmd.args(["status", "-drive", Self::drive_index(drive)]);
        run_captured(cmd).map_or(MediaState::Unknown, |(_, text)| parse_drutil_status(&text))
    }

    /// `drutil info` says what the drive writes; `drutil status` what is in the tray.
    fn probe(&self, drive: &Drive) -> DriveProbe {
        let mut info = Command::new(DRUTIL);
        info.args(["info", "-drive", Self::drive_index(drive)]);
        let writes = run_captured(info).ok().and_then(|(_, text)| parse_drutil_writes(&text));
        let mut status = Command::new(DRUTIL);
        status.args(["status", "-drive", Self::drive_index(drive)]);
        let mut probe =
            run_captured(status).map_or_else(|_| DriveProbe::default(), |(_, text)| parse_drutil_probe(&text));
        probe.writes = writes;
        probe
    }

    fn burn(&self, request: &BurnRequest<'_>, progress: &mut dyn FnMut(Progress)) -> Result<(), String> {
        let o = request.options;
        let mut cmd = Command::new(&self.hdiutil);
        cmd.arg("burn").arg(request.image).arg("-puppetstrings");
        cmd.arg(if o.verify { "-verifyburn" } else { "-noverifyburn" });
        cmd.arg(if o.eject { "-eject" } else { "-noeject" });
        if o.speed > 0 {
            cmd.args(["-speed", &o.speed.to_string()]);
        }
        if o.simulate {
            cmd.arg("-testburn");
        }
        if !request.drive.device.is_empty() {
            cmd.args(["-device", &request.drive.device]);
        }
        let write_share = if o.verify && !o.simulate { 0.8 } else { 1.0 };
        let mut stage = Stage::Preparing;
        let mut message = String::from("Preparing");
        let mut errors: Vec<String> = Vec::new();
        progress(Progress::new(Stage::Preparing, Some(0.0), "Starting hdiutil"));
        let code = run_streaming(cmd, request.cancel, &mut |line| match parse_puppet_line(line) {
            Some(Puppet::Message(m)) => {
                if m.contains("Verif") {
                    stage = Stage::Verifying;
                } else if m.contains("Writing") || m.contains("Burning") {
                    stage = Stage::Writing;
                }
                message.clone_from(&m);
                progress(Progress::new(stage, None, m));
            }
            Some(Puppet::Percent(p)) => {
                let fraction = p.map(|p| match stage {
                    Stage::Verifying => write_share + (1.0 - write_share) * p,
                    _ => p * write_share,
                });
                progress(Progress::new(stage, fraction, message.clone()));
            }
            None => {
                if line.contains("failed") || line.contains("error") || line.contains("Error") {
                    errors.push(line.trim().to_owned());
                }
            }
        })
        .map_err(|e| format!("Could not run {}: {e}", self.hdiutil))?;
        if request.cancel.load(Ordering::SeqCst) {
            return Err("Canceled during the write; the disc is probably unusable".into());
        }
        if code == Some(0) {
            Ok(())
        } else if errors.is_empty() {
            Err(format!("hdiutil burn failed (exit {})", code.map_or("signal".into(), |c| c.to_string())))
        } else {
            Err(errors.join(" | "))
        }
    }

    fn eject(&self, drive: &Drive) -> Result<(), String> {
        let mut cmd = Command::new(DRUTIL);
        cmd.args(["eject", "-drive", Self::drive_index(drive)]);
        match run_captured(cmd) {
            Ok((Some(0), _)) => Ok(()),
            Ok((_, text)) => Err(text.trim().to_owned()),
            Err(e) => Err(e.to_string()),
        }
    }

    fn file_systems(&self) -> Vec<FileSystem> {
        if std::path::Path::new(&self.hdiutil).exists() {
            vec![FileSystem::Iso9660, FileSystem::Joliet, FileSystem::Udf]
        } else {
            Vec::new()
        }
    }

    fn master(
        &self,
        request: &super::MasterRequest<'_>,
        progress: &mut dyn FnMut(Option<f64>),
    ) -> Result<Vec<FileSystem>, String> {
        if crate::disc::needs_builtin(request.tree) {
            return crate::disc::master_folder(request, crate::time::unix_now(), progress);
        }
        hdiutil_master(&self.hdiutil, request, progress)
    }

    fn diagnose(&self) -> Vec<String> {
        let mut problems = Vec::new();
        if !std::path::Path::new(&self.hdiutil).exists() {
            problems.push(format!("{} not found", self.hdiutil));
        }
        if self.discover().is_empty() {
            problems.push("`drutil list` shows no burners (is the drive connected and powered?)".into());
        }
        problems
    }
}

#[derive(Debug, PartialEq)]
pub enum Puppet {
    /// `None` = indeterminate (hdiutil prints -1).
    Percent(Option<f64>),
    Message(String),
}

#[must_use]
pub fn parse_puppet_line(line: &str) -> Option<Puppet> {
    let line = line.trim();
    if let Some(p) = line.strip_prefix("PERCENT:") {
        let v: f64 = p.trim().parse().ok()?;
        return Some(Puppet::Percent((0.0..=100.0).contains(&v).then_some(v / 100.0)));
    }
    line.strip_prefix("MESSAGE:").map(|m| Puppet::Message(m.trim().to_owned()))
}

/// `drutil list` rows: `1  PIONEER  BD-RW   BDR-XD07  1.04  USB  Unsupported`.
#[must_use]
pub fn parse_drutil_list(text: &str) -> Vec<(String, String)> {
    text.lines()
        .filter_map(|line| {
            let words: Vec<&str> = line.split_whitespace().collect();
            let index = words.first()?;
            if !index.chars().all(|c| c.is_ascii_digit()) || words.len() < 5 {
                return None;
            }
            // Columns: index, vendor + product (several words), Rev, Bus, SupportLevel (one or two
            // words, e.g. "Unsupported" or "Apple Shipping"). Anchor on the bus column.
            const BUSES: [&str; 7] = ["USB", "ATAPI", "SATA", "FireWire", "SCSI", "Thunderbolt", "PCIe"];
            let bus = words.iter().rposition(|w| BUSES.contains(w)).unwrap_or(words.len().saturating_sub(2));
            let name = words.get(1..bus.checked_sub(1)?)?.join(" ");
            (!name.is_empty()).then(|| ((*index).to_owned(), name))
        })
        .collect()
}

/// `hdiutil burn -list` prints one `IOService:/…` path per burner.
#[must_use]
pub fn parse_hdiutil_list(text: &str) -> Vec<String> {
    text.lines().map(str::trim).filter(|l| l.starts_with("IOService:")).map(str::to_owned).collect()
}

/// `CD-Write:`, `DVD-Write:` and `BD-Write:` lines of `drutil info`. A family the drive cannot
/// write has no line, or one without `-R`/`+R`/`-RE`. `None` when the output has none of them.
#[must_use]
pub fn parse_drutil_writes(text: &str) -> Option<u32> {
    use krsp::capabilities;
    let mut seen = false;
    let mut writes = 0;
    for (prefix, bit) in [
        ("CD-Write:", capabilities::WRITES_CD),
        ("DVD-Write:", capabilities::WRITES_DVD),
        ("BD-Write:", capabilities::WRITES_BD),
    ] {
        if let Some(line) = text.lines().find(|l| l.trim_start().starts_with(prefix)) {
            seen = true;
            let kinds = line.trim_start().trim_start_matches(prefix);
            if kinds.contains("-R") || kinds.contains("+R") || kinds.contains("RE") {
                writes |= bit;
            }
        }
    }
    seen.then_some(writes)
}

/// The disc type (`Type: DVD+R`) and free space (`Space Free: … blocks: 2295104 / …`, in
/// 2048-byte blocks) of `drutil status`.
#[must_use]
pub fn parse_drutil_probe(text: &str) -> DriveProbe {
    let media = parse_drutil_status(text);
    let has_disc = matches!(media, MediaState::Blank | MediaState::Appendable | MediaState::Complete);
    let disc = text
        .lines()
        .find_map(|l| l.trim_start().strip_prefix("Type:"))
        .and_then(|rest| rest.split_whitespace().next())
        .map(str::to_owned);
    let disc_free_bytes = text
        .lines()
        .find(|l| l.trim_start().starts_with("Space Free:"))
        .and_then(|l| l.split("blocks:").nth(1))
        .and_then(|rest| rest.split_whitespace().next())
        .and_then(|n| n.parse::<u64>().ok())
        .and_then(|blocks| blocks.checked_mul(2048));
    DriveProbe {
        media,
        writes: None,
        disc: disc.filter(|_| has_disc),
        disc_free_bytes: disc_free_bytes.filter(|_| has_disc),
    }
}

#[must_use]
pub fn parse_drutil_status(text: &str) -> MediaState {
    if text.contains("No Media") || text.contains("No media") {
        return MediaState::NoDisc;
    }
    let writability = text.lines().find(|l| l.contains("Writability")).unwrap_or_default().to_ascii_lowercase();
    if writability.contains("blank") {
        MediaState::Blank
    } else if writability.contains("appendable") {
        MediaState::Appendable
    } else if text.contains("Type:") {
        MediaState::Complete
    } else {
        MediaState::Unknown
    }
}

/// Builds the image with `hdiutil makehybrid`: ISO 9660 + Joliet + UDF, or UDF only when a file
/// is 4 GiB or larger. Returns the file systems it built. Progress is indeterminate.
///
/// # Errors
/// A message for the user.
pub fn hdiutil_master(
    hdiutil: &str,
    request: &MasterRequest<'_>,
    progress: &mut dyn FnMut(Option<f64>),
) -> Result<Vec<FileSystem>, String> {
    let _ = fs::remove_file(request.output);
    let udf_only = request.largest_file >= ISO_FILE_LIMIT;
    let mut cmd = Command::new(hdiutil);
    // makehybrid refuses -puppetstrings and prints no progress, so the bar is indeterminate.
    cmd.args(["makehybrid", "-udf"]);
    cmd.arg("-udf-volume-name").arg(unicode_volume_name(request.label, 32));
    if !udf_only {
        cmd.args(["-iso", "-joliet"]);
        cmd.arg("-iso-volume-name").arg(iso_volume_name(request.label));
        cmd.arg("-joliet-volume-name").arg(unicode_volume_name(request.label, 16));
    }
    cmd.arg("-default-volume-name").arg(unicode_volume_name(request.label, 32));
    cmd.arg("-o").arg(request.output);
    cmd.arg(request.tree);
    progress(None);
    let mut errors = ToolOutput::default();
    let code = run_streaming(cmd, request.cancel, &mut |line| {
        errors.record_line(line, line.contains("failed") || line.contains("rror"));
    })
    .map_err(|e| format!("Could not run {hdiutil}: {e}"))?;
    check_tool_result(request, code, errors.into_messages(), "hdiutil makehybrid")?;
    Ok(if udf_only { vec![FileSystem::Udf] } else { vec![FileSystem::Iso9660, FileSystem::Joliet, FileSystem::Udf] })
}

/// Pairs `drutil list` rows with `hdiutil burn -list` IOService paths, then filters by `only_drives`.
///
/// When `only_drives` is non-empty, a drive is kept if any entry matches its `mac-<index>` id,
/// its `drutil` index (`"1"`, `"2"`, …), or its `IOService:…` device path.
#[must_use]
pub fn pair_and_filter_drives(
    listed: Vec<(String, String)>,
    burn_paths: &[String],
    only_drives: &[String],
) -> Vec<Drive> {
    listed
        .into_iter()
        .enumerate()
        .filter_map(|(i, (index, name))| {
            let id = format!("mac-{index}");
            let device = burn_paths.get(i).cloned().unwrap_or_default();
            if !only_drives.is_empty()
                && !only_drives
                    .iter()
                    .any(|wanted| wanted == &id || wanted == &index || (!device.is_empty() && wanted == &device))
            {
                return None;
            }
            Some(Drive { id, name, device })
        })
        .collect()
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
mod tests {
    use super::*;

    #[test]
    fn drutil_probe() {
        let info = "   Interconnect: USB\n   Cache:        768k\n\
                    \x20  CD-Write:     -R, -RW, BUFE, Test, IndexPts, ISRC\n\
                    \x20  DVD-Write:    -R, -R DL, -RW, +R, +R DL, +RW, BUFE, Test\n";
        assert_eq!(parse_drutil_writes(info), Some(krsp::capabilities::WRITES_CD | krsp::capabilities::WRITES_DVD));
        assert_eq!(parse_drutil_writes("Vendor Product\n"), None);
        let status = "           Type: DVD+R                Name: /dev/disk4\n\
                      \x20    Space Free: 510:01:00         blocks:  2295104 /   4.70GB /   4.38GiB\n\
                      \x20   Writability: blank\n";
        let p = parse_drutil_probe(status);
        assert_eq!(p.media, MediaState::Blank);
        assert_eq!(p.disc.as_deref(), Some("DVD+R"));
        assert_eq!(p.disc_free_bytes, Some(2_295_104 * 2048));
        assert_eq!(parse_drutil_probe("No Media Inserted\n").disc, None);
    }

    #[test]
    fn puppetstrings() {
        assert_eq!(parse_puppet_line("PERCENT:12.500000"), Some(Puppet::Percent(Some(0.125))));
        assert_eq!(parse_puppet_line("PERCENT:-1.000000"), Some(Puppet::Percent(None)));
        assert_eq!(parse_puppet_line("MESSAGE:Verifying burn…"), Some(Puppet::Message("Verifying burn…".into())));
        assert_eq!(parse_puppet_line("hdiutil: burn failed - No media"), None);
    }

    #[test]
    fn drutil_output() {
        let list = "   Vendor   Product           Rev   Bus       SupportLevel\n\
                    1  PIONEER  BD-RW   BDR-XD07  1.04  USB       Unsupported\n\
                    2  HL-DT-ST DVDRW  GX50N      RR06  USB       Apple Shipping\n";
        let drives = parse_drutil_list(list);
        assert_eq!(
            drives,
            vec![("1".into(), "PIONEER BD-RW BDR-XD07".into()), ("2".into(), "HL-DT-ST DVDRW GX50N".into())]
        );
        assert_eq!(parse_drutil_status(" Vendor   Product\n Type: No Media Inserted"), MediaState::NoDisc);
        assert_eq!(
            parse_drutil_status("           Type: DVD+R\n    Writability: appendable, blank"),
            MediaState::Blank
        );
        assert_eq!(parse_drutil_status("           Type: CD-R\n    Writability: appendable"), MediaState::Appendable);
        assert_eq!(parse_drutil_status("           Type: DVD-ROM\n"), MediaState::Complete);
        assert_eq!(
            parse_hdiutil_list("IOService:/AppleARMPE/arm-io/IODVDServices\n\tPIONEER BD-RW\n"),
            vec!["IOService:/AppleARMPE/arm-io/IODVDServices".to_string()]
        );
    }

    #[test]
    fn only_drives_filters_instead_of_re_pairing_by_position() {
        let listed = vec![("1".into(), "PIONEER BD-RW BDR-XD07".into()), ("2".into(), "HL-DT-ST DVDRW GX50N".into())];
        let burn_paths = vec!["IOService:/AppleARMPE/usb/Pioneer".into(), "IOService:/AppleARMPE/usb/LG".into()];

        // Filtering by the second burner's IOService path must keep only mac-2 with its own path.
        let by_path = pair_and_filter_drives(listed.clone(), &burn_paths, &["IOService:/AppleARMPE/usb/LG".into()]);
        assert_eq!(
            by_path,
            vec![Drive {
                id: "mac-2".into(),
                name: "HL-DT-ST DVDRW GX50N".into(),
                device: "IOService:/AppleARMPE/usb/LG".into(),
            }]
        );

        // Filtering by mac-<index> or raw drutil index keeps the matching drive and its IOService path.
        let by_id = pair_and_filter_drives(listed.clone(), &burn_paths, &["mac-2".into()]);
        assert_eq!(by_id, by_path);

        let by_index = pair_and_filter_drives(listed.clone(), &burn_paths, &["2".into()]);
        assert_eq!(by_index, by_path);

        // An unknown drive entry must return nothing rather than mis-pairing drive 1.
        let missing = pair_and_filter_drives(listed.clone(), &burn_paths, &["IOService:/missing".into()]);
        assert!(missing.is_empty(), "{missing:?}");

        // Empty filter keeps all drives paired in order.
        let all = pair_and_filter_drives(listed, &burn_paths, &[]);
        assert_eq!(all.len(), 2);
        assert_eq!(all[0].id, "mac-1");
        assert_eq!(all[0].device, "IOService:/AppleARMPE/usb/Pioneer");
        assert_eq!(all[1].id, "mac-2");
        assert_eq!(all[1].device, "IOService:/AppleARMPE/usb/LG");
    }

    #[cfg(target_os = "macos")]
    #[test]
    fn hdiutil_builds_a_disc() {
        super::super::master_tests::check_real_master(true, "hdiutil", &|r, p| {
            hdiutil_master("/usr/bin/hdiutil", r, p)
        });
    }
}
