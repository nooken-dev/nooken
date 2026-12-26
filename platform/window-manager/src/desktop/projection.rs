//! Build final placement from the layout snapshot and the currently displayed viewport.

use godot::builtin::{Rect2, Vector2};

use super::{Presentation, Slot};
use crate::geometry::WorkArea;

/// A snap is anchored to workspace edges, independent of pixel density and screen size.
pub(crate) fn anchor(room: Rect2, selected: Rect2) -> Option<Vector2> {
    if !selected.has_area() || selected == room {
        return None;
    }
    let mut edge = Vector2::new(0.5, 0.5);
    if selected.size.x < room.size.x {
        edge.x = if selected.position.x <= room.position.x { 0.0 } else { 1.0 };
    }
    if selected.size.y < room.size.y {
        edge.y = if selected.position.y <= room.position.y { 0.0 } else { 1.0 };
    }
    Some(edge)
}

/// Resolve an anchored frame after monitor, margin or dock changes.
pub(crate) fn snapped(area: &WorkArea, edge: Vector2) -> Option<Rect2> {
    area.snap(area.room.position + area.room.size * edge, 1.0)
}

/// A compact conversation remains centered on the physical pixel grid.
pub(super) fn conversation(room: Rect2, fraction: Vector2) -> Rect2 {
    let size = (room.size * fraction.clamp(Vector2::new(0.3, 0.3), Vector2::ONE)).round();
    Rect2::new((room.center() - size * 0.5).round(), size)
}

/// Override the ordinary layout only for the client occupying the viewport.
pub(super) fn placement(
    mode: Presentation,
    slot: Slot,
    area: Rect2,
    viewport: Vector2,
    compact: Option<Vector2>,
    ordinary: Rect2,
) -> Rect2 {
    if mode.maximized() != Some(slot) {
        return ordinary;
    }
    match mode {
        _ if mode.fullscreen_slot() == Some(slot) => Rect2::new(Vector2::ZERO, viewport),
        Presentation::Conversation(_) => compact.map_or(area, |fraction| conversation(area, fraction)),
        _ => area,
    }
}
