//! Route one companion seat between the desktop frame, the client and local shortcuts.

use std::collections::BTreeSet;

use godot::builtin::{GString, Vector2, Vector2i};
use godot::global::{Key, MouseButton, MouseButtonMask};
use godot::obj::{EngineBitfield, EngineEnum};
use godot::prelude::GodotConvert;

use super::Slot;

/// Wheel notches are instantaneous. Only persistent buttons can capture the pointer.
const BUTTONS: [(MouseButton, MouseButtonMask); 5] = [
    (MouseButton::LEFT, MouseButtonMask::LEFT),
    (MouseButton::RIGHT, MouseButtonMask::RIGHT),
    (MouseButton::MIDDLE, MouseButtonMask::MIDDLE),
    (MouseButton::XBUTTON1, MouseButtonMask::MB_XBUTTON1),
    (MouseButton::XBUTTON2, MouseButtonMask::MB_XBUTTON2),
];

/// An ongoing client grab can continue outside the visible frame.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) struct Capture {
    /// Owner of all subsequent button and motion events.
    pub(super) slot: Slot,
    /// Last delivered client coordinate, used when leaving the visible image.
    pub(super) pixel: Vector2i,
    /// Original left-button press in the logical output viewport.
    pub(super) press: Vector2,
    /// Native button bits until the last release.
    buttons: u64,
}

impl Capture {
    /// A client-initiated title drag can only take over a single left-button press.
    fn movable(self) -> bool {
        self.buttons == MouseButtonMask::LEFT.ord()
    }

    /// A canceled client receives one release for every press still outstanding.
    pub(super) fn outstanding(self) -> impl Iterator<Item = MouseButton> {
        BUTTONS
            .into_iter()
            .filter_map(move |(button, mask)| (self.buttons & mask.ord() != 0).then_some(button))
    }
}

/// Exactly one pointer destination can own an ongoing gesture.
#[derive(Default)]
enum Pointer {
    /// The next event performs normal hit testing.
    #[default]
    Free,
    /// The frame owns a drag or a resize.
    Frame(Slot),
    /// The client owns a button sequence.
    Client(Capture),
}

/// Keyboard routing result consumed by the scene after native state has been updated.
#[derive(Debug, PartialEq, Eq, GodotConvert)]
#[godot(via = GString)]
pub(super) enum KeyRoute {
    /// This seat has no eligible client.
    Ignore,
    /// Deliver the event to the active application.
    Client,
    /// Swallow repeats and the release of a claimed shortcut.
    Handled,
    /// Roll back the frame drag.
    Cancel,
    /// Ask the application to close.
    Close,
    /// Suspend to the local dock.
    Minimize,
    /// Toggle a dock-respecting maximized window.
    Maximize,
    /// Toggle whole-display presentation.
    Fullscreen,
    /// Open the launcher on this output.
    Launcher,
}

/// Pointer dispatch happens before sending the event to a frame or a feed.
#[derive(Debug, PartialEq, Eq, GodotConvert)]
#[godot(via = GString)]
pub(super) enum PointerRoute {
    /// A stale event from a different owner must not cross an active grab.
    Ignore,
    /// Focus before handling a press so modal redirects can intercept it.
    Focus,
    /// Offer the frame its controls and drag handles before the client.
    Frame,
    /// Continue an existing client button sequence even over window chrome.
    Client,
}

/// Per-output input ownership. Releasing the seat invalidates both mouse and keyboard claims.
#[derive(Default)]
pub(super) struct Seat {
    /// The active drag or pressed client.
    pointer: Pointer,
    /// Physical shortcut keys until their matching release.
    claimed: BTreeSet<i64>,
}

impl Seat {
    /// Host dialogs and other outputs must wait until this pointer is free.
    pub(super) fn grabbed(&self) -> Option<Slot> {
        match self.pointer {
            Pointer::Free => None,
            Pointer::Frame(slot) => Some(slot),
            Pointer::Client(capture) => Some(capture.slot),
        }
    }

