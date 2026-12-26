//! Projection, cropping and case geometry operate on pure Godot value types.

use godot::builtin::math::ApproxEq;
use godot::builtin::{Basis, EulerOrder, Rect2i, Transform3D, Vector2, Vector2i, Vector3};

use super::hit::{Hit, Picker};
use super::{MAX_TILT, RIM, SIZE, Screen, limited_scale, source_rect, upright_angles};
use crate::geometry::Slot;

/// Simulate a captured desktop app whose top rows contain a native caption.
fn client() -> Screen {
    let mut screen = Screen::default();
    screen.fit(Rect2i::from_components(3, 32, 640, 360), SIZE, false);
    screen
}

#[test]
fn old_rotations_keep_heading_but_drop_roll_and_limit_pitch() {
    for sign in [-1.0, 1.0] {
        let angles = Vector3::new(sign * 0.85, -sign * 1.3, 0.4);
        let basis = Basis::from_euler(EulerOrder::YXZ, angles) * Basis::from_scale(Vector3::new(1.2, 2.1, 0.5));
        assert!(upright_angles(basis).approx_eq(&Vector3::new(sign * MAX_TILT, angles.y, 0.0)));
    }
    assert_eq!(upright_angles(Basis::from_scale(Vector3::ZERO)), Vector3::ZERO);
}

#[test]
fn aspect_and_legacy_scales_preserve_both_dimension_limits() {
    let wide = Some(SIZE * Vector2::new(2.0, 0.5));
    assert!((limited_scale(wide, 1.0, 0.1) - 0.36).abs() < 1e-6);
    assert!((limited_scale(wide, 1.0, 6.0) - 2.0).abs() < 1e-6);
    assert!((limited_scale(None, 1.0, 6.0) - 4.0).abs() < 1e-6);
    assert!((limited_scale(wide, 3.0, 1.25) - 3.0).abs() < 1e-6);
    assert!((limited_scale(wide, 0.2, 0.9) - 0.2).abs() < 1e-6);
    assert!((limited_scale(wide, 0.2, 1.1) - 0.22).abs() < 1e-6);
    assert!((limited_scale(wide, 1.2, f64::NAN) - 1.2).abs() < 1e-6);
    assert!((limited_scale(None, f64::INFINITY, 1.0) - 1.0).abs() < 1e-6);
}

#[test]
fn only_a_known_caption_is_removed_and_small_clients_retain_the_toolbar() {
    let size = Vector2i::new(480, 800);
    assert_eq!(source_rect(size, true, 144.0), Rect2i::from_components(3, 48, 474, 749));
    assert_eq!(source_rect(size, false, 144.0), Rect2i::new(Vector2i::ZERO, size));
    for pixel_density in [f64::NAN, f64::INFINITY, -1.0, f64::MAX] {
        assert_eq!(source_rect(size, true, pixel_density), Rect2i::new(Vector2i::ZERO, size));
    }
    for tiny in [Vector2i::new(119, 800), Vector2i::new(480, 132)] {
        assert_eq!(source_rect(tiny, true, 96.0), Rect2i::new(Vector2i::ZERO, tiny));
    }
    assert_eq!(source_rect(Vector2i::new(-10, 500), true, 96.0), Rect2i::default());
}

#[test]
fn every_screen_tracks_the_aperture_and_texture_independently() {
    let mut screen = client();
    let portrait = Rect2i::from_components(0, 0, 400, 800);
    screen.fit(portrait, Vector2::ZERO, false);
    assert!(screen.aperture.approx_eq(&Vector2::new(0.9, 1.8)));
    assert_eq!(screen.aperture, screen.content);
    screen.fit(portrait, SIZE, false);
    assert_eq!(screen.aperture, SIZE);
    assert!(screen.content.approx_eq(&Vector2::new(0.9, 1.8)));
    assert!(matches!(
        screen.ray(Transform3D::IDENTITY, Vector3::new(1.0, 0.0, 1.0), Vector3::FORWARD, false, false),
        Some(Hit::Front {
            inside: false,
            pixel: None,
            ..
        })
    ));
    screen.fit(portrait, SIZE, true);
    assert_eq!(screen.content, SIZE);
    screen.fit(Rect2i::default(), Vector2::ZERO, false);
    assert!(matches!(
        screen.ray(Transform3D::IDENTITY, Vector3::BACK, Vector3::FORWARD, false, false),
        Some(Hit::Front {
            inside: true,
            pixel: None,
            ..
        })
    ));
}

#[test]
fn world_distance_and_native_pixels_survive_scaled_turned_parents() {
    let screen = client();
    let basis = Basis::from_axis_angle(Vector3::UP, 0.55) * Basis::from_scale(Vector3::new(1.5, 2.0, 3.0));
    let pose = Transform3D::new(basis, Vector3::new(-3.0, 4.0, 6.0));
    let direction = -basis.col_c().normalized();
    for (local, pixel) in [
        (Vector3::new(-1.598, 0.898, 2.0), Vector2i::new(3, 32)),
        (Vector3::new(1.598, -0.898, 2.0), Vector2i::new(642, 391)),
    ] {
        let hit = screen.ray(pose, pose * local, direction, false, false);
        assert!(matches!(hit, Some(Hit::Front {distance, pixel:Some(at), inside:true, ..})
            if (distance - 6.0).abs() < 1e-5 && at == pixel));
    }
}

