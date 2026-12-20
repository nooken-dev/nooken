use super::{Account, INVALID_STORED, MAX_CREDENTIAL_BYTES, Pair, STORAGE};
use rustix::{
    fs::{Mode, OFlags, open},
    io::Errno,
    process::geteuid,
};
use std::{
    fs::{self, DirBuilder, File},
    io::{ErrorKind, Read},
    os::unix::fs::{DirBuilderExt, MetadataExt},
};
use zeroize::Zeroizing;

impl Account {
    fn private_directory(&self, create: bool) -> Result<bool, String> {
        let directory = self.path.parent().ok_or(STORAGE)?;
        if create {
            DirBuilder::new()
                .recursive(true)
                .mode(0o700)
                .create(directory)
                .map_err(|_| STORAGE)?;
        }
        match fs::symlink_metadata(directory) {
            Ok(meta)
                if meta.is_dir()
                    && meta.uid() == geteuid().as_raw()
                    && meta.mode() & 0o077 == 0 =>
            {
                Ok(true)
            }
            Err(err) if err.kind() == ErrorKind::NotFound && !create => Ok(false),
            _ => Err(STORAGE.into()),
        }
    }

    pub(super) fn save(&self, pair: &Pair) -> Result<(), String> {
        self.private_directory(true)?;
        // The shared atomic writer creates its temporary file with mode 0600.
        crate::save::atomic(&self.path, &pair.encode()).map_err(|_| STORAGE.into())
    }

    pub(super) fn read(&self) -> Result<Option<Pair>, String> {
        if !self.private_directory(false)? {
            return Ok(None);
        }
        let fd = match open(
            &self.path,
            OFlags::RDONLY | OFlags::NOFOLLOW | OFlags::NONBLOCK | OFlags::CLOEXEC,
            Mode::empty(),
        ) {
            Ok(fd) => fd,
            Err(Errno::NOENT) => return Ok(None),
            Err(Errno::LOOP) => return Err(INVALID_STORED.into()),
            Err(_) => return Err(STORAGE.into()),
        };
        let file = File::from(fd);
        let meta = file.metadata().map_err(|_| STORAGE)?;
        if !meta.is_file() || meta.uid() != geteuid().as_raw() || meta.mode() & 0o077 != 0 {
            return Err(INVALID_STORED.into());
        }
        let mut bytes = Zeroizing::new(Vec::new());
        file.take(MAX_CREDENTIAL_BYTES as u64 + 1)
            .read_to_end(&mut bytes)
            .map_err(|_| STORAGE)?;
        if bytes.len() > MAX_CREDENTIAL_BYTES {
            return Err(INVALID_STORED.into());
        }
        Pair::decode(&bytes).map(Some)
    }

    pub(super) fn forget(&self) -> Result<(), String> {
        if !self.private_directory(false)? {
            return Ok(());
        }
        match fs::remove_file(&self.path) {
            Ok(()) => {
                if self.fixture
                    && let Some(directory) = self.path.parent()
                {
                    let _ = fs::remove_dir(directory);
                }
                Ok(())
            }
            Err(err) if err.kind() == ErrorKind::NotFound => Ok(()),
            Err(_) => Err(STORAGE.into()),
        }
    }
}
