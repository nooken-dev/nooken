//! Physical units, occlusion, first-placement policy and the existing viewport boundaries.

use godot::builtin::math::ApproxEq;
use godot::builtin::{Basis, Rect2, Transform3D, Vector2, Vector3, real};

use super::arc::{self, Avatar, Obstacle, Panel};
use super::{Occupancy, Preview, Screen, Slot, arrange, free_slot, markers, remember_view};
use crate::surface::{MAX_SCALE, MIN_SCALE, RIM, SIZE};

/// Stable fixture identifier in the same range as the desktop capture slots.
fn slot(identifier: i64) -> Slot {
    Slot::new(identifier).expect("fixture identifiers are nonnegative")
}

/// Stock-shaped, newly tiled desktop window.
fn screen(identifier: i64) -> Screen {
    Screen {
        slot: slot(identifier),
        aperture: SIZE,
        scale: 1.0,
        flat: SIZE * 222.0,
        placed: false,
    }
}

/// A row in front of the origin, looking back toward it.
fn origin() -> Avatar {
    Avatar::new(Vector3::ZERO, 0.0)
}

#[test]
fn initial_rows_face_the_avatar_in_each_heading() {
    let feet = Vector3::new(8.0, 1.0, -5.0);
    for heading in [-2.2, 0.0, 0.5, 2.7] {
        let avatar = Avatar::new(feet, heading);
        let center = avatar.initial(0);
        let offset = center.origin - feet;
        assert!(offset.dot(-avatar.facing.col_c()) > 1.0);
        assert!(offset.dot(avatar.facing.col_a()).abs() < 1.0e-5);
        assert!(center.basis.col_c().dot(avatar.facing.col_c()) > 0.9);
        assert!(center.basis.col_c().y < 0.0);
        let bottom = center * (Vector3::DOWN * (SIZE.y * 0.5 + RIM));
        assert!((bottom.y - feet.y - 1.82).abs() < 1.0e-5);
        let next = avatar.initial(3);
        assert!(next.basis.approx_eq(&center.basis));
        assert!((next.origin.y - center.origin.y - SIZE.y - 2.0 * RIM - 0.28).abs() < 1.0e-5);
    }
}

#[test]
fn matching_wings_turn_inward_and_the_vertical_neighbour_keeps_scale() {
    let avatar = origin();
    let center = avatar.initial(0);
    let panel = Panel::new(SIZE, 1.0);
    for (direction, index) in [(Vector2::LEFT, 1), (Vector2::RIGHT, 2)] {
        let side = panel.beside(center, direction);
        assert!(side.approx_eq(&avatar.initial(index)));
        assert!((center.affine_inverse() * side.origin).x * direction.x > SIZE.x);
        assert!(side.basis.col_c().dot(center.basis.col_a()) * direction.x < 0.0);
        assert!(side.basis.col_c().y < 0.0);
    }
    let above = panel.beside(center, Vector2::UP);
    assert_eq!(above.basis, center.basis);
    assert!(above.origin.y - center.origin.y > SIZE.y);
    assert!(panel.beside(above, Vector2::DOWN).approx_eq(&center));
}

#[test]
fn an_extra_wide_wing_stays_ahead_of_the_avatar() {
    let center = Panel::new(SIZE, 1.0);
    let wide = Panel::new(Vector2::new(14.0, 1.8), 4.0);
    let poses = origin().arrange(&[center, wide, wide]);
    for side in &poses[1..] {
        assert!(side.origin.z > 0.0);
        assert!(side.basis.get_scale().approx_eq(&(Vector3::ONE * 4.0)));
    }
}

#[test]
fn height_of_the_tallest_panel_sets_the_next_row() {
    let panels = [
        Panel::new(SIZE, 1.0),
        Panel::new(SIZE, 2.0),
        Panel::new(SIZE, 0.5),
        Panel::new(SIZE, 1.0),
    ];
    let poses = origin().arrange(&panels);
    let bottom = Vector3::DOWN * (SIZE.y * 0.5 + RIM);
    let first_top = poses[1] * -bottom;
    let next_bottom = poses[3] * bottom;
    assert!((next_bottom.y - first_top.y - 0.28).abs() < 1.0e-5);
    assert!(((poses[1] * bottom).y - 1.82).abs() < 1.0e-5);
}

