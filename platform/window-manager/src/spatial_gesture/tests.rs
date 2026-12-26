//! Regressions for capture ownership and world-space geometry without a running camera.

use godot::builtin::math::ApproxEq;
use godot::builtin::{Basis, EulerOrder, Rect2, Transform3D, Vector2, Vector3};
use godot::global::MouseButton;

use super::geometry::{corners, depth_step, edge_at, nudge, place};
use super::{ButtonAction, Completion, Operation, Press, Ray, Resize, Sensitivity, Slot};
use crate::surface::{MAX_TILT, RIM, SIZE};

#[test]
fn editor_depth_follows_the_view_ray_and_clamps_both_ends() {
    let eye = Vector3::new(7.0, 1.0, -3.0);
    let ray = Vector3::new(0.6, 0.0, -0.8);
    let center = eye + ray * 3.0;
    let closer = depth_step(center, eye, true);
    assert!(closer.approx_eq(&(eye + ray * 2.62)));
    assert!(depth_step(closer, eye, false).approx_eq(&center));
    assert!(depth_step(eye + ray, eye, true).approx_eq(&(eye + ray * 0.9)));
    assert!(depth_step(eye + ray * 59.9, eye, false).approx_eq(&(eye + ray * 60.0)));
    assert_eq!(depth_step(eye, eye, true), eye);
}

/// Stock input values from the spatial settings, with fractional angular speeds.
const RATES: Sensitivity = Sensitivity {
    threshold: 5.0,
    turn: 0.3,
    tilt: 0.125,
};

/// A stationary camera looking through the center of a stock panel.
fn press(edge: Vector2) -> Press {
    let origin = Vector3::new(0.0, 2.0, -6.0);
    Press {
        slot: Slot::new(3).unwrap(),
        pose: Transform3D::new(Basis::IDENTITY, origin),
        point: Vector2::new(100.0, 150.0),
        camera: Transform3D::IDENTITY,
        ray: Ray {
            origin: Vector3::new(0.0, 2.0, 0.0),
            direction: Vector3::FORWARD,
        },
        distance: 6.0,
        edge,
        aperture: SIZE,
    }
}

#[test]
fn coalesced_release_crosses_the_threshold_without_opening_a_panel() {
    let mut capture = press(Vector2::ZERO).capture(MouseButton::LEFT, false).unwrap();
    let end = capture.start + Vector2::new(3.0, 4.0);
    assert_eq!(
        capture.button(MouseButton::LEFT, false, end, 1.0, 1.09),
        ButtonAction::UpdateAndFinish
    );
    assert!(capture.sample(end, false, false, RATES));
    let mut changed = capture.original;
    changed.origin.x += 0.15;
    assert_eq!(capture.finish(changed, false), Completion::Save);
}

#[test]
fn an_editor_selects_on_tap_and_only_refits_after_resize() {
    for (button, edge, expected) in [
        (MouseButton::LEFT, Vector2::RIGHT, Completion::Fit),
        (MouseButton::LEFT, Vector2::ZERO, Completion::Place),
        (MouseButton::RIGHT, Vector2::RIGHT, Completion::Place),
    ] {
        let tap = press(edge).capture(button, false).unwrap();
        let mut pose = tap.original;
        assert_eq!(tap.finish(pose, true), Completion::Select);
        let mut drag = press(edge).capture(button, false).unwrap();
        assert!(drag.sample(Vector2::ZERO, true, false, RATES));
        pose.origin.z -= 1.0;
        assert_eq!(drag.finish(pose, true), expected);
    }
    let pick = press(Vector2::RIGHT).capture(MouseButton::RIGHT, false).unwrap();
    let original = pick.original;
    assert_eq!(pick.finish(original, false), Completion::Pick);
}

#[test]
fn only_center_drags_own_depth_and_an_unplaced_drag_stays_a_drag() {
    for (button, edge) in [(MouseButton::LEFT, Vector2::RIGHT), (MouseButton::RIGHT, Vector2::ZERO)] {
        let mut capture = press(edge).capture(button, false).unwrap();
        assert_eq!(
            capture.button(MouseButton::WHEEL_UP, true, capture.start, 1.0, 1.09),
            ButtonAction::Consume
        );
        assert!(!capture.dragging);
    }
    let mut hit = press(Vector2::ZERO);
    hit.ray.origin.x = 0.75;
    let mut capture = hit.capture(MouseButton::LEFT, false).unwrap();
    for (button, factor, expected) in [
        (MouseButton::WHEEL_UP, 0.5, 6.0 / 1.09_f64.sqrt()),
        (MouseButton::WHEEL_UP, 100.0, 0.7),
        (MouseButton::WHEEL_DOWN, 100.0, 60.0),
    ] {
        assert_eq!(capture.button(button, true, capture.start, factor, 1.09), ButtonAction::Update);
        let Operation::Move { offset, depth } = capture.operation else {
            panic!("lost the move grab")
        };
        assert!((depth - expected).abs() < 1e-9);
        assert_eq!(offset, Vector3::new(-0.75, 0.0, 0.0));
    }
    let original = capture.original;
    assert_eq!(capture.finish(original, false), Completion::Select);
}