    /// A captured press cannot be redirected by hover or a newly raised window.
    pub(super) fn route(&self, slot: Slot, pressed: bool) -> PointerRoute {
        if self.grabbed().is_some_and(|owner| owner != slot) {
            return PointerRoute::Ignore;
        }
        match self.pointer {
            Pointer::Free if pressed => PointerRoute::Focus,
            Pointer::Free | Pointer::Frame(_) => PointerRoute::Frame,
            Pointer::Client(_) => PointerRoute::Client,
        }
    }

    /// Record the result of the frame's synchronous move or resize handling.
    pub(super) fn frame(&mut self, slot: Slot, dragging: bool) {
        if matches!(self.route(slot, false), PointerRoute::Frame) {
            self.pointer = if dragging { Pointer::Frame(slot) } else { Pointer::Free };
        }
    }

    /// Update capture only after a client accepts a press. Releases always clear their own bit.
    pub(super) fn delivered(&mut self, slot: Slot, button: MouseButton, pressed: bool, sent: bool, point: Vector2, pixel: Vector2i) {
        let mut capture = match self.pointer {
            Pointer::Client(capture) if capture.slot == slot => capture,
            Pointer::Free if pressed && sent => Capture {
                slot,
                pixel,
                press: point,
                buttons: 0,
            },
            _ => return,
        };
        capture.pixel = pixel;
        if let Some((_, mask)) = BUTTONS.into_iter().find(|(candidate, _)| *candidate == button) {
            if pressed && sent {
                capture.buttons |= mask.ord();
                if button == MouseButton::LEFT {
                    capture.press = point;
                }
            } else if !pressed {
                capture.buttons &= !mask.ord();
            }
        }
        self.pointer = if capture.buttons == 0 {
            Pointer::Free
        } else {
            Pointer::Client(capture)
        };
    }

    /// Expose the latest sample without transferring ownership.
    pub(super) fn client(&self) -> Option<Capture> {
        match self.pointer {
            Pointer::Client(capture) => Some(capture),
            _ => None,
        }
    }

    /// Avoid asking the host about a move on hover or during a multi-button chord.
    pub(super) fn can_take_move(&self) -> bool {
        self.client().is_some_and(Capture::movable)
    }

    /// A requested move releases the client at its last pixel, then continues from the initial grip.
    pub(super) fn take_move(&mut self, slot: Slot) -> Option<Capture> {
        let capture = self.client().filter(|capture| capture.slot == slot && capture.movable())?;
        self.pointer = Pointer::Frame(slot);
        Some(capture)
    }

    /// Clear ownership before dispatching cancellation callbacks, which may themselves cause focus changes.
    pub(super) fn release(&mut self) -> Option<Capture> {
        self.claimed.clear();
        let capture = self.client();
        self.pointer = Pointer::Free;
        capture
    }

    /// Claim shortcuts once per physical press. A client must never receive only their release.
    pub(super) fn key(&mut self, slot: Slot, active: Option<Slot>, code: i64, pressed: bool, echo: bool, action: &str) -> KeyRoute {
        if !pressed && self.claimed.remove(&code) {
            return KeyRoute::Handled;
        }
        if pressed {
            if self.claimed.contains(&code) {
                return KeyRoute::Handled;
            }
            let shortcut = match action {
                _ if code == i64::from(Key::ESCAPE.ord()) && matches!(self.pointer, Pointer::Frame(owner) if owner == slot) => {
                    KeyRoute::Cancel
                }
                "close" | "close_q" => KeyRoute::Close,
                "minimize" => KeyRoute::Minimize,
                "maximize" => KeyRoute::Maximize,
                "fill" => KeyRoute::Fullscreen,
                "desktop_screens" | "launcher" | "quick_find" => KeyRoute::Launcher,
                _ => KeyRoute::Client,
            };
            if shortcut != KeyRoute::Client {
                self.claimed.insert(code);
                if echo {
                    return KeyRoute::Handled;
                }
                if shortcut == KeyRoute::Cancel {
                    self.pointer = Pointer::Free;
                }
                return shortcut;
            }
        }
        if Some(slot) == active { KeyRoute::Client } else { KeyRoute::Ignore }
    }
}
