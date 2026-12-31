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

#[cfg(unix)]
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

pub fn island<T: serde::Serialize + Sync>(root: &Path, previous: Option<&T>, current: &T) -> Result<(), String> {
    let path = root.join("island.json");
    let encode = |snapshot: &T| serde_json::to_vec(snapshot).map_err(|e| e.to_string());

    let Some(previous) = previous else {
        return atomic(&path, &encode(current)?);
    };

    let backup = root.join("island.last.json");

    #[cfg(target_os = "linux")]
    {
        use std::{convert::identity, io, sync::mpsc};

        // TempPath removes each closed file if preparation or backup publication fails.
        fn prepare(path: &Path, snapshot: &impl serde::Serialize, before_sync: impl FnOnce()) -> io::Result<tempfile::TempPath> {
            let bytes = serde_json::to_vec(snapshot).map_err(io::Error::other)?;

            stage_file(path, &bytes, before_sync, identity, |tmp| tempfile::TempPath::try_from_path(tmp))
        }

        let pair = std::thread::scope(|scope| {

            // Start both syncs together so the filesystem can flush both writes at once.
            // Each writer owns its endpoint. An early error or panic releases its peer,
            // leaving the original I/O results to decide whether to retry.
            let (written, ready) = mpsc::sync_channel(0);

            let backup_written = move || {
                let _ = written.send(());
            };

            let primary_written = move || {
                let _ = ready.recv();
            };

            let worker = std::thread::Builder::new()
                .spawn_scoped(scope, || prepare(&backup, previous, backup_written))
                .ok()?;
            let next = prepare(&path, current, primary_written);
            let last = worker
                .join()
                .unwrap_or_else(|_| Err(io::Error::other("The island backup writer stopped.")));

            Some((last, next))

        });

        if let Some((last, next)) = pair {

            for error in [last.as_ref().err(), next.as_ref().err()].into_iter().flatten() {
                if !capacity_error(error) {
                    return Err(error.to_string());
                }
            }

            if let (Ok(last), Ok(next)) = (last, next) {
                // Creating the first backup entry may itself need directory space.
                match last.persist(&backup) {
                    Ok(()) => return next.persist(&path).map_err(|e| e.error.to_string()),
                    Err(e) if capacity_error(&e.error) => {}
                    Err(e) => return Err(e.error.to_string()),
                }
            }

        }
    }

    // On resource pressure, both temporary files are gone before we retry.
    // Replacing the old backup first can free enough space for the primary.
    atomic(&backup, &encode(previous)?)?;
    atomic(&path, &encode(current)?)
}

