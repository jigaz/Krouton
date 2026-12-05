//! Krouton Server's own disc mastering: builds an ISO 9660 / Joliet / UDF image from a folder
//! with no outside tool, the same bytes on every platform.
//!
//! | Folder | File systems | Why |
//! |---|---|---|
//! | `VIDEO_TS` at the top | ISO 9660 (8.3) + UDF 1.02 | what DVD-Video players read; video files first and in player order |
//! | `BDMV` at the top | UDF 2.50 with a metadata partition | what BD-ROM uses |
//! | anything else | ISO 9660 + Joliet + UDF 2.01 | readable everywhere; UDF 2.01 alone with a file of 4 GiB or more |
//!
//! Layout, in 2048-byte sectors: system area (0–15), ISO 9660 descriptors then the UDF
//! recognition sequence (16–), the UDF volume descriptor sequences (32 and 48), the integrity
//! descriptor (64), the anchor (256), then one read-only partition from sector 257 holding the
//! UDF file set, entries and directories (in a duplicated metadata partition for UDF 2.50), the
//! ISO 9660 path tables and directories, and the file contents, which ISO 9660 and UDF share.
//! A second anchor ends the image.
//!
//! `layout` plans the sectors, `image` writes the descriptors and directories, `copy` moves the
//! file contents; `build` here runs them in order.

mod copy;
pub mod ecma;
mod image;
pub mod iso;
mod layout;
mod request;
pub mod tree;
pub mod udf;

pub use request::{FileSystem, ISO_FILE_LIMIT, MasterRequest, iso_volume_name, unicode_volume_name};
pub use tree::{Profile, Tree};

use copy::copy_contents;
use ecma::{Civil, SECTOR_LEN_U64, to_u32};
use image::{Image, write_file_set, write_iso};
use layout::Layout;
use std::fs::{self, File};
use std::path::Path;
use std::sync::atomic::AtomicBool;
use udf::{Allocation, Entry, LongAd, MetadataMap, file_type};

const MAIN_VDS: u32 = 32;
const RESERVE_VDS: u32 = 48;
const VDS_SECTORS: u32 = 16;
const INTEGRITY: u32 = 64;
const ANCHOR: u32 = 256;
const PARTITION: u32 = 257;
/// UDF 2.50 metadata is allocated in 64 KiB units, a Blu-ray ECC block.
const ALIGN: u64 = 32;

/// Builds the image for `request.tree` at `request.output`. `now` (Unix seconds) dates the
/// volume. Returns the file systems written.
///
/// # Errors
/// A message for the user, or `Canceled`. The partial image is removed.
pub fn master_folder(
    request: &MasterRequest<'_>,
    now: u64,
    progress: &mut dyn FnMut(Option<f64>),
) -> Result<Vec<FileSystem>, String> {
    let tree = Tree::scan(request.tree, request.cancel)?;
    let result = build(&tree, request.output, request.label, now, request.cancel, progress);
    if result.is_err() {
        let _ = fs::remove_file(request.output);
    }
    result
}

/// Whether `tree` should be mastered here even on a platform with its own tool: DVD-Video and
/// Blu-ray folders need the file order and UDF revision only this writer guarantees.
#[must_use]
pub fn needs_builtin(tree: &Path) -> bool {
    let has = |name: &str| {
        fs::read_dir(tree)
            .into_iter()
            .flatten()
            .flatten()
            .any(|e| e.file_name().to_str().is_some_and(|n| n.eq_ignore_ascii_case(name)) && e.path().is_dir())
    };
    has("VIDEO_TS") || has("BDMV")
}

