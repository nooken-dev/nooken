//! Replace single files atomically on the same drive. User documents are never
//! deleted when a piece of furniture is moved or an editor action is undone.
use serde_json::{Value, json};
#[cfg(windows)]
use std::os::windows::{ffi::OsStrExt, fs::OpenOptionsExt};
use std::{
    fs::{self, File, OpenOptions},
    io::{Read, Write},
    path::Path,
};
use uuid::Uuid;
#[cfg(windows)]
use windows::{
    Win32::Storage::FileSystem::{MOVEFILE_REPLACE_EXISTING, MOVEFILE_WRITE_THROUGH, MoveFileExW},
    core::PCWSTR,
};

#[cfg(target_os = "linux")]
pub fn replace(src: &Path, dst: &Path) -> Result<(), String> {
    fs::rename(src, dst).map_err(|e| e.to_string())
}

#[cfg(windows)]
pub fn replace(src: &Path, dst: &Path) -> Result<(), String> {
    let from: Vec<u16> = src.as_os_str().encode_wide().chain([0]).collect();
    let to: Vec<u16> = dst.as_os_str().encode_wide().chain([0]).collect();
    // SAFETY: both strings are nul terminated, and valid until the call returns.
    unsafe {
        MoveFileExW(
            PCWSTR(from.as_ptr()),
            PCWSTR(to.as_ptr()),
            MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH,
        )
    }
    .map_err(|e| e.to_string())
}

pub fn atomic(path: &Path, data: &[u8]) -> Result<(), String> {
    staged(path, data, |tmp| replace(tmp, path))
}

pub const CHANGED: &str = "This file changed on disk. Compare the latest version with your draft.";

// Writes to real documents are prepared and flushed before checking again.
// On Windows the read handle excludes in-place writers during validation.
// MoveFileExW needs the target closed. This narrows, but cannot eliminate,
// a race with a different application concurrently publishing its own file.
pub fn document(path: &Path, data: &[u8], reviewed: Option<&[u8]>) -> Result<(), String> {
    #[cfg(windows)]
    use windows::Win32::Storage::FileSystem::{FILE_SHARE_DELETE, FILE_SHARE_READ};
    staged(path, data, |tmp| {
        let Some(expected) = reviewed else {
            return publish_new(tmp, path);
        };
        let mut options = OpenOptions::new();
        #[cfg(windows)]
        options.share_mode((FILE_SHARE_READ | FILE_SHARE_DELETE).0);
        let file = options.read(true).open(path).map_err(|e| e.to_string())?;
        // Unix renames replace the old inode. Retain executable bits on a
        // project script and do not publish a private document as 0644.
        #[cfg(target_os = "linux")]
        {
            use std::os::unix::fs::PermissionsExt;
            let mode = file
                .metadata()
                .map_err(|e| e.to_string())?
                .permissions()
                .mode();
            fs::set_permissions(tmp, fs::Permissions::from_mode(mode & 0o777))
                .map_err(|e| e.to_string())?;
        }
        let mut current = Vec::with_capacity(expected.len());
        (&file)
            .take(expected.len() as u64 + 1)
            .read_to_end(&mut current)
            .map_err(|e| e.to_string())?;
        if current != expected {
            return Err(CHANGED.into());
        }
        drop(file);
        replace(tmp, path)
    })
}

fn staged(
    path: &Path,
    data: &[u8],
    publish: impl FnOnce(&Path) -> Result<(), String>,
) -> Result<(), String> {
    let tmp = path.with_extension(format!("{}.temp", Uuid::new_v4()));
    #[cfg(windows)]
    let mut file = File::create_new(&tmp).map_err(|e| e.to_string())?;
    #[cfg(target_os = "linux")]
    let mut file = {
        use std::os::unix::fs::OpenOptionsExt;
        OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .open(&tmp)
            .map_err(|e| e.to_string())?
    };
    let write = (|| {
        file.write_all(data)
            .and_then(|_| file.sync_all())
            .map_err(|e| e.to_string())?;
        drop(file);
        publish(&tmp)
    })();
    if write.is_err() {
        let _ = fs::remove_file(tmp);
    }
    write
}

pub fn lock(root: &Path) -> Result<File, String> {
    if !root.is_absolute() {
        return Err("Use an absolute data directory.".into());
    }
    // The transfer utility swaps whole directories during a restore. Hold
    // its sibling lock until the in-profile lock has been acquired. A reader
    // must never start building a fresh world in the middle of that swap.
    let startup = if root
        .file_name()
        .is_some_and(|name| name.eq_ignore_ascii_case(std::ffi::OsStr::new("Puffin Bay")))
    {
        let parent = root.parent().ok_or("No island data folder.")?;
        fs::create_dir_all(parent).map_err(|e| e.to_string())?;
        let transfer = OpenOptions::new()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .open(parent.join(".puffinbay-transfer.lock"))
            .map_err(|e| e.to_string())?;
        transfer.try_lock().map_err(|_|"An island backup or restore is in progress. Open the island again when it finishes.")?;
        Some(transfer)
    } else {
        None
    };
    fs::create_dir_all(root).map_err(|e| e.to_string())?;
    let file = OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .open(root.join(".gameos.lock"))
        .map_err(|e| e.to_string())?;
    file.try_lock()
        .map_err(|_| "This island is already open. Please use the other window.".to_string())?;
    fs::create_dir_all(root.join("Studio")).map_err(|e| e.to_string())?;
    drop(startup);
    Ok(file)
}

