mod bookmarks;
#[cfg(all(windows, debug_assertions))]
mod capture;
mod codex;
#[cfg_attr(target_os = "linux", path = "../../linux/bridge/src/desktop.rs")]
mod desktop;
#[cfg(windows)]
mod display;
#[cfg(windows)]
mod downloads;
mod drawer;
mod files;
#[cfg(windows)]
mod handoff;
mod jobs;
mod layout;
mod media;
mod model;
mod plotter;
#[cfg(target_os = "linux")]
#[path = "../../linux/bridge/src/presenter.rs"]
mod presenter;
mod printer;
#[cfg(windows)]
mod reader;
mod save;
#[cfg(windows)]
mod site;
#[cfg(windows)]
mod smarthome;
mod system_watch;
#[cfg(windows)]
mod t3;
mod table;
#[cfg(windows)]
mod terminal;
#[cfg(windows)]
mod web;
#[cfg(windows)]
mod web_native;
#[cfg(windows)]
mod window_capture;
#[cfg(windows)]
mod workbench;

#[cfg(target_os = "linux")]
#[path = "../../linux/bridge/src/services.rs"]
mod linux;
#[cfg(target_os = "linux")]
use linux::{display, handoff, reader, smarthome, t3, web, workbench};

#[cfg(windows)]
#[doc(hidden)]
pub fn run_window_host() -> Result<(), String> {
    t3::run_host()
}

#[cfg(any(feature = "godot", target_os = "linux"))]
include!("godot_api.rs");

#[cfg(all(windows, not(feature = "godot")))]
mod unreal;
