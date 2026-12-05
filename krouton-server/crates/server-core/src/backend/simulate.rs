//! A drive-less backend: every step of a real job (upload, queue, write, verify, eject) with
//! realistic timing and telemetry, so a server can be tested end to end before a burner is plugged in.

use super::{Backend, BurnRequest, Drive, Progress, Stage};
use crate::config::BackendKind;
use crate::disc::{FileSystem, MasterRequest};
use krsp::control::MediaState;
use std::fs::{self, File};
use std::io::{Seek, SeekFrom, Write};
use std::path::Path;
use std::sync::atomic::Ordering;
use std::time::{Duration, Instant};

#[derive(Debug)]
pub struct SimulatedBackend {
    drives: u32,
    seconds: u64,
}

impl SimulatedBackend {
    #[must_use]
    pub fn new(drives: u32, seconds: u64) -> Self {
        Self { drives: drives.max(1), seconds: seconds.max(1) }
    }
}

impl Backend for SimulatedBackend {
    fn kind(&self) -> BackendKind {
        BackendKind::Simulate
    }

    fn discover(&self) -> Vec<Drive> {
        (1..=self.drives)
            .map(|n| Drive {
                id: format!("sim-{n}"),
                name: format!("Simulated BD-RE Drive {n}"),
                device: format!("sim{n}"),
            })
            .collect()
    }

    fn media(&self, _drive: &Drive) -> MediaState {
        MediaState::Blank
    }

    /// A simulated drive writes every family and holds any image.
    fn probe(&self, drive: &Drive) -> super::DriveProbe {
        super::DriveProbe {
            writes: Some(krsp::identity::caps::WRITES_ANY),
            ..super::DriveProbe::media_only(self.media(drive))
        }
    }

    fn burn(&self, request: &BurnRequest<'_>, progress: &mut dyn FnMut(Progress)) -> Result<(), String> {
        // The image must really be there and complete, exactly as a real burn would need.
        let len = std::fs::metadata(request.image).map_err(|e| format!("Image missing: {e}"))?.len();
        if len != request.image_bytes {
            return Err(format!("Image is {len} bytes, expected {}", request.image_bytes));
        }
        let total = Duration::from_secs(self.seconds);
        let write_share = if request.options.verify { 0.8 } else { 1.0 };
        let speed = if request.options.speed == 0 { 8.0 } else { f64::from(request.options.speed) };
        let started = Instant::now();
        progress(Progress::new(Stage::Preparing, Some(0.0), "Spinning up"));
        loop {
            if request.cancel.load(Ordering::SeqCst) {
                return Err("Cancelled".into());
            }
            let f = (started.elapsed().as_secs_f64() / total.as_secs_f64()).min(1.0);
            let (stage, message) =
                if f < write_share { (Stage::Writing, "Writing") } else { (Stage::Verifying, "Verifying") };
            let mut p = Progress::new(stage, Some(f), message);
            p.speed_x = if stage == Stage::Writing { speed } else { 0.0 };
            p.fifo_fill = 1.0;
            p.drive_buffer_fill = 0.95;
            progress(p);
            if f >= 1.0 {
                return Ok(());
            }
            std::thread::sleep(Duration::from_millis(250));
        }
    }

    fn eject(&self, _drive: &Drive) -> Result<(), String> {
        Ok(())
    }

    fn file_systems(&self) -> Vec<FileSystem> {
        vec![FileSystem::Iso9660, FileSystem::Joliet, FileSystem::Udf]
    }

    fn master(
        &self,
        request: &super::MasterRequest<'_>,
        progress: &mut dyn FnMut(Option<f64>),
    ) -> Result<Vec<FileSystem>, String> {
        simulate_master(request, progress)
    }

    fn diagnose(&self) -> Vec<String> {
        Vec::new()
    }
}

/// Writes a placeholder image as large as the files would need, with an ISO 9660 signature at
/// sector 16, in a few progress steps.
///
/// # Errors
/// Disk errors, or `Cancelled`.
pub fn simulate_master(
    request: &MasterRequest<'_>,
    progress: &mut dyn FnMut(Option<f64>),
) -> Result<Vec<FileSystem>, String> {
    let mut bytes = 18 * 2048;
    for entry in file_sizes(request.tree) {
        bytes += entry.div_ceil(2048) * 2048 + 2048;
    }
    let mut out = File::create(request.output).map_err(|e| format!("Could not create the image: {e}"))?;
    for step in 1..=4u32 {
        if request.cancel.load(Ordering::SeqCst) {
            return Err("Cancelled".into());
        }
        std::thread::sleep(std::time::Duration::from_millis(20));
        progress(Some(f64::from(step) / 4.0));
    }
    let io = |e: std::io::Error| format!("Could not write the image: {e}");
    out.set_len(bytes).map_err(io)?;
    out.seek(SeekFrom::Start(16 * 2048 + 1)).map_err(io)?;
    out.write_all(b"CD001").map_err(io)?;
    Ok(vec![FileSystem::Iso9660, FileSystem::Joliet, FileSystem::Udf])
}

fn file_sizes(dir: &Path) -> Vec<u64> {
    let mut sizes = Vec::new();
    let mut stack = vec![dir.to_path_buf()];
    while let Some(d) = stack.pop() {
        for entry in fs::read_dir(&d).into_iter().flatten().flatten() {
            match entry.metadata() {
                Ok(m) if m.is_dir() => stack.push(entry.path()),
                Ok(m) => sizes.push(m.len()),
                Err(_) => {}
            }
        }
    }
    sizes
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
mod tests {
    use super::*;
    use crate::testutil::TempDir;
    use std::sync::atomic::AtomicBool;

    #[test]
    fn simulate_writes_a_placeholder_and_stops_on_cancel() {
        let tmp = TempDir::new("master-sim");
        let tree = tmp.path().join("tree");
        fs::create_dir_all(&tree).unwrap();
        fs::write(tree.join("a.bin"), vec![1u8; 5000]).unwrap();
        let out = tmp.path().join("x.iso");
        let mut request = MasterRequest {
            tree: &tree,
            output: &out,
            label: "x",
            largest_file: 5000,
            cancel: &AtomicBool::new(false),
        };
        let mut steps = 0;
        assert_eq!(
            simulate_master(&request, &mut |_| steps += 1).unwrap(),
            vec![FileSystem::Iso9660, FileSystem::Joliet, FileSystem::Udf]
        );
        let image = fs::read(&out).unwrap();
        assert_eq!(image.len() % 2048, 0);
        assert!(image.len() > 5000 + 16 * 2048);
        assert_eq!(&image[16 * 2048 + 1..16 * 2048 + 6], b"CD001");
        assert_eq!(steps, 4);
        let cancelled = AtomicBool::new(true);
        request.cancel = &cancelled;
        assert_eq!(simulate_master(&request, &mut |_| {}), Err("Cancelled".into()));
    }
}
