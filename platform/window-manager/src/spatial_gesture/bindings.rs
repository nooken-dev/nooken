//! Godot supplies camera samples and applies accepted world transforms.
//! Capture never retains a scene object, a mutable dictionary, or a camera.

use godot::builtin::{
    PackedVector2Array, PackedVector3Array, RealConv, Rect2, Transform3D, VarDictionary, Variant, Vector2, Vector3, real,
};
use godot::global::MouseButton;
use godot::meta::ToGodot;
use godot::prelude::{GodotClass, godot_api};

use super::{ButtonAction, Capture, Completion, Operation, Press, Ray, Sensitivity, Slot, Turn, geometry};

impl Press {
    /// Decode the one-time probes together before accepting the press.
    fn read(number: i64, point: Vector2, probes: &VarDictionary) -> Option<Self> {
        Some(Self {
            slot: Slot::new(number)?,
            point,
            pose: probes.get("pose")?.try_to().ok()?,
            camera: probes.get("camera")?.try_to().ok()?,
            ray: Ray {
                origin: probes.get("origin")?.try_to().ok()?,
                direction: probes.get("direction")?.try_to().ok()?,
            },
            distance: probes.get("distance")?.try_to().ok()?,
            edge: probes.get("edge")?.try_to().ok()?,
            aperture: probes.get("aperture")?.try_to().ok()?,
        })
    }
}

/// A walking or editor gesture exists only for the duration of a captured press.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct LandsideSpatialGesture {
    /// Consumed before the adapter can reenter a panel, picker or editor callback.
    capture: Option<Capture>,
    /// The current settings are loaded on press and refreshed on configuration changes.
    rates: Sensitivity,
    /// Multiplier per wheel step along the camera axis.
    depth_step: f64,
}

#[godot_api]
impl LandsideSpatialGesture {
    /// Apply one depth update.
    #[constant]
    const UPDATE: i64 = ButtonAction::Update as i64;

    /// Commit the displayed pose.
    #[constant]
    const FINISH: i64 = ButtonAction::Finish as i64;

    /// Apply the last pointer sample and then commit.
    #[constant]
    const UPDATE_AND_FINISH: i64 = ButtonAction::UpdateAndFinish as i64;

    /// Open the tapped panel.
    #[constant]
    const OPEN: i64 = Completion::Open as i64;

    /// Show the window picker.
    #[constant]
    const PICK: i64 = Completion::Pick as i64;

    /// Keep the change inside the active editor transaction.
    #[constant]
    const PLACE: i64 = Completion::Place as i64;

    /// Refit the edited screen after a resize.
    #[constant]
    const FIT: i64 = Completion::Fit as i64;

    /// Save a placement outside the editor.
    #[constant]
    const SAVE: i64 = Completion::Save as i64;

    /// Apply a complete settings snapshot without looking up the configuration on each event.
    #[func]
    fn preferences(&mut self, threshold: f64, turn: f64, tilt: f64, depth_step: f64) {
        if [threshold, turn, tilt, depth_step]
            .into_iter()
            .all(|value| value.is_finite() && value > 0.0)
        {
            self.rates = Sensitivity { threshold, turn, tilt };
            self.depth_step = depth_step;
        }
    }

    /// Acquire one owner and its initial pose.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot passes the dictionary handle by value")]
    fn begin(&mut self, number: i64, button: MouseButton, point: Vector2, shift: bool, probes: VarDictionary) -> bool {
        if self.capture.is_some() {
            return false;
        }
        self.capture = Press::read(number, point, &probes).and_then(|press| press.capture(button, shift));
        self.capture.is_some()
    }

    /// Test the original screen for disappearance or hiding before routing each event.
    #[func]
    fn slot(&self) -> i64 {
        self.capture.as_ref().map_or(-1, |capture| capture.slot.number())
    }

    /// Always release capture, including when the original screen is already gone.
    #[func]
    fn cancel(&mut self) -> Transform3D {
        self.capture.take().map_or(Transform3D::IDENTITY, |capture| capture.original)
    }

    /// Route the wheel and the owning release without consuming another pointer sample.
    #[func]
    fn button(&mut self, button: MouseButton, pressed: bool, at: Vector2, factor: f64) -> i64 {
        self.capture.as_mut().map_or(ButtonAction::Consume, |capture| {
            capture.button(button, pressed, at, factor, self.depth_step)
        }) as i64
    }