pub fn prefs(root: &Path, key: &str, body: &str) -> Result<Value, String> {
    if !matches!(
        key,
        "settings" | "browser" | "projects" | "tasks" | "journal" | "devices" | "patterns"
    ) {
        return Err("Unknown preference group.".into());
    }
    let path = root.join(format!("{key}.json"));
    if body.is_empty() {
        if !path.exists() {
            return Ok(json!({}));
        }
        return serde_json::from_slice(&fs::read(path).map_err(|e| e.to_string())?)
            .map_err(|e| e.to_string());
    }
    let data: Value = serde_json::from_str(body).map_err(|e| e.to_string())?;
    if !data.is_object() {
        return Err("Settings must be an object.".into());
    }
    atomic(&path, body.as_bytes())?;
    Ok(json!({"ok":true}))
}

#[cfg(target_os = "linux")]
pub fn publish_new(src: &Path, dst: &Path) -> Result<(), String> {
    use rustix::fs::{CWD, RenameFlags, renameat_with};
    renameat_with(CWD, src, CWD, dst, RenameFlags::NOREPLACE).map_err(|e| e.to_string())
}

#[cfg(windows)]
pub fn publish_new(src: &Path, dst: &Path) -> Result<(), String> {
    use windows::Win32::Storage::FileSystem::MoveFileW;
    let from: Vec<u16> = src.as_os_str().encode_wide().chain([0]).collect();
    let to: Vec<u16> = dst.as_os_str().encode_wide().chain([0]).collect();
    // SAFETY: both strings are nul terminated and valid for the call.
    unsafe { MoveFileW(PCWSTR(from.as_ptr()), PCWSTR(to.as_ptr())) }.map_err(|e| e.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn checked_documents_reject_later_writers_and_create_without_clobber() {
        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("notes.md");
        document(&file, b"first", None).unwrap();
        assert!(document(&file, b"duplicate", None).is_err());
        for changed in [b"second".as_slice(), b"FIRST", b"first!", b""] {
            fs::write(&file, changed).unwrap();
            assert_eq!(
                document(&file, b"merged", Some(b"first")).unwrap_err(),
                CHANGED
            );
            assert_eq!(fs::read(&file).unwrap(), changed);
        }
        #[cfg(windows)]
        {
            let _editor = OpenOptions::new().write(true).open(&file).unwrap();
            assert!(document(&file, b"pending", Some(b"")).is_err());
        }
        document(&file, b"saved", Some(b"")).unwrap();
        assert_eq!(fs::read(&file).unwrap(), b"saved");
        assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 1);
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn checked_save_preserves_owner_only_script_mode() {
        use std::os::unix::fs::PermissionsExt;
        let dir = tempfile::tempdir().unwrap();
        let script = dir.path().join("launch.sh");
        document(&script, b"original", None).unwrap();
        fs::set_permissions(&script, fs::Permissions::from_mode(0o700)).unwrap();
        document(&script, b"edited", Some(b"original")).unwrap();
        assert_eq!(
            fs::metadata(&script).unwrap().permissions().mode() & 0o777,
            0o700
        );
    }

    #[test]
    fn no_island_start_during_a_backup_or_restore() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path().join("Puffin Bay");
        let guard = File::create_new(tmp.path().join(".puffinbay-transfer.lock")).unwrap();
        guard.try_lock().unwrap();
        assert!(lock(&root).unwrap_err().contains("backup"));
        assert!(!root.exists());
        drop(guard);
        let _main = lock(&root).unwrap();
        let other = File::open(tmp.path().join(".puffinbay-transfer.lock")).unwrap();
        assert!(other.try_lock().is_ok());
        assert!(
            File::open(root.join(".gameos.lock"))
                .unwrap()
                .try_lock()
                .is_err()
        );
    }
    #[test]
    fn reading_writing_and_locking() {
        let dir = tempfile::tempdir().unwrap();
        let first = lock(dir.path()).unwrap();
        assert!(lock(dir.path()).is_err());
        prefs(dir.path(), "settings", r#"{"value":1}"#).unwrap();
        assert!(prefs(dir.path(), "../settings", "{}").is_err());
        assert!(prefs(dir.path(), "settings", "broken").is_err());
        assert_eq!(prefs(dir.path(), "settings", "").unwrap()["value"], 1);
        drop(first);
        assert!(lock(dir.path()).is_ok());
    }
}
