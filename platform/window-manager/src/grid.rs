//! Shared geometry for the tiled desktop, floating snap targets and the layout preview.

use godot::builtin::{Array, RealConv, Rect2, VarDictionary, Vector2, Vector2Axis as Axis, real};
use godot::prelude::{GodotClass, ToGodot, godot_api};

use super::geometry::{WorkArea, fitted_gap, perpendicular, pixel_area};

/// Select the primary divider for a pair or a three-pane arrangement.
/// A particularly wide or tall triple has three equal panes.
pub(crate) fn primary_axis(room: Rect2, count: u32) -> Option<Axis> {
    let aspect = f64::from(room.size.x) / f64::from(room.size.y);
    if count == 2 || (count == 3 && aspect > 0.64 && aspect < 2.2) {
        Some(if aspect >= 1.0 { Axis::X } else { Axis::Y })
    } else {
        None
    }
}

impl WorkArea {
    /// Keep each side readable, reverting to an equal split for invalid saved fractions.
    fn weight(&self, axis: Axis, free: f64, ratio: f64) -> f64 {
        let lower = (f64::from(self.minimum[axis]) / free.max(1.0)).clamp(0.2, 0.5);
        if ratio.is_finite() { ratio.clamp(lower, 1.0 - lower) } else { 0.5 }
    }

    /// Track the center of the divider while saving a fraction independent of the gap.
    pub(crate) fn split_ratio(&self, count: u32, pointer: Vector2) -> f64 {
        let Some(axis) = primary_axis(self.room, count) else {
            return 0.5;
        };
        let length = self.room.size[axis];
        let gap = fitted_gap(length, 2, self.gap);
        let free = (f64::from(length) - gap).max(1.0);
        let position = f64::from(pointer[axis]) - f64::from(self.room.position[axis]) - gap * 0.5;
        self.weight(axis, free, position / free)
    }

    /// Project a pane onto one axis. Rounding the shared boundaries spends each pixel once.
    fn part(&self, mut area: Rect2, axis: Axis, index: u32, count: u32, ratio: f64) -> Rect2 {
        let gap = fitted_gap(area.size[axis], count, self.gap);
        let free = f64::from(area.size[axis]) - f64::from(count - 1) * gap;
        let boundary = |edge: u32| {
            if count == 2 && edge == 1 {
                (free * self.weight(axis, free, ratio)).round()
            } else {
                (free * f64::from(edge) / f64::from(count)).round()
            }
        };
        let start = boundary(index);
        area.position[axis] += real::from_f64(start + f64::from(index) * gap);
        area.size[axis] = real::from_f64(boundary(index + 1) - start);
        area
    }

    /// Favor complete rows of landscape windows within the available width and height.
    fn rows(&self, count: u32) -> u32 {
        if count == 3 {
            return if self.room.size.x > self.room.size.y { 1 } else { 3 };
        }
        let capacity = |axis: Axis| {
            ((f64::from(self.room.size[axis]) + self.gap) / (f64::from(self.minimum[axis]) + self.gap))
                .floor()
                .max(1.0)
        };
        let maximum = capacity(Axis::Y).min(f64::from(count));
        let minimum = (f64::from(count) / capacity(Axis::X)).ceil().min(maximum);
        let ideal = (1.3 * f64::from(count) * f64::from(self.room.size.y) / f64::from(self.room.size.x)).sqrt();
        let mut rows = 1;
        let mut lowest_cost = f64::INFINITY;
        for candidate in 1..=count {
            let height = f64::from(candidate);
            if height < minimum {
                continue;
            }
            if height > maximum {
                break;
            }
            let cost = (ideal - height).abs() + if count.is_multiple_of(candidate) { 0.0 } else { 0.16 };
            if cost < lowest_cost {
                lowest_cost = cost;
                rows = candidate;
            }
        }
        rows
    }