#[test]
fn fractional_turn_rates_survive_the_half_degree_label_boundary() {
    let mut capture = press(Vector2::ZERO).capture(MouseButton::RIGHT, false).unwrap();
    let end = capture.start + Vector2::RIGHT * 105.0;
    assert!(capture.sample(end, true, false, RATES));
    // Rounding the configured 0.3 to f32 before multiplying flips this label to 32.
    let turn = capture.turn().unwrap();
    assert!((turn.degrees() - 31.0).abs() < 1e-6);
    let faster = Sensitivity { turn: 0.6, ..RATES };
    assert!(capture.sample(end + Vector2::RIGHT * 100.0, true, false, faster));
    assert!((capture.turn().unwrap().angles.y.to_degrees() - 91.5).abs() < 1e-5);
}

#[test]
fn turning_clears_legacy_roll_and_changes_only_the_active_axis() {
    let mut hit = press(Vector2::ONE);
    let scale = Vector3::new(0.75, 1.25, 0.8);
    hit.pose.basis = Basis::from_euler(EulerOrder::YXZ, Vector3::new(0.05, -0.7, 0.2)) * Basis::from_scale(scale);
    let mut capture = hit.capture(MouseButton::RIGHT, false).unwrap();
    let start = capture.start;
    assert!(!capture.sample(start + Vector2::ONE, true, false, RATES));
    assert!(capture.sample(start + Vector2::new(100.0, 80.0), true, false, RATES));
    let turn = capture.turn().unwrap();
    let heading = turn.angles.y;
    assert!((turn.degrees() - 30.0).abs() < 1e-6);
    let pose = turn.pose(capture.original);
    assert!(pose.basis.get_scale().approx_eq(&scale));
    assert_eq!(pose.origin, capture.original.origin);
    assert!(pose.basis.orthonormalized().get_euler().z.abs() < 1e-6);
    let stop = start + Vector2::new(200.0, 500.0);
    assert!(capture.sample(stop, true, true, RATES));
    assert!((capture.turn().unwrap().angles.x - MAX_TILT).abs() < 1e-6);
    assert!(capture.sample(stop + Vector2::new(30.0, -8.0), false, false, RATES));
    let turn = capture.turn().unwrap();
    assert!((turn.angles.y - heading).abs() < 1e-6);
    assert!((turn.degrees() - 19.0).abs() < 1e-6);
    assert!(capture.sample(start, true, true, RATES));
    assert!((capture.turn().unwrap().angles.x + MAX_TILT).abs() < 1e-6);
}

#[test]
fn all_eight_grips_preserve_their_opposite_point() {
    let pose = press(Vector2::ZERO).pose;
    let edges = [
        Vector2::new(-1.0, 1.0),
        Vector2::ONE,
        Vector2::new(1.0, -1.0),
        -Vector2::ONE,
        Vector2::LEFT,
        Vector2::RIGHT,
        Vector2::UP,
        Vector2::DOWN,
    ];
    let bounds = SIZE * 0.5 + Vector2::ONE * (RIM * 0.6);
    let projected = corners(pose, SIZE).map(|point| {
        let local = point - pose.origin;
        Vector2::new(local.x, -local.y) * 100.0
    });
    for edge in edges {
        let grip = bounds * edge;
        assert_eq!(edge_at(&projected, Vector2::new(grip.x, -grip.y) * 100.0, 12.0), edge);
        let ray = |at: Vector2| Ray {
            origin: Vector3::new(at.x, at.y + pose.origin.y, 0.0),
            direction: Vector3::FORWARD,
        };
        let resize = Resize::new(pose, SIZE, edge, ray(grip)).unwrap();
        let tangent = (Vector2::ONE - edge.abs()) * 0.35;
        let changed = resize.pose(pose, ray(grip * 1.5 + tangent), None).unwrap();
        let opposite = Vector3::new(-grip.x, -grip.y, 0.0);
        assert!((changed * opposite).approx_eq(&(pose * opposite)));
        assert!(changed.basis.get_scale().approx_eq(&(Vector3::ONE * 1.25)));
    }
}

