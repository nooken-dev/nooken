//! Move a client continuously between a physical monitor and a flat window.
//!
//! Store the four corners as `(pixel_x * depth, pixel_y * depth, depth)`. Keeping
//! depth until the final perspective divide makes input and drawing agree even
//! while a steeply tilted panel is in flight.

mod bindings;

use godot::builtin::{Projection, RealConv, Rect2, Transform3D, Vector2, Vector3, Vector4, real};

use super::{invertible, valid_size};

/// Minimum relative depth of the captured window's extended title bar.
const NEAR: real = 0.05;
/// Clockwise order expected by the compositor shader.
const CORNERS: [Vector2; 4] = [Vector2::ZERO, Vector2::RIGHT, Vector2::ONE, Vector2::DOWN];

/// A planar client or window frame in homogeneous canvas coordinates.
#[derive(Clone, Copy)]
struct Quad([Vector3; 4]);

impl Quad {
    /// Capture the client without the bezel. A back-facing or partially clipped
    /// client should go straight to its destination without a distorted frame.
    fn project(
        pose: Transform3D,
        opening: Vector2,
        eye: Transform3D,
        projection: Projection,
        viewport: Vector2,
        near: real,
    ) -> Option<Self> {
        if !valid_size(opening) || !valid_size(viewport) || !near.is_finite() || near <= 0.0 || !invertible(eye) || !invertible(pose) {
            return None;
        }
        if (eye.origin - pose.origin).dot(pose.basis.col_c()) <= 0.0 {
            return None;
        }
        let local = eye.affine_inverse() * pose;
        let center = projection * Vector4::new(local.origin.x, local.origin.y, local.origin.z, 1.0);
        if !center.is_finite() || center.w <= 0.0 {
            return None;
        }
        let mut corners = [Vector3::ZERO; 4];
        for (corner, texture_coordinates) in corners.iter_mut().zip(CORNERS) {
            let offset = (texture_coordinates - Vector2::splat(0.5)) * opening;
            let at = local * Vector3::new(offset.x, -offset.y, 0.0);
            if -at.z <= near {
                return None;
            }
            let clip = projection * Vector4::new(at.x, at.y, at.z, 1.0);
            let pixel = Vector2::new(clip.x + clip.w, clip.w - clip.y) * viewport * (0.5 / center.w);
            *corner = Vector3::new(pixel.x, pixel.y, clip.w / center.w);
        }
        Self::checked(corners)
    }

    /// Reject empty, non-finite and behind-camera input at the host boundary.
    fn checked(points: [Vector3; 4]) -> Option<Self> {
        points
            .iter()
            .all(|point| point.is_finite() && point.z > 0.0)
            .then_some(Self(points))
    }

    /// Extend the client to the edge of the title bar before flattening it.
    fn frame(self, capture: Rect2, client: Rect2, density: Vector2, progress: real) -> Option<Self> {
        if !capture.is_finite() || !capture.has_area() || !client.is_finite() || !client.has_area() || !valid_size(density) {
            return None;
        }
        let [top_left, top_right, bottom_right, bottom_left] = self.0;
        let quad = CORNERS.map(|corner| {
            let pixel = capture.position + capture.size * corner;
            let texture_coordinates = (pixel - client.position) / client.size;
            let top = top_left.lerp(top_right, texture_coordinates.x);
            let bottom = bottom_left.lerp(bottom_right, texture_coordinates.x);
            let flat = pixel / density;
            top.lerp(bottom, texture_coordinates.y)
                .lerp(Vector3::new(flat.x, flat.y, 1.0), progress)
        });
        quad.iter().all(|point| point.is_finite()).then_some(Self(quad))
    }

    /// Invert the same homogeneous plane as the shader. Once a drag begins
    /// the caller may legitimately request UVs outside the unit square.
    fn uv(self, point: Vector2) -> Option<Vector2> {
        let origin = self.0[0];
        let right = self.0[1] - origin;
        let down = self.0[3] - origin;
        let residual = |vector: Vector3| Vector2::new(vector.x, vector.y) - point * vector.z;
        let horizontal = residual(right);
        let vertical = residual(down);
        let target = -residual(origin);
        let determinant = horizontal.cross(vertical);
        if !determinant.is_finite() || determinant.abs() < 1e-5 {
            return None;
        }
        let texture_coordinates = Vector2::new(target.cross(vertical), horizontal.cross(target)) / determinant;
        (texture_coordinates.is_finite() && origin.z + right.z * texture_coordinates.x + down.z * texture_coordinates.y >= NEAR)
            .then_some(texture_coordinates)
    }