    /// Emit frames in slot order directly into the caller's snapshot.
    pub(crate) fn layout(&self, count: u32, ratio: f64, mut emit: impl FnMut(Rect2)) {
        if let Some(axis) = primary_axis(self.room, count) {
            emit(self.part(self.room, axis, 0, 2, ratio));
            let remainder = self.part(self.room, axis, 1, 2, ratio);
            for index in 0..count - 1 {
                emit(self.part(remainder, perpendicular(axis), index, count - 1, 0.5));
            }
            return;
        }
        if count <= 1 {
            if count == 1 {
                emit(self.room);
            }
            return;
        }
        let rows = self.rows(count);
        let mut remaining = count;
        for row in 0..rows {
            let band = self.part(self.room, Axis::Y, row, rows, 0.5);
            let columns = remaining.div_ceil(rows - row);
            for column in 0..columns {
                emit(self.part(band, Axis::X, column, columns, 0.5));
            }
            remaining -= columns;
        }
    }

    /// Snap from either side of the outer margin. A corner wins over top-edge maximization.
    pub(crate) fn snap(&self, pointer: Vector2, distance: f64) -> Option<Rect2> {
        if !pointer.is_finite() || !distance.is_finite() || distance < 0.0 {
            return None;
        }
        let margin = self.room.grow(real::from_f64(distance));
        if !margin.encloses(Rect2::new(pointer, Vector2::ZERO)) {
            return None;
        }
        let delta = (pointer - self.room.position).abs().coord_min((pointer - self.room.end()).abs());
        let horizontal = f64::from(delta.x) <= distance;
        let vertical = f64::from(delta.y) <= distance;
        let center = self.room.center();
        if horizontal {
            let half = self.part(self.room, Axis::X, u32::from(pointer.x >= center.x), 2, 0.5);
            return Some(if vertical {
                self.part(half, Axis::Y, u32::from(pointer.y >= center.y), 2, 0.5)
            } else {
                half
            });
        }
        vertical.then(|| {
            if pointer.y < center.y {
                self.room
            } else {
                self.part(self.room, Axis::Y, 1, 2, 0.5)
            }
        })
    }
}

/// Stateless Godot entry points shared by desktop interaction and settings previews.
#[derive(GodotClass)]
#[class(no_init, base = RefCounted)]
struct LandsideGrid;

#[godot_api]
impl LandsideGrid {
    /// Return the Godot axis ordinal or -1 for a grid without a draggable divider.
    #[func]
    fn split_axis(room: Rect2, count: i64) -> i32 {
        pixel_area(room)
            .and_then(|area| primary_axis(area, u32::try_from(count).ok()?))
            .map_or(-1, |axis| axis as i32)
    }

    /// Convert a pointer in physical pixels into the desk's preferred split.
    #[func]
    fn split_ratio(room: Rect2, count: i64, pointer: Vector2, gap: f64, minimum: Vector2) -> f64 {
        let (Some(grid), Ok(count)) = (WorkArea::new(room, gap, minimum), u32::try_from(count)) else {
            return 0.5;
        };
        grid.split_ratio(count, pointer)
    }

    /// Build an ordered slot-to-frame dictionary without retaining any Godot containers.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] requires owned Array handles")]
    fn tiles(room: Rect2, slots: Array<i64>, gap: f64, ratio: f64, minimum: Vector2) -> VarDictionary {
        let mut frames = VarDictionary::new();
        if let (Some(grid), Ok(count)) = (WorkArea::new(room, gap, minimum), u32::try_from(slots.len())) {
            let mut order = slots.iter_shared();
            grid.layout(count, ratio, |frame| {
                if let Some(slot) = order.next() {
                    frames.set(&slot.to_variant(), &frame.to_variant());
                }
            });
        }
        frames
    }

    /// Return the preview target or the empty-rectangle sentinel outside snap zones.
    #[func]
    fn snap(room: Rect2, pointer: Vector2, distance: f64, gap: f64, minimum: Vector2) -> Rect2 {
        WorkArea::new(room, gap, minimum)
            .and_then(|grid| grid.snap(pointer, distance))
            .unwrap_or_default()
    }
}

#[cfg(test)]
mod tests;
