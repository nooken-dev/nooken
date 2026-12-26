//! Per-monitor state at the Godot boundary. The scene owns the meshes and their textures.

use godot::builtin::{Array, Basis, PackedVector2Array, Rect2i, Transform3D, VarDictionary, Vector2, Vector2i, Vector3, real, vdict};
use godot::prelude::{GodotClass, ToGodot, Variant, godot_api};

use super::camera::{Flight, Lens};
use super::hit::{Hit, Picker};
use super::{MAX_SCALE, MAX_TILT, MIN_SCALE, PIXELS_PER_METRE, RIM, SIZE, Screen, limited_scale, source_rect, upright_angles};
use crate::geometry::Slot;
use godot::prelude::Gd;

/// Physical opening and active crop of one in-world monitor.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct LandsideMonitorSurface {
    /// Updated only on a client configure or a manual change of frame shape.
    screen: Screen,
}

#[godot_api]
impl LandsideMonitorSurface {
    /// Dimensions shared with the renderer, mesh authoring and saved placement adapters.
    #[func]
    fn dimensions() -> VarDictionary {
        vdict! {
            "size" => SIZE, "rim" => RIM, "minimum" => MIN_SCALE, "maximum" => MAX_SCALE,
            "pixels_per_metre" => PIXELS_PER_METRE, "max_tilt" => MAX_TILT,
        }
    }

    /// Keep legacy pose recovery and gesture pitch constraints consistent.
    #[func]
    fn upright_angles(axes: Basis) -> Vector3 {
        upright_angles(axes)
    }

    /// Apply the platform's caption and capture inset to a newly received frame.
    #[func]
    fn source_rect(full: Vector2i, calculator: bool, pixel_density: f64) -> Rect2i {
        source_rect(full, calculator, pixel_density)
    }

    /// Return the opening. The adapter rebuilds its mesh only if this value changed.
    #[func]
    fn fit(&mut self, source: Rect2i, frame: Vector2, stretch: bool) -> Vector2 {
        self.screen.fit(source, frame, stretch);
        self.screen.aperture
    }

    /// Size of the textured plane inside the opening, in metres.
    #[func]
    fn content(&self) -> Vector2 {
        self.screen.content
    }

    /// Apply shape-aware scaling to the current frame.
    #[func]
    fn limited_scale(&self, stretch: bool, original: f64, factor: f64) -> f64 {
        limited_scale(stretch.then_some(self.screen.aperture), original, factor)
    }

    /// Anchor a group to a finite eye position or dismiss it.
    #[func]
    fn recall(&mut self, position: Vector3) {
        self.screen.recall = position.is_finite().then_some(position);
    }

    /// Forward the temporary editing anchor for cancel and restore.
    #[func]
    fn recalled_at(&self) -> Vector3 {
        self.screen.recall.unwrap_or(Vector3::splat(f32::INFINITY))
    }

    /// Return the local transform of the foreground visual or nil for a physical screen.
    #[func]
    fn projection(&mut self, screen: Transform3D, camera: Transform3D, near: f64, arranging: bool) -> Variant {
        self.screen
            .projection(screen, camera, near, arranging)
            .map_or_else(Variant::nil, |pose| pose.to_variant())
    }

    /// Recover the local center of a client pixel for programmatic pointer input.
    #[func]
    fn local_point(&self, pixel: Vector2) -> Vector3 {
        self.screen.local_point(pixel)
    }

    /// Map a world ray to the original image or an inert part of the case.
    #[func]
    fn ray(&self, identifier: i64, pose: Transform3D, origin: Vector3, direction: Vector3, drag: bool, two_sided: bool) -> VarDictionary {
        describe(identifier, self.screen.ray(pose, origin, direction, drag, two_sided))
    }
}

