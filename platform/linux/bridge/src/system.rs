//! Physical desktop controls for the hosted and native sessions.
use serde_json::Value;
use std::env;

pub(crate) use crate::wireless::command;
#[path = "accounts.rs"]
mod accounts;
#[path = "clock.rs"]
mod clock;
#[path = "controls.rs"]
mod controls;
#[path = "displays.rs"]
mod displays;
#[path = "lock_watch.rs"]
mod lock_watch;
#[path = "package_dependencies.rs"]
mod package_dependencies;
#[path = "removable_drives.rs"]
mod removable_drives;
#[path = "status_tray.rs"]
pub(crate) mod status_tray;
pub(crate) use lock_watch::LockWatch;

/// Checks whether the caller runs on a native local Wayland desktop.
///
/// # Errors
/// Returns an error outside a local Linux desktop session.
fn local() -> Result<(), String> {
    if env::var_os("WAYLAND_DISPLAY").is_some_and(|display| !display.is_empty())
        && env::var_os("XDG_RUNTIME_DIR").is_some_and(|directory| !directory.is_empty())
        && ["NOOKEN_WSLG", "WSL_DISTRO_NAME", "WSL_INTEROP", "SSH_CONNECTION"]
            .iter()
            .all(|key| env::var_os(key).is_none())
        && !std::fs::read_to_string("/proc/sys/kernel/osrelease")
            .unwrap_or_default()
            .to_ascii_lowercase()
            .contains("microsoft")
    {
        return Ok(());
    }

    Err("Open these controls on your local Linux desktop.".into())
}

/// A background request for one native desktop service.
pub(crate) enum Job {
    /// Inspect or change hardware controls.
    Controls,
    /// Manage outputs in the dedicated Sway session.
    Displays,
    /// Inspect or change the login account.
    Accounts,
    /// Inspect or change the system clock.
    Clock,
    /// Inspect or update the tray integration.
    Tray,
    /// List or open removable storage on Linux and the WSL host.
    RemovableDrives,
}

impl Job {
    /// Dispatches the request to its service. Hardware controls can also report unavailable status.
    ///
    /// # Errors
    /// Returns an error for a service requiring a local session, invalid arguments, or a service failure.
    pub(crate) fn run(self, arguments: &Value) -> Result<Value, String> {
        let execute: fn(&Value) -> Result<Value, String> = match self {
            Self::Controls => return controls::run(arguments),
            Self::Displays => displays::run,
            Self::RemovableDrives => return removable_drives::run(arguments),
            Self::Accounts => accounts::run,
            Self::Clock => clock::run,
            Self::Tray => status_tray::run,
        };

        local()?;
        execute(arguments)
    }
}

/// Only native code may choose a program. The terminal handles authentication.
///
/// # Errors
/// Returns an error if the session is nonlocal, the section is unknown, or its request is invalid.
pub(crate) fn authorize(request: &Value) -> Result<Vec<String>, String> {
    if request["section"].as_str() == Some("plugin_dependencies") {
        return package_dependencies::prepare(&request["args"]);
    }

    local()?;

    match request["section"].as_str() {
        Some("clock") => clock::privileged(&request["args"]),
        Some("accounts") => accounts::privileged(&request["args"]),
        _ => Err("Unknown authorization request.".into()),
    }
}
