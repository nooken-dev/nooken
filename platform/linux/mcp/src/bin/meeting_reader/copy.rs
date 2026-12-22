//! Opens the source beneath the island's pinned Objects directory.

use std::fs::File;
use std::path::{Path, PathBuf};

use rustix::fs::{FileType, Mode, OFlags, fstat, open, openat};
use serde::Deserialize;

use super::ReaderError;

/// Supported formats and their input limits.
#[derive(Clone, Copy, Debug, Deserialize)]
#[serde(rename_all = "lowercase")]
pub(super) enum SourceKind {
    /// UTF-8 plain text, markup, table, or subtitle file.
    Text,
    /// PDF document.
    Pdf,
    /// Photo or still image.
    Image,
    /// Video container with at least one video stream.
    Video,
}

impl SourceKind {
    /// Reports the format in a byte-limit error.
    pub(super) const fn label(self) -> &'static str {
        match self {
            Self::Text => "text",
            Self::Pdf => "pdf",
            Self::Image => "image",
            Self::Video => "video",
        }
    }

    /// Returns the maximum supported copy size in bytes.
    pub(super) const fn byte_limit(self) -> u64 {
        match self {
            Self::Text => 8 << 20,
            Self::Pdf | Self::Image => 64 << 20,
            Self::Video => 8 << 30,
        }
    }
}

/// Validated components of an authorized island copy on the local file system.
pub(super) struct IslandCopy {
    /// Absolute profile root, with redundant separators removed.
    root: PathBuf,
    /// The item's hexadecimal ID in the Objects directory.
    asset: String,
    /// A single file basename underneath this item's `content` directory.
    filename: String,
}

impl IslandCopy {
    /// Validates the external path components before opening anything.
    ///
    /// # Errors
    /// Returns an error for a relative root, malformed asset ID, or unsafe basename.
    pub(super) fn new(root: &Path, asset: String, filename: String) -> Result<Self, ReaderError> {
        if !root.is_absolute()
            || asset.len() != 32
            || !asset.bytes().all(|byte| byte.is_ascii_digit() || (b'a'..=b'f').contains(&byte))
            || matches!(filename.as_str(), "" | "." | "..")
            || filename.contains(['/', '\\', '\0'])
        {
            return Err(ReaderError::InvalidCopy);
        }
        Ok(Self {
            root: root.components().collect(),
            asset,
            filename,
        })
    }

    /// Opens a seekable regular source with one link, checking every step beneath the root.
    ///
    /// # Errors
    /// Returns an error for absent, inaccessible, linked, unsupported, or oversized files.
    pub(super) fn open(&self, kind: SourceKind) -> Result<File, ReaderError> {
        let flags = OFlags::RDONLY | OFlags::NOFOLLOW | OFlags::NONBLOCK | OFlags::CLOEXEC;
        let directory_flags = flags | OFlags::DIRECTORY;
        let mut directory = open(&self.root, directory_flags, Mode::empty())?;
        for name in ["Objects", self.asset.as_str(), "content"] {
            directory = openat(&directory, name, directory_flags, Mode::empty())?;
        }
        let file = openat(&directory, &self.filename, flags, Mode::empty())?;
        let metadata = fstat(&file)?;
        if FileType::from_raw_mode(metadata.st_mode) != FileType::RegularFile || metadata.st_nlink != 1 {
            return Err(ReaderError::NotRegularCopy);
        }
        if u64::try_from(metadata.st_size).map_err(|_| ReaderError::InvalidCopy)? > kind.byte_limit() {
            return Err(ReaderError::CopyTooLarge(kind));
        }
        Ok(File::from(file))
    }
}

/// Exercises file selection without relying on any decoder programs.
#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use std::os::unix::fs::symlink;

    /// Well-formed ID used by test island layouts.
    const ASSET: &str = "11111111111111111111111111111111";

    /// Path components from the game are validated even if invoked directly.
    #[test]
    fn copy_rejects_a_non_leaf_filename() {
        assert!(matches!(
            IslandCopy::new(Path::new("/tmp"), ASSET.to_owned(), "../brief.md".to_owned()),
            Err(ReaderError::InvalidCopy)
        ));
    }

    /// Symlinks in the middle of the island path cannot reach outside it.
    #[test]
    fn copy_refuses_symlinked_content_directory() {
        let root = tempfile::tempdir().unwrap();
        let target = tempfile::tempdir().unwrap();
        let asset = root.path().join("Objects").join(ASSET);
        fs::create_dir_all(&asset).unwrap();
        fs::write(target.path().join("brief.md"), b"brief").unwrap();
        symlink(target.path(), asset.join("content")).unwrap();
        let copy = IslandCopy::new(root.path(), ASSET.to_owned(), "brief.md".to_owned()).unwrap();
        assert!(copy.open(SourceKind::Text).is_err());
    }

    /// An otherwise regular file with a second link is not an independent island copy.
    #[test]
    fn copy_refuses_a_hardlinked_file() {
        let root = tempfile::tempdir().unwrap();
        let folder = root.path().join("Objects").join(ASSET).join("content");
        fs::create_dir_all(&folder).unwrap();
        let source = folder.join("brief.md");
        fs::write(&source, b"brief").unwrap();
        fs::hard_link(source, folder.join("duplicate.md")).unwrap();
        let copy = IslandCopy::new(root.path(), ASSET.to_owned(), "brief.md".to_owned()).unwrap();
        assert!(matches!(copy.open(SourceKind::Text), Err(ReaderError::NotRegularCopy)));
    }
}
