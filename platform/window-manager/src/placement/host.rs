//! Physical Windows work areas and Wayland mode changes for the game and its video popout.
//!
//! Unlike an in-game tile, a host window must leave room for operating system decorations.
//! Persist the fraction of unused space on each edge so moving or removing a display never
//! restores a client into coordinates belonging to another monitor.

mod bindings;
mod output;
mod wayland;

#[cfg(test)]
mod tests;

use godot::builtin::{RealConv, Rect2i, Vector2, Vector2i, real};

/// The six fields of an existing window record, independent of Godot array ownership.
#[derive(Debug, PartialEq)]
struct Placement {
    /// Monitor index at the time of the save.
    screen: i32,
    /// Horizontal and vertical offsets as fractions of available travel.
    offset: [f64; 2],
    /// Client size without the operating system frame, in physical pixels.
    size: Vector2i,
    /// Maximize the main window after restoring its ordinary geometry.
    maximized: bool,
}

impl Placement {
    /// Preserve exact pixels on the same monitor. A window with no room to move is centered on a larger monitor.
    fn capture(screen: i32, work: Rect2i, outer: Rect2i, size: Vector2i) -> Self {
        let travel = work.size - outer.size;
        let offset = outer.position - work.position;
        let fraction = |distance, free| {
            if free > 0 {
                (f64::from(distance) / f64::from(free)).clamp(0.0, 1.0)
            } else {
                0.5
            }
        };
        Self {
            screen,
            offset: [fraction(offset.x, travel.x), fraction(offset.y, travel.y)],
            size,
            maximized: false,
        }
    }

    /// Track the monitor of a maximized window without replacing the geometry used by Restore.
    fn maximize(previous: Option<Self>, screen: i32, default_size: Vector2i) -> Self {
        Self {
            screen,
            offset: previous.as_ref().map_or([0.5; 2], |saved| saved.offset),
            size: previous.map_or(default_size, |saved| saved.size),
            maximized: true,
        }
    }
}

/// A removed monitor falls back to the game display, even while the host reports no outputs.
fn screen_slot(saved: Option<&Placement>, fallback: i32, count: i32) -> i32 {
    saved
        .map(|placement| placement.screen)
        .filter(|screen| (0..count).contains(screen))
        .unwrap_or_else(|| fallback.clamp(0, count.saturating_sub(1).max(0)))
}

/// Client coordinates after accounting for the taskbar and the window manager's frame.
struct WorkArea {
    /// First usable client pixel, which may be on a monitor with negative coordinates.
    start: Vector2i,
    /// Largest client that leaves room for the frame.
    available: Vector2i,
}

impl WorkArea {
    /// The frame position is the top-left inset and its size is the sum of both insets.
    fn new(work: Rect2i, frame: Rect2i) -> Self {
        Self {
            start: work.position + frame.position,
            available: (work.size - frame.size).coord_max(Vector2i::ONE),
        }
    }

    /// Keep the entire title bar reachable on displays smaller than the usual minimum.
    fn minimum(&self, minimum: Vector2i) -> Vector2i {
        minimum.coord_min(self.available)
    }

    /// Honor a saved edge anchor after resolution changes or constrain the proposed client to this monitor.
    fn fit(&self, minimum: Vector2i, proposed: Rect2i, saved: Option<&Placement>) -> Rect2i {
        let desired = saved.map_or(proposed.size, |record| record.size);
        let size = desired.coord_max(minimum).coord_min(self.available);
        let travel = self.available - size;
        let position = if let Some(record) = saved {
            let [horizontal, vertical] = record.offset.map(real::from_f64);
            self.start + (travel.to_vector2() * Vector2::new(horizontal, vertical)).round().to_vector2i()
        } else {
            proposed.position.clamp(self.start, self.start + travel)
        };
        Rect2i::new(position, size)
    }
}
