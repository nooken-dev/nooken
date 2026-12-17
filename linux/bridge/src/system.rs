//! Physical desktop controls are scoped to the native Linux session.
use serde_json::Value;
use std::env;

pub(crate) use crate::wireless::command;
#[path = "accounts.rs"]
mod accounts;
#[path = "clock.rs"]
mod clock;
#[path = "controls.rs"]
mod controls;
#[path = "status_tray.rs"]
pub(crate) mod status_tray;

fn local() -> Result<(), String> {
    if env::var_os("WAYLAND_DISPLAY").is_some_and(|d| !d.is_empty())
        && env::var_os("XDG_RUNTIME_DIR").is_some_and(|d| !d.is_empty())
        && [
            "PUFFIN_WSLG",
            "WSL_DISTRO_NAME",
            "WSL_INTEROP",
            "SSH_CONNECTION",
        ]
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

pub(crate) fn run(job: &str, args: &Value) -> Result<Value, String> {
    // Controls can also return an unavailable status for non-native sessions.
    if job == "controls" {
        return controls::run(args);
    }
    local()?;
    match job {
        "tray" => status_tray::run(args),
        "clock" => clock::run(args),
        "accounts" => accounts::run(args),
        _ => Err("Unknown system setting.".into()),
    }
}

/// Only native code may choose a program. The terminal handles authentication.
pub(crate) fn authorize(request: &Value) -> Result<Vec<String>, String> {
    local()?;
    match request["section"].as_str() {
        Some("clock") => clock::privileged(&request["args"]),
        Some("accounts") => accounts::privileged(&request["args"]),
        _ => Err("Unknown authorization request.".into()),
    }
}
