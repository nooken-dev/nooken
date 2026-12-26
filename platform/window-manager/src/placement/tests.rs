//! Saved geometry regression tests.

use godot::builtin::{Basis, EulerOrder, Rect2, Transform3D, Vector2, Vector2i, Vector3};

use super::{Floating, Frame, MAX_SCALE, MIN_SCALE, Pose, snap};

#[test]
fn accepts_only_discrete_snap_coordinates() {
    assert_eq!(snap([0.0, 0.5]), Some(Vector2::new(0.0, 0.5)));
    assert_eq!(snap([1.0, 1.0]), Some(Vector2::ONE));
    assert_eq!(snap([0.5, 0.3]), None);
    assert_eq!(snap([f64::NAN, 0.0]), None);
}

#[test]
fn floating_coordinates_follow_changes_in_dock_position_and_available_size() {
    let old = Rect2::new(Vector2::new(15.0, 55.0), Vector2::new(1200.0, 800.0));
    let new = Rect2::new(Vector2::new(20.0, 10.0), Vector2::new(1918.0, 1080.0));
    let pixels = Vector2i::new(480, 240);
    let window = Floating::capture(old, Vector2::new(315.0, 455.0), pixels).unwrap();
    assert_eq!(window.relative, Vector2::new(0.25, 0.5));
    assert_eq!(window.position(new), Some(Vector2::new(500.0, 550.0)));
    assert_eq!(window.pixels, pixels);
    assert_eq!(window.position(Rect2::default()), None);
    assert_eq!(Floating::capture(Rect2::default(), old.position, pixels), None);
    assert_eq!(Floating::capture(old, Vector2::new(f32::INFINITY, 0.0), pixels), None);
    assert_eq!(
        Floating::capture(old, Vector2::new(-100.0, 900.0), pixels).unwrap().relative,
        Vector2::DOWN
    );
}

#[test]
fn saved_dimensions_are_bounded_before_integer_conversion() {
    let window = Floating::decode([2.0, -10.0, f64::MAX, f64::MIN]).unwrap();
    assert_eq!(window.relative, Vector2::RIGHT);
    assert_eq!(window.pixels, Vector2i::new(8192, 64));
    assert_eq!(Floating::decode([0.0, 1.0, 70.99, 5000.0]).unwrap().pixels, Vector2i::new(70, 4320));
    assert_eq!(Floating::decode([0.0, 1.0, f64::INFINITY, 128.0]), None);
    assert_eq!(Floating::decode([f64::NAN, 0.0, 640.0, 480.0]), None);
}

#[test]
fn leveling_a_legacy_screen_preserves_column_order_heading_origin_and_scale() {
    let scale = Vector3::new(1.1, 0.8, 1.2);
    let origin = Vector3::new(-4.0, 2.75, 0.125);
    let limit = 20.0_f32.to_radians();
    for tilt in [-1.1_f32, -0.1, 0.0, 0.2, 1.1] {
        for heading in [-3.0, -0.6, 0.0, 0.4, 3.1] {
            let rotated = Basis::from_euler(EulerOrder::YXZ, Vector3::new(tilt, heading, -0.72));
            let original = Transform3D::new(rotated * Basis::from_scale(scale), origin);
            let pose = Pose::new(original).unwrap();
            let decoded = Pose::decode(pose.encode().map(f64::from)).unwrap();
            assert_eq!(decoded.transform, original);
            let restored = decoded.upright(limit).unwrap();
            assert_eq!(restored.origin, origin);
            assert!((restored.basis.get_scale() - scale).length() < 0.000_01);
            let angles = restored.basis.orthonormalized().get_euler();
            assert!((angles - Vector3::new(tilt.clamp(-limit, limit), heading, 0.0)).length() < 0.000_01);
        }
    }
}

#[test]
fn invalid_or_degenerate_saved_transforms_never_reach_orthonormalization() {
    for scale in [
        Vector3::ZERO,
        Vector3::new(1.0, -1.0, 1.0),
        Vector3::splat(0.16),
        Vector3::splat(4.02),
    ] {
        assert!(Pose::new(Transform3D::new(Basis::from_scale(scale), Vector3::ZERO)).is_none());
    }
    for scale in [MIN_SCALE, MAX_SCALE] {
        assert!(Pose::new(Transform3D::new(Basis::from_scale(Vector3::splat(scale)), Vector3::ZERO)).is_some());
    }
    let pose = Pose::new(Transform3D::IDENTITY).unwrap();
    assert!(pose.upright(-0.1).is_none());
    assert!(pose.upright(f32::NAN).is_none());
    for index in 0..12 {
        for invalid in [f64::MAX, f64::NAN, f64::NEG_INFINITY] {
            let mut values = pose.encode().map(f64::from);
            values[index] = invalid;
            assert!(Pose::decode(values).is_none());
        }
    }
}

#[test]
fn legacy_screen_density_is_a_fallback_for_explicit_stretch_metadata() {
    let surface = Vector2::new(3.2, 1.8);
    let frame = |stretch, density| Frame::decode([2.8, 1.1], surface, stretch, density).unwrap();
    assert_eq!(
        frame(None, Some(220.0)),
        Frame {
            extent: Vector2::new(2.8, 1.1),
            stretch: true
        }
    );
    assert!(!frame(Some(false), Some(220.0)).stretch);
    assert!(frame(Some(true), None).stretch);
    assert!(!frame(None, Some(0.0)).stretch);
    assert!(!frame(None, Some(f64::INFINITY)).stretch);
    for invalid in [[-1.0, 1.0], [0.0, 4.0], [100.0, 1.0], [1.0, 50.0], [f64::NAN, 1.0]] {
        assert_eq!(Frame::decode(invalid, surface, None, None), None);
    }
}
