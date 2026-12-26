//! Framing and animation of the temporary spatial camera.
//!
//! Fit a single monitor front-on or cover all tilted corners of a desk plus the
//! player. The normal camera remains owned by the game throughout an edit.

use glam::Quat;
use godot::builtin::{Basis, Quaternion, RealConv, Transform3D, Vector2, Vector3, real};

use super::{RIM, invertible, valid_size};

/// An interruptible camera flight. Its origin is the last transform actually drawn.
pub(super) struct Flight {
    /// Where the player was looking when the transition began.
    origin: Transform3D,
    /// Exact final pose to avoid small residual drift in pointer mapping.
    target: Transform3D,
    /// Cache orientations once. Native slerp avoids an engine call every tick.
    rotations: [Quat; 2],
    /// Time already spent moving, in seconds. Held input does not advance the clock.
    elapsed: f64,
    /// Length of the current flight, in seconds.
    duration: f64,
}

impl Flight {
    /// Immediate changes and zero-distance moves finish synchronously.
    pub(super) fn start(origin: Transform3D, target: Transform3D, seconds: f64) -> Self {
        let target = if invertible(target) { target } else { origin };
        let origin = if invertible(origin) { origin } else { target };
        if !invertible(origin) {
            return Self::default();
        }
        let rotations = [origin, target].map(|pose| {
            let rotation = pose.basis.get_quaternion();
            Quat::from_xyzw(rotation.x, rotation.y, rotation.z, rotation.w).normalize()
        });
        let duration = if seconds.is_finite() && seconds > 0.0 && origin != target {
            seconds
        } else {
            0.0
        };
        Self {
            origin,
            target,
            rotations,
            elapsed: 0.0,
            duration,
        }
    }

    /// Pointer coordinates are stable once the flight has settled.
    pub(super) fn settled(&self) -> bool {
        self.elapsed >= self.duration
    }

    /// Interpolate rotation along the short arc and decelerate toward the destination.
    pub(super) fn advance(&mut self, delta: f64) -> Transform3D {
        if delta.is_finite() && delta > 0.0 {
            self.elapsed = (self.elapsed + delta).min(self.duration);
        }
        if self.settled() {
            return self.target;
        }
        if self.elapsed == 0.0 {
            return self.origin;
        }
        let weight = 1.0 - (1.0 - self.elapsed / self.duration).powi(3);
        let weight = real::from_f64(weight);
        let rotation = self.rotations[0].slerp(self.rotations[1], weight);
        let orientation = Basis::from_quaternion(Quaternion::new(rotation.x, rotation.y, rotation.z, rotation.w));
        let scale = self.origin.basis.get_scale().lerp(self.target.basis.get_scale(), weight);
        Transform3D::new(
            orientation * Basis::from_scale(scale),
            self.origin.origin.lerp(self.target.origin, weight),
        )
    }
}

impl Default for Flight {
    /// Initially no camera movement is pending.
    fn default() -> Self {
        Self {
            origin: Transform3D::IDENTITY,
            target: Transform3D::IDENTITY,
            rotations: [Quat::IDENTITY; 2],
            elapsed: 0.0,
            duration: 0.0,
        }
    }
}

/// Per-pixel slope of the camera's perspective frustum.
pub(super) struct Lens {
    /// Logical viewport dimensions. A render scale does not affect the framing.
    viewport: Vector2,
    /// Metres per vertical pixel at unit depth.
    slope: real,
}

impl Lens {
    /// Godot uses a vertical field of view, measured in degrees.
    pub(super) fn new(viewport: Vector2, field_of_view: real) -> Option<Self> {
        if !valid_size(viewport) || !field_of_view.is_finite() || field_of_view <= 0.0 || field_of_view >= 180.0 {
            return None;
        }
        let slope = (field_of_view.to_radians() * 0.5).tan() * 2.0 / viewport.y;
        (slope.is_finite() && slope > 0.0).then_some(Self { viewport, slope })
    }

    /// Fit a complete case and leave the sidebar on the right uncovered.
    pub(super) fn focus(&self, screen: Transform3D, aperture: Vector2, padding: Vector2, sidebar: real) -> Option<Transform3D> {
        if !invertible(screen) || !valid_size(aperture) || !padding.is_finite() || !sidebar.is_finite() {
            return None;
        }
        let axes = screen.basis;
        let outer = (aperture + Vector2::splat(2.0 * RIM)) * Vector2::new(axes.col_a().length(), axes.col_b().length());
        let insets = padding.clamp(Vector2::ZERO, self.viewport * 0.5) + Vector2::new(sidebar, 0.0);
        let available = (self.viewport - insets).coord_max(Vector2::ONE);
        let unit = (outer.x / available.x).max(outer.y / available.y);
        let distance = unit / self.slope;
        let basis = axes.orthonormalized();
        let eye = screen.origin + basis * Vector3::new(sidebar * 0.5 * unit, 0.0, distance);
        eye.is_finite().then_some(Transform3D::new(basis, eye))
    }

    /// Solve the positive and negative frustum planes independently along each
    /// axis. This avoids wasting space when the closest monitor is off center.
    pub(super) fn overview(
        &self,
        player: Vector3,
        heading: real,
        pitch_degrees: real,
        margin: Vector2,
        screens: impl IntoIterator<Item = (Transform3D, Vector2)>,
    ) -> Option<Overview> {
        if !player.is_finite() || !heading.is_finite() || !pitch_degrees.is_finite() || !margin.is_finite() {
            return None;
        }
        let axes = Basis::from_axis_angle(Vector3::UP, heading) * Basis::from_axis_angle(Vector3::RIGHT, -pitch_degrees.to_radians());
        let local = axes.transposed();
        let slope = (self.viewport * 0.5 - margin.coord_max(Vector2::ZERO)).coord_max(self.viewport * 0.25) * self.slope;
        let feet = local * player;
        let mut positive = Vector2::splat(real::NEG_INFINITY);
        let mut negative = positive;
        let mut include = |position: Vector3| {
            let span = Vector2::new(position.x, position.y) / slope;
            let depth = Vector2::splat(position.z);
            positive = positive.coord_max(depth + span);
            negative = negative.coord_max(depth - span);
        };
        include(feet);
        for (pose, aperture) in screens {
            if !invertible(pose) || !valid_size(aperture) {
                return None;
            }
            let center = local * pose.origin;
            let half = aperture * 0.5 + Vector2::splat(RIM);
            let right = local * pose.basis.col_a() * half.x;
            let up = local * pose.basis.col_b() * half.y;
            include(center + right + up);
            include(center + right - up);
            include(center - right + up);
            include(center - right - up);
        }
        let focus = (positive - negative) * slope * 0.5;
        let depth = (positive + negative) * 0.5;
        let center = axes * Vector3::new(focus.x, focus.y, feet.z);
        let distance = (depth.x.max(depth.y) - feet.z).max(6.0);
        let pose = Transform3D::new(axes, center + axes.col_c() * distance);
        pose.is_finite().then_some(Overview { pose, center, distance })
    }
}

/// Two camera adapters share one framing solution. The walking orbit uses
/// center and distance, while arrange mode drives a separate camera directly.
pub(super) struct Overview {
    /// Pose for the temporary camera.
    pub(super) pose: Transform3D,
    /// World point on the player's depth plane.
    pub(super) center: Vector3,
    /// Orbit radius in metres from that point.
    pub(super) distance: real,
}

#[cfg(test)]
mod tests;
