//! Screen placement in metres. An avatar's heading, independent of the
//! orbit camera, anchors a row of one central screen and up to two wings.

use std::f64::consts::PI;

use godot::builtin::{Basis, RealConv, Transform3D, Vector2, Vector3, real};

use crate::surface::{MAX_SCALE, MIN_SCALE, PIXELS_PER_METRE, RIM, SIZE, limited_scale};

/// Open space between neighbouring bezels in metres.
const GAP: f64 = 0.28;
/// Downward pitch of the central panel in radians.
const TILT: f64 = 0.21;
/// Desired radius in metres before limiting the hinge angle.
const RADIUS: f64 = 10.0;
/// Height above the avatar's feet reserved for their head and cap.
const CLEARANCE: f64 = 1.82;

/// Screen pose reference shared across all rows in one arrangement.
pub(super) struct Avatar {
    /// World position at floor level.
    feet: Vector3,
    /// Local +Z points back toward the avatar.
    pub(super) facing: Basis,
}

/// Godot angles are doubles until constructing a single-precision basis.
fn yaw(angle: f64) -> Basis {
    Basis::from_axis_angle(Vector3::UP, real::from_f64(angle))
}

/// Local horizontal axis tips the face toward the player.
fn pitch() -> Basis {
    Basis::from_axis_angle(Vector3::RIGHT, real::from_f64(TILT))
}

impl Avatar {
    /// The player's forward axis is opposite the normal on a screen.
    pub(super) fn new(feet: Vector3, heading: f64) -> Self {
        Self {
            feet,
            facing: yaw(heading + PI),
        }
    }

    /// Reserve headroom even when the tallest panel is on one of the sides.
    fn center(&self, height: f64, row: f64, scale: real) -> Transform3D {
        let axes = (self.facing * pitch()).scaled(Vector3::ONE * scale);
        let base = self.feet + Vector3::UP * real::from_f64(CLEARANCE + row);
        let depth = 1.96_f64.max(1.35 + TILT.sin() * height * 0.5);
        let center = base - self.facing.col_c() * real::from_f64(depth) + Vector3::UP * real::from_f64(TILT.cos() * height * 0.5);
        Transform3D::new(axes, center)
    }

    /// A new capture has the stock aperture until its first client buffer.
    pub(super) fn initial(&self, index: i32) -> Transform3D {
        let panel = Panel::new(SIZE, 1.0);
        let height = f64::from(panel.extent.y);
        let center = self.center(height, f64::from(index.div_euclid(3)) * (height + GAP), panel.scale);
        match index.rem_euclid(3) {
            0 => center,
            1 => panel.wing(center, panel, -1.0),
            _ => panel.wing(center, panel, 1.0),
        }
    }

    /// Place a single selected client without moving its neighbours.
    pub(super) fn bring(&self, panel: Panel) -> Transform3D {
        self.center(f64::from(panel.extent.y), 0.0, panel.scale)
    }

    /// Stack each row above the tallest preceding case, preserving the caller's order.
    pub(super) fn arrange(&self, panels: &[Panel]) -> Vec<Transform3D> {
        let mut poses = Vec::with_capacity(panels.len());
        let mut row = 0.0;
        for group in panels.chunks(3) {
            let middle = group[0];
            let height = group.iter().map(|panel| f64::from(panel.extent.y)).fold(0.0, f64::max);
            let center = self.center(height, row, middle.scale);
            poses.push(center);
            for (panel, side) in group[1..].iter().zip([-1.0, 1.0]) {
                poses.push(middle.wing(center, *panel, side));
            }
            row += height * TILT.cos() + GAP;
        }
        poses
    }
}

/// A physical case, including the bezel and uniform scale.
#[derive(Clone, Copy)]
pub(super) struct Panel {
    /// Scaled outer width and height in metres.
    extent: Vector2,
    /// Uniform basis scale retained on placement.
    scale: real,
}

impl Panel {
    /// Include both sides of the rim before scaling.
    pub(super) fn new(aperture: Vector2, scale: real) -> Self {
        Self {
            extent: (aperture + Vector2::ONE * RIM * 2.0) * scale,
            scale,
        }
    }

    /// A fresh flat view provides logical pixels. Previously positioned panels keep their own scale.
    pub(super) fn fitted(aperture: Vector2, scale: real, flat: Vector2, placed: bool) -> Self {
        let scale = if placed || flat == Vector2::ZERO || !flat.is_finite() || aperture.x <= 0.0 || aperture.y <= 0.0 {
            scale
        } else {
            let ratio = flat / aperture;
            (ratio.x.min(ratio.y) / PIXELS_PER_METRE).clamp(MIN_SCALE, MAX_SCALE)
        };
        Self::new(aperture, scale)
    }

