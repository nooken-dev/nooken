//! Observe a secured desktop without running utilities on the game thread.
use std::{
    env,
    fs::{File, TryLockError},
    path::{Path, PathBuf},
    sync::mpsc::{self, Receiver, TryRecvError},
    thread,
    time::{Duration, Instant},
};

use rustix::fs::{Mode, OFlags, open};

#[path = "../../lock/src/marker.rs"]
mod marker;

pub(crate) const UNLOCKED: i32 = 0;
pub(crate) const LOCKING: i32 = 1;
pub(crate) const LOCKED: i32 = 2;

struct Markers {
    ready: PathBuf,
    starting: PathBuf,
    rendering: PathBuf,
}

fn markers() -> Option<Markers> {
    super::local().ok()?;

    let runtime = PathBuf::from(env::var_os("XDG_RUNTIME_DIR")?);
    let display = env::var_os("WAYLAND_DISPLAY")?;

    runtime.is_absolute().then(|| Markers {
        ready: marker::path(&runtime, &display, "ready"),
        starting: marker::path(&runtime, &display, "start"),
        rendering: marker::path(&runtime, &display, "rendering"),
    })
}

fn held(path: &Path) -> bool {
    open(path, OFlags::RDWR | OFlags::CLOEXEC | OFlags::NOFOLLOW, Mode::empty())
        .is_ok_and(|fd| marker::held(&File::from(fd)).unwrap_or(false))
}

#[derive(Default)]
pub(crate) struct LockWatch {
    markers: Option<Markers>,
    rendering: Option<File>,
    initialized: bool,
    external: Option<Receiver<Option<bool>>>,
    queried: Option<Instant>,
    desktop_locked: bool,
}

impl LockWatch {
    pub(crate) fn state(&mut self, unfocused: bool) -> i32 {
        if !self.initialized {

            self.initialized = true;
            self.markers = markers();

        }

        let Some(markers) = &self.markers else { return UNLOCKED };
        // Sample the request first so the transition to a secured lock
        // cannot look like an unlock when the request guard is released.
        let starting = held(&markers.starting);

        if held(&markers.ready) {
            return LOCKED;
        }

        if starting {
            return LOCKING;
        }

        if self.external_locked(unfocused) {
            return LOCKED;
        }

        if self.rendering.is_none()
            && let Some(markers) = &self.markers
            && let Ok(fd) = open(
                &markers.rendering,
                OFlags::RDWR | OFlags::CLOEXEC | OFlags::NOFOLLOW | OFlags::CREATE,
                Mode::RUSR | Mode::WUSR,
            )
        {

            let guard = File::from(fd);

            match guard.try_lock_shared() {
                Ok(()) => self.rendering = Some(guard),
                Err(TryLockError::WouldBlock) => return LOCKING,
                Err(_) => {}
            }

        }

        UNLOCKED
    }

    pub(crate) fn render_idle(&mut self) {
        self.rendering = None;
    }

    fn external_locked(&mut self, unfocused: bool) -> bool {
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

        let markers = Markers {
            ready: directory.path().join("ready"),
            starting: directory.path().join("start"),
            rendering: directory.path().join("rendering"),
        };

        let producer = File::create(&markers.ready).unwrap();
        let request = File::create(&markers.starting).unwrap();
        let rendering_path = markers.rendering.clone();

        let mut watch = LockWatch {
            markers: Some(markers),
            initialized: true,
            ..LockWatch::default()
        };

        assert_eq!(watch.state(false), UNLOCKED);

        let rendering = File::open(&rendering_path).unwrap();

        assert!(matches!(rendering.try_lock(), Err(TryLockError::WouldBlock)));

        request.lock().unwrap();

        assert_eq!(watch.state(false), LOCKING);

        watch.render_idle();
        rendering.try_lock().unwrap();
        producer.lock_shared().unwrap();

        assert_eq!(watch.state(false), LOCKING);

        producer.unlock().unwrap();
        producer.lock().unwrap();
        request.unlock().unwrap();
        rendering.unlock().unwrap();

        assert_eq!(watch.state(false), LOCKED);

        producer.unlock().unwrap();

        assert_eq!(watch.state(false), UNLOCKED);

        assert!(matches!(rendering.try_lock(), Err(TryLockError::WouldBlock)));
    }
}
