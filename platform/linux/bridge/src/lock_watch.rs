//! Observe a secured desktop without running utilities on the game thread.
use std::{
    env,
    fs::File,
    path::{Path, PathBuf},
    sync::mpsc::{self, Receiver, TryRecvError},
    thread,
    time::{Duration, Instant},
};

use rustix::fs::{Mode, OFlags, open};

#[path = "../../lock/src/marker.rs"]
mod marker;

#[derive(Default)]
pub(crate) struct LockWatch {
    ready: Option<PathBuf>,
    initialized: bool,
    external: Option<Receiver<Option<bool>>>,
    queried: Option<Instant>,
    desktop_locked: bool,
}

impl LockWatch {
    pub(crate) fn locked(&mut self, unfocused: bool) -> bool {
        if !self.initialized {
            self.initialized = true;
            if super::local().is_ok()
                && let (Some(runtime), Some(display)) = (env::var_os("XDG_RUNTIME_DIR"), env::var_os("WAYLAND_DISPLAY"))
                && Path::new(&runtime).is_absolute()
            {
                self.ready = Some(marker::path(Path::new(&runtime), &display, "ready"));
            }
        }
        let Some(path) = &self.ready else { return false };
        if open(path, OFlags::RDWR | OFlags::CLOEXEC | OFlags::NOFOLLOW, Mode::empty())
            .is_ok_and(|fd| marker::held(&File::from(fd)).unwrap_or(false))
        {
            return true;
        }

        // The marker follows Puffin and Swaylock from compositor acknowledgement
        // to unlock. Other desktop lockers report their own secure state.
        if !unfocused {
            self.desktop_locked = false;
            self.external = None;
            return false;
        }
        if let Some(result) = &self.external {
            match result.try_recv() {
                Ok(observed) => {
                    if let Some(locked) = observed {
                        self.desktop_locked = locked;
                    }
                    self.external = None;
                }
                Err(TryRecvError::Disconnected) => self.external = None,
                Err(TryRecvError::Empty) => {}
            }
        }
        if self.external.is_none() && self.queried.is_none_or(|time| time.elapsed() >= Duration::from_secs(1)) {
            let (send, result) = mpsc::channel();
            self.queried = Some(Instant::now());
            if thread::Builder::new()
                .spawn(move || {
                    let _ = send.send(desktop_locked());
                })
                .is_ok()
            {
                self.external = Some(result);
            }
        }
        self.desktop_locked
    }
}

fn desktop_locked() -> Option<bool> {
    let timeout = Duration::from_millis(450);
    let omarchy = "/usr/bin/omarchy-shell";
    if env::var_os("HYPRLAND_INSTANCE_SIGNATURE").is_some()
        && Path::new(omarchy).is_file()
        && let Ok(output) = super::command(omarchy, &["lock", "status"], None, timeout)
        && let Ok(status) = serde_json::from_str::<serde_json::Value>(&output)
        && status["secure"].as_bool() == Some(true)
    {
        return Some(true);
    }
    let hint = super::command(
        "/usr/bin/loginctl",
        &["show-session", "self", "--property=LockedHint", "--value"],
        None,
        timeout,
    )
    .ok()?;
    match hint.trim() {
        "yes" => Some(true),
        "no" => Some(false),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_an_exclusive_ready_marker_pauses_the_game() {
        let directory = tempfile::tempdir().unwrap();
        let path = directory.path().join("ready");
        let producer = File::create(&path).unwrap();
        let mut watch = LockWatch {
            ready: Some(path),
            initialized: true,
            ..LockWatch::default()
        };
        assert!(!watch.locked(false));
        producer.lock_shared().unwrap();
        assert!(!watch.locked(false));
        producer.unlock().unwrap();
        producer.lock().unwrap();
        assert!(watch.locked(false));
        producer.unlock().unwrap();
        assert!(!watch.locked(false));
    }
}
