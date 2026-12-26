//! Direct viewport panning and wheel routing. The scene applies commands after the model releases capture.

use godot::builtin::Vector2;
use godot::global::MouseButton;

use super::{Scrolling, Slot};

/// Hold the press anchor throughout the drag, including excursions beyond either end.
pub(super) struct Pan {
    /// Canvas position at capture, before conversion to physical pixels.
    origin: f64,
    /// Subpixel offset actually being displayed when the animation was interrupted.
    displayed: f64,
}

/// Event details after the platform's configured modifier aliases have been resolved.
#[derive(Clone, Copy)]
pub(super) struct Button {
    /// Physical mouse button or one of the four wheel directions.
    pub(super) index: MouseButton,
    /// False for releases, including Godot's synthetic release after each wheel tick.
    pub(super) pressed: bool,
    /// Configured window modifier, including the optional Ctrl+Alt alias.
    pub(super) modified: bool,
    /// Shift redirects both horizontal and vertical wheel events to the strip.
    pub(super) shifted: bool,
}

/// A scene action to execute outside the native object borrow.
#[derive(Debug, PartialEq)]
pub(super) enum Action {
    /// Let the focused application or another desktop control handle the event.
    Ignore,
    /// Capture suppressed an unrelated input, or there was no window to select.
    Consume,
    /// Interrupt the current animation without jumping to its destination.
    Capture,
    /// Focus a newly revealed window.
    Focus(Slot),
    /// Restore the current selection's full visibility after a partial pan.
    Reflow,
    /// An unmodified horizontal wheel scrolls the desktop only over empty space.
    Wheel {
        /// Only the press advances focus. Claim its release on the same terms.
        step: Option<Vector2>,
        /// The scene owns hit testing, including floating views and animated frames.
        background_only: bool,
    },
}

impl Button {
    /// Translate a wheel tick into a horizontal focus command.
    fn wheel(self) -> Action {
        let direction = match self.index {
            MouseButton::WHEEL_LEFT => Vector2::LEFT,
            MouseButton::WHEEL_RIGHT => Vector2::RIGHT,
            MouseButton::WHEEL_UP if self.shifted => Vector2::LEFT,
            MouseButton::WHEEL_DOWN if self.shifted => Vector2::RIGHT,
            _ => return Action::Ignore,
        };
        Action::Wheel {
            step: self.pressed.then_some(direction),
            background_only: !self.modified && !self.shifted,
        }
    }
}

impl Scrolling {
    /// Capture starts inside the viewport. A matching release can occur anywhere and with any modifiers.
    pub(super) fn button(&mut self, button: Button, point: Vector2, density: Vector2, displayed: f64, selected: Option<Slot>) -> Action {
        if self.pan.is_some() {
            if button.index != MouseButton::MIDDLE || button.pressed {
                return Action::Consume;
            }
            self.pan = None;
            return match self.nearest_visible(selected, &[]) {
                Some(slot) if Some(slot) != selected => Action::Focus(slot),
                Some(_) => Action::Reflow,
                None => Action::Consume,
            };
        }
        let Some(viewport) = &self.viewport else {
            return Action::Ignore;
        };
        if !viewport.clip.contains_point(point * density) {
            return Action::Ignore;
        }
        if button.index == MouseButton::MIDDLE && button.pressed && button.modified {
            self.pan = Some(Pan {
                origin: f64::from(point.x),
                displayed: viewport.clamp_offset(displayed),
            });
            return Action::Capture;
        }
        button.wheel()
    }

    /// Use the current horizontal pixel density and the original unrounded pointer anchor on every motion.
    pub(super) fn pan_to(&mut self, horizontal: f64, density: f64) -> f64 {
        if let (Some(pan), Some(viewport)) = (&self.pan, &self.viewport) {
            self.offset = viewport.clamp_offset(pan.displayed + (pan.origin - horizontal) * density);
        }
        self.offset
    }

    /// Release capture without changing focus. Return whether a reveal animation should run.
    pub(super) fn cancel_pan(&mut self, selected: Option<Slot>) -> bool {
        if self.pan.take().is_some()
            && let Some(target) = self.reveal(selected)
        {
            self.offset = target;
            return true;
        }
        false
    }
}
