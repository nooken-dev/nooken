//! Stable window placement and saved sessions.
//!
//! Position belongs to a computer's application profile. Slots, host tokens
//! and extra toplevels are temporary and never become persistence keys.

use godot::builtin::{Basis, EulerOrder, RealConv, Rect2, Transform3D, Vector2, Vector2i, Vector3, real};

use super::workspaces::Page;

mod bindings;
mod host;
mod session;

pub(super) use bindings::instance;

#[cfg(test)]
mod tests;

/// Saved transforms allow a small tolerance beyond the normal 0.18–4.0 editing limits.
const MIN_SCALE: real = 0.17;

/// Largest plausible scale for an existing island screen.
const MAX_SCALE: real = 4.01;

/// Snap coordinates identify the start, center or end of each axis.
fn snap([horizontal, vertical]: [f64; 2]) -> Option<Vector2> {
    let edge = |value| matches!(value, 0.0 | 0.5 | 1.0);
    (edge(horizontal) && edge(vertical)).then(|| Vector2::new(real::from_f64(horizontal), real::from_f64(vertical)))
}

/// The position is proportional to the available work area. Client dimensions stay in physical pixels.
#[derive(Debug, PartialEq)]
struct Floating {
    /// Normalized offset from the workspace's upper left.
    relative: Vector2,
    /// Client buffer dimensions before any title bar, borders or workspace clipping.
    pixels: Vector2i,
}

impl Floating {
    /// Capture a deliberate move. An empty work area can occur while replacing a display.
    fn capture(room: Rect2, position: Vector2, pixels: Vector2i) -> Option<Self> {
        if !room.has_area() || !room.is_finite() || !position.is_finite() {
            return None;
        }
        let relative = ((position - room.position) / room.size).clamp(Vector2::ZERO, Vector2::ONE);
        Some(Self { relative, pixels })
    }

    /// Decode a JSON array without allowing oversized dimensions to overflow integer conversion.
    fn decode(values: [f64; 4]) -> Option<Self> {
        if !values.into_iter().all(f64::is_finite) {
            return None;
        }
        let [horizontal, vertical, width, height] = values;
        let relative = Vector2::new(real::from_f64(horizontal.clamp(0.0, 1.0)), real::from_f64(vertical.clamp(0.0, 1.0)));
        let pixels = Vector2::new(
            real::from_f64(width.clamp(64.0, 8192.0).trunc()),
            real::from_f64(height.clamp(64.0, 4320.0).trunc()),
        )
        .to_vector2i();
        Some(Self { relative, pixels })
    }

    /// Round once, after applying the current dock reservation and display resolution.
    fn position(&self, room: Rect2) -> Option<Vector2> {
        let at = (room.position + self.relative * room.size).round();
        (room.has_area() && room.is_finite() && at.is_finite()).then_some(at)
    }
}

/// A spatial pose whose axes are safe to normalize and whose scales fit a monitor.
struct Pose {
    /// World-space position and the original rotation, including legacy banking.
    transform: Transform3D,
    /// Local dimensions retained when leveling an old screen.
    scale: Vector3,
}

impl Pose {
    /// Reject degenerate, reflected or non-finite transforms before normalizing any axes.
    fn new(transform: Transform3D) -> Option<Self> {
        let basis = transform.basis;
        let determinant = basis.determinant();
        if !transform.origin.is_finite() || !basis.is_finite() || !determinant.is_finite() || determinant <= 0.001 {
            return None;
        }
        let scale = basis.get_scale();
        [scale.x, scale.y, scale.z]
            .into_iter()
            .all(|axis| (MIN_SCALE..=MAX_SCALE).contains(&axis))
            .then_some(Self { transform, scale })
    }

    /// Saved poses store the origin followed by three basis columns, independent of matrix layout.
    fn decode(values: [f64; 12]) -> Option<Self> {
        let [
            origin_x,
            origin_y,
            origin_z,
            right_x,
            right_y,
            right_z,
            up_x,
            up_y,
            up_z,
            back_x,
            back_y,
            back_z,
        ] = values.map(real::from_f64);
        let origin = Vector3::new(origin_x, origin_y, origin_z);
        let axes = Basis::from_cols(
            Vector3::new(right_x, right_y, right_z),
            Vector3::new(up_x, up_y, up_z),
            Vector3::new(back_x, back_y, back_z),
        );
        Self::new(Transform3D::new(axes, origin))
    }

    /// Keep the original format so older clients can open new saves.
    fn encode(&self) -> [real; 12] {
        let origin = self.transform.origin;
        let axes = self.transform.basis;
        let right = axes.col_a();
        let up = axes.col_b();
        let back = axes.col_c();
        [
            origin.x, origin.y, origin.z, right.x, right.y, right.z, up.x, up.y, up.z, back.x, back.y, back.z,
        ]
    }

    /// Remove bank and limit tilt while retaining heading, origin and each local scale.
    fn upright(&self, max_tilt: real) -> Option<Transform3D> {
        if !max_tilt.is_finite() || max_tilt < 0.0 {
            return None;
        }
        let angles = crate::surface::angles_with_limit(self.transform.basis, max_tilt);
        let basis = Basis::from_euler(EulerOrder::YXZ, angles) * Basis::from_scale(self.scale);
        basis.is_finite().then_some(Transform3D::new(basis, self.transform.origin))
    }
}

/// Optional resized screen frame. A missing or invalid frame keeps the normal client proportions.
#[derive(Debug, PartialEq)]
struct Frame {
    /// Local frame extent before applying the saved transform's scale.
    extent: Vector2,
    /// Whether the image must stretch to fill an older reshaped frame.
    stretch: bool,
}

impl Frame {
    /// A positive pixel density was the original marker for stretching content.
    fn decode([width, height]: [f64; 2], surface: Vector2, stretch: Option<bool>, density: Option<f64>) -> Option<Self> {
        let extent = Vector2::new(real::from_f64(width), real::from_f64(height));
        let limit = surface * (MAX_SCALE / MIN_SCALE);
        if !extent.is_finite() || !limit.is_finite() || extent.x <= 0.0 || extent.y <= 0.0 || extent.x > limit.x || extent.y > limit.y {
            return None;
        }
        let stretch = stretch.unwrap_or_else(|| density.is_some_and(|value| value.is_finite() && value > 0.0));
        Some(Self { extent, stretch })
    }
}
