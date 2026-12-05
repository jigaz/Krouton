//! What a mastering run is asked to build, and the names it gives the volume. Shared by the
//! built-in writer ([`crate::disc`]) and the backends that call an outside tool.

use std::path::Path;
use std::sync::atomic::AtomicBool;

/// A file system a disc image holds. A mastering run reports what it built, and `welcome`'s
/// `fileSystems` lists what the server can build, by [`FileSystem::wire_name`].
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FileSystem {
    /// ISO 9660, readable everywhere; names are limited and no file may reach 4 GiB.
    Iso9660,
    /// Joliet: long Unicode names on top of ISO 9660, for Windows.
    Joliet,
    /// UDF, which holds files of any size (and is what DVD-Video and Blu-ray players read).
    Udf,
}

impl FileSystem {
    /// The name on the wire (`welcome`'s `fileSystems`).
    #[must_use]
    pub fn wire_name(self) -> &'static str {
        match self {
            Self::Iso9660 => "iso9660",
            Self::Joliet => "joliet",
            Self::Udf => "udf",
        }
    }

    /// `ISO 9660 + Joliet + UDF`, for log lines and job messages.
    #[must_use]
    pub fn summary(systems: &[Self]) -> String {
        systems.iter().map(ToString::to_string).collect::<Vec<_>>().join(" + ")
    }
}

impl std::fmt::Display for FileSystem {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(match self {
            Self::Iso9660 => "ISO 9660",
            Self::Joliet => "Joliet",
            Self::Udf => "UDF",
        })
    }
}

/// ISO 9660 cannot hold a file of this size or larger in a single extent.
pub const ISO_FILE_LIMIT: u64 = 4 * 1024 * 1024 * 1024;

/// Everything a mastering run needs.
#[derive(Debug)]
pub struct MasterRequest<'a> {
    /// The unpacked folder; its contents become the disc's root.
    pub tree: &'a Path,
    /// Where to write the image (overwritten).
    pub output: &'a Path,
    /// The disc's name as the user typed it.
    pub label: &'a str,
    /// The size of the largest file in `tree`: at [`ISO_FILE_LIMIT`] or more the image is UDF only.
    pub largest_file: u64,
    /// Set when the job is cancelled; the run stops and returns `Cancelled`.
    pub cancel: &'a AtomicBool,
}

/// ISO 9660 volume identifier: d-characters (`A–Z 0–9 _`), at most 32.
#[must_use]
pub fn iso_volume_name(label: &str) -> String {
    let name: String = label
        .trim()
        .chars()
        .map(|c| if c.is_ascii_alphanumeric() { c.to_ascii_uppercase() } else { '_' })
        .take(32)
        .collect();
    let name = name.trim_matches('_').to_owned();
    if name.is_empty() { "KROUTON".into() } else { name }
}

/// Joliet/UDF volume name: the label as typed, without control characters, at most `max` chars.
#[must_use]
pub fn unicode_volume_name(label: &str, max: usize) -> String {
    let name: String = label.trim().chars().filter(|c| !c.is_control()).take(max).collect();
    let name = name.trim().to_owned();
    if name.is_empty() { "Krouton".into() } else { name }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn volume_names() {
        assert_eq!(iso_volume_name("Holiday 2026 – Ünïcode!"), "HOLIDAY_2026____N_CODE");
        assert_eq!(iso_volume_name("   "), "KROUTON");
        assert_eq!(iso_volume_name(&"a".repeat(40)).len(), 32);
        assert_eq!(unicode_volume_name("Fotos – Ünïcode\n", 16), "Fotos – Ünïcode");
        assert_eq!(unicode_volume_name("\t", 16), "Krouton");
    }

    #[test]
    fn file_system_names() {
        let all = [FileSystem::Iso9660, FileSystem::Joliet, FileSystem::Udf];
        assert_eq!(all.map(FileSystem::wire_name), ["iso9660", "joliet", "udf"]);
        assert_eq!(FileSystem::summary(&all), "ISO 9660 + Joliet + UDF");
    }
}
