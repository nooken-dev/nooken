//! Project the full layout into visible frames using one coherent set of live preferences.

use godot::builtin::{Array, Dictionary, RealConv, Rect2, VarDictionary, Vector2, real};
use godot::prelude::godot_api;

use super::{LandsideDesktop, Slot};
use crate::desktop::{projection, room};
use crate::geometry::WorkArea;

/// Monitor geometry for a single layout calculation.
pub(super) struct Projection {
    /// Desktop area excluding the dock and margins.
    area: WorkArea,
    /// Fullscreen uses the entire surface, including reserved margins.
    viewport: Vector2,
    /// Enabled only for conversation clients.
    conversation: Option<Vector2>,
}

#[godot_api(secondary)]
impl LandsideDesktop {
    /// Translate the dock reservation into the same physical coordinates as tile placement.
    #[func]
    fn work_area(viewport: Vector2, margin: f64, dock: f64, top: bool) -> Rect2 {
        room(viewport, real::from_f64(margin), real::from_f64(dock), top)
    }

    /// The save and tile adapters share the same authoritative snap anchors.
    #[func]
    fn anchors(&self) -> Dictionary<i64, Vector2> {
        self.snaps.clone()
    }

    /// Validate the selected page before evaluating tile and scrolling visibility.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives owned handles")]
    fn begin_layout(&mut self, members: Array<i64>, bounds: Rect2, viewport: Vector2, compact: Vector2, gap: f64, minimum: Vector2) -> i64 {
        self.mode
            .reconcile(&members.iter_shared().filter_map(Slot::new).collect::<Vec<_>>());
        self.projection = WorkArea::new(bounds, gap, minimum).map(|area| Projection {
            area,
            viewport,
            conversation: (compact.is_finite() && compact != Vector2::ZERO).then_some(compact),
        });
        self.exclusive()
    }

    /// Keep previously visible siblings below an expanding window, without
    /// granting input to the old layout or exposing clients from another page.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot passes shared array handles")]
    fn backdrop_slots(&self, members: Array<i64>) -> Array<i64> {
        if !self.mode.expands_over_page() {
            return Array::new();
        }
        let front = self.mode.exclusive();
        members
            .iter_shared()
            .filter_map(Slot::new)
            .filter(|slot| Some(*slot) != front)
            .map(Slot::number)
            .collect()
    }

    /// Fullscreen reduces world rendering only after the last animation sample.
    #[func]
    fn covers_world(&self, moving: bool) -> bool {
        self.mode.covers_world(moving)
    }

    /// Omit off-screen columns. Empty rectangles instruct the scene to refit free-floating clients.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives owned handles")]
    fn project(&self, members: Array<i64>, tiles: VarDictionary, scrolling: bool, visible: Array<i64>) -> Dictionary<i64, Rect2> {
        let mut frames = Dictionary::new();
        let Some(projection) = &self.projection else { return frames };
        let only = self.mode.exclusive();
        for identifier in members.iter_shared() {
            let Some(slot) = Slot::new(identifier) else { continue };
            if only.is_some_and(|selected| selected != slot) {
                continue;
            }
            let tile = tiles.get(identifier).and_then(|value| value.try_to::<Rect2>().ok());
            if scrolling && tile.is_some() && !visible.contains(identifier) {
                continue;
            }
            let ordinary = tile.or_else(|| {
                self.snaps
                    .get(identifier)
                    .and_then(|edge| projection::snapped(&projection.area, edge))
            });
            let frame = projection::placement(
                self.mode,
                slot,
                projection.area.room,
                projection.viewport,
                projection.conversation,
                ordinary.unwrap_or_default(),
            );
            frames.set(identifier, frame);
        }
        frames
    }

    /// Retain a fractional edge rather than an absolute rectangle across resolution changes.
    #[func]
    fn snap_window(&mut self, identifier: i64, bounds: Rect2, selected: Rect2) -> bool {
        if identifier < 0 || !selected.is_finite() || !selected.has_area() {
            return false;
        }
        if let Some(edge) = projection::anchor(bounds, selected) {
            self.snaps.set(identifier, edge);
            return true;
        }
        false
    }

    /// Dragging a client onto a tile releases its old floating anchor.
    #[func]
    fn unsnap(&mut self, identifier: i64) {
        self.snaps.remove(identifier);
    }

    /// Use physical coordinates, retaining a narrow snap zone at reduced UI scale.
    #[func]
    fn snap_preview(bounds: Rect2, point: Vector2, distance: f64, density: f64, gap: f64, minimum: Vector2) -> Rect2 {
        let radius = (distance * 2.0 / 3.0).max(distance * density);
        WorkArea::new(bounds, gap, minimum)
            .and_then(|area| area.snap(point.clamp(area.room.position, area.room.end()), radius))
            .unwrap_or_default()
    }
}
