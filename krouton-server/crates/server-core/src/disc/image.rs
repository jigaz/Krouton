//! Writes the plan's sectors into the image file: the UDF file set, the ISO 9660 and Joliet
//! tables and directories, and the positioned writes they share.

use super::ecma::{Civil, SECTOR_LEN_U64, to_u32};
use super::layout::Layout;
use super::udf::{Allocation, Entry, LongAd, file_type};
use super::{PARTITION, Tree, udf};
use std::fs::File;
use std::io::{Seek, SeekFrom, Write};

pub(super) struct Image<'a> {
    pub(super) file: File,
    pub(super) layout: &'a Layout,
}

impl Image<'_> {
    pub(super) fn put(&mut self, sector: u64, bytes: &[u8]) -> Result<(), String> {
        let io = |e: std::io::Error| format!("Could not write the image: {e}");
        self.file.seek(SeekFrom::Start(sector * SECTOR_LEN_U64)).map_err(io)?;
        self.file.write_all(bytes).map_err(io)
    }

    /// Writes into the partition holding the file set: both copies of the metadata partition
    /// for UDF 2.50, the physical partition otherwise.
    pub(super) fn put_namespace(&mut self, block: u64, bytes: &[u8]) -> Result<(), String> {
        let base = u64::from(PARTITION);
        if self.layout.metadata {
            let (meta, mirror) = (self.layout.meta_start, self.layout.mirror_start);
            self.put(base + meta + block, bytes)?;
            self.put(base + mirror + block, bytes)
        } else {
            self.put(base + block, bytes)
        }
    }
}

/// The file set descriptor, then every entry and directory.
pub(super) fn write_file_set(image: &mut Image<'_>, tree: &Tree, v: &udf::Volume) -> Result<(), String> {
    let layout = image.layout;
    let root = layout.icb(0);
    image.put_namespace(0, &udf::file_set(v, 0, root))?;
    image.put_namespace(1, &udf::terminating(v, 1))?;
    for (i, node) in tree.nodes.iter().enumerate() {
        let entry = if node.is_dir() {
            let subdirs = node.children().iter().filter(|&&c| tree.nodes[c].is_dir()).count();
            Entry {
                file_type: file_type::DIRECTORY,
                unique: Layout::unique(i),
                length: layout.stream_len[i],
                links: u16::try_from(1 + subdirs).unwrap_or(u16::MAX),
                modified: Civil::from_unix(node.mtime),
                allocation: Allocation::Short(udf::extents(layout.stream_len[i], layout.stream_block[i])),
            }
        } else {
            let pieces = udf::extents(node.size(), layout.file_block[i]);
            let allocation = if layout.metadata {
                Allocation::Long(
                    pieces.iter().map(|&(length, block)| LongAd { length, block, partition: 0, unique: 0 }).collect(),
                )
            } else {
                Allocation::Short(pieces)
            };
            Entry {
                file_type: file_type::FILE,
                unique: Layout::unique(i),
                length: node.size(),
                links: 1,
                modified: Civil::from_unix(node.mtime),
                allocation,
            }
        };
        let fe = udf::file_entry(v, layout.entry_block[i], layout.metadata, &entry)
            .map_err(|e| format!("{e}: {}", tree.path_of(i)))?;
        image.put_namespace(u64::from(layout.entry_block[i]), &fe)?;
        if node.is_dir() {
            let start = layout.stream_block[i];
            let mut stream = Vec::with_capacity(usize::try_from(layout.stream_len[i]).unwrap_or(0));
            let parent = (udf::FID_DIRECTORY | udf::FID_PARENT, Vec::new(), layout.icb(node.parent));
            let children = node.children().iter().map(|&c| {
                let flags = if tree.nodes[c].is_dir() { udf::FID_DIRECTORY } else { 0 };
                (flags, udf::fid_name(&tree.nodes[c].name), layout.icb(c))
            });
            for (flags, name, icb) in std::iter::once(parent).chain(children) {
                let block = start + to_u32(stream.len() as u64 / SECTOR_LEN_U64)?;
                stream.extend(udf::fid(v, block, flags, &name, icb));
            }
            image.put_namespace(u64::from(start), &stream)?;
        }
    }
    Ok(())
}

/// ISO 9660 and Joliet path tables and directories.
pub(super) fn write_iso(image: &mut Image<'_>, tree: &Tree) -> Result<(), String> {
    let layout = image.layout;
    let file_sector: Vec<u32> =
        layout.file_block.iter().zip(&tree.nodes).map(|(&b, n)| if n.size() > 0 { PARTITION + b } else { 0 }).collect();
    for (k, names) in [&layout.iso, &layout.joliet].into_iter().enumerate() {
        let Some(names) = names else { continue };
        let (l_at, m_at) = layout.iso_tables[k];
        let (l, m) = names.path_tables(tree, &layout.iso_dirs[k]);
        image.put(u64::from(l_at), &l)?;
        image.put(u64::from(m_at), &m)?;
        for (at, extent) in names.directories(tree, &layout.iso_dirs[k], &file_sector) {
            image.put(u64::from(at), &extent)?;
        }
    }
    Ok(())
}
