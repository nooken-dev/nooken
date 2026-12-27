//! Track the native player's live configuration inputs between timer ticks.
use godot::prelude::*;
use rustix::event::{PollFd, PollFlags, Timespec, poll};
use rustix::fs::inotify::{self, CreateFlags, WatchFlags};
use std::{fs::Metadata, io::ErrorKind, os::fd::OwnedFd, os::unix::fs::MetadataExt, path::PathBuf};

#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct GameConfigWatch {
    watch: Option<(PackedStringArray, ConfigWatch)>,
}

#[godot_api]
impl GameConfigWatch {
    #[func]
    fn sources_unchanged(&mut self, paths: PackedStringArray) -> bool {
        if let Some((previous, watch)) = &mut self.watch
            && *previous == paths
            && watch.unchanged()
        {
            return watch.can_skip_read();
        }

        self.watch = None;

        if !paths.is_empty() && paths.len() <= 128 {

            let names = paths.as_slice().iter().map(|path| path.to_string().into());

            self.watch = ConfigWatch::start(names).map(|watch| (paths, watch));

        }

        false
    }
}

struct ConfigWatch {
    events: OwnedFd,
    inputs: Vec<(PathBuf, Option<Metadata>)>,
    skipped: u8,
}

impl ConfigWatch {
    fn start(paths: impl Iterator<Item = PathBuf>) -> Option<Self> {
        let events = inotify::init(CreateFlags::CLOEXEC | CreateFlags::NONBLOCK).ok()?;
        let mut inputs = Vec::new();
        let changes = WatchFlags::ATTRIB
            | WatchFlags::MODIFY
            | WatchFlags::CLOSE_WRITE
            | WatchFlags::CREATE
            | WatchFlags::DELETE
            | WatchFlags::MOVE
            | WatchFlags::MOVE_SELF
            | WatchFlags::DELETE_SELF;

        for path in paths {

            // Packed resources report a virtual path. Leave them to Godot.
            if !path.is_absolute() {
                return None;
            }

            let metadata = match path.metadata() {
                Ok(meta) if meta.is_dir() || meta.is_file() => {

                    inotify::add_watch(&events, &path, changes).ok()?;
                    Some(meta)

                }

                Err(error) if error.kind() == ErrorKind::NotFound => None,
                _ => return None,
            };

            inputs.push((path, metadata));

        }

        Some(Self {
            events,
            inputs,
            skipped: 0,
        })
    }

    fn can_skip_read(&mut self) -> bool {
        // Writes through an existing shared mapping may leave timestamps
        // unchanged and produce no event. Recheck content every 16 polls.
        self.skipped = (self.skipped + 1) % 16;
        self.skipped != 0
    }

    fn unchanged(&self) -> bool {
        // Any notification, including overflow, invalidates the entire watch.
        let mut fds = [PollFd::new(&self.events, PollFlags::IN)];

        if !matches!(poll(&mut fds, Some(&Timespec::default())), Ok(0)) {
            return false;
        }

        // Watches follow inodes. Recheck each name for newly created files,
        // replaced ancestors, symlink targets and writes outside inotify.
        let stamp = |m: &Metadata| (m.dev(), m.ino(), m.len(), m.mtime(), m.mtime_nsec(), m.ctime(), m.ctime_nsec());

        self.inputs.iter().all(|(path, before)| match (before, path.metadata()) {
            (Some(old), Ok(new)) => stamp(old) == stamp(&new),
            (None, Err(error)) => error.kind() == ErrorKind::NotFound,
            _ => false,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs::{self, File};

    #[test]
    fn quiet_watches_still_request_periodic_content_checks() {
        let dir = tempfile::tempdir().unwrap();
        let mut watch = ConfigWatch::start([dir.path().join("missing.toml")].into_iter()).unwrap();

        for tick in 1..=48 {

            assert!(watch.unchanged());

            assert_eq!(watch.can_skip_read(), tick % 16 != 0);

        }
    }

    #[test]
    fn edits_and_replacements_are_visible_even_with_the_original_mtime() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("game.toml");
        let staged = dir.path().join("edit");

        fs::write(&path, "x = 1").unwrap();

        let time = path.metadata().unwrap().modified().unwrap();

        for (name, text) in [(&path, "x = 2"), (&staged, "x = 3")] {

            let watch = ConfigWatch::start([path.clone()].into_iter()).unwrap();

            assert!(watch.unchanged());

            fs::write(name, text).unwrap();
            File::open(name).unwrap().set_modified(time).unwrap();

            if name != &path {
                fs::rename(name, &path).unwrap();
            }

            assert!(!watch.unchanged());

        }
    }

    #[test]
    fn missing_files_and_fragment_directories_are_rechecked() {
        let dir = tempfile::tempdir().unwrap();
        let folder = dir.path().join("config.d");
        let patch = dir.path().join("game.local.toml");
        let fragment = folder.join("photo.toml");
        let observe = || ConfigWatch::start([folder.clone(), patch.clone()].into_iter()).unwrap();
        let watch = observe();

        assert!(watch.unchanged());

        fs::create_dir(&folder).unwrap();

        assert!(!watch.unchanged());

        let watch = observe();

        fs::write(&fragment, "").unwrap();

        assert!(!watch.unchanged());

        let watch = observe();

        fs::remove_file(&fragment).unwrap();

        assert!(!watch.unchanged());

        let watch = observe();

        fs::write(&patch, "").unwrap();

        assert!(!watch.unchanged());

        let watch = observe();

        fs::remove_file(&patch).unwrap();

        assert!(!watch.unchanged());
    }

    #[test]
    fn packed_and_relative_paths_require_a_full_read() {
        for path in ["res://game.toml", "game.toml"] {
            assert!(ConfigWatch::start([PathBuf::from(path)].into_iter()).is_none());
        }
    }
}
