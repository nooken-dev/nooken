use std::{
    ffi::OsStr,
    fs::{File, TryLockError},
    hash::{DefaultHasher, Hash, Hasher},
    io,
    path::{Path, PathBuf},
};

pub fn path(runtime: &Path, display: &OsStr, kind: &str) -> PathBuf {
    let mut key = DefaultHasher::new();
    runtime.join(display).hash(&mut key);
    runtime.join(format!("puffin-lock-{:016x}-{kind}", key.finish()))
}

pub fn held(file: &File) -> io::Result<bool> {
    match file.try_lock_shared() {
        Ok(()) => file.unlock().map(|()| false),
        Err(TryLockError::WouldBlock) => Ok(true),
        Err(TryLockError::Error(error)) => Err(error),
    }
}