    /// Commit based on the actual pose, after camera and editor constraints.
    #[func]
    fn finish(&mut self, actual: Transform3D, editing: bool) -> i64 {
        self.capture
            .take()
            .map_or(Completion::Select, |capture| capture.finish(actual, editing)) as i64
    }

    /// Keep raw rotation deltas but clamp the camera's sample point inside the viewport.
    #[func]
    fn sample(&mut self, at: Vector2, motion: bool, shift: bool, viewport: Vector2) -> Variant {
        if self
            .capture
            .as_mut()
            .is_some_and(|capture| capture.sample(at, motion, shift, self.rates))
        {
            at.clamp(Vector2::ZERO, viewport.coord_max(Vector2::ZERO)).to_variant()
        } else {
            Variant::nil()
        }
    }

    /// Current highlight. Both center dragging and turning clear the active grips.
    #[func]
    fn edge(&self) -> Vector2 {
        self.capture.as_ref().map_or(Vector2::ZERO, Capture::edge)
    }

    /// A short secondary click has no angle label.
    #[func]
    fn turning(&self) -> bool {
        self.capture
            .as_ref()
            .is_some_and(|capture| capture.dragging && capture.turn().is_some())
    }

    /// Select the label, Shift hint and icon for the active axis.
    #[func]
    fn tilting(&self) -> bool {
        self.capture.as_ref().and_then(Capture::turn).is_some_and(|turn| turn.tilting)
    }

    /// Signed, rounded degrees in the active axis.
    #[func]
    fn degrees(&self) -> f64 {
        self.capture.as_ref().and_then(Capture::turn).map_or(0.0, Turn::degrees)
    }

    /// Forward depth of the grabbed point, suitable for `Camera3D.project_position`.
    #[func]
    fn depth(&self) -> f64 {
        match self.capture.as_ref().map(|capture| &capture.operation) {
            Some(Operation::Move { depth, .. }) => *depth,
            _ => 0.0,
        }
    }

    /// Use the camera-projected grab point only for translation.
    #[func]
    fn pose(&self, projected: Vector3) -> Transform3D {
        let Some(capture) = &self.capture else {
            return Transform3D::IDENTITY;
        };
        match &capture.operation {
            Operation::Turn(turn) => turn.pose(capture.original),
            Operation::Move { offset, .. } => Transform3D::new(capture.original.basis, projected + *offset),
            Operation::Resize(_) => capture.original,
        }
    }

    /// Resize limits can change if the client changes aspect during a gesture.
    #[func]
    fn resize(&self, origin: Vector3, direction: Vector3, aperture: Vector2, stretched: bool) -> Variant {
        let Some(Capture {
            original,
            operation: Operation::Resize(resize),
            ..
        }) = &self.capture
        else {
            return Variant::nil();
        };
        resize
            .pose(*original, Ray { origin, direction }, stretched.then_some(aperture))
            .map_or_else(Variant::nil, |pose| pose.to_variant())
    }

    /// Current world-space grip positions, in drawing order.
    #[func]
    fn corners(pose: Transform3D, aperture: Vector2) -> PackedVector3Array {
        geometry::corners(pose, aperture).into()
    }

    /// Pick a grip from the current camera projection.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot passes the packed array handle by value")]
    fn edge_at(points: PackedVector2Array, at: Vector2, handle: real) -> Vector2 {
        geometry::edge_at(points.as_slice(), at, handle)
    }

    /// Shift-wheel depth adjustment outside a captured pointer drag.
    #[func]
    fn depth_step(center: Vector3, eye: Vector3, closer: bool) -> Vector3 {
        geometry::depth_step(center, eye, closer)
    }

    /// Pixel position to reproject at the current center depth.
    #[func]
    fn nudge(center: Vector2, direction: Vector2, distance: f64, viewport: Rect2) -> Vector2 {
        geometry::nudge(center, direction, real::from_f64(distance), viewport)
    }

    /// Both input paths use the same physical limits.
    #[func]
    fn placement(pose: Transform3D, aperture: Vector2, camera: Transform3D, near: f64, altitude: f64) -> Variant {
        geometry::place(pose, aperture, camera, near, altitude).map_or_else(Variant::nil, |accepted| accepted.to_variant())
    }
}
