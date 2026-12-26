//! Arrange controls in viewport pixels. Only the camera performs projection.

use godot::builtin::{Rect2, Transform3D, Vector2, Vector3, real};

use super::arc::{Obstacle, Panel, has_room};

/// Return the shared edge of each unoccupied neighbour. All directions use
/// the same snapshot so the scene visits each visible case only once per tick.
pub(super) fn open_edges<'a>(
    pose: Transform3D,
    aperture: Vector2,
    scale: real,
    directions: &'a [Vector2],
    obstacles: &'a [Obstacle],
) -> impl Iterator<Item = (Vector2, Vector3)> + 'a {
    let panel = Panel::new(aperture, scale);
    directions.iter().copied().filter_map(move |direction| {
        if !has_room(panel.beside(pose, direction), aperture, obstacles) {
            return None;
        }
        let edge = aperture * direction * 0.5;
        Some((direction, pose * Vector3::new(edge.x, -edge.y, 0.0)))
    })
}

/// Keep each numbered tag away from the top and bottom toolbars.
pub(super) fn label(projected: Vector2, size: Vector2, height: real) -> Option<Vector2> {
    let at = projected - size * 0.5;
    (at.y > 95.0 && at.y < height - 119.0).then(|| at.round())
}

/// Position an add button outside the case and inside its safe interaction area.
pub(super) fn button(viewport: Vector2, center: Vector2, edge: Vector2, direction: Vector2, size: Vector2) -> Option<Vector2> {
    let away = (edge - center).try_normalized().unwrap_or(Vector2::ZERO);
    let at = edge + away * if direction.y == 0.0 { 34.0 } else { 37.0 };
    let margins = Vector2::new(26.0, 114.0);
    let room = Rect2::new(margins, viewport - 2.0 * margins);
    room.contains_point(at).then(|| (at - size * 0.5).round())
}

/// Preserve the current zoom until a projected resize grip would be clipped.
/// A projection behind the camera yields no points and cannot trigger a reframe.
pub(super) fn clipped(viewport: Rect2, points: &[Vector2]) -> bool {
    let room = viewport.grow_individual(-65.0, -147.0, -65.0, -110.0);
    points.iter().any(|point| !room.contains_point(*point))
}