/// Reuse the same result schema for captured drags and normal picks.
fn describe(identifier: i64, hit: Option<Hit>) -> VarDictionary {
    let missing = Vector2i::new(-1, -1);
    match hit {
        None => VarDictionary::new(),
        Some(Hit::Case { distance }) => vdict! {
            "id" => identifier, "distance" => distance, "uv" => Vector2::ZERO, "pixel" => missing, "inside" => false, "case" => true,
        },
        Some(Hit::Front {
            distance,
            texture_coordinates,
            inside,
            pixel,
        }) => vdict! {
            "id" => identifier, "distance" => distance, "uv" => texture_coordinates, "pixel" => pixel.unwrap_or(missing), "inside" => inside,
        },
    }
}

/// Pick one winner before crossing back to Godot.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct LandsideMonitorPicker {
    /// Empty outside the synchronous ray query.
    query: Option<Picker>,
}

#[godot_api]
impl LandsideMonitorPicker {
    /// Use camera bounds for every candidate.
    #[func]
    fn begin(&mut self, origin: Vector3, direction: Vector3, near: real, far: real, two_sided: bool) {
        self.query = Some(Picker::new(origin, direction, near, far, two_sided));
    }

    /// A visible case and its physical transform. No reference persists beyond this call.
    #[func]
    #[expect(
        clippy::needless_pass_by_value,
        reason = "Godot #[func] supplies an owned handle to the monitor state"
    )]
    fn consider(&mut self, identifier: i64, monitor: Gd<LandsideMonitorSurface>, pose: Transform3D, foreground: bool) {
        if let (Some(query), Some(slot)) = (self.query.as_mut(), Slot::new(identifier)) {
            query.consider(slot, &monitor.bind().screen, pose, foreground);
        }
    }

    /// Allocate a result only after selection.
    #[func]
    fn finish(&mut self) -> VarDictionary {
        self.query
            .take()
            .and_then(|query| query.closest())
            .map_or_else(VarDictionary::new, |(slot, hit)| describe(slot.number(), Some(hit)))
    }
}

/// The host owns the two camera nodes. Framing and interpolation live here.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct LandsideMonitorCamera {
    /// One flight can be retargeted at any time from the actual displayed pose.
    flight: Flight,
}

#[godot_api]
impl LandsideMonitorCamera {
    /// Begin a new flight or replace an interrupted one.
    #[func]
    fn aim(&mut self, from: Transform3D, target: Transform3D, seconds: f64) {
        self.flight = Flight::start(from, target, seconds);
    }

    /// Report when a stationary screen can take pointer input.
    #[func]
    fn settled(&self) -> bool {
        self.flight.settled()
    }

    /// The host pauses process callbacks during capture.
    #[func]
    fn advance(&mut self, delta: f64) -> Transform3D {
        self.flight.advance(delta)
    }

    /// Frame one monitor inside the available viewport.
    #[func]
    fn focus(viewport: Vector2, field_of_view: real, pose: Transform3D, aperture: Vector2, padding: Vector2, sidebar: real) -> Variant {
        Lens::new(viewport, field_of_view)
            .and_then(|lens| lens.focus(pose, aperture, padding, sidebar))
            .map_or_else(Variant::nil, |pose| pose.to_variant())
    }

    /// Frame the player with the visible screens in a single pass.
    #[func]
    #[expect(
        clippy::too_many_arguments,
        reason = "Godot passes scene data as typed value arrays across the extension boundary"
    )]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives owned array handles")]
    fn overview(
        viewport: Vector2,
        field_of_view: real,
        player: Vector3,
        angle: real,
        pitch: real,
        margin: Vector2,
        poses: Array<Transform3D>,
        openings: PackedVector2Array,
    ) -> VarDictionary {
        if poses.len() != openings.len() {
            return VarDictionary::new();
        }
        let screens = poses.iter_shared().zip(openings.as_slice().iter().copied());
        let Some(group) = Lens::new(viewport, field_of_view).and_then(|lens| lens.overview(player, angle, pitch, margin, screens)) else {
            return VarDictionary::new();
        };
        vdict! {"pose" => group.pose, "center" => group.center, "distance" => group.distance}
    }
}
