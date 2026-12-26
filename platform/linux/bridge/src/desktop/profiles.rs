//! Store and copy closed app profiles using the same keys as the launcher.
use super::Desktop;
use serde_json::{Value, json};

use std::{
    fs::{self, DirBuilder, File, OpenOptions},
    io,
    os::unix::fs::{DirBuilderExt, OpenOptionsExt},
    path::{Path, PathBuf},
    thread::{self, JoinHandle},
};

use tempfile::TempDir;

pub(super) fn qa_folder() -> Option<PathBuf> {
    ["NOOKEN_WORKSPACE_QA", "NOOKEN_WAYLAND_QA"]
        .into_iter()
        .find_map(|key| std::env::var_os(key).filter(|path| !path.is_empty()).map(PathBuf::from))
}

pub(super) fn data_home(qa: Option<&Path>) -> io::Result<PathBuf> {
    qa.map(|folder| folder.join("data"))
        .or_else(dirs::data_dir)
        .ok_or_else(|| io::Error::other("No Linux data directory."))
}

fn sessions(data: &Path) -> PathBuf {
    data.join("puffin-bay/sessions")
}

fn digest(owner: &str) -> String {
    blake3::hash(owner.as_bytes()).to_hex()[..32].to_owned()
}

pub(super) fn folder(data: &Path, owner: &str) -> PathBuf {
    sessions(data).join(digest(owner))
}

/// Seed an isolated terminal with the local provider fixture from its disposable test account.
#[cfg(test)]
pub(super) fn terminal_fixture(owner: &str, source: &Path, relative: &str) -> PathBuf {
    let data = data_home(None).unwrap();
    let destination = folder(&data, owner).join("environment").join(relative);

    fs::create_dir_all(destination.parent().unwrap()).unwrap();
    fs::copy(source, &destination).unwrap();
    destination
}

fn lock(data: &Path, owner: &str) -> io::Result<File> {
    let parent = sessions(data).join(".locks");

    DirBuilder::new().mode(0o700).recursive(true).create(&parent)?;
    OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .mode(0o600)
        .open(parent.join(digest(owner)))
}

pub(super) fn hold(data: &Path, owner: &str) -> io::Result<File> {
    let file = lock(data, owner)?;

    file.try_lock_shared()?;
    Ok(file)
}

fn copy_tree(source: &Path, target: &Path) -> io::Result<()> {
    for entry in fs::read_dir(source)? {

        let entry = entry?;
        let name = entry.file_name();

        if matches!(
            name.to_str(),
            Some(
                "cache"
                    | "cache2"
                    | "Cache"
                    | "Code Cache"
                    | "GPUCache"
                    | "lock"
                    | ".parentlock"
                    | "parent.lock"
                    | "SingletonLock"
                    | "SingletonCookie"
                    | "SingletonSocket"
            )
        ) {
            continue;
        }

        let kind = entry.file_type()?;
        let path = target.join(name);

        if kind.is_dir() {

            DirBuilder::new().mode(0o700).create(&path)?;
            copy_tree(&entry.path(), &path)?;

        } else if kind.is_file() {
            fs::copy(entry.path(), path)?;
        }

    }

    Ok(())
}

struct Copy {
    staged: TempDir,
    target: PathBuf,
    _locks: [File; 2],
}

impl Copy {
    fn begin(data: &Path, source: &str, destination: &str, copy: &str) -> Result<Self, String> {
        let locks = [lock(data, source), lock(data, destination)].map(|file| file.map_err(|_| "Couldn’t access the computer profiles."));
        let [source_lock, destination_lock] = locks;
        let locks = [source_lock?, destination_lock?];

        for file in &locks {
            file.try_lock()
                .map_err(|_| "Apps are still closing. Try copying again in a moment.")?;
        }

        let staged = tempfile::Builder::new()
            .prefix(".copy-")
            .tempdir_in(sessions(data))
            .map_err(|_| "Couldn’t prepare space for the profile copy.")?;
        let source = folder(data, source);

        match fs::symlink_metadata(&source) {
            Ok(entry) if entry.is_dir() => {
                copy_tree(&source, staged.path()).map_err(|_| "Couldn’t copy the app data. Check available disk space and permissions.")?
            }

            Err(error) if error.kind() == io::ErrorKind::NotFound => (),
            _ => return Err("Couldn’t read this computer’s profile.".into()),
        }

        Ok(Self {
            staged,
            target: folder(data, copy),
            _locks: locks,
        })
    }

