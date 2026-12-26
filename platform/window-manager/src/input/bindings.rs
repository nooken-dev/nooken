//! Apply scene observations to a single native input seat.

use godot::builtin::{VarDictionary, Vector2, Vector2i, vdict};
use godot::global::MouseButton;
use godot::prelude::{GodotClass, godot_api};

use super::capture::Capture;
use super::{Focus, Input, Pointer, Route, Slot};

/// Client input across the primary game window, including a moving panel.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct LandsideAppInput {
    /// No scene node or client handles survive in the seat.
    seat: Input,
}

#[godot_api]
impl LandsideAppInput {
    /// True once the bridge confirms delivery of keyboard focus.
    #[func]
    fn keyboard(&self) -> bool {
        self.seat.focus == Focus::Client
    }

    /// The client is waiting for a buffer or the end of a resize.
    #[func]
    fn pending(&self) -> bool {
        self.seat.focus == Focus::Pending
    }

    /// Ask whether to contact the bridge now or defer until the client is ready.
    #[func]
    fn request(&mut self, starting: bool, resizing: bool) -> bool {
        self.seat.request(starting, resizing)
    }

    /// Report the result after the bridge has had an opportunity to reject focus.
    #[func]
    fn focused(&mut self, accepted: bool) {
        self.seat.focused(accepted);
    }

    /// Forget any held buttons and keys. Return true if the native seat also needs releasing.
    #[func]
    fn blur(&mut self) -> bool {
        self.seat.blur()
    }

    /// Remember only a nonempty native identity, independent of the current slot number.
    #[func]
    fn remember(&mut self, token: String) {
        self.seat.returning = (!token.is_empty()).then_some(token);
    }

    /// Consume the pending return even when another surface now covers the client.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned String")]
    fn restore(&mut self, current: String, available: bool) -> bool {
        self.seat.restore(&current, available)
    }

    /// Consume a matching release before the host callback.
    #[func]
    fn allows_key(&mut self, code: i64, pressed: bool) -> bool {
        self.seat.allows_key(code, pressed)
    }

    /// Track only successful presses. A repeated key has one outstanding release.
    #[func]
    fn pressed(&mut self, code: i64) {
        if self.keyboard() {
            self.seat.keys.insert(code);
        }
    }

    /// A synthetic desktop command must temporarily release forwarded modifiers.
    #[func]
    fn key_down(&self, code: i64) -> bool {
        self.seat.keys.contains(&code)
    }

    /// Programmatic actions wait while the player has an outstanding key press.
    #[func]
    fn any_key(&self) -> bool {
        !self.seat.keys.is_empty()
    }

    /// Native button bits shared with the secondary-output seat.
    #[func]
    fn held(&self) -> i64 {
        self.seat.capture.map_or(0, Capture::mask)
    }

    /// Return the last valid client coordinate to continue a drag outside the frame.
    #[func]
    fn pixel(&self) -> Vector2i {
        self.seat.pixel
    }

    /// Use the scene's one hit test, keeping the frequent motion path free of dictionaries.
    #[func]
    #[expect(
        clippy::too_many_arguments,
        reason = "Typed event fields cross the extension boundary once without an allocated Variant dictionary"
    )]
    fn pointer(&self, selected: i64, hit: i64, pixel: Vector2i, button: MouseButton, pressed: bool, live: bool, unbounded: bool) -> Route {
        let Some(slot) = Slot::new(selected) else { return Route::Ignore };
        self.seat.route(&Pointer {
            slot,
            hit: Slot::new(hit),
            pixel,
            button,
            pressed,
            live,
            unbounded,
        })
    }

    /// Apply the dispatch result and return the button mask for camera and panel capture.
    #[func]
    fn delivered(&mut self, number: i64, button: MouseButton, pressed: bool, sent: bool, point: Vector2, pixel: Vector2i) -> i64 {
        if let Some(slot) = Slot::new(number) {
            self.seat.delivered(slot, button, pressed, sent, point, pixel);
        }
        self.held()
    }

    /// Refuse a move request after a focus change or during a button chord.
    #[func]
    fn movable(&self, number: i64) -> bool {
        Slot::new(number).is_some_and(|slot| self.seat.movable(slot))
    }

    /// Transfer a released press to the title drag, keeping the original pointer offset.
    #[func]
    fn take_move(&mut self, number: i64) -> VarDictionary {
        if self.movable(number)
            && let Some(grab) = self.seat.capture.take()
        {
            return vdict! { "press" => grab.press, "point" => self.seat.point };
        }
        VarDictionary::new()
    }
}