#[cfg(target_os = "linux")]
fn capacity_error(error: &std::io::Error) -> bool {
    use rustix::io::Errno;
    use std::io::ErrorKind;

    matches!(
        error.kind(),
        ErrorKind::StorageFull | ErrorKind::QuotaExceeded | ErrorKind::OutOfMemory
    ) || matches!(Errno::from_io_error(error), Some(Errno::MFILE | Errno::NFILE))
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
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;

            let mode = file.metadata().map_err(|e| e.to_string())?.permissions().mode();

            fs::set_permissions(tmp, fs::Permissions::from_mode(mode & 0o777)).map_err(|e| e.to_string())?;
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

fn staged(path: &Path, data: &[u8], publish: impl FnOnce(&Path) -> Result<(), String>) -> Result<(), String> {
    stage_file(path, data, || {}, |e| e.to_string(), publish)
}

fn stage_file<T, E>(
    path: &Path,
    data: &[u8],
    before_sync: impl FnOnce(),
    io_error: impl Fn(std::io::Error) -> E,
    finish: impl FnOnce(&Path) -> Result<T, E>,
) -> Result<T, E> {
    let tmp = path.with_extension(format!("{}.temp", Uuid::new_v4()));
    #[cfg(windows)]
    let mut file = File::create_new(&tmp).map_err(&io_error)?;

    #[cfg(unix)]
    let mut file = {

        use std::os::unix::fs::OpenOptionsExt;

        OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .open(&tmp)
            .map_err(&io_error)?

    };

    let write = (|| {

        file.write_all(data).map_err(&io_error)?;
        before_sync();
        file.sync_all().map_err(io_error)?;
        drop(file);
        finish(&tmp)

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
        .is_some_and(|name| name.eq_ignore_ascii_case(std::ffi::OsStr::new("Nooken")))
    {

        let parent = root.parent().ok_or("No island data folder.")?;

        fs::create_dir_all(parent).map_err(|e| e.to_string())?;

        let transfer = OpenOptions::new()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .open(parent.join(".nooken-transfer.lock"))
            .map_err(|e| e.to_string())?;

        transfer
            .try_lock()
            .map_err(|_| "An island backup or restore is in progress. Open the island again when it finishes.")?;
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

        return serde_json::from_slice(&fs::read(path).map_err(|e| e.to_string())?).map_err(|e| e.to_string());

    }

    let data: Value = serde_json::from_str(body).map_err(|e| e.to_string())?;

    if !data.is_object() {
        return Err("Settings must be an object.".into());
    }

    atomic(&path, body.as_bytes())?;
    Ok(json!({"ok":true}))
}

/// One native snapshot at a time for a preference group. Synchronous
/// operations finish the pending snapshot before accessing the same file.
#[cfg(feature = "godot")]
#[derive(Default)]
pub(crate) struct PreferenceWriter {
    worker: Option<std::thread::JoinHandle<Result<(), String>>>,
}

#[cfg(feature = "godot")]
impl PreferenceWriter {
    pub(crate) fn start(&mut self, root: std::path::PathBuf, group: &'static str, body: String) -> Result<(), String> {
        if self.worker.is_some() {
            return Err("A preference write is still pending.".into());
        }

        if body.is_empty() {
            return Err("Settings must be an object.".into());
        }

        let worker = std::thread::Builder::new()
            .name("nooken-preferences".into())
            .spawn(move || prefs(&root, group, &body).map(|_| ()))
            .map_err(|error| error.to_string())?;

        self.worker = Some(worker);
        Ok(())
    }

    pub(crate) fn poll(&mut self) -> Option<Result<(), String>> {
        if self.worker.as_ref().is_some_and(|worker| !worker.is_finished()) {
            return None;
        }

        Some(self.finish())
    }

    pub(crate) fn finish(&mut self) -> Result<(), String> {
        let Some(worker) = self.worker.take() else {
            return Ok(());
        };

        worker.join().unwrap_or_else(|_| Err("The preference writer stopped.".into()))
    }
}

#[cfg(feature = "godot")]
impl Drop for PreferenceWriter {
    fn drop(&mut self) {
        let _ = self.finish();
    }
}

#[cfg(unix)]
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

    #[cfg(target_os = "linux")]
    #[test]
    fn only_resource_exhaustion_allows_retrying_snapshot_preparation() {
        use rustix::io::Errno;

        for error in [Errno::NOSPC, Errno::DQUOT, Errno::MFILE, Errno::NFILE, Errno::NOMEM] {
            assert!(capacity_error(&error.into()));
        }

        for error in [Errno::IO, Errno::FBIG, Errno::ACCESS, Errno::ROFS] {
            assert!(!capacity_error(&error.into()));
        }
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn failed_island_preparation_discards_the_other_snapshot() {
        use std::collections::BTreeMap;

        let dir = tempfile::tempdir().unwrap();
        let valid = BTreeMap::new();
        // A tuple key fails JSON encoding on just one side of the save.
        let invalid = BTreeMap::from([((1, 2), true)]);

        for (previous, current) in [(&valid, &invalid), (&invalid, &valid)] {

            assert!(island(dir.path(), Some(previous), current).is_err());

            assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 0);

        }
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn island_writers_finish_after_either_serializer_panics() {
        struct Snapshot(Option<u8>);

        impl serde::Serialize for Snapshot {
            fn serialize<S: serde::Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
                serializer.serialize_u8(self.0.expect("simulated snapshot panic"))
            }
        }

        let (done, wait) = std::sync::mpsc::channel();

        let writer = std::thread::spawn(move || {

            let dir = tempfile::tempdir().unwrap();
            let root = dir.path();
            let valid = Snapshot(Some(1));
            let broken = Snapshot(None);

            assert!(island(root, Some(&broken), &valid).is_err());
            assert!(std::panic::catch_unwind(|| island(root, Some(&valid), &broken)).is_err());

            assert_eq!(fs::read_dir(root).unwrap().count(), 0);

            island(root, Some(&valid), &Snapshot(Some(2))).unwrap();

            assert_eq!(fs::read(root.join("island.last.json")).unwrap(), b"1");
            assert_eq!(fs::read(root.join("island.json")).unwrap(), b"2");

            done.send(()).unwrap();

        });

        wait.recv_timeout(std::time::Duration::from_secs(10))
            .expect("the snapshot writers did not finish");
        writer.join().unwrap();
    }

    #[cfg(feature = "godot")]
    #[test]
    fn autosave_finishes_before_explicit_settings_and_flushes_on_drop() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        let mut autosave = PreferenceWriter::default();

        prefs(root, "projects", r#"{"draft":true}"#).unwrap();
        autosave
            .start(root.into(), "settings", r#"{"where":["bay",1,2,3]}"#.into())
            .unwrap();

        assert!(autosave.start(root.into(), "settings", "{}".into()).is_err());

        autosave.finish().unwrap();

        assert_eq!(prefs(root, "settings", "").unwrap()["where"][1], 1);

        prefs(root, "settings", r#"{"where":["bay",4,5,6]}"#).unwrap();

        assert_eq!(prefs(root, "settings", "").unwrap()["where"][1], 4);

        autosave.start(root.into(), "settings", "[]".into()).unwrap();

        assert!(autosave.finish().is_err());

        assert_eq!(prefs(root, "settings", "").unwrap()["where"][1], 4);

        autosave
            .start(root.into(), "settings", r#"{"where":["bay",7,8,9]}"#.into())
            .unwrap();
        drop(autosave);

        assert_eq!(prefs(root, "settings", "").unwrap()["where"][1], 7);
        assert_eq!(prefs(root, "projects", "").unwrap(), json!({"draft":true}));
    }

    #[cfg(feature = "godot")]
    #[test]
    fn project_and_settings_snapshots_write_independently() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        let mut projects = PreferenceWriter::default();
        let mut settings = PreferenceWriter::default();

        projects.start(root.into(), "projects", r#"{"tab":2}"#.into()).unwrap();
        settings.start(root.into(), "settings", r#"{"focus":true}"#.into()).unwrap();
        projects.finish().unwrap();
        prefs(root, "projects", r#"{"tab":3}"#).unwrap();
        settings.finish().unwrap();

        assert_eq!(prefs(root, "projects", "").unwrap(), json!({"tab":3}));
        assert_eq!(prefs(root, "settings", "").unwrap(), json!({"focus":true}));
    }

    #[cfg(feature = "godot")]
    #[test]
    fn polling_returns_while_a_write_is_pending() {
        let (ready, wait) = std::sync::mpsc::channel();

        let mut autosave = PreferenceWriter {
            worker: Some(std::thread::spawn(move || {
                wait.recv_timeout(std::time::Duration::from_secs(3))
                    .map_err(|error| error.to_string())
            })),
        };

        assert!(autosave.poll().is_none());

        ready.send(()).unwrap();
        autosave.finish().unwrap();

        assert!(matches!(autosave.poll(), Some(Ok(()))));
    }

    #[test]
    fn checked_documents_reject_later_writers_and_create_without_clobber() {
        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("notes.md");

        document(&file, b"first", None).unwrap();

        assert!(document(&file, b"duplicate", None).is_err());

        for changed in [b"second".as_slice(), b"FIRST", b"first!", b""] {

            fs::write(&file, changed).unwrap();

            assert_eq!(document(&file, b"merged", Some(b"first")).unwrap_err(), CHANGED);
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

    #[cfg(unix)]
    #[test]
    fn checked_save_preserves_owner_only_script_mode() {
        use std::os::unix::fs::PermissionsExt;

        let dir = tempfile::tempdir().unwrap();
        let script = dir.path().join("launch.sh");

        document(&script, b"original", None).unwrap();
        fs::set_permissions(&script, fs::Permissions::from_mode(0o700)).unwrap();
        document(&script, b"edited", Some(b"original")).unwrap();

        assert_eq!(fs::metadata(&script).unwrap().permissions().mode() & 0o777, 0o700);
    }

    #[test]
    fn no_island_start_during_a_backup_or_restore() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path().join("Nooken");
        let guard = File::create_new(tmp.path().join(".nooken-transfer.lock")).unwrap();

        guard.try_lock().unwrap();

        assert!(lock(&root).unwrap_err().contains("backup"));
        assert!(!root.exists());

        drop(guard);

        let _main = lock(&root).unwrap();
        let other = File::open(tmp.path().join(".nooken-transfer.lock")).unwrap();

        assert!(other.try_lock().is_ok());
        assert!(File::open(root.join(".gameos.lock")).unwrap().try_lock().is_err());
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