/// Writes the image for an already-scanned tree.
///
/// # Errors
/// A message for the user, or `Canceled`.
pub fn build(
    tree: &Tree,
    output: &Path,
    label: &str,
    now: u64,
    cancel: &AtomicBool,
    progress: &mut dyn FnMut(Option<f64>),
) -> Result<Vec<FileSystem>, String> {
    let profile = tree.profile();
    let layout = Layout::new(tree, profile)?;
    let total = layout.total_sectors();
    let created = Civil::from_unix(now);
    let volume = udf::Volume {
        revision: layout.revision,
        label: unicode_volume_name(label, 126),
        created,
        set_id: format!(
            "{:08X}{:08X}",
            now & 0xFFFF_FFFF,
            fnv(label.as_bytes()) ^ (tree.nodes.len() as u64 & 0xFFFF_FFFF)
        ),
    };
    let file = File::create(output).map_err(|e| format!("Could not create the image: {e}"))?;
    file.set_len(total * SECTOR_LEN_U64).map_err(|e| format!("Not enough space for the image: {e}"))?;
    let mut image = Image { file, layout: &layout };
    progress(Some(0.0));

    // Volume recognition: ISO 9660 descriptors first when there is a bridge, then UDF's.
    let mut sector = 16u64;
    let iso_volume = iso::VolumeParams {
        iso_name: &iso_volume_name(label),
        joliet_name: &unicode_volume_name(label, 16),
        sectors: to_u32(total)?,
        created,
    };
    for (k, names) in [&layout.iso, &layout.joliet].into_iter().enumerate() {
        if let Some(names) = names {
            let (l, m) = layout.iso_tables[k];
            image.put(sector, &names.volume_descriptor(&iso_volume, layout.iso_dirs[k][0], l, m))?;
            sector += 1;
        }
    }
    if layout.iso.is_some() {
        image.put(sector, &iso::terminator())?;
        sector += 1;
    }
    for id in [b"BEA01", layout.revision.nsr(), b"TEA01"] {
        image.put(sector, &udf::recognition(id))?;
        sector += 1;
    }

    // Volume descriptor sequences, integrity, anchors.
    let v = &volume;
    let metadata_map = layout.metadata.then_some(MetadataMap { file: 0, mirror: 1, alignment: 32 });
    let file_set_ad = LongAd { length: 2048, block: 0, partition: layout.namespace_partition(), unique: 0 };
    for start in [MAIN_VDS, RESERVE_VDS] {
        let s = u64::from(start);
        image.put(s, &udf::primary(v, 0, start))?;
        image.put(s + 1, &udf::implementation_use(v, 1, start + 1))?;
        image.put(s + 2, &udf::partition(v, 2, start + 2, PARTITION, to_u32(layout.partition_len)?))?;
        image.put(s + 3, &udf::logical_volume(v, 3, start + 3, file_set_ad, (2 * 2048, INTEGRITY), metadata_map))?;
        image.put(s + 4, &udf::unallocated_space(v, 4, start + 4))?;
        image.put(s + 5, &udf::terminating(v, start + 5))?;
    }
    let mut sizes = vec![to_u32(layout.partition_len)?];
    if layout.metadata {
        sizes.push(to_u32(layout.metadata_blocks())?);
    }
    let dirs = tree.nodes.iter().skip(1).filter(|n| n.is_dir()).count() as u64;
    let files = tree.nodes.len() as u64 - 1 - dirs;
    let next_unique = udf::FIRST_UNIQUE_ID + tree.nodes.len() as u64;
    image
        .put(u64::from(INTEGRITY), &udf::integrity(v, INTEGRITY, &sizes, next_unique, to_u32(files)?, to_u32(dirs)?))?;
    image.put(u64::from(INTEGRITY) + 1, &udf::terminating(v, INTEGRITY + 1))?;
    let vds = (VDS_SECTORS * 2048, MAIN_VDS);
    let reserve = (VDS_SECTORS * 2048, RESERVE_VDS);
    image.put(u64::from(ANCHOR), &udf::anchor(v, ANCHOR, vds, reserve))?;
    image.put(total - 1, &udf::anchor(v, to_u32(total - 1)?, vds, reserve))?;

    // UDF 2.50: the metadata file and its mirror, in the physical partition.
    if layout.metadata {
        let bytes = layout.metadata_blocks() * SECTOR_LEN_U64;
        for (block, kind, start) in
            [(0u32, file_type::METADATA, layout.meta_start), (1, file_type::METADATA_MIRROR, layout.mirror_start)]
        {
            let entry = Entry {
                file_type: kind,
                unique: 0,
                length: bytes,
                links: 1,
                modified: created,
                allocation: Allocation::Short(udf::extents(bytes, to_u32(start)?)),
            };
            image.put(u64::from(PARTITION + block), &udf::file_entry(v, block, true, &entry)?)?;
        }
    }

    write_file_set(&mut image, tree, v)?;
    write_iso(&mut image, tree)?;
    copy_contents(&mut image, tree, profile, cancel, progress)?;
    image.file.sync_all().map_err(|e| format!("Could not write the image: {e}"))?;
    let mut systems = Vec::new();
    if layout.iso.is_some() {
        systems.push(FileSystem::Iso9660);
    }
    if layout.joliet.is_some() {
        systems.push(FileSystem::Joliet);
    }
    systems.push(FileSystem::Udf);
    Ok(systems)
}

fn fnv(bytes: &[u8]) -> u64 {
    bytes.iter().fold(0x811C_9DC5u64, |h, &b| (h ^ u64::from(b)).wrapping_mul(0x0100_0193)) & 0xFFFF_FFFF
}

#[cfg(test)]
mod tests;
