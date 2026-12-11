//! Copies the files' contents into the image, in the order the profile asks for.

use super::ecma::SECTOR_LEN_U64;
use super::image::Image;
use super::{PARTITION, Profile, Tree};
use std::fs::File;
#[cfg(not(any(target_os = "linux", target_os = "android")))]
use std::io::Write;
use std::io::{Read, Seek, SeekFrom};
use std::sync::atomic::{AtomicBool, Ordering};

/// Copies every file's contents to its place, reporting progress by bytes.
pub(super) fn copy_contents(
    image: &mut Image<'_>,
    tree: &Tree,
    profile: Profile,
    cancel: &AtomicBool,
    progress: &mut dyn FnMut(Option<f64>),
) -> Result<(), String> {
    let total = tree.total_bytes().max(1);
    let mut done = 0u64;
    let mut buffer = copy_buffer();
    for i in tree.file_order(profile) {
        let node = &tree.nodes[i];
        if node.size() == 0 {
            continue;
        }
        let mut source = File::open(&node.source).map_err(|e| format!("Could not read {}: {e}", tree.path_of(i)))?;
        let at = u64::from(PARTITION) + u64::from(image.layout.file_block[i]);
        image.file.seek(SeekFrom::Start(at * SECTOR_LEN_U64)).map_err(|e| format!("Could not write the image: {e}"))?;
        let mut left = node.size();
        while left > 0 {
            if cancel.load(Ordering::SeqCst) {
                return Err("Canceled".into());
            }
            let got = copy_some(&mut source, &mut image.file, left.min(COPY_CHUNK), &mut buffer)
                .map_err(|e| format!("Could not copy {} into the image: {e}", tree.path_of(i)))?;
            if got == 0 {
                return Err(format!("{} changed while the disc was being built", tree.path_of(i)));
            }
            left = left.saturating_sub(got);
            done += got;
            progress(Some(done as f64 / total as f64));
        }
    }
    Ok(())
}

/// Bytes copied between progress reports and cancel checks.
const COPY_CHUNK: u64 = 8 << 20;

/// Linux: `io::copy` between two files is `copy_file_range`, so file contents move inside the
/// kernel (page cache to page cache, or a reflink on Btrfs and XFS) without passing through a
/// user-space buffer.
#[cfg(any(target_os = "linux", target_os = "android"))]
fn copy_buffer() -> Vec<u8> {
    Vec::new()
}

#[cfg(any(target_os = "linux", target_os = "android"))]
fn copy_some(source: &mut File, out: &mut File, want: u64, _buffer: &mut [u8]) -> std::io::Result<u64> {
    std::io::copy(&mut Read::by_ref(source).take(want), out)
}

/// Elsewhere: 1 MiB reads and writes (std's generic copy would use 8 KiB).
#[cfg(not(any(target_os = "linux", target_os = "android")))]
fn copy_buffer() -> Vec<u8> {
    vec![0u8; 1 << 20]
}

#[cfg(not(any(target_os = "linux", target_os = "android")))]
fn copy_some(source: &mut File, out: &mut File, want: u64, buffer: &mut [u8]) -> std::io::Result<u64> {
    let want = usize::try_from(want.min(buffer.len() as u64)).unwrap_or(buffer.len());
    let chunk = buffer.get_mut(..want).unwrap_or_default();
    let got = source.read(chunk)?;
    out.write_all(chunk.get(..got).unwrap_or_default())?;
    Ok(got as u64)
}
