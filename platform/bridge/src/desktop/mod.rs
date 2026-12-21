//! Session-local bindings for virtual monitors using authorized native window tokens.

mod command;
mod feed;
mod foreground;
#[cfg(feature = "godot")]
mod gpu;
mod input;
mod isolation;
mod placement;
mod telemetry;
mod windows_app;

use crate::window_capture::Device;
use feed::Feed;
#[cfg(feature = "godot")]
use godot::prelude::VarArray;
use std::{collections::BTreeMap, rc::Rc};
use windows_app::Window;

/// A frame presented to Godot as a native texture or a byte array and its metadata.
#[cfg(feature = "godot")]
type Output = VarArray;

/// A captured frame and its pixels for the Unreal backend.
#[cfg(not(feature = "godot"))]
type Output = Option<crate::window_capture::Frame>;

/// Windows desktop state for the running game session.
#[derive(Default)]
pub(crate) struct Desktop {
    /// Window tokens authorized for this game session.
    catalog: windows_app::Catalog,
    /// Installed applications exposed to the Unreal frontend.
    #[cfg(not(feature = "godot"))]
    library: windows_app::Library,
    /// Calculator launch awaiting a captured window.
    launching: Option<windows_app::CalculatorLaunch>,
    /// Initial placement of a launched window awaiting binding.
    staged: Option<placement::Placement>,
    /// Input routed to the window bound to the active monitor.
    input: input::Router,
    /// Monitor currently receiving input, if any.
    active: Option<i64>,
    /// Capture and placement state indexed by monitor.
    feeds: BTreeMap<i64, Feed>,
    /// Capture device shared by all active feeds.
    device: Option<Rc<Device>>,
    /// Reason the shared capture device uses compatibility mode.
    compatible: Option<String>,
    /// On-demand desktop performance counters.
    counters: Option<telemetry::Telemetry>,
    /// Visibility coordination for Chromium sources.
    visibility: isolation::Visibility,
}

impl Desktop {
    /// Releases focus and stops forwarding input to the current monitor.
    fn blur(&mut self) {
        self.input.blur();
        self.active = None;
    }

    /// Releases focus when the active monitor no longer has a usable input destination.
    fn check_focus(&mut self) {
        if let Some(index) = self.active
            && (!self.input.active() || !self.feeds.get(&index).is_some_and(Feed::ready))
        {
            self.blur();
        }
    }

    /// Routes input to the active monitor and updates placement for intentional actions.
    fn dispatch(&mut self, index: i64, starts_action: bool, send: impl FnOnce(&mut input::Router) -> bool) -> bool {
        self.check_focus();

        if self.active != Some(index) {
            return false;
        }

        let Some(feed) = self.feeds.get_mut(&index) else {
            return false;
        };

        if starts_action {
            feed.placement.begin_action();
        }

        let delivered = send(&mut self.input);

        if starts_action {
            feed.placement.tick();
        }

        delivered
    }

    /// Sends a pointer event to the focused feed and reports whether it was routed.
    pub(crate) fn pointer(&mut self, index: i64, action: i32, horizontal: i32, vertical: i32, buttons: i32) -> bool {
        self.dispatch(index, action != 0, |input| input.pointer(action, horizontal, vertical, buttons))
    }

    /// Sends a key event to the focused feed and reports whether it was routed.
    pub(crate) fn key(&mut self, index: i64, virtual_key: i32, unicode: i32, down: bool, modifiers: i32, echo: bool) -> bool {
        self.dispatch(index, down, |input| input.key(virtual_key, unicode, down, modifiers, echo))
    }

    /// Sends text to the focused feed and reports whether it was routed.
    pub(crate) fn text(&mut self, index: i64, text: &str) -> bool {
        self.dispatch(index, true, |input| input.text(text))
    }

    /// Polls the monitor for a new frame, returning an empty response if none is available.
    pub(crate) fn frame(&mut self, index: i64) -> Output {
        self.feeds.get_mut(&index).map(Feed::frame).unwrap_or_default()
    }
}

impl Drop for Desktop {
    /// Releases native input ownership before the desktop is dropped.
    fn drop(&mut self) {
        self.blur();
    }
}

#[cfg(test)]
mod tests {
    use super::Desktop;
    use serde_json::json;

    #[test]
    fn stale_bindings_are_never_input_destinations() {
        let mut desktop = Desktop::default();

        assert!(desktop.command(0, "bind", 0, "12345").is_err());
        assert!(desktop.command(0, "resize", 0, "960x640").is_err());
        assert!(!desktop.pointer(0, 1, 1, 1, 1));
        assert!(!desktop.key(0, 65, 65, true, 0, false));
        assert!(desktop.command(0, "shutdown", 0, "").is_ok());
    }

    #[test]
    fn launch_status_and_cancel_report_idle_without_a_monitor() {
        let mut desktop = Desktop::default();

        for command in ["launch_status", "cancel_launch", "launch_status"] {
            assert_eq!(desktop.command(0, command, -1, "").unwrap(), json!({"pending": false}));
        }
    }
}