#[test]
fn fit_uses_the_shorter_pixel_ratio_clamps_the_result_and_preserves_edits() {
    let view = |flat, placed| origin().bring(Panel::fitted(SIZE, 0.75, flat, placed)).basis.get_scale();
    for (flat, expected) in [
        (Vector2::ONE, MIN_SCALE),
        (SIZE * Vector2::new(666.0, 444.0), 2.0),
        (SIZE * 2300.0, MAX_SCALE),
    ] {
        assert!(view(flat, false).approx_eq(&(Vector3::ONE * expected)));
        assert!(view(flat, true).approx_eq(&(Vector3::ONE * 0.75)));
    }
    assert!(view(Vector2::ZERO, false).approx_eq(&(Vector3::ONE * 0.75)));
}

#[test]
fn remember_logical_pixels_only_invalidates_an_automatic_frame_after_a_change() {
    let size = Vector2::new(1200.0, 800.0);
    let density = Vector2::new(1.5, 2.0);
    let flat = Vector2::new(800.0, 400.0);
    let observe = |previous, frame| remember_view(true, size, density, previous, frame, true);
    assert_eq!(observe(flat, Vector2::ZERO), Some((flat, true)));
    assert_eq!(observe(Vector2::ZERO, Vector2::ZERO), Some((flat, true)));
    assert_eq!(observe(size, Vector2::ZERO), Some((flat, false)));
    assert_eq!(observe(size, SIZE), Some((flat, true)));
    assert_eq!(remember_view(false, size, density, flat, SIZE, true), None);
    assert_eq!(remember_view(false, size, density, flat, SIZE, false), Some((flat, false)));
    assert_eq!(remember_view(true, size, Vector2::ZERO, flat, SIZE, false), None);
    assert_eq!(remember_view(true, Vector2::ZERO, density, flat, SIZE, false), None);
}

#[test]
fn gather_moves_only_the_selected_slot_to_the_front() {
    let order = |requested| {
        let mut screens = [7, 2, 8, 1, 5].map(screen);
        let poses = arrange(&origin(), &mut screens, requested, false);
        assert_eq!(poses.len(), screens.len());
        screens.map(|entry| entry.slot.number())
    };
    assert_eq!(order(Some(slot(1))), [1, 7, 2, 8, 5]);
    assert_eq!(order(Some(slot(33))), [7, 2, 8, 1, 5]);
    assert_eq!(order(None), [7, 2, 8, 1, 5]);
    assert!(arrange(&origin(), &mut [], None, false).is_empty());
}

#[test]
fn entering_arrange_preserves_custom_desks_but_places_fresh_tiles() {
    let mut active = screen(8);
    active.placed = true;
    let mut neighbour = screen(4);
    let edit = |other| arrange(&origin(), &mut [other, active], Some(active.slot), true);
    assert_eq!(edit(neighbour).len(), 2);
    neighbour.placed = true;
    assert!(edit(neighbour).is_empty());
    neighbour.placed = false;
    neighbour.flat = Vector2::ZERO;
    assert!(edit(neighbour).is_empty());
    assert!(arrange(&origin(), &mut [active], Some(active.slot), true).is_empty());
    assert!(arrange(&origin(), &mut [active, neighbour], Some(slot(6)), true).is_empty());
}

#[test]
fn headroom_covers_all_four_corners_even_with_legacy_bank() {
    let axes = Basis::from_axis_angle(Vector3::RIGHT, -0.25) * Basis::from_axis_angle(Vector3::BACK, 0.42);
    let pose = Transform3D::new(axes.scaled(Vector3::ONE * 1.3), Vector3::new(1.0, -2.0, 5.0));
    let lifted = arc::clear_cap(2.0, SIZE, pose);
    let half = SIZE * 0.5 + Vector2::ONE * RIM;
    let mut lowest = real::INFINITY;
    for horizontal in [-half.x, half.x] {
        for vertical in [-half.y, half.y] {
            lowest = lowest.min((lifted * Vector3::new(horizontal, vertical, 0.0)).y);
        }
    }
    assert!((lowest - 3.82).abs() < 1.0e-5);
    assert_eq!(arc::clear_cap(2.0, SIZE, lifted), lifted);
    assert_eq!(lifted.basis, pose.basis);
}

#[test]
fn resizing_is_reversible_and_respects_reshaped_cases() {
    let pose = origin().initial(0);
    let grown = arc::resize(0.0, SIZE, pose, 1.0, false, 1.0);
    assert!(grown.origin.y > pose.origin.y);
    let restored = arc::resize(0.0, SIZE, grown, 1.1, false, -1.0);
    assert!(restored.basis.approx_eq(&pose.basis));
    let wide = arc::resize(0.0, SIZE * Vector2::new(2.0, 1.0), pose, 1.0, true, 48.0);
    assert!(wide.basis.get_scale().approx_eq(&(Vector3::ONE * 2.0)));
}

