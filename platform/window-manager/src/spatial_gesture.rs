//! Pointer capture for physical windows viewed through the headset.
//!
//! Each press owns one window and one button through release or cancellation.
//! All poses are derived from the press, so a rejected move cannot shift the
//! grab point and a later cancellation can restore the original transform.

mod bindings;
mod geometry;

#[cfg(test)]
mod tests;

use godot::builtin::math::ApproxEq;
use godot::builtin::{Basis, EulerOrder, RealConv, Transform3D, Vector2, Vector3, real};
use godot::global::MouseButton;

use super::geometry::Slot;
use super::surface::{MAX_TILT, invertible, upright_angles, valid_size};
use geometry::{Ray, Resize};

/// Effects that require a camera probe or an explicit release from the scene.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(i64)]
enum ButtonAction {
    /// Keep capture without applying an unrelated button.
    Consume,
    /// A vertical wheel step changed the grab depth.
    Update,
    /// The last displayed pose is already current.
    Finish,
    /// A coalesced release carries a final, previously unseen position.
    UpdateAndFinish,
}

/// The scene may select the owner on any completed gesture.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(i64)]
enum Completion {
    /// An editor tap or a drag that never changed the pose.
    Select,
    /// Open a panel after a primary tap while walking.
    Open,
    /// A secondary tap opens the window chooser.
    Pick,
    /// Mark the manual placement, letting the editor own persistence until Done.
    Place,
    /// After an editor resize, also bring the panel back inside the editor.
    Fit,
    /// Commit a changed pose immediately while walking.
    Save,
}

/// Live preferences in canvas pixels and degrees per pixel. Keep double precision
/// until writing a world-space angle to avoid changing half-degree label rounding.
#[derive(Clone, Copy, Default)]
struct Sensitivity {
    /// Minimum pointer travel before a tap becomes a drag.
    threshold: f64,
    /// Horizontal yaw speed.
    turn: f64,
    /// Vertical pitch speed.
    tilt: f64,
}

/// Angular displacement is accumulated only along the currently active axis.
struct Turn {
    /// Current upright angles, including unwrapped yaw for the feedback label.
    angles: Vector3,
    /// A horizontal turn reports relative degrees.
    initial_yaw: real,
    /// A pitch adjustment reports absolute degrees relative to level.
    tilting: bool,
}

impl Turn {
    /// Drop roll from legacy placements without changing their position or scale.
    fn new(basis: Basis, tilting: bool) -> Self {
        let angles = upright_angles(basis);
        Self {
            angles,
            initial_yaw: angles.y,
            tilting,
        }
    }

    /// Integrate raw screen deltas, including movement beyond the viewport.
    fn advance(&mut self, delta: Vector2, rates: Sensitivity) {
        if self.tilting {
            let pitch = f64::from(self.angles.x) + f64::from(delta.y) * rates.tilt.to_radians();
            self.angles.x = real::from_f64(pitch).clamp(-MAX_TILT, MAX_TILT);
        } else {
            let yaw = f64::from(self.angles.y) + f64::from(delta.x) * rates.turn.to_radians();
            self.angles.y = real::from_f64(yaw);
        }
    }

    /// Godot's default Euler order turns about world up before applying local pitch.
    fn pose(&self, original: Transform3D) -> Transform3D {
        let basis = Basis::from_euler(EulerOrder::YXZ, self.angles) * Basis::from_scale(original.basis.get_scale());
        Transform3D::new(basis, original.origin)
    }

    /// Report the signed amount before the UI picks its direction and units.
    fn degrees(&self) -> f64 {
        let radians = if self.tilting {
            f64::from(self.angles.x)
        } else {
            f64::from(self.angles.y) - f64::from(self.initial_yaw)
        };
        radians.to_degrees().round()
    }
}

/// Only center drags own depth. A failed edge projection falls back to a center drag.
enum Operation {
    /// Preserve the world-space offset from the originally grabbed point.
    Move {
        /// Difference between the screen center and the hit on its surface.
        offset: Vector3,
        /// Distance along the camera's forward axis, in metres.
        depth: f64,
    },
    /// Uniform scaling about the opposite grip.
    Resize(Resize),
    /// Secondary-button turn or tilt.
    Turn(Turn),
}

/// Initial scene probes, all taken before moving or rotating the screen.
struct Press {
    /// The capture owner.
    slot: Slot,
    /// Raw pointer position in viewport pixels.
    point: Vector2,
    /// Original full world transform, including scale.
    pose: Transform3D,
    /// Camera transform used for the initial forward depth.
    camera: Transform3D,
    /// Camera ray at the press.
    ray: Ray,
    /// Distance along the ray supplied by the surface hit test.
    distance: real,
    /// Local grip, or zero for a hit inside the panel.
    edge: Vector2,
    /// Physical size of the screen opening in metres.
    aperture: Vector2,
}

