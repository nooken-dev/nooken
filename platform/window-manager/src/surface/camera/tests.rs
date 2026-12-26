//! Verify the fit geometrically and sample flights at distinct refresh rates.

use godot::builtin::math::ApproxEq;
use godot::builtin::{Basis, Transform3D, Vector2, Vector3, real};

use super::{Flight, Lens, RIM};

/// Convert a world position into viewport coordinates from the temporary lens.
fn project(lens: &Lens, view: Transform3D, point: Vector3) -> Vector2 {
    let local = view.affine_inverse() * point;
    assert!(local.z < 0.0);
    lens.viewport * 0.5 + Vector2::new(local.x, -local.y) / (-local.z * lens.slope)
}

#[test]
fn focus_preserves_room_for_the_sidebar_and_centers_the_case() {
    let lens = Lens::new(Vector2::new(1280.0, 720.0), 65.0).unwrap();
    let axis = Basis::from_axis_angle(Vector3::UP, 1.1) * Basis::from_scale(Vector3::new(1.8, 0.75, 1.0));
    let pose = Transform3D::new(axis, Vector3::new(8.0, 1.6, -3.0));
    let size = Vector2::new(3.2, 1.8);
    let view = lens.focus(pose, size, Vector2::new(92.0, 64.0), 260.0).unwrap();
    let center = project(&lens, view, pose.origin);
    assert!(center.distance_to(Vector2::new(510.0, 360.0)) < 1e-3);
    let left = project(&lens, view, pose * Vector3::new(-size.x * 0.5 - RIM, 0.0, 0.0));
    assert!((left.x - 46.0).abs() < 1e-3);
}

#[test]
fn asymmetrical_tilted_desks_and_player_fit_in_wide_and_tall_overviews() {
    let player = Vector3::new(-15.0, 2.0, 16.0);
    let frames = [
        (
            Transform3D::new(Basis::from_axis_angle(Vector3::UP, -1.35), Vector3::new(6.0, 2.0, -4.0)),
            Vector2::new(7.0, 4.0),
        ),
        (
            Transform3D::new(Basis::from_axis_angle(Vector3::RIGHT, 0.3), Vector3::new(-4.0, 8.0, -7.0)),
            Vector2::new(2.0, 10.0),
        ),
    ];
    for viewport in [Vector2::new(1920.0, 1080.0), Vector2::new(650.0, 1100.0)] {
        let lens = Lens::new(viewport, 70.0).unwrap();
        let padding = Vector2::new(90.0, 152.0);
        let group = lens.overview(player, -2.3, 12.0, padding, frames).unwrap();
        assert!(group.center.approx_eq(&(group.pose * (Vector3::FORWARD * group.distance))));
        let check = |point| {
            let pixel = project(&lens, group.pose, point);
            let inset = pixel.coord_min(viewport - pixel) - padding;
            assert!(inset.x >= -0.002 && inset.y >= -0.002, "pixel={pixel}, viewport={viewport}");
        };
        check(player);
        for (pose, aperture) in frames {
            let half = aperture * 0.5 + Vector2::splat(RIM);
            for horizontal in [-half.x, half.x] {
                for vertical in [-half.y, half.y] {
                    check(pose * Vector3::new(horizontal, vertical, 0.0));
                }
            }
        }
    }
}

#[test]
fn camera_rejects_degenerate_viewports_and_missing_lenses() {
    assert!(Lens::new(Vector2::ZERO, 75.0).is_none());
    for field_of_view in [0.0, real::NAN, 180.0, -60.0] {
        assert!(Lens::new(Vector2::ONE, field_of_view).is_none());
    }
    let lens = Lens::new(Vector2::ONE, 75.0).unwrap();
    assert!(lens.focus(Transform3D::IDENTITY, Vector2::ZERO, Vector2::ZERO, 0.0).is_none());
    let feet = Vector3::new(1.0, -0.75, 6.0);
    let group = lens.overview(feet, 1.0, 0.0, Vector2::ZERO, []).unwrap();
    assert!((group.distance - 6.0).abs() < 1e-6);
    assert!(feet.approx_eq(&group.center));
}

#[test]
fn flight_has_exact_endpoints_independent_of_tick_rate() {
    let first = Transform3D::IDENTITY;
    let end = Transform3D::new(Basis::from_axis_angle(Vector3::UP, 1.2), Vector3::new(-3.0, 2.0, 7.0));
    for rate in [24, 60, 120, 144] {
        let mut flight = Flight::start(first, end, 0.24);
        let mut pose = flight.advance(0.0);
        assert_eq!(pose, first);
        for _ in 0..rate {
            let before = pose.origin.distance_to(end.origin);
            pose = flight.advance(1.0 / f64::from(rate));
            assert!(pose.origin.distance_to(end.origin) <= before + 1e-5);
            if flight.settled() {
                break;
            }
        }
        assert_eq!(pose, end);
        assert_eq!(flight.advance(20.0), end);
    }
    for invalid in [f64::NAN, 0.0, -1.0] {
        assert_eq!(Flight::start(first, end, invalid).advance(0.0), end);
    }
}

#[test]
fn interrupted_flight_begins_at_last_drawn_pose_and_pausing_prevents_drift() {
    let mut flight = Flight::start(Transform3D::IDENTITY, Transform3D::new(Basis::IDENTITY, Vector3::BACK), 0.24);
    let halfway = flight.advance(0.12);
    assert!((halfway.origin.z - 0.875).abs() < 1e-6);
    for noop in [0.0, f64::NAN, -1.0] {
        assert_eq!(flight.advance(noop), halfway);
    }
    let mut retargeted = Flight::start(halfway, Transform3D::IDENTITY, 0.12);
    assert_eq!(retargeted.advance(0.0), halfway);
    assert_eq!(retargeted.advance(0.12), Transform3D::IDENTITY);
    assert!(retargeted.settled());
}
