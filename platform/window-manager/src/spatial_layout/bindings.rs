//! Typed adapter for Godot's screen snapshots, scene updates and cameras.

use godot::builtin::{
    Array, Basis, Dictionary, GString, PackedVector2Array, Rect2, Transform3D, VarDictionary, Vector2, Vector3, real, vdict,
};
use godot::prelude::{GodotClass, godot_api};

use super::arc::{self, Avatar, Obstacle, Panel};
use super::{Occupancy, Preview, Screen, Slot, markers};

/// Keep the pending slot pair and a reusable batch of physical case sizes.
/// Camera probes and input never retain references to scene nodes.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct LandsideSpatialLayout {
    /// No live or saved screen is replaced until the picker confirms.
    preview: Option<Preview>,
    /// Reuse the allocation when gathering screens repeatedly in Arrange.
    group: Vec<Screen>,
}

/// A non-finite marker position asks the scene to hide the corresponding control.
fn marker(position: Option<Vector2>) -> Vector2 {
    position.unwrap_or(Vector2::new(real::INFINITY, real::INFINITY))
}

#[godot_api]
impl LandsideSpatialLayout {
    /// The capture slot awaiting a client or the existing negative sentinel.
    #[func]
    fn pending(&self) -> i64 {
        self.preview.map_or(-1, |preview| preview.target.number())
    }

    /// The original placement remains selected while adding a neighbour.
    #[func]
    fn anchor(&self) -> i64 {
        self.preview.map_or(-1, |preview| preview.anchor.number())
    }

    /// A second add cannot steal a pending preview.
    #[func]
    fn can_add(&self, allocate: bool, free: i64) -> bool {
        self.preview.is_none() && (allocate || Slot::new(free).is_some())
    }

    /// An unsuccessful allocation leaves the desktop unchanged.
    #[func]
    fn reserve(&mut self, anchor: i64, target: i64) -> bool {
        if self.preview.is_some() {
            return false;
        }
        self.preview = Slot::new(anchor)
            .zip(Slot::new(target))
            .and_then(|(anchor, target)| Preview::start(anchor, target));
        self.preview.is_some()
    }

    /// Release both ends of the preview and return the frame to remove from the scene.
    #[func]
    fn cancel(&mut self) -> i64 {
        self.preview.take().map_or(-1, |preview| preview.target.number())
    }

    /// Reuse disconnected clients in insertion order.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot gives #[func] an owned Dictionary handle")]
    fn free_slot(states: Dictionary<i64, GString>, skip: i64) -> i64 {
        let clients = states
            .iter_shared()
            .filter_map(|(identifier, state)| Some((Slot::new(identifier)?, Occupancy::from_host(&state))));
        super::free_slot(clients, Slot::new(skip)).map_or(-1, Slot::number)
    }

    /// Update logical dimensions only for relevant views.
    #[func]
    fn remember_view(selected: bool, size: Vector2, density: Vector2, previous: Vector2, frame: Vector2, placed: bool) -> VarDictionary {
        super::remember_view(selected, size, density, previous, frame, placed).map_or_else(
            VarDictionary::new,
            |(flat, placed)| vdict! { "flat_size" => flat, "placed" => placed },
        )
    }

    /// World orientation for the center of the desk.
    #[func]
    fn facing(heading: f64) -> Basis {
        Avatar::new(Vector3::ZERO, heading).facing
    }

    /// Point one screen at the viewer without changing its scale.
    #[func]
    fn face(feet: Vector3, center: Vector3, scale: Vector3) -> Basis {
        arc::face(feet - center, scale)
    }

    /// Initial placement for each newly allocated desktop slot.
    #[func]
    fn initial(feet: Vector3, heading: f64, index: i32) -> Transform3D {
        Avatar::new(feet, heading).initial(index)
    }

    /// Recall the selected screen only when it has no location in this area.
    #[func]
    fn recall(same_area: bool, placed: bool, flat: Vector2) -> bool {
        !same_area || super::needs_placement(placed, flat)
    }

    /// Bring the selected screen to the player, deriving its first size from the desktop.
    #[func]
    fn bring(feet: Vector3, heading: f64, aperture: Vector2, scale: real, flat: Vector2, placed: bool) -> Transform3D {
        Avatar::new(feet, heading).bring(Panel::fitted(aperture, scale, flat, placed))
    }

    /// Begin a fresh snapshot even when an interrupted editor left a partial batch.
    #[func]
    fn begin_group(&mut self) {
        self.group.clear();
    }

    /// Supply a typed record for one assigned client without allocating a dictionary per screen.
    #[func]
    fn include_screen(&mut self, identifier: i64, aperture: Vector2, scale: real, flat: Vector2, placed: bool) {
        if let Some(slot) = Slot::new(identifier) {
            self.group.push(Screen {
                slot,
                aperture,
                scale,
                flat,
                placed,
            });
        }
    }

    /// Batch new transforms by slot, with the center screen first.
    #[func]
    fn arrange(&mut self, feet: Vector3, heading: f64, selected: i64, editing: bool) -> Dictionary<i64, Transform3D> {
        let poses = super::arrange(&Avatar::new(feet, heading), &mut self.group, Slot::new(selected), editing);
        self.group
            .drain(..)
            .zip(poses)
            .map(|(screen, pose)| (screen.slot.number(), pose))
            .collect()
    }

    /// Apply the same headroom rule during dragging and wheel resizing.
    #[func]
    fn clear_cap(feet: real, aperture: Vector2, pose: Transform3D) -> Transform3D {
        arc::clear_cap(feet, aperture, pose)
    }

    /// Resize proportionally while retaining the heading and tilt of the case.
    #[func]
    fn resize(feet: real, aperture: Vector2, pose: Transform3D, original: f64, stretched: bool, steps: f64) -> Transform3D {
        arc::resize(feet, aperture, pose, original, stretched, steps)
    }

    /// Pull the camera back only for an actual clipped handle.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot gives #[func] an owned packed array handle")]
    fn clipped(viewport: Rect2, projected: PackedVector2Array) -> bool {
        markers::clipped(viewport, projected.as_slice())
    }

    /// Physical pose used when the player accepts one of the offered directions.
    #[func]
    fn beside(pose: Transform3D, aperture: Vector2, scale: real, direction: Vector2) -> Transform3D {
        Panel::new(aperture, scale).beside(pose, direction)
    }

    /// Reuse one set of obstacles for every add button on the selected case.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot gives #[func] owned array handles")]
    fn open_edges(
        pose: Transform3D,
        aperture: Vector2,
        scale: real,
        directions: PackedVector2Array,
        transforms: Array<Transform3D>,
        apertures: PackedVector2Array,
    ) -> Dictionary<Vector2, Vector3> {
        if transforms.len() != apertures.len() {
            return Dictionary::new();
        }
        let obstacles: Vec<_> = transforms
            .iter_shared()
            .zip(apertures.as_slice())
            .map(|(pose, &aperture)| Obstacle { aperture, pose })
            .collect();
        markers::open_edges(pose, aperture, scale, directions.as_slice(), &obstacles).collect()
    }

    /// Top-center position of a numbered screen label in viewport pixels.
    #[func]
    fn label(projected: Vector2, size: Vector2, height: real) -> Vector2 {
        marker(markers::label(projected, size, height))
    }

    /// Projected position of a neighbour button, after toolbar clipping.
    #[func]
    fn button(viewport: Vector2, center: Vector2, edge: Vector2, direction: Vector2, size: Vector2) -> Vector2 {
        marker(markers::button(viewport, center, edge, direction, size))
    }
}
