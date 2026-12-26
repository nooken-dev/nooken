//! Adapter for the live `SubViewport` and its perspective-correct canvas shader.

use godot::builtin::{
    PackedVector2Array, PackedVector3Array, Projection, Rect2, Transform3D, VarDictionary, Variant, Vector2, Vector4, real, vdict,
};
use godot::prelude::{GodotClass, ToGodot, godot_api};

use super::{Destination, Panel, Quad};

/// Transition state for the single active visor panel.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct LandsideWindowPanel {
    /// Absent when there is no live capture.
    active: Option<Panel>,
}

#[godot_api]
impl LandsideWindowPanel {
    /// Snapshot the physical corners once, before reparenting the live client.
    #[func]
    fn project(
        pose: Transform3D,
        opening: Vector2,
        eye: Transform3D,
        projection: Projection,
        viewport: Vector2,
        near: real,
    ) -> PackedVector3Array {
        Quad::project(pose, opening, eye, projection, viewport, near)
            .map(|quad| PackedVector3Array::from(quad.0.as_slice()))
            .unwrap_or_default()
    }

    /// Retarget the displayed frame. Return false if it should complete immediately.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] takes an owned array handle")]
    fn play(&mut self, world: PackedVector3Array, returning: bool, seconds: f64, now: i64) -> bool {
        let Some(world) = world.as_slice().try_into().ok().and_then(Quad::checked) else {
            self.active = None;
            return false;
        };
        let target = if returning { Destination::World } else { Destination::Desktop };
        let panel = Panel::start(world, target, seconds, now, self.active.as_ref());
        let moving = panel.duration > 0.0;
        self.active = Some(panel);
        moving
    }

    /// Stop an abandoned capture so the next client cannot inherit its trajectory.
    #[func]
    fn clear(&mut self) {
        self.active = None;
    }

    /// Preserve the rendered client position for the lifetime of a pressed button.
    #[func]
    fn hold(&mut self, pressed: bool, now: i64) {
        if let Some(panel) = &mut self.active {
            panel.hold(pressed, now);
        }
    }

    /// Report true at the last frame so the adapter can reparent the live client.
    #[func]
    fn advance(&mut self, now: i64) -> bool {
        self.active.as_mut().is_none_or(|panel| panel.advance(now))
    }

    /// Flatness is also exposed to the end-to-end pointer capture test.
    #[func]
    fn flatness(&self) -> real {
        self.active.as_ref().map_or(0.0, |panel| panel.current)
    }

    /// Convert a hit back to the existing flat window coordinate system.
    #[func]
    fn client_point(&self, client: Rect2, density: Vector2, point: Vector2) -> Variant {
        let Some(panel) = &self.active else { return Variant::nil() };
        let texture_coordinates = panel
            .world
            .frame(client, client, density, panel.current)
            .and_then(|quad| quad.uv(point));
        texture_coordinates.map_or_else(Variant::nil, |texture_coordinates| {
            ((client.position + client.size * texture_coordinates) / density).to_variant()
        })
    }

    /// A single crossing supplies the clipped mesh and all per-frame shader parameters.
    #[func]
    fn mesh(&self, capture: Rect2, client: Rect2, density: Vector2) -> VarDictionary {
        let Some(panel) = &self.active else { return VarDictionary::new() };
        let Some(quad) = panel.world.frame(capture, client, density, panel.current) else {
            return VarDictionary::new();
        };
        let Some(polygon) = quad.polygon() else {
            return VarDictionary::new();
        };
        let start = (client.position - capture.position) / capture.size;
        let end = start + client.size / capture.size;
        let [left, right, bottom_right, bottom_left] = quad.0;
        let opacity = (panel.current / 0.65).clamp(0.0, 1.0);
        vdict! {
            "depth" => Vector4::new(left.z, right.z, bottom_right.z, bottom_left.z),
            "client" => Vector4::new(start.x, start.y, end.x, end.y),
            "opacity" => opacity * opacity * (3.0 - 2.0 * opacity),
            "points" => &PackedVector2Array::from(&polygon.positions[..polygon.vertex_count]),
            "uvs" => &PackedVector2Array::from(&polygon.uvs[..polygon.vertex_count]),
        }
    }
}
