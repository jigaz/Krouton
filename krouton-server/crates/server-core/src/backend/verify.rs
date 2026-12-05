//! Read-back verification: compares the burned disc with the image, for backends whose tool
//! cannot verify on its own.

use super::{Progress, Stage};
use std::io::Read;
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

/// Compares the first `image_bytes` of `device` with `image`, reporting progress from
/// `start_fraction` to 1. Retries opening the device for a while: drives need a few seconds after
/// a burn before the new disc is readable.
pub fn verify_readback(
    device: &Path,
    image: &Path,
    image_bytes: u64,
    cancel: &AtomicBool,
    start_fraction: f64,
    progress: &mut dyn FnMut(Progress),
) -> Result<(), String> {
    const CHUNK: usize = 1024 * 1024;
    let mut disc = None;
    for attempt in 0..15 {
        match std::fs::File::open(device) {
            Ok(f) => {
                disc = Some(f);
                break;
            }
            Err(e) if attempt == 14 => return Err(format!("Could not open {} to verify: {e}", device.display())),
            Err(_) => std::thread::sleep(Duration::from_secs(2)),
        }
        if cancel.load(Ordering::SeqCst) {
            return Err("Cancelled".into());
        }
    }
    let mut disc = disc.ok_or_else(|| "Could not open the drive to verify".to_string())?;
    let mut source = std::fs::File::open(image).map_err(|e| format!("Could not reopen the image: {e}"))?;
    let mut a = vec![0u8; CHUNK];
    let mut b = vec![0u8; CHUNK];
    let mut done: u64 = 0;
    let mut last_report = 0u64;
    while done < image_bytes {
        if cancel.load(Ordering::SeqCst) {
            return Err("Cancelled".into());
        }
        let want = usize::try_from((image_bytes - done).min(CHUNK as u64)).unwrap_or(CHUNK);
        let (Some(da), Some(db)) = (a.get_mut(..want), b.get_mut(..want)) else { break };
        source.read_exact(da).map_err(|e| format!("Image read failed during verify: {e}"))?;
        disc.read_exact(db).map_err(|e| format!("Disc read failed at byte {done}: {e}"))?;
        if da != db {
            let offset = done + da.iter().zip(db.iter()).position(|(x, y)| x != y).unwrap_or(0) as u64;
            return Err(format!("Verification failed: the disc differs from the image at sector {}", offset / 2048));
        }
        done += want as u64;
        if done - last_report >= 32 * CHUNK as u64 || done == image_bytes {
            last_report = done;
            #[allow(clippy::cast_precision_loss)]
            let f = start_fraction + (1.0 - start_fraction) * (done as f64 / image_bytes.max(1) as f64);
            progress(Progress::new(Stage::Verifying, Some(f), "Verifying"));
        }
    }
    Ok(())
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
mod tests {
    use super::*;

    #[test]
    fn readback_detects_mismatch() {
        let tmp = crate::testutil::TempDir::new("verify");
        let image = tmp.path().join("image.iso");
        let disc = tmp.path().join("disc.bin");
        let data: Vec<u8> = (0..3 * 1024 * 1024 + 4096).map(|i| (i % 251) as u8).collect();
        std::fs::write(&image, &data).unwrap();
        let mut burned = data.clone();
        burned.extend_from_slice(&[0; 8192]); // discs read past the image end; only the image length is compared
        std::fs::write(&disc, &burned).unwrap();
        let n = data.len() as u64;
        let mut last = 0.0;
        verify_readback(&disc, &image, n, &AtomicBool::new(false), 0.8, &mut |p| last = p.fraction.unwrap()).unwrap();
        assert!((last - 1.0).abs() < 1e-9);
        burned[2048 * 700 + 5] ^= 1;
        std::fs::write(&disc, &burned).unwrap();
        let err = verify_readback(&disc, &image, n, &AtomicBool::new(false), 0.8, &mut |_| {}).unwrap_err();
        assert!(err.contains("sector 700"), "{err}");
    }
}