    /// Clip the extended frame in homogeneous coordinates. Dividing first
    /// would send behind-camera chrome to the opposite end of the canvas.
    fn polygon(self) -> Option<Polygon> {
        let mut result = Polygon::default();
        for (index, &vertex) in self.0.iter().enumerate() {
            let next = (index + 1) % CORNERS.len();
            let successor = self.0[next];
            if vertex.z >= NEAR {
                result.push(vertex, CORNERS[index]);
            }
            if (vertex.z < NEAR) != (successor.z < NEAR) {
                let fraction = (NEAR - vertex.z) / (successor.z - vertex.z);
                result.push(vertex.lerp(successor, fraction), CORNERS[index].lerp(CORNERS[next], fraction));
            }
        }
        (result.vertex_count >= 3).then_some(result)
    }
}

/// Intersecting a planar quadrilateral with a half-plane adds at most one
/// vertex. Allow up to two edge points per corner for malformed external quads.
#[derive(Default)]
struct Polygon {
    /// Canvas coordinates after the perspective divide, mirrored by texture UVs.
    positions: [Vector2; 8],
    /// Texture coordinates before interpolation by the GPU.
    uvs: [Vector2; 8],
    /// Length of both initialized prefixes.
    vertex_count: usize,
}

impl Polygon {
    /// Record a visible vertex and the matching position in the captured texture.
    fn push(&mut self, point: Vector3, texture_coordinates: Vector2) {
        self.positions[self.vertex_count] = Vector2::new(point.x, point.y) / point.z;
        self.uvs[self.vertex_count] = texture_coordinates;
        self.vertex_count += 1;
    }
}

/// Which end of the same transition is being requested.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Destination {
    /// Return to the original monitor.
    World,
    /// Open the flat window.
    Desktop,
}

impl Destination {
    /// Weight of the flat pose at the chosen endpoint.
    fn weight(self) -> real {
        match self {
            Self::World => 0.0,
            Self::Desktop => 1.0,
        }
    }
}

/// A transition runs on monotonic time independently of the game's time scale.
struct Panel {
    /// Initial projected plane, retained across reversals.
    world: Quad,
    /// Flatness of the most recently displayed image.
    current: real,
    /// Flatness when the current leg began.
    initial: real,
    /// Requested endpoint.
    target: Destination,
    /// Elapsed microseconds at the last sample.
    elapsed: i64,
    /// Time for this leg in microseconds, proportional to the remaining distance.
    duration: f64,
    /// Timestamp of the last step or None while the player holds a client button.
    clock: Option<i64>,
}

impl Panel {
    /// Start at the opposite endpoint unless a reversal supplies a visible image.
    fn start(world: Quad, target: Destination, seconds: f64, now: i64, previous: Option<&Self>) -> Self {
        let initial = previous.map_or_else(|| 1.0 - target.weight(), |panel| panel.current);
        let duration = seconds * f64::from((target.weight() - initial).abs()) * 1e6;
        let duration = if duration.is_finite() && duration > 10.0 { duration } else { 0.0 };
        Self {
            world: previous.map_or(world, |panel| panel.world),
            initial,
            current: if duration > 0.0 { initial } else { target.weight() },
            target,
            elapsed: 0,
            duration,
            clock: Some(now),
        }
    }

    /// Pause on the actual visible image. Advancing the clock at press time
    /// could move the intended pointer target without first drawing it.
    fn hold(&mut self, pressed: bool, now: i64) {
        match (pressed, self.clock) {
            (true, Some(_)) => self.clock = None,
            (false, None) => self.clock = Some(now),
            _ => {}
        }
    }

    /// Sine in-out gives a stationary first and final frame on each leg.
    #[expect(
        clippy::cast_precision_loss,
        reason = "Only elapsed microseconds over the short transition are used"
    )]
    fn advance(&mut self, now: i64) -> bool {
        let Some(previous) = self.clock else { return false };
        let current = previous.max(now);
        self.elapsed = self.elapsed.saturating_add(current.saturating_sub(previous));
        self.clock = Some(current);
        if self.elapsed as f64 >= self.duration {
            self.current = self.target.weight();
            return true;
        }
        let phase = self.elapsed as f64 / self.duration;
        let weight = (1.0 - (std::f64::consts::PI * phase).cos()) * 0.5;
        self.current = self.initial + (self.target.weight() - self.initial) * real::from_f64(weight);
        false
    }
}

#[cfg(test)]
mod tests;