#[test]
fn facing_the_player_preserves_scale_and_resets_the_pitch() {
    let scale = Vector3::ONE * 1.75;
    let axes = arc::face(Vector3::new(5.0, -3.0, 0.0), scale);
    assert!(axes.get_scale().approx_eq(&scale));
    assert!(axes.col_c().x > 1.6 && axes.col_c().y < 0.0);
    assert!(axes.col_a().y.abs() < 1.0e-6);
}

#[test]
fn occlusion_uses_the_candidate_plane_and_a_separate_depth_band() {
    let pose = origin().initial(1);
    let blocker = |offset| Obstacle {
        aperture: SIZE,
        pose: pose.translated_local(offset),
    };
    assert!(!arc::has_room(pose, SIZE, &[blocker(Vector3::ZERO)]));
    assert!(!arc::has_room(pose, SIZE, &[blocker(Vector3::BACK * 0.09)]));
    assert!(arc::has_room(pose, SIZE, &[blocker(Vector3::BACK * 0.11)]));
    assert!(arc::has_room(pose, SIZE, &[blocker(Vector3::RIGHT * 3.4)]));
    let singular = Transform3D::new(Basis::from_scale(Vector3::ZERO), Vector3::ZERO);
    assert!(!arc::has_room(singular, SIZE, &[]));
}

#[test]
fn all_add_handles_share_a_snapshot_and_only_the_occupied_side_disappears() {
    let center = origin().initial(0);
    let left = Obstacle {
        aperture: SIZE,
        pose: origin().initial(1),
    };
    let right = center * (Vector3::RIGHT * SIZE.x * 0.5);
    let above = center * (Vector3::UP * SIZE.y * 0.5);
    let directions = [Vector2::LEFT, Vector2::UP, Vector2::RIGHT];
    let open: Vec<_> = markers::open_edges(center, SIZE, 1.0, &directions, &[left]).collect();
    assert_eq!(open, [(Vector2::UP, above), (Vector2::RIGHT, right)]);
}

#[test]
fn toolbar_safe_regions_respect_exclusive_right_and_bottom_edges() {
    let viewport = Rect2::from_components(0.0, 0.0, 1000.0, 654.0);
    assert!(!markers::clipped(viewport, &[]));
    assert!(!markers::clipped(
        viewport,
        &[Vector2::new(65.0, 147.0), Vector2::new(934.0, 543.0)]
    ));
    assert!(markers::clipped(viewport, &[Vector2::new(935.0, 150.0)]));
    assert!(markers::clipped(viewport, &[Vector2::new(90.0, 544.0)]));
    assert!(markers::clipped(Rect2::from_components(0.0, 0.0, 30.0, 10.0), &[Vector2::ONE]));
    let size = Vector2::new(20.0, 20.0);
    assert!(markers::label(Vector2::new(240.0, 105.0), size, 654.0).is_none());
    assert_eq!(
        markers::label(Vector2::new(240.0, 106.0), size, 654.0),
        Some(Vector2::new(230.0, 96.0))
    );
    let at = |edge, direction| markers::button(viewport.size, viewport.center(), edge, direction, size);
    assert_eq!(at(Vector2::new(700.0, 327.0), Vector2::RIGHT), Some(Vector2::new(724.0, 317.0)));
    assert_eq!(at(Vector2::new(500.0, 180.0), Vector2::UP), Some(Vector2::new(490.0, 133.0)));
    assert!(at(Vector2::new(500.0, 150.0), Vector2::UP).is_none());
}

#[test]
fn pending_slots_cannot_replace_their_source_or_a_starting_client() {
    let states = [
        (slot(0), "starting"),
        (slot(3), "live"),
        (slot(1), "closed"),
        (slot(2), "error"),
        (slot(5), ""),
    ]
    .map(|(identifier, label)| (identifier, Occupancy::from_host(&label)));
    assert_eq!(free_slot(states.into_iter(), None), Some(slot(1)));
    assert_eq!(free_slot(states.into_iter(), Some(slot(1))), Some(slot(2)));
    assert_eq!(free_slot(states[..2].iter().copied(), None), None);
    assert_eq!(free_slot(states[4..].iter().copied(), None), Some(slot(5)));
    assert_eq!(Preview::start(slot(3), slot(3)), None);
    assert_eq!(
        Preview::start(slot(3), slot(1)),
        Some(Preview {
            anchor: slot(3),
            target: slot(1)
        })
    );
}