impl Press {
    /// A resize uses the original plane even when the hit lay on the bezel.
    fn primary(&self) -> Operation {
        if let Some(resize) = Resize::new(self.pose, self.aperture, self.edge, self.ray) {
            return Operation::Resize(resize);
        }
        let grab = self.ray.origin + self.ray.direction * self.distance;
        let depth = -(self.camera.affine_inverse() * grab).z;
        Operation::Move {
            offset: self.pose.origin - grab,
            depth: f64::from(depth),
        }
    }

    /// Only left and right presses on an existing plane can acquire capture.
    fn capture(self, button: MouseButton, shift: bool) -> Option<Capture> {
        if !self.point.is_finite() || !invertible(self.pose) || !invertible(self.camera) || !valid_size(self.aperture) {
            return None;
        }
        let operation = match button {
            MouseButton::LEFT if self.distance.is_finite() && self.distance >= 0.0 && self.ray.valid() => self.primary(),
            MouseButton::RIGHT => Operation::Turn(Turn::new(self.pose.basis, shift)),
            _ => return None,
        };
        Some(Capture {
            slot: self.slot,
            original: self.pose,
            start: self.point,
            last: self.point,
            dragging: false,
            operation,
        })
    }
}

/// One press, retained even if the pointer or the screen moves outside the original hit.
struct Capture {
    /// The owner is stable through all subsequent hit tests.
    slot: Slot,
    /// Escape and interruption restore exactly this pose.
    original: Transform3D,
    /// Threshold and first delta are always relative to the initial press.
    start: Vector2,
    /// Raw last sample, used to avoid applying the final delta twice.
    last: Vector2,
    /// A scroll counts as a drag even when the pointer stays still.
    dragging: bool,
    /// The press selects one mode for the entire gesture.
    operation: Operation,
}

impl Capture {
    /// A secondary click is always a turn candidate, even on a grip.
    fn turn(&self) -> Option<&Turn> {
        match &self.operation {
            Operation::Turn(turn) => Some(turn),
            _ => None,
        }
    }

    /// Keep highlighting the captured edge until release.
    fn edge(&self) -> Vector2 {
        match &self.operation {
            Operation::Resize(resize) => resize.edge,
            _ => Vector2::ZERO,
        }
    }

    /// Consume other buttons while captured. Only the original release can commit.
    fn button(&mut self, button: MouseButton, pressed: bool, at: Vector2, factor: f64, step: f64) -> ButtonAction {
        if !pressed {
            let owner = if self.turn().is_some() {
                MouseButton::RIGHT
            } else {
                MouseButton::LEFT
            };
            return if button != owner {
                ButtonAction::Consume
            } else if at == self.last {
                ButtonAction::Finish
            } else {
                ButtonAction::UpdateAndFinish
            };
        }
        let Operation::Move { depth, .. } = &mut self.operation else {
            return ButtonAction::Consume;
        };
        let steps = match button {
            MouseButton::WHEEL_UP => -factor,
            MouseButton::WHEEL_DOWN => factor,
            _ => return ButtonAction::Consume,
        };
        if !step.is_finite() || step <= 0.0 || !steps.is_finite() {
            return ButtonAction::Consume;
        }
        *depth = (*depth * step.powf(steps)).clamp(0.7, 60.0);
        self.dragging = true;
        ButtonAction::Update
    }

    /// Changing Shift between motion and release must not switch the final axis.
    fn sample(&mut self, at: Vector2, motion: bool, shift: bool, rates: Sensitivity) -> bool {
        if !at.is_finite() {
            return false;
        }
        let previous = if self.dragging { self.last } else { self.start };
        self.last = at;
        if !self.dragging && f64::from(at.distance_to(self.start)) < rates.threshold {
            return false;
        }
        self.dragging = true;
        if let Operation::Turn(turn) = &mut self.operation {
            if motion || previous == self.start {
                turn.tilting = shift;
            }
            turn.advance(at - previous, rates);
        }
        true
    }

    /// A rejected or fully reversed drag never opens an app or replaces an automatic placement.
    fn finish(self, actual: Transform3D, editing: bool) -> Completion {
        match (self.dragging, editing) {
            (false, true) => Completion::Select,
            (false, false) if self.turn().is_some() => Completion::Pick,
            (false, false) => Completion::Open,
            (true, _) if self.original.approx_eq(&actual) => Completion::Select,
            (true, false) => Completion::Save,
            (true, true) if self.edge() != Vector2::ZERO => Completion::Fit,
            (true, true) => Completion::Place,
        }
    }
}
