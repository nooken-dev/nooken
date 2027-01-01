//! Keep the sandbox's Firefox profile separate from build caches and other desktops.
use super::{Client, Desktop, profiles};
use serde_json::{Value, json};
use std::{
    fs::{self, OpenOptions},
    io,
    os::unix::fs::{DirBuilderExt, OpenOptionsExt},
    path::{Path, PathBuf},
    time::{Duration, Instant},
};

pub(super) fn qa_folder(isolated: Option<&Path>) -> Option<PathBuf> {
    profiles::qa_folder()
        .or_else(|| std::env::var_os("NOOKEN_QA_PROFILES").filter(|path| !path.is_empty()).map(PathBuf::from))
        .or_else(|| isolated.map(Path::to_owned))
}

pub(super) fn profile(qa: Option<&Path>) -> io::Result<PathBuf> {
    let profile = if let Some(qa) = qa {
        qa.join("sandbox-browser")
    } else {
        dirs::home_dir()
            .ok_or_else(|| io::Error::other("No Linux home directory."))?
            .join(".local/share/nooken/white-sandbox/browser")
    };

    if !profile.is_absolute() {
        return Err(io::Error::other("Expected an absolute browser profile directory."));
    }

    Ok(profile)
}

fn open_marker(isolated: Option<&Path>) -> io::Result<PathBuf> {
    Ok(profile(qa_folder(isolated).as_deref())?.join("open"))
}

fn remember_open(marker: &Path) -> io::Result<()> {
    fs::DirBuilder::new().mode(0o700).recursive(true).create(marker.parent().expect("browser directory"))?;
    OpenOptions::new().create(true).append(true).mode(0o600).open(marker)?;
    Ok(())
}

fn forget_open(marker: &Path) -> io::Result<()> {
    match fs::remove_file(marker) {
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(()),
        result => result,
    }
}

fn sandbox_firefox(client: &Client) -> bool {
    client.launch.persistent_sandbox_browser() && !client.closed
}

impl Desktop {
    pub(super) fn sandbox_browser_resume(&self, qa: bool) -> Result<Value, String> {
        open_marker(qa.then_some(self.root.as_path()))
            .and_then(|marker| marker.try_exists())
            .map(|resume| json!({"resume":resume}))
            .map_err(|_| "Couldn’t read the Firefox session state.".into())
    }

    pub(super) fn track_sandbox_browser(&mut self) {
        let mut browsers = self.clients.values().filter(|client| sandbox_firefox(client));

        if let Some(marker) = &self.sandbox_browser_open {
            if browsers.next().is_none() && forget_open(marker).is_ok() {
                self.sandbox_browser_open = None;
            }
        } else if let Some(browser) = browsers.find(|client| client.mapped)
            && let Ok(marker) = open_marker(browser.launch.sandbox_qa.then_some(self.root.as_path()))
            && remember_open(&marker).is_ok()
        {
            // If startup failed before a window mapped, keep the saved state
            // so the next launch can try again.
            self.sandbox_browser_open = Some(marker);
        }
    }

    pub(super) fn shutdown_sandbox_browser(&mut self) {
        for client in self.clients.values_mut().filter(|client| sandbox_firefox(client)) {
            client.poll();
        }

        self.track_sandbox_browser();

        let Some(client) = self.clients.values_mut().find(|client| sandbox_firefox(client) && client.has_window()) else {
            return;
        };

        // Quit the Firefox application as a whole so SessionStore saves every
        // window. An xdg-toplevel close only closes one of them.
        const EVDEV_LEFT_CTRL: i32 = 29;
        const EVDEV_Q: i32 = 16;
        client.focus(true);
        // SAFETY: this is a mapped Firefox view on its own Wayland seat.
        unsafe {
            for (key, down) in [(EVDEV_LEFT_CTRL, 1), (EVDEV_Q, 1), (EVDEV_Q, 0), (EVDEV_LEFT_CTRL, 0)] {
                (client.api.key)(client.server, key, down);
            }
        }

        let deadline = Instant::now() + Duration::from_secs(3);

        // Dispatch events while Firefox flushes its session. If a browser
        // dialog delays quit, the supervisor and Firefox's crash recovery
        // handle the remaining shutdown.
        while !client.app().exited(false, false) && Instant::now() < deadline {
            // SAFETY: we still own the display and only this thread polls it.
            unsafe { (client.api.poll_covered)(client.server) };
            std::thread::sleep(Duration::from_millis(20));
        }
    }
}
