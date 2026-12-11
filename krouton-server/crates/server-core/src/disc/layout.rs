//! Where every sector of the image goes: the plan `build` and the writers follow.

use super::ecma::{sector_count, to_u32};
use super::iso::{Flavor, Names};
use super::udf::{self, LongAd, Revision};
use super::{ALIGN, ISO_FILE_LIMIT, PARTITION, Profile, Tree};

/// Where everything goes, in blocks of the physical partition unless noted.
#[derive(Debug)]
pub(super) struct Layout {
    pub(super) revision: Revision,
    pub(super) iso: Option<Names>,
    pub(super) joliet: Option<Names>,
    pub(super) metadata: bool,
    /// Per node, in the partition that holds the file set (the metadata partition for UDF 2.50).
    pub(super) entry_block: Vec<u32>,
    pub(super) stream_block: Vec<u32>,
    pub(super) stream_len: Vec<u64>,
    pub(super) meta_start: u64,
    pub(super) mirror_start: u64,
    pub(super) file_block: Vec<u32>,
    pub(super) iso_tables: [(u32, u32); 2],
    pub(super) iso_dirs: [Vec<u32>; 2],
    pub(super) partition_len: u64,
}

impl Layout {
    pub(super) fn new(tree: &Tree, profile: Profile) -> Result<Self, String> {
        let large = tree.largest_file() >= ISO_FILE_LIMIT;
        let (revision, iso, joliet, metadata) = match profile {
            Profile::Data => (Revision::V2_01, !large, !large, false),
            Profile::DvdVideo if large => {
                return Err("A DVD-Video disc can't hold a file of 4 GiB or more".into());
            }
            Profile::DvdVideo => (Revision::V1_02, true, false, false),
            Profile::BluRay => (Revision::V2_50, false, false, true),
        };
        let n = tree.nodes.len();
        let mut entry_block = vec![0u32; n];
        let mut stream_block = vec![0u32; n];
        let mut stream_len = vec![0u64; n];
        let mut next: u64 = 2; // file set descriptor, then its terminator
        for (i, node) in tree.nodes.iter().enumerate() {
            entry_block[i] = to_u32(next)?;
            next += 1;
            if node.is_dir() {
                let names: usize =
                    node.children().iter().map(|&c| udf::fid_len(udf::fid_name(&tree.nodes[c].name).len())).sum();
                stream_len[i] = (udf::fid_len(0) + names) as u64;
                stream_block[i] = to_u32(next)?;
                next += sector_count(stream_len[i]);
            }
        }
        let mut cursor = next;
        let (mut meta_start, mut mirror_start) = (0, 0);
        if metadata {
            let size = next.next_multiple_of(ALIGN);
            meta_start = ALIGN;
            mirror_start = meta_start + size;
            cursor = mirror_start + size;
        }
        let level1 = profile == Profile::DvdVideo;
        let iso = iso.then(|| Names::plan(tree, Flavor::Iso { level1 }));
        let joliet = joliet.then(|| Names::plan(tree, Flavor::Joliet));
        let mut iso_tables = [(0, 0); 2];
        let mut iso_dirs = [vec![0u32; n], vec![0u32; n]];
        for (k, names) in [&iso, &joliet].into_iter().enumerate() {
            let Some(names) = names else { continue };
            let table = sector_count(names.path_table_bytes);
            iso_tables[k] = (to_u32(u64::from(PARTITION) + cursor)?, to_u32(u64::from(PARTITION) + cursor + table)?);
            cursor += 2 * table;
            for &dir in &names.path_order {
                iso_dirs[k][dir] = to_u32(u64::from(PARTITION) + cursor)?;
                cursor += sector_count(names.dir_bytes[dir]);
            }
        }
        if metadata {
            cursor = cursor.next_multiple_of(ALIGN);
        }
        let mut file_block = vec![0u32; n];
        for i in tree.file_order(profile) {
            let size = tree.nodes[i].size();
            if size > 0 {
                file_block[i] = to_u32(cursor)?;
                cursor += sector_count(size);
            }
        }
        to_u32(u64::from(PARTITION) + cursor + 1)?;
        Ok(Self {
            revision,
            iso,
            joliet,
            metadata,
            entry_block,
            stream_block,
            stream_len,
            meta_start,
            mirror_start,
            file_block,
            iso_tables,
            iso_dirs,
            partition_len: cursor,
        })
    }

    pub(super) fn total_sectors(&self) -> u64 {
        u64::from(PARTITION) + self.partition_len + 1
    }

    pub(super) fn metadata_blocks(&self) -> u64 {
        self.mirror_start - self.meta_start
    }

    /// The partition reference of the file set: 1 (the metadata map) for UDF 2.50.
    pub(super) fn namespace_partition(&self) -> u16 {
        u16::from(self.metadata)
    }

    pub(super) fn unique(i: usize) -> u64 {
        if i == 0 { 0 } else { udf::FIRST_UNIQUE_ID + (i as u64 - 1) }
    }

    pub(super) fn icb(&self, i: usize) -> LongAd {
        LongAd {
            length: 2048,
            block: self.entry_block[i],
            partition: self.namespace_partition(),
            unique: u32::try_from(Self::unique(i) & 0xFFFF_FFFF).unwrap_or(0),
        }
    }
}
