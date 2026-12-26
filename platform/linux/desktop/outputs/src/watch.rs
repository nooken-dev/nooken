//! Reconcile a dedicated seat, including monitor sleep, unplug and workspace recovery.

use std::collections::BTreeSet;
use std::env;
use std::io;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::thread;
use std::time::Duration;

use signal_hook::consts::{SIGINT, SIGTERM};
use signal_hook::flag;

use crate::background::{Backdrop, Backgrounds};
use crate::seat::{Owner, Seat, Window};
use crate::snapshot::Snapshot;
use crate::{Session, remove, required};

#[cfg(test)]
mod tests;

/// Match the topology sampling cadence used by the dedicated desktop.
const INTERVAL: Duration = Duration::from_millis(400);
/// Shared file consumed by the game.
const STATE: &str = "outputs.json";

/// Long-lived state belongs only to this Sway socket.
#[derive(Default)]
struct Watcher {
    /// Sway retains `for_window` rules across cable disconnects.
    assigned: BTreeSet<String>,
    /// Last known game connector, even while the game is temporarily absent.
    previous: Option<String>,
}

impl Watcher {
    /// Park existing outer apps, assign new companions and recover the game from an
    /// inaccessible output. Keep the former destination if the compositor rejects the move.
    ///
    /// # Errors
    /// Propagates an interrupted Sway exchange. Rejected assignments retry at the next sample.
    fn reconcile<'sample>(
        &mut self,
        seat: &'sample Seat,
        windows: &[Window<'sample>],
        game: Option<&Window<'sample>>,
        dedicated: bool,
        mut command: impl FnMut(&str) -> io::Result<bool>,
    ) -> io::Result<Option<&'sample str>> {
        if dedicated {
            for window in windows {
                if window.owner == Owner::External && seat.output(window.output).is_some() {
                    command(&window.park())?;
                }
            }
        }
        for output in &seat.outputs {
            if !self.assigned.contains(output.name()) && command(&output.assignment())? {
                self.assigned.insert(output.name().to_owned());
            }
        }
        let Some(game) = game else { return Ok(None) };
        let mut current = game.output;
        let live = seat.output(current);
        let lost = self.previous.as_deref().is_some_and(|name| seat.output(name).is_none());
        // Sway can move the workspace itself on unplug yet leave it behind another workspace.
        if (live.is_none() || lost)
            && let Some(target) = live.or_else(|| seat.outputs.first())
            && command(&game.move_to(target))?
        {
            current = target.name();
        }
        if self.previous.as_deref() != Some(current) {
            self.previous = Some(current.to_owned());
        }
        Ok(Some(current))
    }

    /// Sample the seat until signalled or the compositor socket disappears.
    ///
    /// # Errors
    /// Returns an unavailable preference directory, failed compositor command, wallpaper
    /// process error or an inability to publish the current snapshot.
    fn monitor(&mut self, session: &Session, wallpaper: &Path, stopping: &AtomicBool) -> io::Result<()> {
        let configuration_directory = match env::var_os("XDG_CONFIG_HOME") {
            Some(folder) => PathBuf::from(folder),
            None => PathBuf::from(required("HOME")?).join(".config"),
        }
        .join("puffin-bay/displays.json");
        let dedicated = env::var_os("PUFFIN_DEDICATED_DESKTOP").is_some_and(|value| value == "1");
        let mut backdrop: Option<Backdrop> = None;
        let mut previous: Option<Snapshot> = None;
        while !stopping.load(Ordering::Relaxed) {
            if let Some(child) = &mut backdrop {
                child.poll()?;
            }
            let Ok(seat) = Seat::read(&session.socket) else {
                if !session.socket.exists() {
                    break;
                }
                // Keep the last coherent snapshot through a transient IPC failure.
                thread::sleep(INTERVAL);
                continue;
            };
            let windows = seat.windows();
            let game = windows.iter().find(|window| window.owner == Owner::Game);
            let current = self.reconcile(&seat, &windows, game, dedicated, |command| session.command(command))?;
            let backgrounds = Backgrounds::load(&configuration_directory, &seat);
            if previous.as_ref().is_none_or(|state| state.backgrounds != backgrounds) || backdrop.is_none() {
                backgrounds.apply(&seat, wallpaper, &mut backdrop)?;
            }
            let snapshot = Snapshot::new(&seat, &windows, game, current, dedicated, backgrounds);
            if previous.as_ref() != Some(&snapshot) {
                session.publish(STATE, &snapshot)?;
                previous = Some(snapshot);
            }
            thread::sleep(INTERVAL);
        }
        Ok(())
    }
}

/// Install signal handlers before advertising the seat. The backdrop is stopped before
/// the last snapshot disappears, including when a compositor command fails.
///
/// # Errors
/// Returns signal registration, watcher or runtime file cleanup failures.
pub(crate) fn run(session: &Session, wallpaper: &Path) -> io::Result<()> {
    let stopping = Arc::new(AtomicBool::new(false));
    flag::register(SIGTERM, Arc::clone(&stopping))?;
    flag::register(SIGINT, Arc::clone(&stopping))?;
    session.clear_commands()?;
    let result = Watcher::default().monitor(session, wallpaper, &stopping);
    result.and(remove(&session.folder.join(STATE)))
}
