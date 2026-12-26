//! Physical-pixel conventions shared by the three tiling strategies.

use godot::builtin::{AnyArray, Rect2, VarDictionary, Vector2, Vector2Axis};
use godot::meta::ToGodot;

/// A snapshot of usable space and the live tile preferences for one reflow.
pub(super) struct WorkArea {
    /// Whole-pixel workspace after reserving the dock and margins.
    pub(super) room: Rect2,
    /// Desired separation in whole physical pixels.
    pub(super) gap: f64,
    /// Preferred tile size before the workspace forces it to shrink.
    pub(super) minimum: Vector2,
}

impl WorkArea {
    /// Accept only usable dimensions so every tiler can safely divide by the preferred size.
    pub(super) fn new(room: Rect2, gap: f64, minimum: Vector2) -> Option<Self> {
        let room = pixel_area(room)?;
        (minimum.is_finite() && minimum.x > 0.0 && minimum.y > 0.0).then_some(Self {
            room,
            gap: rounded_gap(gap),
            minimum,
        })
    }
}

/// A local window slot. The desktop's negative sentinel never enters a layout.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Ord, PartialOrd)]
pub(super) struct Slot(i64);

impl Slot {
    /// Decode a local identifier, including zero, at the Godot boundary.
    pub(super) fn new(number: i64) -> Option<Self> {
        (number >= 0).then_some(Self(number))
    }

    /// Preserve enumeration order while rejecting malformed entries in untyped arrays.
    pub(super) fn read(values: &AnyArray) -> Vec<Self> {
        values
            .iter_shared()
            .filter_map(|value| Self::new(value.try_to::<i64>().ok()?))
            .collect()
    }

    /// Recover the integer used in frame dictionaries and game commands.
    pub(super) fn number(self) -> i64 {
        self.0
    }
}

/// A compact ordered set of visible windows, retained between layout passes.
/// Keeping positions in Rust makes focus and resize independent of mutable snapshots.
#[derive(Default)]
pub(super) struct Frames {
    /// Traversal order also resolves ties when selecting a replacement window.
    pub(super) entries: Vec<(Slot, Rect2)>,
}

impl Frames {
    /// Find a projected window, skipping any hidden branch.
    pub(super) fn bounds(&self, slot: Slot) -> Option<Rect2> {
        self.entries.iter().find(|(window, _)| *window == slot).map(|(_, bounds)| *bounds)
    }

    /// Create a fresh ordered snapshot for Godot without retaining references to its contents.
    pub(super) fn snapshot(&self) -> VarDictionary {
        self.entries
            .iter()
            .map(|(slot, bounds)| (slot.number().to_variant(), bounds.to_variant()))
            .collect()
    }
}

/// Choose the long axis, with horizontal winning a tie.
pub(super) fn long_axis(size: Vector2) -> Vector2Axis {
    if size.x >= size.y { Vector2Axis::X } else { Vector2Axis::Y }
}

/// Keep whole pixels inside the work area, refusing empty or invalid bounds.
pub(super) fn pixel_area(room: Rect2) -> Option<Rect2> {
    let bounds = Rect2::from_position_end(room.position.ceil(), room.end().floor());
    (bounds.is_finite() && bounds.has_area()).then_some(bounds)
}

/// A negative or invalid gutter contributes no spacing.
fn rounded_gap(requested: f64) -> f64 {
    if requested.is_finite() { requested.round().max(0.0) } else { 0.0 }
}

/// Reserve at least as much space for each pane as for each gutter.
pub(super) fn fitted_gap(length: f32, count: u32, gap: f64) -> f64 {
    gap.min((f64::from(length) / (2.0 * f64::from(count) - 1.0)).floor())
}

/// Return the perpendicular axis of a two-dimensional split.
pub(super) fn perpendicular(axis: Vector2Axis) -> Vector2Axis {
    match axis {
        Vector2Axis::X => Vector2Axis::Y,
        Vector2Axis::Y => Vector2Axis::X,
    }
}

#[cfg(test)]
mod tests {
    use godot::builtin::Rect2;

    use super::pixel_area;

    #[test]
    fn fractional_bounds_round_inward_even_at_negative_origins() {
        let room = Rect2::from_components(-20.6, -2.5, 320.8, 201.4);
        assert_eq!(pixel_area(room), Some(Rect2::from_components(-20.0, -2.0, 320.0, 200.0)));
    }

    #[test]
    fn empty_and_non_finite_bounds_do_not_create_targets() {
        for width in [0.0, 0.5, -1.0, f32::NAN, f32::INFINITY] {
            assert_eq!(pixel_area(Rect2::from_components(0.0, 0.0, width, 80.0)), None);
        }
    }
}