    fn publish(self) -> Result<(), String> {
        // Every copy has a new identity. The previous destination data remains
        // available if publishing the new identity in the island save fails.
        rustix::fs::renameat_with(
            rustix::fs::CWD,
            self.staged.path(),
            rustix::fs::CWD,
            &self.target,
            rustix::fs::RenameFlags::NOREPLACE,
        )
        .map_err(|_| "Couldn’t install the copied profile.".into())
    }
}

pub(super) struct CopyJob(Option<JoinHandle<Result<Copy, String>>>);

impl Drop for CopyJob {
    fn drop(&mut self) {
        if let Some(worker) = self.0.take() {
            let _ = worker.join();
        }
    }
}

impl Desktop {
    pub(super) fn close_computers(&mut self, argument: &str) -> Result<Value, String> {
        let owners: Vec<String> = serde_json::from_str(argument).map_err(|_| "Choose computers to close.")?;

        if owners.iter().any(String::is_empty) {
            return Err("Choose a physical computer.".into());
        }

        for client in self.clients.values_mut() {
            if !client.closed && !client.launch.shared && owners.contains(&client.launch.computer) {
                client.request_close();
            }
        }

        Ok(json!({"requested": true}))
    }

    pub(super) fn copy_computer(&mut self, argument: &str) -> Result<Value, String> {
        let [source, destination, copy]: [String; 3] =
            serde_json::from_str(argument).map_err(|_| "Choose a source and destination computer.")?;

        if source.is_empty()
            || destination.is_empty()
            || source == destination
            || copy == source
            || copy == destination
            || copy
                .strip_prefix("@computer:")
                .and_then(|identifier| uuid::Uuid::parse_str(identifier).ok())
                .is_none()
        {
            return Err("Choose two different computers.".into());
        }

        if self.profile_copy.is_some() {
            return Err("A profile copy is already running.".into());
        }

        self.pump_hidden(None);

        if self
            .clients
            .values()
            .any(|client| !client.closed && (client.launch.computer == source || client.launch.computer == destination))
        {
            return Err("Close apps on both computers before copying.".into());
        }

        let data = data_home(qa_folder().as_deref()).map_err(|_| "Couldn’t find the app profile folder.")?;
        let worker = thread::Builder::new()
            .name("Computer profile copy".into())
            .spawn(move || Copy::begin(&data, &source, &destination, &copy))
            .map_err(|_| "Couldn’t start the profile copy.")?;

        self.profile_copy = Some(CopyJob(Some(worker)));
        Ok(json!({"pending": true}))
    }

    pub(super) fn copy_computer_status(&mut self) -> Result<Value, String> {
        let Some(job) = &mut self.profile_copy else {
            return Err("No profile copy is running.".into());
        };

        let Some(worker) = job.0.take_if(|worker| worker.is_finished()) else {
            return Ok(json!({"pending": true}));
        };

        self.profile_copy = None;
        worker.join().map_err(|_| "Couldn’t complete the profile copy.")??.publish()?;
        Ok(json!({"copied": true}))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn copying_a_closed_computer_preserves_independent_app_data() {
        let data = tempfile::tempdir().unwrap();
        let root = data.path();
        let source = folder(root, "shore");
        let destination = folder(root, "cove");
        let copied = folder(root, "new-cove");

        for path in [
            source.join("firefox-1/firefox/cache2"),
            source.join("editor-0/config"),
            destination.clone(),
        ] {
            fs::create_dir_all(path).unwrap();
        }

        fs::write(source.join("firefox-1/firefox/prefs.js"), "browser settings").unwrap();
        fs::write(source.join("editor-0/config/preferences"), "editor settings").unwrap();
        fs::write(destination.join("old"), "previous destination data").unwrap();
        std::os::unix::fs::symlink(destination.join("old"), source.join("linked")).unwrap();

        let live = hold(root, "shore").unwrap();

        assert!(Copy::begin(root, "shore", "cove", "new-cove").is_err());

        drop(live);
        Copy::begin(root, "shore", "cove", "new-cove").unwrap().publish().unwrap();

        assert_eq!(
            fs::read_to_string(copied.join("firefox-1/firefox/prefs.js")).unwrap(),
            "browser settings"
        );
        assert_eq!(
            fs::read_to_string(copied.join("editor-0/config/preferences")).unwrap(),
            "editor settings"
        );

        assert!(!copied.join("firefox-1/firefox/cache2").exists());
        assert!(fs::symlink_metadata(copied.join("linked")).is_err());

        fs::write(copied.join("editor-0/config/preferences"), "new editor settings").unwrap();

        assert_eq!(
            fs::read_to_string(source.join("editor-0/config/preferences")).unwrap(),
            "editor settings"
        );
        assert_eq!(fs::read_to_string(destination.join("old")).unwrap(), "previous destination data");
    }
}
