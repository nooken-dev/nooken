//! Perspective-correct input and animation regression checks.

use godot::builtin::{Basis, Projection, Rect2, Transform3D, Vector2, Vector3, real};

use super::{Destination, Panel, Quad};

/// A tilted, off-center screen at a known distance.
fn monitor() -> Transform3D {
    Transform3D::new(Basis::from_axis_angle(Vector3::UP, 0.95), Vector3::new(0.7, -0.5, -4.0))
}

/// Camera looks down -Z.
fn projected(lens: Projection) -> Quad {
    Quad::project(
        monitor(),
        Vector2::new(3.2, 1.8),
        Transform3D::IDENTITY,
        lens,
        Vector2::new(1600.0, 900.0),
        0.05,
    )
    .unwrap()
}

/// Render one point on the same plane that the fragment shader uses.
fn pixel(quad: Quad, texture_coordinates: Vector2) -> Vector2 {
    let [top_left, top_right, _, bottom_left] = quad.0;
    let point = top_left + (top_right - top_left) * texture_coordinates.x + (bottom_left - top_left) * texture_coordinates.y;
    Vector2::new(point.x, point.y) / point.z
}

#[test]
fn animated_pointer_and_image_match_over_tilt_density_and_lens_changes() {
    let perspective = Projection::create_perspective(60.0, 16.0 / 9.0, 0.05, 100.0, false);
    let orthogonal = Projection::create_orthogonal(-4.0, 4.0, -2.25, 2.25, 0.05, 100.0);
    let client = Rect2::from_components(264.0, 156.0, 960.0, 540.0);
    for lens in [perspective, orthogonal] {
        let world = projected(lens);
        for density in [
            Vector2::ONE,
            Vector2::splat(1.25),
            Vector2::splat(2.0),
            Vector2::new(1.125_439_6, 1.125),
        ] {
            for step in 0..=20_u16 {
                let weight = real::from(step) / 20.0;
                let quad = world.frame(client, client, density, weight).unwrap();
                for texture_coordinates in [Vector2::ZERO, Vector2::ONE, Vector2::new(0.7, 0.4), Vector2::new(-0.25, 1.1)] {
                    let at = pixel(quad, texture_coordinates);
                    let actual = quad.uv(at).unwrap();
                    assert!(((texture_coordinates - actual) * client.size).length() < 0.002);
                    if step == 20 {
                        assert!(at.distance_to((client.position + client.size * texture_coordinates) / density) < 0.001);
                    }
                }
            }
        }
    }
}

#[test]
fn grazing_back_facing_and_clipped_clients_do_not_start_a_capture() {
    let lens = Projection::create_perspective(60.0, 16.0 / 9.0, 0.05, 100.0, false);
    let origin = Transform3D::IDENTITY;
    let viewport = Vector2::new(1920.0, 1080.0);
    let mut pose = monitor();
    pose.origin = Vector3::new(0.0, 0.0, -0.1);
    assert!(Quad::project(pose, Vector2::ONE, origin, lens, viewport, 0.05).is_none());
    assert!(Quad::project(origin, Vector2::ONE, origin, lens, viewport, 0.05).is_none());
    pose.origin = Vector3::BACK;
    assert!(Quad::project(pose, Vector2::ONE, origin, lens, viewport, 0.05).is_none());
    assert!(Quad::checked([Vector3::ZERO; 4]).is_none());
    let line = Quad([Vector3::BACK; 4]);
    assert_eq!(line.uv(Vector2::ZERO), None);
    assert!(line.frame(Rect2::default(), Rect2::default(), Vector2::ZERO, 0.5).is_none());
}

#[test]
fn clip_title_bar_before_perspective_divide_and_maintain_contiguous_uvs() {
    let quad = Quad([
        Vector3::new(0.0, 0.0, -0.5),
        Vector3::new(400.0, 0.0, 0.5),
        Vector3::new(400.0, 240.0, 1.5),
        Vector3::new(0.0, 240.0, 0.5),
    ]);
    let polygon = quad.polygon().unwrap();
    assert_eq!(polygon.vertex_count, 5);
    for (index, texture_coordinates) in polygon.uvs[..polygon.vertex_count].iter().enumerate() {
        assert!(
            texture_coordinates.x >= 0.0 && texture_coordinates.y >= 0.0 && texture_coordinates.x <= 1.0 && texture_coordinates.y <= 1.0
        );
        assert!(polygon.positions[index].is_finite());
        assert!(pixel(quad, *texture_coordinates).distance_to(polygon.positions[index]) < 0.02);
    }
    assert!(Quad([Vector3::FORWARD; 4]).polygon().is_none());
}

#[test]
fn reversing_mid_open_uses_the_actual_frame_and_proportional_time() {
    let world = projected(Projection::create_perspective(60.0, 16.0 / 9.0, 0.05, 100.0, false));
    let mut open = Panel::start(world, Destination::Desktop, 0.2, 100, None);
    assert!(!open.advance(100_100));
    assert!((open.current - 0.5).abs() < 1e-5);
    let mut close = Panel::start(world, Destination::World, 0.2, 100_100, Some(&open));
    assert!((open.current - close.current).abs() < 1e-5);
    assert!(!close.advance(150_100));
    assert!((close.current - 0.25).abs() < 1e-5);
    assert!(close.advance(200_100));
    assert!(close.current.abs() < 1e-5);
}

#[test]
fn a_held_client_never_moves_between_button_press_and_release() {
    let world = projected(Projection::create_perspective(60.0, 16.0 / 9.0, 0.05, 100.0, false));
    let mut panel = Panel::start(world, Destination::Desktop, 0.2, 0, None);
    assert!(!panel.advance(20_000));
    let at_press = panel.current;
    panel.hold(true, 21_000);
    assert!(!panel.advance(2_000_000));
    assert!((panel.current - at_press).abs() < 1e-6);
    panel.hold(false, 2_000_000);
    assert!(!panel.advance(2_020_000));
    assert!(panel.current > at_press && panel.current < 0.2);
    assert!(panel.advance(2_180_000));
    assert!((panel.current - 1.0).abs() < 1e-6);
    assert!(Panel::start(world, Destination::Desktop, 0.0, 0, None).advance(0));
}
