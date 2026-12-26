//! Grips are hit-tested in viewport pixels. The drag itself stays on the original world plane.

use godot::builtin::{Plane, RealConv, Rect2, Transform3D, Vector2, Vector3, real};

use crate::surface::{RIM, invertible, limited_scale, valid_size};

/// Clockwise order from the screen's upper left, in local coordinates with positive Y up.
const CORNERS: [Vector2; 4] = [
    Vector2::new(-1.0, 1.0),
    Vector2::new(1.0, 1.0),
    Vector2::new(1.0, -1.0),
    Vector2::new(-1.0, -1.0),
];

/// Grips, scale pivots and physical clearance all use the same part of the bezel.
fn extent(aperture: Vector2) -> Vector2 {
    aperture * 0.5 + Vector2::ONE * (RIM * 0.6)
}

/// World positions for the engine's current camera projection.
pub(super) fn corners(pose: Transform3D, aperture: Vector2) -> [Vector3; 4] {
    let bounds = extent(aperture);
    CORNERS.map(|corner| pose * Vector3::new(corner.x * bounds.x, corner.y * bounds.y, 0.0))
}

/// Cap grip thickness on small or foreshortened panels so the center remains draggable.
pub(super) fn edge_at(points: &[Vector2], at: Vector2, handle: real) -> Vector2 {
    let Ok(points) = <&[Vector2; 4]>::try_from(points) else {
        return Vector2::ZERO;
    };
    let mut nearest = handle;
    let mut edge = Vector2::ZERO;
    for (index, &start) in points.iter().enumerate() {
        let next = (index + 1) % points.len();
        let side = points[next] - start;
        let opposite = points[(index + 2) % points.len()];
        let width = side.length();
        if width <= real::EPSILON {
            continue;
        }
        let thickness = (side / width).cross(opposite - start).abs();
        let limit = handle.min(thickness * 0.22);
        if at.distance_to(start) < (limit * 1.55).min(width * 0.34) {
            return CORNERS[index];
        }
        let along = ((at - start).dot(side) / side.length_squared()).clamp(0.0, 1.0);
        let distance = at.distance_to(start + side * along);
        if distance < limit && distance < nearest {
            nearest = distance;
            edge = (CORNERS[index] + CORNERS[next]) * 0.5;
        }
    }
    edge
}

/// One camera ray. Orthographic cameras may supply a different origin for each point.
#[derive(Clone, Copy)]
pub(super) struct Ray {
    /// World-space origin.
    pub(super) origin: Vector3,
    /// Unit direction in world space.
    pub(super) direction: Vector3,
}

impl Ray {
    /// Never use a zero or non-finite ray to begin a grab.
    pub(super) fn valid(self) -> bool {
        self.origin.is_finite() && self.direction.is_finite() && self.direction.length_squared() > real::EPSILON
    }

    /// A parallel ray or a plane behind the camera keeps the last visible pose.
    fn intersect(self, plane: Plane) -> Option<Vector3> {
        plane.intersect_ray(self.origin, self.direction).filter(|point| point.is_finite())
    }
}

/// Immutable geometry for one scale gesture.
pub(super) struct Resize {
    /// Local signs identify the grabbed corner or side.
    pub(super) edge: Vector2,
    /// Every later sample intersects the same plane, even after floor correction.
    plane: Plane,
    /// Point on the opposite edge or corner, held fixed throughout scaling.
    pivot: Vector3,
    /// Only the component along this vector changes the scale.
    arm: Vector3,
}

impl Resize {
    /// Reflect the grabbed coordinates across the screen center on the active axes only.
    pub(super) fn new(pose: Transform3D, aperture: Vector2, edge: Vector2, ray: Ray) -> Option<Self> {
        if edge == Vector2::ZERO || !edge.is_finite() {
            return None;
        }
        let plane = Plane::from_point_normal(pose.origin, pose.basis.col_c().try_normalized()?);
        let grab = ray.intersect(plane)?;
        let mut anchor = pose.affine_inverse() * grab;
        let bounds = extent(aperture);
        if edge.x != 0.0 {
            anchor.x = -bounds.x * edge.x;
        }
        if edge.y != 0.0 {
            anchor.y = -bounds.y * edge.y;
        }
        let pivot = pose * anchor;
        Some(Self {
            edge,
            plane,
            pivot,
            arm: grab - pivot,
        })
    }

    /// Retain the client's aspect and use the same scale limits as the editor.
    pub(super) fn pose(&self, original: Transform3D, ray: Ray, stretched: Option<Vector2>) -> Option<Transform3D> {
        let target = ray.intersect(self.plane)?;
        let ratio = f64::from(self.arm.dot(target - self.pivot)) / f64::from(self.arm.length_squared()).max(0.000_001);
        let scale = f64::from(original.basis.col_a().length());
        let factor = real::from_f64(limited_scale(stretched, scale, ratio) / scale);
        let basis = original.basis.scaled(Vector3::ONE * factor);
        let origin = self.pivot + (original.origin - self.pivot) * factor;
        Some(Transform3D::new(basis, origin))
    }
}

/// The editor moves along the eye-to-screen ray in 38 cm steps. A held
/// monitor instead uses proportional depth changes along the camera axis.
pub(super) fn depth_step(center: Vector3, eye: Vector3, closer: bool) -> Vector3 {
    let arm = center - eye;
    let distance = arm.length();
    if !distance.is_finite() || distance == 0.0 {
        return center;
    }
    let delta = if closer { -0.38 } else { 0.38 };
    eye + (arm / distance) * (distance + delta).clamp(0.9, 60.0)
}

/// Keyboard nudges stay in camera axes, keeping the center inside the viewport.
pub(super) fn nudge(center: Vector2, direction: Vector2, distance: real, area: Rect2) -> Vector2 {
    let inset = Vector2::ONE * 32.0;
    let margin = inset.coord_min((area.size * 0.5).coord_max(Vector2::ZERO));
    (center + direction * distance).clamp(area.position + margin, area.end() - margin)
}

/// Floor clearance uses the entire rotated frame, even at the pitch stops.
/// The closest point must clear the near plane through a full turn.
pub(super) fn place(mut pose: Transform3D, aperture: Vector2, camera: Transform3D, near: f64, altitude: f64) -> Option<Transform3D> {
    if !invertible(pose) || !invertible(camera) || !valid_size(aperture) || !altitude.is_finite() || !near.is_finite() {
        return None;
    }
    let bounds = extent(aperture);
    let floor = altitude
        + 0.025
        + f64::from(pose.basis.col_a().y.abs()) * f64::from(bounds.x)
        + f64::from(pose.basis.col_b().y.abs()) * f64::from(bounds.y);
    pose.origin.y = pose.origin.y.max(real::from_f64(floor));
    let local = camera.affine_inverse() * pose;
    let nearest = -f64::from(local.origin.z)
        - f64::from(local.basis.col_a().z.abs()) * f64::from(bounds.x)
        - f64::from(local.basis.col_b().z.abs()) * f64::from(bounds.y);
    (pose.is_finite() && nearest > near.max(0.25)).then_some(pose)
}
