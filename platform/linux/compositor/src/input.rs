//! Translate host events to the single Smithay seat owned by a private display.

mod target;
pub(crate) use target::Target;

use smithay::{
    backend::input::{Axis, AxisSource, ButtonState, InputTime, KeyState, Keycode},
    input::{
        Seat, SeatHandler, SeatState,
        keyboard::FilterResult,
        pointer::{AxisFrame, ButtonEvent, CursorImageStatus, MotionEvent},
    },
    reexports::wayland_server::{Resource, protocol::wl_surface::WlSurface},
    utils::{Logical, Point, SERIAL_COUNTER},
    wayland::{pointer_constraints::PointerConstraintsHandler, selection::data_device::set_data_device_focus},
};
use std::{collections::BTreeSet, time::Instant};

use crate::{cursor::PointerImages, drag::Drag, shell::Shell, windows::ViewId};

/// Linux `BTN_LEFT`. Only a sole left-button grab can move a host frame.
const LEFT: u32 = 0x110;

/// Keyboard/button latches and image ownership belong to the seat, never the outer desktop.
#[derive(Default)]
pub(super) struct Input {
    /// Evdev codes sent to the client that still need a release.
    keys: BTreeSet<u32>,
    /// All buttons are released when the host hands focus to another view.
    buttons: BTreeSet<u32>,
    /// Client cursor and independently changing drag icon.
    pub(super) images: PointerImages,
    /// A local drag and its outstanding island transfer, if any.
    pub(super) drag: Drag,
}

impl Input {
    /// A move request cannot take a drag that was already claimed by data transfer.
    pub(super) fn exclusive_left(&self) -> bool {
        self.buttons.len() == 1 && self.buttons.contains(&LEFT) && !self.drag.active()
    }

    /// Cursor and drag buffers do not dirty the application canvas.
    pub(super) fn image_committed(&mut self, surface: &WlSurface) {
        self.images.commit(surface);
    }

    /// Forget the client buffer as soon as its protocol resource dies.
    pub(super) fn image_destroyed(&mut self, surface: &WlSurface) {
        self.images.destroy(surface);
    }
}

impl SeatHandler for Shell {
    type KeyboardFocus = Target;
    type PointerFocus = WlSurface;
    type TouchFocus = WlSurface;

    fn seat_state(&mut self) -> &mut SeatState<Self> {
        &mut self.seats
    }

    fn cursor_image(&mut self, _seat: &Seat<Self>, image: CursorImageStatus) {
        self.input.images.set_cursor(image);
    }

    fn focus_changed(&mut self, seat: &Seat<Self>, focused: Option<&Target>) {
        let client = focused.and_then(|target| self.display.get_client(target.surface.id()).ok());
        set_data_device_focus(&self.display, seat, client);
    }
}

impl PointerConstraintsHandler for Shell {}

impl smithay::input::tablet::TabletSeatHandler for Shell {
    type ToolFocus = WlSurface;
}

impl Shell {
    /// Reconcile keyboard focus with newly mapped, raised or destroyed toplevels.
    pub(super) fn sync_focus(&mut self) {
        self.views.activate();
        if let Some(keyboard) = self.seat.get_keyboard() {
            let target = self
                .views
                .active
                .and_then(|identifier| self.views.get(identifier))
                .and_then(crate::windows::View::top)
                .and_then(Target::for_window);
            if keyboard.current_focus() != target {
                #[cfg(feature = "xwayland")]
                self.raise_active();
                keyboard.set_focus(self, target, SERIAL_COUNTER.next_serial());
                #[cfg(feature = "xwayland")]
                self.confirm_x11_focus();
            }
        }
    }

    /// Release held input before changing the active view to prevent stuck keys and pointer grabs.
    pub(super) fn focus(&mut self, identifier: ViewId, active: bool) {
        if active == (self.views.active == Some(identifier)) || self.views.get(identifier).is_none() {
            return;
        }
        if let Some(previous) = self.views.active {
            if let Some(view) = self.views.get_mut(previous) {
                view.typing.cancel();
            }
            while let Some(code) = self.input.keys.last().copied() {
                self.key(previous, code, false);
            }
            while let Some(code) = self.input.buttons.last().copied() {
                self.button(previous, code, false);
            }
            self.leave(previous);
        }
        self.views.active = active.then_some(identifier);
        self.sync_focus();
    }

    /// Route hover without implicitly granting keyboard or button focus.
    pub(super) fn hover(&mut self, identifier: ViewId, point: Point<f64, Logical>) {
        if !point.x.is_finite() || !point.y.is_finite() {
            return;
        }
        let Some(view) = self.views.get(identifier).filter(|view| view.main().is_some()) else {
            return;
        };
        let Some(pointer) = self.seat.get_pointer() else { return };
        let focus = view.under(point);
        self.views.hover = Some(identifier);
        let event = MotionEvent {
            location: point,
            serial: SERIAL_COUNTER.next_serial(),
            time: InputTime::now(),
        };
        pointer.motion(self, focus, &event);
        pointer.frame(self);
    }

    /// Retain the original press target while a selection or window drag is in progress.
    pub(super) fn leave(&mut self, identifier: ViewId) {
        if self.views.hover != Some(identifier) {
            return;
        }
        self.views.hover = None;
        if self.input.buttons.is_empty() {
            self.clear_pointer_target();
        }
    }

