//! Godot conversion boundary for one workspace's split tree.

use godot::builtin::{AnyArray, AnyDictionary, Array, Rect2, VarDictionary, Vector2, Vector2Axis as Axis, vdict};
use godot::obj::EngineEnum;
use godot::prelude::{GodotClass, godot_api};

use super::super::geometry::{Frames, Slot, long_axis};
use super::projection::{Divider, neighbor};
use super::{Dwindle, Edge};

/// Godot owns the lifetime of one native split tree per desk.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
pub(crate) struct LandsideDwindle {
    /// Retained state, recomputed snapshots and active divider handles.
    pub(crate) tree: Dwindle,
}

impl Divider {
    /// Copy the exact geometry used for hit testing into the desktop control snapshot.
    pub(crate) fn snapshot(&self) -> VarDictionary {
        vdict! {
            "id" => self.identifier,
            "axis" => self.axis.ord(),
            "rect" => self.handle,
            "area" => self.area,
            "ratio" => self.fraction,
            "min" => self.minimum,
            "max" => self.maximum,
        }
    }
}

#[godot_api]
impl LandsideDwindle {
    /// Export the current visible dividers in parent-first order.
    #[func]
    fn dividers(&self) -> Array<VarDictionary> {
        self.tree.projection.dividers.iter().map(Divider::snapshot).collect()
    }

    /// Return the next forced split direction or -1 for automatic.
    #[func]
    fn next_axis(&self) -> i32 {
        self.tree.next_axis.map_or(-1, EngineEnum::ord)
    }

    /// Arm one axis override, or clear it for an unknown axis.
    #[func]
    fn set_next_axis(&mut self, axis: i32) {
        self.tree.next_axis = Axis::try_from_ord(axis);
    }

    /// Return the root share for saving to the game profile.
    #[func]
    fn root_ratio(&self) -> f64 {
        self.tree.root_ratio()
    }

    /// Read a saved split preference and apply it to the root.
    #[func]
    fn set_root_ratio(&mut self, ratio: f64) {
        self.tree.set_root_ratio(ratio);
    }

    /// Retire every visible handle on this desk.
    #[func]
    fn clear(&mut self) {
        self.tree.clear();
    }

    /// Remember an existing leaf for subsequent insertion.
    #[func]
    fn focus(&mut self, number: i64) {
        if let Some(slot) = Slot::new(number).filter(|slot| self.tree.order.contains(slot)) {
            self.tree.focused = Some(slot);
        }
    }

    /// Remove a closed window immediately, returning whether it existed.
    #[func]
    fn remove(&mut self, number: i64) -> bool {
        Slot::new(number).is_some_and(|slot| self.tree.retain(|window| window != slot))
    }

    /// Reconcile the live and hidden slot lists, returning a new ordered snapshot.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] requires owned Array handles")]
    fn layout(&mut self, room: Rect2, slots: AnyArray, focused: i64, gap: f64, hidden: AnyArray, minimum: Vector2) -> VarDictionary {
        self.tree
            .layout(room, &Slot::read(&slots), Slot::new(focused), gap, &Slot::read(&hidden), minimum);
        self.tree.projection.frames.snapshot()
    }

    /// Apply a physical pointer coordinate to a visible divider.
    #[func]
    fn drag(&mut self, identifier: i64, pointer: Vector2) -> bool {
        self.tree.drag(identifier, pointer)
    }

    /// Rebalance a divider when its handle is double-clicked.
    #[func]
    fn reset(&mut self, identifier: i64) -> bool {
        self.tree.reset(identifier)
    }

    /// Toggle an existing split or the next split direction.
    #[func]
    fn toggle_split(&mut self, number: i64) -> bool {
        Slot::new(number).is_some_and(|slot| self.tree.toggle_split(slot))
    }

    /// Move a single edge in the dominant direction of the requested vector.
    #[func]
    fn resize(&mut self, number: i64, direction: Vector2, pixels: f64) -> bool {
        if !direction.is_finite() || direction == Vector2::ZERO {
            return false;
        }
        let axis = long_axis(direction.abs());
        let side = Edge::from_direction(direction[axis]);
        Slot::new(number).is_some_and(|slot| self.tree.resize(slot, axis, Some(side), pixels))
    }

    /// Grow or shrink a pane regardless of the side occupied by its closest divider.
    #[func]
    fn resize_by(&mut self, number: i64, axis: i32, pixels: f64) -> bool {
        let (Some(slot), Some(axis)) = (Slot::new(number), Axis::try_from_ord(axis)) else {
            return false;
        };
        self.tree.resize(slot, axis, None, pixels)
    }

    /// Swap two visible leaf occupants.
    #[func]
    fn swap(&mut self, first: i64, second: i64) -> bool {
        let (Some(first), Some(second)) = (Slot::new(first), Slot::new(second)) else {
            return false;
        };
        self.tree.swap(first, second)
    }

    /// Swap with the next projected window in the requested direction.
    #[func]
    fn swap_direction(&mut self, number: i64, direction: Vector2) -> bool {
        Slot::new(number).is_some_and(|slot| self.tree.swap_direction(slot, direction))
    }

    /// Identify a directional neighbor, returning -1 at a workspace boundary.
    #[func]
    fn neighbor(&self, number: i64, direction: Vector2) -> i64 {
        Slot::new(number)
            .and_then(|slot| neighbor(&self.tree.projection.frames, slot, direction))
            .map_or(-1, Slot::number)
    }

    /// Apply the same directional ranking to a mix of floating and tiled rectangles.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] requires an owned Dictionary handle")]
    fn neighbor_in(windows: AnyDictionary, number: i64, direction: Vector2) -> i64 {
        let Some(slot) = Slot::new(number) else {
            return -1;
        };
        let frames = Frames {
            entries: windows
                .iter_shared()
                .filter_map(|(key, value)| Some((Slot::new(key.try_to::<i64>().ok()?)?, value.try_to::<Rect2>().ok()?)))
                .collect(),
        };
        neighbor(&frames, slot, direction).map_or(-1, Slot::number)
    }
}