    /// Hinge adjacent cases at their inner edges. Very wide panels must still
    /// have their centers in front of the player. Pitch adds corner clearance.
    fn wing(self, pose: Transform3D, next: Self, side: real) -> Transform3D {
        let axes = pose.basis.orthonormalized();
        let width = f64::from(self.extent.x);
        let neighbour = f64::from(next.extent.x);
        let angle = ((width * 0.5 / RADIUS).atan() + (neighbour * 0.5 / RADIUS).atan()).clamp(0.23, 0.46);
        let angle = angle.min((2.86 / (neighbour + GAP)).min(1.0).asin());
        let turned = yaw(-f64::from(side) * angle) * axes;
        let gap = GAP + f64::from(self.extent.y.min(next.extent.y)) * f64::from(axes.col_c().y.abs()) * (angle * 0.5).tan();
        let offset = (axes.col_a() * real::from_f64(width + gap) + turned.col_a() * real::from_f64(neighbour + gap)) * (0.5 * side);
        Transform3D::new(turned.scaled(Vector3::ONE * next.scale), pose.origin + offset)
    }

    /// Vertical additions keep the original heading. Horizontal additions turn inward.
    pub(super) fn beside(self, mut pose: Transform3D, direction: Vector2) -> Transform3D {
        if direction.x != 0.0 {
            return self.wing(pose, self, direction.x);
        }
        pose.origin -= Vector3::UP * direction.y * real::from_f64(f64::from(self.extent.y) * TILT.cos() + GAP);
        pose
    }
}

/// Reorient only the basis. The assigned screen stays at its current center and scale.
pub(super) fn face(toward: Vector3, scale: Vector3) -> Basis {
    let heading = f64::from(toward.x).atan2(f64::from(toward.z));
    (yaw(heading) * pitch()).scaled(scale)
}

/// The rectangular frame's half-extents in its own plane.
fn half_case(aperture: Vector2) -> Vector2 {
    aperture * 0.5 + Vector2::ONE * RIM
}

/// Lift a rotated or banked lower corner clear of the avatar's cap.
pub(super) fn clear_cap(feet: real, aperture: Vector2, mut pose: Transform3D) -> Transform3D {
    let half = half_case(aperture);
    let rise = f64::from(pose.basis.col_a().y.abs()) * f64::from(half.x) + f64::from(pose.basis.col_b().y.abs()) * f64::from(half.y);
    pose.origin.y = pose.origin.y.max(real::from_f64(f64::from(feet) + CLEARANCE + rise));
    pose
}

/// The toolbar and wheel scale the original case by ten percent per step.
pub(super) fn resize(feet: real, aperture: Vector2, mut pose: Transform3D, original: f64, stretched: bool, steps: f64) -> Transform3D {
    let size = limited_scale(stretched.then_some(aperture), original, 1.1_f64.powf(steps));
    pose.basis = pose.basis.orthonormalized().scaled(Vector3::ONE * real::from_f64(size));
    clear_cap(feet, aperture, pose)
}

/// A visible screen that can block the proposed placement.
#[derive(Clone, Copy)]
pub(super) struct Obstacle {
    /// Physical opening in unscaled local coordinates.
    pub(super) aperture: Vector2,
    /// Current physical transform, independent of any foreground projection.
    pub(super) pose: Transform3D,
}

/// Project each other case onto the candidate's axes. A separate depth band
/// permits stacked rows or panels that overlap only in the camera's image.
pub(super) fn has_room(pose: Transform3D, aperture: Vector2, obstacles: &[Obstacle]) -> bool {
    if !pose.is_finite() || pose.basis.determinant().abs() <= real::EPSILON {
        return false;
    }
    let inverse = pose.affine_inverse();
    let size = half_case(aperture);
    obstacles.iter().all(|other| {
        let relative = inverse * other.pose;
        let half = half_case(other.aperture);
        let extent = relative.basis.col_a().abs() * half.x + relative.basis.col_b().abs() * half.y;
        let offset = relative.origin.abs();
        f64::from(offset.z) > f64::from(extent.z) + 0.1 || offset.x >= size.x + extent.x || offset.y >= size.y + extent.y
    })
}