#[test]
fn stretched_frames_limit_scale_and_a_parallel_ray_preserves_the_current_pose() {
    let mut hit = press(Vector2::RIGHT);
    hit.aperture *= Vector2::new(2.0, 0.5);
    hit.ray.origin.x = hit.aperture.x * 0.5 + RIM * 0.6;
    let resize = Resize::new(hit.pose, hit.aperture, hit.edge, hit.ray).unwrap();
    let mut ray = hit.ray;
    ray.origin.x *= 9.0;
    let changed = resize.pose(hit.pose, ray, Some(hit.aperture)).unwrap();
    assert!(changed.basis.get_scale().approx_eq(&(Vector3::ONE * 2.0)));
    ray.direction = Vector3::RIGHT;
    assert!(resize.pose(hit.pose, ray, None).is_none());
    ray.direction = Vector3::BACK;
    assert!(resize.pose(hit.pose, ray, None).is_none());
    hit.ray = ray;
    assert_eq!(hit.capture(MouseButton::LEFT, false).unwrap().edge(), Vector2::ZERO);
}

#[test]
fn thin_panels_retain_a_draggable_center_and_corner_priority() {
    let points = [
        Vector2::ZERO,
        Vector2::new(20.0, 1.0),
        Vector2::new(18.0, 6.0),
        Vector2::new(1.0, 6.0),
    ];
    assert_eq!(edge_at(&points, Vector2::new(10.0, 3.0), 32.0), Vector2::ZERO);
    assert_eq!(edge_at(&points, Vector2::new(19.9, 1.0), 32.0), Vector2::ONE);
    assert_eq!(edge_at(&points, Vector2::new(10.0, 0.5), 32.0), Vector2::DOWN);
    assert_eq!(edge_at(&points[..3], Vector2::ONE, 12.0), Vector2::ZERO);
    assert_eq!(edge_at(&[Vector2::ZERO; 4], Vector2::ZERO, 12.0), Vector2::ZERO);
}

#[test]
fn the_whole_frame_clears_the_floor_and_the_nearest_corner_clears_the_camera() {
    let mut pose = press(Vector2::ZERO).pose;
    pose.origin.y = -2.0;
    pose.basis = Basis::from_euler(EulerOrder::YXZ, Vector3::new(0.35, 0.9, -0.4));
    let placed = place(pose, SIZE, Transform3D::IDENTITY, 0.05, 2.0).unwrap();
    let lowest = corners(placed, SIZE).map(|point| point.y).into_iter().reduce(f32::min).unwrap();
    assert!((lowest - 2.025).abs() < 1e-5);
    pose.origin.z = -1.0;
    assert!(place(pose, SIZE, Transform3D::IDENTITY, 0.05, 0.0).is_none());
    pose.basis = Basis::IDENTITY;
    assert!(place(pose, SIZE, Transform3D::IDENTITY, 1.0, 0.0).is_none());
    pose.origin.z = -0.25;
    assert!(place(pose, SIZE, Transform3D::IDENTITY, 0.05, 0.0).is_none());
}

#[test]
fn keyboard_nudges_use_camera_pixels_and_stay_in_a_nonzero_viewport() {
    let room = Rect2::new(Vector2::new(10.0, 20.0), Vector2::new(1600.0, 960.0));
    assert_eq!(
        nudge(room.center(), Vector2::RIGHT, 48.0, room),
        room.center() + Vector2::RIGHT * 48.0
    );
    assert_eq!(nudge(room.position, -Vector2::ONE, 48.0, room), room.position + Vector2::ONE * 32.0);
    let tiny = Rect2::new(Vector2::ZERO, Vector2::ONE * 48.0);
    assert_eq!(nudge(tiny.end(), Vector2::ONE, 48.0, tiny), tiny.center());
}

#[test]
fn malformed_probes_do_not_capture_or_place_a_window() {
    let mut hit = press(Vector2::ZERO);
    hit.ray.direction = Vector3::ZERO;
    assert!(hit.capture(MouseButton::LEFT, false).is_none());
    let mut hit = press(Vector2::ZERO);
    hit.camera.basis = Basis::from_scale(Vector3::ZERO);
    assert!(place(hit.pose, SIZE, hit.camera, 0.1, 0.0).is_none());
    assert!(hit.capture(MouseButton::RIGHT, false).is_none());
    let mut hit = press(Vector2::ZERO);
    hit.aperture = Vector2::ZERO;
    assert!(place(hit.pose, hit.aperture, hit.camera, 0.1, 0.0).is_none());
    assert!(hit.capture(MouseButton::LEFT, false).is_none());
}

#[test]
fn a_press_owns_only_its_button_and_a_tap_keeps_the_panel_automatic() {
    assert!(press(Vector2::ZERO).capture(MouseButton::MIDDLE, false).is_none());
    let mut capture = press(Vector2::ZERO).capture(MouseButton::LEFT, false).unwrap();
    let at = capture.start + Vector2::ONE;
    assert!(!capture.sample(at, true, false, RATES));
    assert_eq!(capture.button(MouseButton::RIGHT, false, at, 1.0, 1.09), ButtonAction::Consume);
    assert_eq!(capture.button(MouseButton::LEFT, false, at, 1.0, 1.09), ButtonAction::Finish);
    let original = capture.original;
    assert_eq!(capture.finish(original, false), Completion::Open);
}
