//! A check every mastering path shares: build a small tree with the real tool and look for the
//! file-system signatures in the image.

#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use crate::disc::{FileSystem, MasterRequest};
use crate::testutil::TempDir;
use std::fs;
use std::sync::atomic::AtomicBool;

/// The image a real tool builds from a small tree, checked for the file-system signatures.
/// Runs wherever the tool is installed; set `KROUTON_REQUIRE_MASTERING=1` (CI) to make a
/// missing tool a failure instead of a skip.
pub(crate) type MasterFn<'f> =
    &'f dyn Fn(&MasterRequest<'_>, &mut dyn FnMut(Option<f64>)) -> Result<Vec<FileSystem>, String>;

pub(crate) fn check_real_master(tool_available: bool, tool: &str, master: MasterFn<'_>) {
    if !tool_available {
        assert!(std::env::var("KROUTON_REQUIRE_MASTERING").as_deref() != Ok("1"), "{tool} is required on this runner");
        eprintln!("skipping: {tool} not installed");
        return;
    }
    let tmp = TempDir::new("master");
    let tree = tmp.path().join("tree");
    fs::create_dir_all(tree.join("Fotos – Ünïcode")).unwrap();
    fs::write(tree.join("README.txt"), b"Burned by Krouton.\n").unwrap();
    fs::write(tree.join("Fotos – Ünïcode").join("IMG_0001.JPG"), vec![7u8; 100_000]).unwrap();
    let output = tmp.path().join("disc.iso");
    let request = MasterRequest {
        tree: &tree,
        output: &output,
        label: "Holiday 2026",
        largest_file: 100_000,
        cancel: &AtomicBool::new(false),
    };
    let systems = master(&request, &mut |_| {}).unwrap();
    let image = fs::read(&output).unwrap();
    assert!(image.len() >= 100_000 && image.len().is_multiple_of(2048), "{} bytes", image.len());
    let has = |needle: &[u8]| image.windows(needle.len()).any(|w| w == needle);
    if systems.contains(&FileSystem::Iso9660) {
        assert_eq!(&image[16 * 2048 + 1..16 * 2048 + 6], b"CD001", "no ISO 9660 primary volume descriptor");
        let lower = image.to_ascii_lowercase();
        assert!(lower.windows(7).any(|w| w == b"holiday"), "volume name missing");
    }
    if systems.contains(&FileSystem::Udf) {
        assert!(has(b"NSR02") || has(b"NSR03"), "no UDF descriptor");
    }
    assert!(has(b"Burned by Krouton.\n"), "file contents missing");
}

#[test]
fn the_builtin_writer_builds_a_disc() {
    check_real_master(true, "built-in", &|r, p| crate::disc::master_folder(r, 1_795_000_000, p));
}
