//! Native services shared by Nooken.

// Link the window manager's GodotClass registrations into every native bridge.
#[cfg(feature = "godot")]
use nooken_window_manager as _;

#[cfg(not(feature = "godot"))]
mod bookmarks;
#[cfg(all(windows, debug_assertions, not(feature = "godot")))]
mod capture;
#[cfg(any(target_os = "macos", target_os = "linux"))]
mod claude;
#[cfg(feature = "godot")]
mod clipboard_files;
#[cfg(all(target_os = "linux", feature = "godot"))]
#[path = "../../linux/bridge/src/config_watch.rs"]
mod config_watch;
// The Mac window session uses AppKit buffers through Godot's packed arrays.
#[cfg(any(feature = "godot", not(target_os = "macos")))]
#[cfg_attr(target_os = "linux", path = "../../linux/bridge/src/desktop.rs")]
#[cfg_attr(target_os = "macos", path = "../../macos/desktop.rs")]
mod desktop;
#[cfg(all(windows, not(feature = "godot")))]
mod display;
#[cfg(all(windows, not(feature = "godot")))]
mod downloads;
mod drawer;
#[cfg(feature = "godot")]
mod favicon;
mod files;
#[cfg(feature = "godot")]
mod game_config;
#[cfg(any(feature = "godot", windows))]
mod handoff;
#[cfg(any(feature = "godot", windows))]
mod host_apps;
mod jobs;
mod layout;
#[cfg(all(target_os = "linux", target_arch = "x86_64", feature = "godot"))]
#[path = "../../linux/bridge/src/managed_companion.rs"]
mod managed_companion;
mod media;
mod plotter;
#[cfg(feature = "godot")]
mod plugin_archive;
#[cfg(feature = "godot")]
mod plugin_runtime;
mod plugins;
#[cfg(all(target_os = "linux", feature = "godot"))]
#[path = "../../linux/bridge/src/presenter.rs"]
mod presenter;
#[cfg(all(windows, not(feature = "godot")))]
mod reader;
mod save;
#[cfg(all(windows, not(feature = "godot")))]
mod site;
#[cfg(all(target_os = "linux", feature = "godot"))]
#[path = "../../linux/bridge/src/system.rs"]
mod system;
mod system_watch;
#[cfg(windows)]
mod t3;
#[cfg(all(target_os = "linux", feature = "godot"))]
#[path = "../../linux/bridge/src/tailscale.rs"]
mod tailscale;
#[cfg(all(windows, not(feature = "godot")))]
mod terminal;
#[cfg(all(windows, not(feature = "godot")))]
mod view_host;
#[cfg(all(windows, not(feature = "godot")))]
mod web;
#[cfg(all(windows, not(feature = "godot")))]
mod web_native;
mod web_url;
#[cfg(windows)]
mod window_capture;
#[cfg(all(target_os = "linux", feature = "godot"))]
#[path = "../../linux/bridge/src/wireless.rs"]
mod wireless;

#[cfg(unix)]
#[path = "../../linux/bridge/src/services.rs"]
mod linux;
#[cfg(all(unix, feature = "godot"))]
use linux::t3;

#[cfg(windows)]
#[doc(hidden)]
/// Runs the companion process that hosts an app window on Windows.
///
/// # Errors
///
/// Returns an error when the host request is invalid or Windows cannot attach the window.
pub fn run_window_host() -> Result<(), String> {
    t3::run_host()
}

#[cfg(feature = "godot")]
include!("godot_api.rs");
