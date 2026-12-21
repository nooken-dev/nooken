//! Native readers receive the selected island document as a read-only,
//! seekable descriptor on a private session bus. No shell, path supplied by
//! a caller, extracted pages or temporary PDF copies are involved.
use rustix::fs::{CWD, Mode, OFlags, ResolveFlags, openat2};
use serde_json::Value;
use std::{
    fs::File,
    io::Read,
    os::unix::fs::{FileExt, MetadataExt},
    path::Path,
};

const MISSING: &str = "This island copy is unavailable.";
type Result<T> = std::result::Result<T, &'static str>;

pub(super) fn viewer() -> Result<&'static str> {
    ["papers", "evince", "zathura"]
        .into_iter()
        .find(|exe| super::files::runnable(&Path::new("/usr/bin").join(exe)))
        .ok_or("Install GNOME Papers, Evince or Zathura with PDF support to open this report.")
}

pub(super) fn document(root: &Path, id: &str) -> Result<(File, String)> {
    if id.len() != 32 || !id.bytes().all(|c| c.is_ascii_hexdigit()) {
        return Err(MISSING);
    }
    let dir = openat2(
        CWD,
        root.join("Objects").join(id),
        OFlags::DIRECTORY | OFlags::RDONLY | OFlags::CLOEXEC,
        Mode::empty(),
        ResolveFlags::NO_SYMLINKS,
    )
    .map_err(|_| MISSING)?;
    let regular = |name: &str| -> Result<File> {
        let f = File::from(
            openat2(
                &dir,
                name,
                OFlags::RDONLY | OFlags::CLOEXEC | OFlags::NONBLOCK | OFlags::NOCTTY,
                Mode::empty(),
                ResolveFlags::BENEATH | ResolveFlags::NO_SYMLINKS | ResolveFlags::NO_XDEV,
            )
            .map_err(|_| MISSING)?,
        );
        let meta = f.metadata().map_err(|_| MISSING)?;
        if !meta.is_file() || meta.nlink() != 1 {
            return Err(MISSING);
        }
        Ok(f)
    };
    let meta: Value =
        serde_json::from_reader(regular("object.json")?.take(65536)).map_err(|_| MISSING)?;
    let name = meta["filename"]
        .as_str()
        .filter(|s| crate::files::safe_leaf(s))
        .ok_or(MISSING)?;
    if !name.to_ascii_lowercase().ends_with(".pdf") {
        return Err("Choose a PDF document.");
    }
    let file = regular(&format!("content/{name}"))?;
    let mut header = [0; 5];
    if file.read_exact_at(&mut header, 0).is_err() || &header != b"%PDF-" {
        return Err("This file does not have a PDF header.");
    }
    Ok((file, name.to_owned()))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{fs, os::unix::fs::symlink};
    const ID: &str = "abcdef1234567890abcdef1234567890";

    #[test]
    fn opens_only_a_regular_island_copy_and_pins_it() {
        let root = tempfile::tempdir().unwrap();
        let dir = root.path().join("Objects").join(ID);
        let file = dir.join("content/Field report #1.PDF");
        let meta = dir.join("object.json");
        fs::create_dir_all(file.parent().unwrap()).unwrap();
        fs::write(&meta, br#"{"filename":"Field report #1.PDF"}"#).unwrap();
        fs::write(&file, "%PDF-1.7").unwrap();
        let (mut pinned, name) = document(root.path(), ID).unwrap();
        assert_eq!(name, "Field report #1.PDF");
        let outside = root.path().join("outside.pdf");
        fs::rename(&file, &outside).unwrap();
        symlink(&outside, &file).unwrap();
        assert_eq!(document(root.path(), ID).unwrap_err(), MISSING);
        fs::remove_file(&file).unwrap();
        fs::hard_link(&outside, &file).unwrap();
        assert_eq!(document(root.path(), ID).unwrap_err(), MISSING);
        fs::remove_file(&file).unwrap();
        fs::write(&file, "wrong type").unwrap();
        assert!(document(root.path(), ID).is_err());
        let mut body = String::new();
        pinned.read_to_string(&mut body).unwrap();
        assert_eq!(body, "%PDF-1.7");
        assert!(document(root.path(), "..").is_err());
        fs::write(&meta, br#"{"filename":"../../../outside.pdf"}"#).unwrap();
        assert_eq!(document(root.path(), ID).unwrap_err(), MISSING);
    }
}
