//! Display background preferences and the lifetime of the matching swaybg process.

use std::collections::BTreeMap;
use std::fs;
use std::io;
use std::path::Path;
use std::process::{Child, Command};
use std::thread;
use std::time::{Duration, Instant};

use rustix::process::{Pid, Signal, kill_process};
use serde::Serialize;
use serde_json::Value;

use crate::seat::Seat;

/// Modes understood by the game and the outer fallback surface.
#[derive(PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
enum Mode {
    /// The live camera covers the fallback wallpaper while the game is awake.
    Camera,
    /// Leave the fallback wallpaper exposed.
    Wallpaper,
    /// Fill the output with the configured color.
    Solid,
}

/// A sanitized preference, independent of malformed settings on other outputs.
#[derive(PartialEq, Eq, Serialize)]
struct Background {
    /// What the game should show on this display.
    mode: Mode,
    /// Validated six-digit RGB color including the leading hash.
    color: String,
}

impl Background {
    /// Apply per-field defaults for a damaged entry, preserving a valid color or mode.
    fn read(value: &Value) -> Self {
        let mode = match value.get("mode").and_then(Value::as_str) {
            Some("wallpaper") => Mode::Wallpaper,
            Some("solid") => Mode::Solid,
            _ => Mode::Camera,
        };
        let color = value
            .get("color")
            .and_then(Value::as_str)
            .filter(|color| color.len() == 7 && color.starts_with('#') && color.bytes().skip(1).all(|byte| byte.is_ascii_hexdigit()))
            .unwrap_or("#000000");
        Self {
            mode,
            color: color.to_owned(),
        }
    }
}

/// A stable map lets output enumeration order change without restarting swaybg.
#[derive(PartialEq, Eq, Serialize)]
pub(crate) struct Backgrounds(BTreeMap<String, Background>);

impl Backgrounds {
    /// Treat an unreadable or malformed optional config as an unset preference.
    pub(crate) fn load(path: &Path, seat: &Seat) -> Self {
        let preferences = fs::read(path)
            .ok()
            .and_then(|bytes| serde_json::from_slice(&bytes).ok())
            .unwrap_or(Value::Null);
        Self::from_preferences(&preferences, seat)
    }

    /// A missing or non-object override uses the default object for that output.
    fn from_preferences(preferences: &Value, seat: &Seat) -> Self {
        let default = &preferences["default_background"];
        let overrides = &preferences["backgrounds"];
        Self(
            seat.outputs
                .iter()
                .map(|output| {
                    let name = output.name();
                    let entry = overrides.get(name).filter(|value| value.is_object()).unwrap_or(default);
                    (name.to_owned(), Background::read(entry))
                })
                .collect(),
        )
    }

    /// Construct argument pairs in Sway enumeration order without invoking a shell.
    fn command(&self, seat: &Seat, wallpaper: &Path) -> Command {
        let mut command = Command::new("swaybg");
        for output in &seat.outputs {
            if let Some(entry) = self.0.get(output.name()) {
                command.args(["-o", output.name()]);
                match entry.mode {
                    Mode::Wallpaper | Mode::Camera => command.args(["-m", "fill", "-i"]).arg(wallpaper),
                    Mode::Solid => command.args(["-m", "solid_color", "-c", &entry.color]),
                };
            }
        }
        command
    }

    /// Start the replacement before releasing the previous wallpaper. A seat without swaybg
    /// can still publish topology and accept hotkeys.
    ///
    /// # Errors
    /// Reports process creation failures other than an unavailable optional executable.
    pub(crate) fn apply(&self, seat: &Seat, wallpaper: &Path, active: &mut Option<Backdrop>) -> io::Result<()> {
        if self.0.is_empty() {
            *active = None;
        } else {
            match self.command(seat, wallpaper).spawn() {
                Ok(child) => *active = Some(Backdrop(child)),
                Err(error) if matches!(error.kind(), io::ErrorKind::NotFound | io::ErrorKind::PermissionDenied) => {}
                Err(error) => return Err(error),
            }
        }
        Ok(())
    }
}

/// The watcher owns and reaps only the process it started.
pub(crate) struct Backdrop(Child);

impl Backdrop {
    /// Reap an early exit even when no preference changes, without repeatedly
    /// relaunching a failed wallpaper on every seat sample.
    ///
    /// # Errors
    /// Reports a failure to inspect the child process.
    pub(crate) fn poll(&mut self) -> io::Result<()> {
        self.0.try_wait()?;
        Ok(())
    }

    /// Allow a normal Wayland disconnect, escalating after one second if the child stalls.
    ///
    /// # Errors
    /// Reports failures to inspect or reap the child.
    fn stop(&mut self) -> io::Result<()> {
        if self.0.try_wait()?.is_some() {
            return Ok(());
        }
        // The child may exit between try_wait and either signal. Waiting still reaps it.
        let _ = kill_process(Pid::from_child(&self.0), Signal::TERM);
        let deadline = Instant::now() + Duration::from_secs(1);
        while Instant::now() < deadline {
            if self.0.try_wait()?.is_some() {
                return Ok(());
            }
            thread::sleep(Duration::from_millis(10));
        }
        let _ = self.0.kill();
        self.0.wait()?;
        Ok(())
    }
}

impl Drop for Backdrop {
    /// Cover replacement, shutdown and failures during state publication.
    fn drop(&mut self) {
        if let Err(error) = self.stop() {
            eprintln!("Cannot reap the dedicated wallpaper process: {error}");
        }
    }
}

#[cfg(test)]
mod tests {
    //! A short-lived wallpaper must not remain a zombie on an otherwise idle seat.

    use std::path::PathBuf;
    use std::process::Command;
    use std::thread;
    use std::time::{Duration, Instant};

    use super::Backdrop;

    #[test]
    fn sampling_an_unchanged_seat_reaps_an_early_child_exit() {
        let mut backdrop = Backdrop(Command::new("/bin/true").spawn().unwrap());
        let process = PathBuf::from(format!("/proc/{}", backdrop.0.id()));
        let deadline = Instant::now() + Duration::from_secs(2);
        while process.exists() && Instant::now() < deadline {
            backdrop.poll().unwrap();
            thread::sleep(Duration::from_millis(1));
        }
        assert!(!process.exists());
        backdrop.poll().unwrap();
    }
}