    /// Explicitly withdraw a pointer or drag offer from its last destination.
    pub(super) fn clear_pointer_target(&mut self) {
        let Some(pointer) = self.seat.get_pointer() else { return };
        let event = MotionEvent {
            location: pointer.current_location(),
            serial: SERIAL_COUNTER.next_serial(),
            time: InputTime::now(),
        };
        pointer.motion(self, None, &event);
        pointer.frame(self);
        if !self.input.drag.active() {
            self.input.images.set_cursor(CursorImageStatus::default_named());
        }
    }

    /// Forward one real transition, ignoring button codes outside the evdev mouse range.
    pub(super) fn button(&mut self, identifier: ViewId, code: u32, down: bool) {
        if self.views.active != Some(identifier)
            || !(LEFT..0x120).contains(&code)
            || (down && self.views.hover != Some(identifier) && self.input.buttons.is_empty())
        {
            return;
        }
        let Some(pointer) = self.seat.get_pointer() else { return };
        if !transition(&mut self.input.buttons, code, down) {
            return;
        }
        if !down
            && code == LEFT
            && let Some(view) = self.views.get_mut(identifier)
        {
            view.requests.moving = false;
        }
        let state = if down { ButtonState::Pressed } else { ButtonState::Released };
        pointer.button(
            self,
            &ButtonEvent {
                button: code,
                state,
                serial: SERIAL_COUNTER.next_serial(),
                time: InputTime::now(),
            },
        );
        pointer.frame(self);
    }

    /// Deliver wheel detents or continuous touchpad travel, including a finger-lift frame.
    pub(super) fn scroll(&mut self, identifier: ViewId, horizontal: f64, vertical: f64, finger: bool) {
        if self.views.active != Some(identifier) || self.views.hover != Some(identifier) {
            return;
        }
        let Some(pointer) = self.seat.get_pointer() else { return };
        let source = if finger { AxisSource::Finger } else { AxisSource::Wheel };
        let mut frame = AxisFrame::new(InputTime::now()).source(source);
        if finger && horizontal == 0.0 && vertical == 0.0 {
            frame = frame.stop(Axis::Horizontal).stop(Axis::Vertical);
        } else {
            for (axis, travel) in [(Axis::Horizontal, horizontal), (Axis::Vertical, vertical)] {
                if !travel.is_finite() || travel == 0.0 || travel.abs() > 10_000.0 {
                    continue;
                }
                frame = frame.value(axis, travel);
                if !finger {
                    frame = frame.v120(axis, wheel_units(travel));
                }
            }
        }
        pointer.axis(self, frame);
        pointer.frame(self);
    }

    /// Advertise Num Lock without injecting a synthetic key into the client.
    pub(super) fn num_lock(&mut self, identifier: ViewId, enabled: bool) {
        if self.views.active == Some(identifier)
            && let Some(keyboard) = self.seat.get_keyboard()
        {
            let mut modifiers = keyboard.modifier_state();
            if modifiers.num_lock != enabled {
                modifiers.num_lock = enabled;
                keyboard.set_modifier_state(modifiers);
                keyboard.advertise_modifier_state(self);
            }
        }
    }

    /// Wayland clients generate repeats. The host sends only physical state changes.
    pub(super) fn key(&mut self, identifier: ViewId, code: u32, down: bool) {
        if self.views.active != Some(identifier) || !(1..=0x2ff).contains(&code) {
            return;
        }
        let Some(keyboard) = self.seat.get_keyboard() else { return };
        if !transition(&mut self.input.keys, code, down) {
            return;
        }
        let state = if down { KeyState::Pressed } else { KeyState::Released };
        let serial = SERIAL_COUNTER.next_serial();
        let copying = if down && matches!(code, 45 | 46 | 110) {
            keyboard
                .current_focus()
                .and_then(|target| target.surface.client())
                .map(|client| client.id())
        } else {
            None
        };
        keyboard.input::<(), _>(
            self,
            Keycode::from(code + 8),
            state,
            serial,
            InputTime::now(),
            |shell, modifiers, symbol| {
                if modifiers.ctrl
                    && let Some(client) = copying
                {
                    shell.clipboard.shortcut(client, serial);
                }
                if down
                    && !modifiers.ctrl
                    && !modifiers.alt
                    && !modifiers.logo
                    && (matches!(code, 14 | 111) || symbol.modified_sym().key_char().is_some_and(|character| !character.is_control()))
                    && let Some(view) = shell.views.get_mut(identifier)
                    && view.frames.current().is_some()
                {
                    view.typing.arm(Instant::now());
                }
                FilterResult::Forward
            },
        );
    }
}

/// One 15-pixel wheel notch corresponds to 120 high-resolution units.
#[expect(
    clippy::cast_possible_truncation,
    reason = "travel is range-checked to 10000 pixels before rounding to protocol integers"
)]
fn wheel_units(travel: f64) -> i32 {
    (travel * 8.0).round() as i32
}

/// Report only physical press and release edges, including synthesized release on focus loss.
fn transition(held: &mut BTreeSet<u32>, code: u32, down: bool) -> bool {
    if down { held.insert(code) } else { held.remove(&code) }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn repeats_and_stray_releases_do_not_cross_the_seat() {
        let mut held = BTreeSet::new();
        assert!(!transition(&mut held, 21, false));
        assert!(transition(&mut held, 21, true));
        assert!(!transition(&mut held, 21, true));
        assert!(transition(&mut held, 21, false));
        assert!(held.is_empty());
    }

    #[test]
    fn wheel_preserves_direction_and_partial_ticks() {
        assert_eq!(wheel_units(-15.0), -120);
        assert_eq!(wheel_units(3.75), 30);
    }
}