#[test]
fn pointer_capture_can_leave_the_client_but_cannot_return_out_of_bounds_pixels() {
    let screen = client();
    let corner = Vector3::new(-10.0, -10.0, 2.0);
    assert_eq!(screen.ray(Transform3D::IDENTITY, corner, Vector3::FORWARD, false, true), None);
    assert!(matches!(screen.ray(Transform3D::IDENTITY, corner, Vector3::FORWARD, true, false),
        Some(Hit::Front { inside:false, pixel:Some(pixel), .. }) if pixel == Vector2i::new(3, 391)));
    let edge = Vector3::new(1.6, 0.0, 2.0);
    assert!(matches!(
        screen.ray(Transform3D::IDENTITY, edge, Vector3::FORWARD, false, false),
        Some(Hit::Front {
            inside: false,
            pixel: None,
            ..
        })
    ));
}

#[test]
fn edge_on_and_rear_grabs_are_only_available_to_the_layout_editor() {
    let screen = client();
    let from_side = Vector3::new(2.0, 0.0, -0.04);
    let pose = Transform3D::IDENTITY;
    assert_eq!(screen.ray(pose, from_side, Vector3::LEFT, false, false), None);
    assert!(matches!(screen.ray(pose, from_side, Vector3::LEFT, false, true),
        Some(Hit::Case { distance }) if (distance - (0.4 - RIM)).abs() < 1e-5));
    assert_eq!(screen.ray(pose, Vector3::FORWARD, Vector3::BACK, false, false), None);
    assert_eq!(
        screen.ray(pose, Vector3::FORWARD, Vector3::BACK, false, true),
        Some(Hit::Case { distance: 1.0 })
    );
    assert_eq!(screen.ray(pose, from_side, Vector3::LEFT, true, true), None);
    assert_eq!(
        screen.ray(pose, Vector3::ZERO, Vector3::RIGHT, false, true),
        Some(Hit::Case { distance: 0.0 })
    );
}

#[test]
fn unprojectable_and_invalid_rays_are_misses() {
    let screen = client();
    let invalid = Transform3D::new(Basis::from_scale(Vector3::ZERO), Vector3::ZERO);
    assert_eq!(screen.ray(invalid, Vector3::BACK, Vector3::FORWARD, false, false), None);
    for direction in [Vector3::ZERO, Vector3::RIGHT, Vector3::BACK, Vector3::new(f32::NAN, 0.0, -1.0)] {
        assert_eq!(screen.ray(Transform3D::IDENTITY, Vector3::BACK, direction, false, true), None);
    }
}

#[test]
fn projection_preserves_every_view_ray_and_ends_on_departure() {
    let mut screen = client();
    let pose = Transform3D::new(Basis::from_axis_angle(Vector3::RIGHT, 0.25), Vector3::new(1.5, 0.5, -5.0));
    let mut camera = Transform3D::IDENTITY;
    assert_eq!(screen.projection(pose, camera, 0.05, false), None);
    screen.recall = Some(camera.origin);
    let visual = screen.projection(pose, camera, 0.05, false).unwrap();
    for corner in [Vector3::new(1.6, -0.9, 0.0), Vector3::new(-1.6, 0.9, 0.0)] {
        let ray = pose * corner - camera.origin;
        let projected = pose * (visual * corner) - camera.origin;
        assert!(ray.normalized().approx_eq(&projected.normalized()));
        assert!(projected.length() < ray.length());
    }
    camera.origin.x = 0.21;
    assert!(screen.projection(pose, camera, 0.05, true).is_some());
    assert!(screen.recall.is_some());
    assert_eq!(screen.projection(pose, camera, 0.05, false), None);
    assert_eq!(screen.projection(pose, Transform3D::IDENTITY, 0.05, false), None);
}

#[test]
fn native_pixels_roundtrip_through_the_screen_plane_even_when_letterboxed() {
    let mut screen = client();
    screen.fit(screen.source, Vector2::new(1.7, 3.9), false);
    for column in [3, 4, 320, 641, 642] {
        for row in [32, 33, 180, 390, 391] {
            let expected = Vector2i::new(column, row);
            let local = screen.local_point(expected.to_vector2());
            let hit = screen.ray(Transform3D::IDENTITY, local + Vector3::BACK, Vector3::FORWARD, false, false);
            assert!(matches!(hit, Some(Hit::Front { inside:true, pixel:Some(pixel), .. }) if expected == pixel));
        }
    }
}

#[test]
fn picking_respects_clips_and_draw_order_and_favors_the_nearest_foreground_screen() {
    let screen = client();
    let pose = |distance| Transform3D::new(Basis::IDENTITY, Vector3::FORWARD * distance);
    let slot = |number| Slot::new(number).unwrap();
    let mut query = Picker::new(Vector3::ZERO, Vector3::FORWARD, 0.05, 10.0, false);
    query.consider(slot(1), &screen, pose(0.04), false);
    query.consider(slot(2), &screen, pose(10.0), true);
    assert!(query.closest().is_none());
    query.consider(slot(3), &screen, pose(0.05), false);
    query.consider(slot(4), &screen, pose(0.05), false);
    assert_eq!(query.closest().unwrap().0, slot(3));
    query.consider(slot(5), &screen, pose(9.0), true);
    query.consider(slot(6), &screen, pose(4.0), true);
    query.consider(slot(7), &screen, pose(0.1), false);
    query.consider(slot(8), &screen, pose(4.0), true);
    assert_eq!(query.closest().unwrap().0, slot(6));
}
