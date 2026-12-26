//! Map a shared client image to the physical screen in the island.
//!
//! The rendered foreground copy can move closer to the camera to avoid scenery.
//! Input and saved positions always refer to the original physical plane.

mod bindings;
mod camera;
mod hit;
mod panel;

use godot::builtin::math::ApproxEq;
use godot::builtin::{Basis, RealConv, Rect2i, Transform3D, Vector2, Vector2i, Vector3, real};

/// Aperture of the original landscape screen in metres.
pub(crate) const SIZE: Vector2 = Vector2::new(3.2, 1.8);
/// Distance from the opening to the widest part of its molded bezel.
pub(crate) const RIM: real = 0.038;
/// Smallest supported uniform scale relative to the original case.
pub(crate) const MIN_SCALE: real = 0.18;
/// Largest supported uniform scale relative to the original case.
pub(crate) const MAX_SCALE: real = 4.0;
/// Native client density used when carrying a desktop window into the world.
pub(crate) const PIXELS_PER_METRE: real = 222.0;
/// Forward and backward pitch limit for upright screen placement, in radians.
pub(crate) const MAX_TILT: real = 20.0_f32.to_radians();

/// Discard legacy roll and bound pitch while preserving a monitor's heading.
pub(crate) fn upright_angles(axes: Basis) -> Vector3 {
    angles_with_limit(axes, MAX_TILT)
}

/// Recover older pose files whose saved pitch can exceed the current limit.
pub(super) fn angles_with_limit(axes: Basis, max_tilt: real) -> Vector3 {
    if !axes.is_finite() || axes.determinant().abs() <= real::EPSILON {
        return Vector3::ZERO;
    }
    let angles = axes.orthonormalized().get_euler();
    Vector3::new(angles.x.clamp(-max_tilt, max_tilt), angles.y, 0.0)
}

/// Keep both dimensions within the original scale limits after a free reshape.
/// Preserve a legacy size outside the limits until the user resizes toward the supported range.
pub(crate) fn limited_scale(aperture: Option<Vector2>, original: f64, factor: f64) -> f64 {
    let minimum = f64::from(MIN_SCALE);
    let maximum = f64::from(MAX_SCALE);
    if !original.is_finite() || original <= 0.0 {
        return 1.0;
    }
    if !factor.is_finite() {
        return original;
    }
    let Some(size) = aperture.filter(|value| valid_size(*value)) else {
        return (original * factor).clamp(minimum, maximum);
    };
    let shape = size / SIZE;
    let low = original.min(minimum / f64::from(shape.x.min(shape.y).min(1.0)));
    let high = original.max(maximum / f64::from(shape.x.max(shape.y).max(1.0)));
    (original * factor).clamp(low, high)
}

/// Reject degenerate geometry before projection or UV division.
pub(crate) fn valid_size(size: Vector2) -> bool {
    size.is_finite() && size.x > 0.0 && size.y > 0.0
}

/// Remove the captured Windows Calculator caption and fringe only when the toolbar still fits.
fn source_rect(full: Vector2i, calculator: bool, pixel_density: f64) -> Rect2i {
    if full.x <= 0 || full.y <= 0 {
        return Rect2i::default();
    }
    if calculator && pixel_density.is_finite() && pixel_density > 0.0 && full.x >= 120 {
        let caption = (pixel_density / 3.0).round();
        if f64::from(full.y) > caption + 100.0 {
            #[expect(
                clippy::cast_possible_truncation,
                reason = "The rounded caption is inside the positive i32 client height"
            )]
            let height = caption as i32;
            return Rect2i::from_components(3, height, full.x - 6, full.y - height - 3);
        }
    }
    Rect2i::new(Vector2i::ZERO, full)
}

/// Visible client pixels and physical extents are updated together on configure.
struct Screen {
    /// Region of the original image, before UV normalization.
    source: Rect2i,
    /// Physical opening inside the case, in metres.
    aperture: Vector2,
    /// Physical region containing the client, excluding any letterboxing.
    content: Vector2,
    /// Eye position of the last group recall. Motion clears this after leaving the group.
    recall: Option<Vector3>,
}

impl Default for Screen {
    /// Empty panels use the proportions of the stock frame.
    fn default() -> Self {
        Self {
            source: Rect2i::default(),
            aperture: SIZE,
            content: SIZE,
            recall: None,
        }
    }
}

impl Screen {
    /// Move only the rendered copy to the foreground during arrange mode or a nearby recall.
    /// Walking more than twenty centimetres away dismisses a recall permanently.
    fn projection(&mut self, screen: Transform3D, camera: Transform3D, near: f64, arranging: bool) -> Option<Transform3D> {
        if !arranging && camera.origin.distance_squared_to(self.recall?) > 0.04 {
            self.recall = None;
            return None;
        }
        if !near.is_finite() || near <= 0.0 || !invertible(camera) || !invertible(screen) {
            return None;
        }
        let depth = -(camera.affine_inverse() * screen.origin).z;
        Some(foreground(near, f64::from(depth), screen.affine_inverse() * camera.origin))
    }

    /// A manually shaped screen retains its opening when a new client buffer arrives.
    fn fit(&mut self, source: Rect2i, frame: Vector2, stretch: bool) {
        self.source = if source.has_area() { source } else { Rect2i::default() };
        let extent = if self.source.has_area() {
            self.source.size.to_vector2()
        } else {
            SIZE
        };
        let aspect = extent.x / extent.y;
        let fitted = |bounds: Vector2| Vector2::new(aspect, 1.0) * (bounds.x / aspect).min(bounds.y);
        let target = if valid_size(frame) { frame } else { fitted(SIZE) };
        if !self.aperture.approx_eq(&target) {
            self.aperture = target;
        }
        self.content = if stretch { self.aperture } else { fitted(self.aperture) };
    }
}

/// Keep invalid or singular saved transforms out of the inverse transform path.
pub(crate) fn invertible(pose: Transform3D) -> bool {
    pose.is_finite() && pose.basis.determinant().abs() > real::EPSILON
}

/// Move the visual toward the eye without altering its apparent size or the input plane.
fn foreground(near: f64, depth: f64, local_eye: Vector3) -> Transform3D {
    let scale = real::from_f64((near * 3.0 / depth.max(0.01)).clamp(0.09, 1.0));
    Transform3D::new(Basis::from_scale(Vector3::ONE * scale), local_eye * (1.0 - scale))
}

#[cfg(test)]
mod tests;
