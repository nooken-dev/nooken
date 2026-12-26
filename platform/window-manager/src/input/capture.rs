//! Client pointer capture is identical on the primary and companion displays.

use godot::builtin::{Vector2, Vector2i};
use godot::global::{MouseButton, MouseButtonMask};
use godot::obj::EngineBitfield;

use crate::geometry::Slot;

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
pub(crate) struct Capture {
    /// Owner of all subsequent button and motion events.
    pub(crate) slot: Slot,
    /// Last delivered client coordinate, used when leaving the visible image.
    pub(crate) pixel: Vector2i,
    /// Original left-button press in the logical output viewport.
    pub(crate) press: Vector2,
    /// Native button bits until the last release.
    buttons: u64,
}

impl Capture {
    /// A client-initiated title drag can only take over a single left-button press.
    pub(crate) fn movable(self) -> bool {
        self.buttons == MouseButtonMask::LEFT.ord()
    }

    /// A canceled client receives one release for every press still outstanding.
    pub(crate) fn outstanding(self) -> impl Iterator<Item = MouseButton> {
        BUTTONS
            .into_iter()
            .filter_map(move |(button, mask)| (self.buttons & mask.ord() != 0).then_some(button))
    }
}

impl Capture {
    /// Godot uses a separate bit for each held button. Wheels have no persistent bit.
    fn bit(button: MouseButton) -> u64 {
        BUTTONS
            .into_iter()
            .find_map(|(key, mask)| (key == button).then(|| mask.ord()))
            .unwrap_or_default()
    }

    /// Return the exact pressed mask to consumers that distinguish a left drag from a chord.
    pub(crate) fn mask(self) -> i64 {
        self.buttons.cast_signed()
    }

    /// Only releases matched to a delivered press can reach this client.
    pub(super) fn holds(self, button: MouseButton) -> bool {
        self.buttons & Self::bit(button) != 0
    }

    /// Apply the result of native dispatch. A foreign event leaves a grab untouched.
    /// A failed release still ends that button's capture, preventing a stuck pointer.
    pub(crate) fn delivered(
        current: Option<Self>,
        slot: Slot,
        button: MouseButton,
        pressed: bool,
        sent: bool,
        point: Vector2,
        pixel: Vector2i,
    ) -> Option<Self> {
        let bit = Self::bit(button);
        let mut capture = match current {
            Some(capture) if capture.slot == slot => capture,
            Some(other) => return Some(other),
            None if pressed && sent && bit != 0 => Self {
                slot,
                pixel,
                press: point,
                buttons: 0,
            },
            None => return None,
        };
        capture.pixel = pixel;
        if pressed && sent {
            capture.buttons |= bit;
            if button == MouseButton::LEFT {
                capture.press = point;
            }
        } else if !pressed {
            capture.buttons &= !bit;
        }
        (capture.buttons != 0).then_some(capture)
    }
}
