//! Ownership of client input in the primary game window.
//!
//! A scene change can reuse the same slot for another native application.
//! Blur ends every outstanding key and pointer sequence. Only a matching
//! client token may claim focus again when the host window is reactivated.

mod bindings;
pub(super) mod capture;

use std::collections::BTreeSet;

use godot::builtin::{GString, Vector2, Vector2i};
use godot::global::MouseButton;
use godot::prelude::GodotConvert;

use super::geometry::Slot;
use capture::Capture;

/// Whether the native client can currently receive keyboard events.
#[derive(Debug, Default, Clone, Copy, PartialEq, Eq)]
enum Focus {
    /// Island or launcher handles the keyboard.
    #[default]
    Idle,
    /// Wait for the first usable buffer or a completed configure.
    Pending,
    /// The bridge acknowledged focus.
    Client,
}

/// One client's response to a pointer event.
#[derive(Debug, PartialEq, Eq, GodotConvert)]
#[godot(via = GString)]
enum Route {
    /// Allow ordinary host hover behavior.
    Ignore,
    /// Suppress an unmatched release, an inert press or a blocked action.
    Consume,
    /// Change focus to the other screen the player pressed.
    Select,
    /// A press missed every screen. The game chooses whether the island is accessible.
    Outside,
    /// The target must receive keyboard focus before forwarding this press.
    Activate,
    /// Send a motion or matched button to the active client.
    Client,
    /// A captured pointer has left the image. Use the previous native coordinate.
    Captured,
}

/// Inputs from one scene hit test, independent of the platform event type.
struct Pointer {
    /// Selected screen when the event arrived.
    slot: Slot,
    /// Closest screen under the pointer, if any.
    hit: Option<Slot>,
    /// Pixel in the original client buffer. Negative X is the miss sentinel.
    pixel: Vector2i,
    /// None for motion, the physical button or wheel direction otherwise.
    button: MouseButton,
    /// True only on a press, including a wheel step.
    pressed: bool,
    /// Only a mapped client accepts input.
    live: bool,
    /// A flat nested client can continue a drag with negative coordinates.
    unbounded: bool,
}

impl Pointer {
    /// Motions can fall through to the host. Button events must not click through.
    fn inactive(&self) -> Route {
        if self.button == MouseButton::NONE {
            Route::Ignore
        } else {
            Route::Consume
        }
    }
}

/// The primary seat spans the flat window and its in-world representation.
#[derive(Default)]
struct Input {
    /// Current handoff between the game and the native client.
    focus: Focus,
    /// Exact identity to restore once on a host focus-in event.
    returning: Option<String>,
    /// Only successfully forwarded presses are eligible for release.
    keys: BTreeSet<i64>,
    /// Active button sequence, including the owning slot.
    capture: Option<Capture>,
    /// Last client pixel even when the final button has just been released.
    pixel: Vector2i,
    /// Last logical pointer position for client-initiated window moves.
    point: Vector2,
}

impl Input {
    /// Resolve a launch or configuration change to a single focus state.
    fn request(&mut self, starting: bool, resizing: bool) -> bool {
        if starting || resizing {
            self.focus = Focus::Pending;
            return false;
        }
        true
    }

    /// A rejected focus request never inherits the previous client's keys.
    fn focused(&mut self, accepted: bool) {
        if accepted {
            self.focus = Focus::Client;
        } else {
            self.blur();
        }
    }

    /// Reset local ownership before calling the host. A lost native surface
    /// can still require the bridge to discard pressed buttons and key state.
    fn blur(&mut self) -> bool {
        let active = self.focus == Focus::Client || self.capture.is_some();
        self.keys.clear();
        self.capture = None;
        self.returning = None;
        self.focus = Focus::Idle;
        self.pixel = Vector2i::ZERO;
        self.point = Vector2::ZERO;
        active
    }

    /// An empty token, a recycled slot or a blocked screen cannot regain focus later.
    fn restore(&mut self, current: &str, available: bool) -> bool {
        let previous = self.returning.take();
        available && !current.is_empty() && previous.as_deref() == Some(current)
    }

    /// A release belongs to the window that received its press. Opening a screen
    /// with Enter or E cannot send that key's release to its first application.
    fn allows_key(&mut self, code: i64, pressed: bool) -> bool {
        self.focus == Focus::Client && (pressed || self.keys.remove(&code))
    }

    /// Resolve once before calling the host. Delivery is recorded separately
    /// because the host can decline to focus or forward the event.
    fn route(&self, sample: &Pointer) -> Route {
        if let Some(grab) = self.capture {
            if grab.slot != sample.slot {
                return Route::Consume;
            }
        } else if sample.hit != Some(sample.slot) {
            return match (sample.pressed, sample.hit) {
                (true, Some(_)) => Route::Select,
                (true, None) => Route::Outside,
                _ => sample.inactive(),
            };
        }
        let outside = sample.hit != Some(sample.slot) || ((!sample.unbounded || self.capture.is_none()) && sample.pixel.x < 0);
        if !sample.live || (outside && self.capture.is_none()) {
            return sample.inactive();
        }
        if !sample.pressed && sample.button != MouseButton::NONE && !self.capture.is_some_and(|grab| grab.holds(sample.button)) {
            return Route::Consume;
        }
        if self.focus != Focus::Client {
            return if sample.pressed { Route::Activate } else { sample.inactive() };
        }
        if outside { Route::Captured } else { Route::Client }
    }

    /// Record a dispatch result. Never let an old release land on a new client.
    fn delivered(&mut self, slot: Slot, button: MouseButton, pressed: bool, sent: bool, point: Vector2, pixel: Vector2i) {
        if self.focus != Focus::Client || self.capture.is_some_and(|capture| capture.slot != slot) {
            return;
        }
        self.point = point;
        self.pixel = pixel;
        self.capture = Capture::delivered(self.capture, slot, button, pressed, sent, point, pixel);
    }

    /// A client can hand its own unchorded left press to the title-bar drag.
    fn movable(&self, slot: Slot) -> bool {
        self.focus == Focus::Client && self.capture.is_some_and(|grab| grab.slot == slot && grab.movable())
    }
}

#[cfg(test)]
mod tests;
