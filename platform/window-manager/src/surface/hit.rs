//! Translate a world ray into an app pixel or an inert part of the monitor case.

use godot::builtin::{Rect2, Transform3D, Vector2, Vector2i, Vector3, Vector3Axis, real};

use super::{RIM, Screen, invertible};
use crate::geometry::Slot;

/// Rear of the molded shell relative to the Z=0 screen plane, in metres.
const CASE_BACK: real = -0.079;

/// Back and side hits never carry app input, even if the monitor is reversed.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) enum Hit {
    /// The untextured shell can be moved while arranging a screen.
    Case {
        /// Distance along the original, unscaled ray.
        distance: real,
    },
    /// A captured drag may leave the client and continue receiving clamped pixels.
    Front {
        /// Distance along the original, unscaled ray.
        distance: real,
        /// Coordinates relative to the client content with the top row at zero.
        texture_coordinates: Vector2,
        /// Whether the pointer is still inside the textured region.
        inside: bool,
        /// None before the first buffer arrives or on an uncaptured border.
        pixel: Option<Vector2i>,
    },
}

impl Hit {
    /// Compare hits in world units even when the local planes have different scales.
    fn distance(self) -> real {
        match self {
            Self::Case { distance } | Self::Front { distance, .. } => distance,
        }
    }
}

/// One candidate for the closest pick. Foreground cases always win over physical ones.
#[derive(Clone, Copy)]
struct Candidate {
    /// In-world screen to focus or move.
    slot: Slot,
    /// Intersection on its unprojected plane.
    hit: Hit,
    /// True when the visual has been recalled in front of the island.
    front: bool,
}

/// Collect all visible surfaces without creating a Variant dictionary for each intersection.
pub(super) struct Picker {
    /// Camera or orthogonal ray origin in world space.
    eye: Vector3,
    /// World direction, normalized by the viewport.
    ray: Vector3,
    /// Inclusive near and exclusive far clipping distances.
    range: std::ops::Range<real>,
    /// Arrange and walk modes can pick a case from the back.
    two_sided: bool,
    /// Closest hit, retaining scene order for equal distances.
    best: Option<Candidate>,
}

impl Picker {
    /// Start one query per pointer sample.
    pub(super) fn new(eye: Vector3, ray: Vector3, near: real, far: real, two_sided: bool) -> Self {
        Self {
            eye,
            ray,
            range: near..far,
            two_sided,
            best: None,
        }
    }

    /// Prefer the foreground layer, then the closest case on that layer.
    pub(super) fn consider(&mut self, slot: Slot, screen: &Screen, pose: Transform3D, front: bool) {
        if !front && self.best.is_some_and(|best| best.front) {
            return;
        }
        let Some(hit) = screen.ray(pose, self.eye, self.ray, false, self.two_sided) else {
            return;
        };
        if !self.range.contains(&hit.distance()) {
            return;
        }
        if self
            .best
            .is_none_or(|best| front != best.front || hit.distance() < best.hit.distance())
        {
            self.best = Some(Candidate { slot, hit, front });
        }
    }

    /// Return the single best result for scene occlusion and focus dispatch.
    pub(super) fn closest(&self) -> Option<(Slot, Hit)> {
        self.best.map(|selected| (selected.slot, selected.hit))
    }
}

impl Screen {
    /// Map from the center of a native pixel to the original plane. Callers use
    /// the actual viewport to finish the projection into logical canvas units.
    pub(super) fn local_point(&self, pixel: Vector2) -> Vector3 {
        if !self.source.has_area() || !pixel.is_finite() {
            return Vector3::ZERO;
        }
        let half = Vector2::splat(0.5);
        let texture_coordinates = (pixel + half - self.source.position.to_vector2()) / self.source.size.to_vector2();
        let point = (texture_coordinates - half) * self.content;
        Vector3::new(point.x, -point.y, 0.0)
    }

    /// Reject singular transforms before inversion. Do not normalize the transformed
    /// direction because all hit distances are compared in the same world space.
    pub(super) fn ray(&self, pose: Transform3D, origin: Vector3, direction: Vector3, drag: bool, two_sided: bool) -> Option<Hit> {
        if !invertible(pose) || !origin.is_finite() || !direction.is_finite() {
            return None;
        }
        let inverse = pose.affine_inverse();
        let eye = inverse * origin;
        let local = inverse.basis * direction;
        if !eye.is_finite() || !local.is_finite() || local == Vector3::ZERO || (eye.z < 0.0 && !two_sided) {
            return None;
        }
        if local.z.abs() < 0.000_01 || eye.z * local.z >= 0.0 {
            return if two_sided && !drag { self.rim(eye, local) } else { None };
        }
        let distance = -eye.z / local.z;
        let hit = eye + local * distance;
        if !distance.is_finite() || !hit.is_finite() {
            return None;
        }
        let point = Vector2::new(hit.x, -hit.y);
        if !drag && !Rect2::new(-self.aperture * 0.5, self.aperture).grow(RIM).contains_point(point) {
            return if two_sided { self.rim(eye, local) } else { None };
        }
        if eye.z < 0.0 {
            return Some(Hit::Case { distance });
        }
        let texture_coordinates = point / self.content + Vector2::ONE * 0.5;
        let inside = Rect2::new(Vector2::ZERO, Vector2::ONE).contains_point(texture_coordinates);
        let pixel = (self.source.has_area() && (inside || drag)).then(|| {
            let offset = (texture_coordinates * self.source.size.to_vector2()).floor().to_vector2i();
            self.source.position + offset.clamp(Vector2i::ZERO, self.source.size - Vector2i::ONE)
        });
        Some(Hit::Front {
            distance,
            texture_coordinates,
            inside,
            pixel,
        })
    }

    /// Intersect the ray's forward half with all three slabs of the case. A ray
    /// originating inside the shell has already hit it at distance zero.
    fn rim(&self, eye: Vector3, direction: Vector3) -> Option<Hit> {
        let half = self.aperture * 0.5 + Vector2::ONE * RIM;
        let mut enter: real = 0.0;
        let mut exit = real::INFINITY;
        for (axis, low, high) in [
            (Vector3Axis::X, -half.x, half.x),
            (Vector3Axis::Y, -half.y, half.y),
            (Vector3Axis::Z, CASE_BACK, 0.0),
        ] {
            if direction[axis] == 0.0 {
                if !(low..=high).contains(&eye[axis]) {
                    return None;
                }
                continue;
            }
            let start = (low - eye[axis]) / direction[axis];
            let end = (high - eye[axis]) / direction[axis];
            enter = enter.max(start.min(end));
            exit = exit.min(start.max(end));
            if enter > exit {
                return None;
            }
        }
        enter.is_finite().then_some(Hit::Case { distance: enter })
    }
}
