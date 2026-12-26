//! Primary input regression traces. Companion outputs use the same capture implementation.

use godot::builtin::{Vector2, Vector2i};
use godot::global::MouseButton;

use super::{Focus, Input, Pointer, Route, Slot};

/// A live foreground press on the first application.
fn press() -> Pointer {
    let slot = Slot::new(0).unwrap();
    Pointer {
        slot,
        hit: Some(slot),
        pixel: Vector2i::new(15, 17),
        button: MouseButton::LEFT,
        pressed: true,
        live: true,
        unbounded: false,
    }
}

#[test]
fn keyboard_ownership_tracks_acknowledgements_and_drops_every_unmatched_release() {
    let mut seat = Input::default();
    assert!(seat.request(false, false));
    assert!(!seat.allows_key(77, true));
    seat.focused(true);
    assert!(!seat.allows_key(77, false));
    assert!(seat.allows_key(77, true));
    seat.keys.insert(77);
    assert!(seat.allows_key(77, false));
    assert!(!seat.allows_key(77, false));
    seat.keys.insert(90);
    assert!(seat.blur());
    assert!(!seat.blur());
    seat.focused(true);
    assert!(!seat.allows_key(90, false));
    seat.keys.insert(42);
    seat.focused(false);
    assert_eq!(seat.focus, Focus::Idle);
    assert!(seat.keys.is_empty());
}

#[test]
fn resize_and_startup_wait_for_a_ready_client_and_host_focus_is_single_use() {
    let mut seat = Input::default();
    for (starting, resizing) in [(true, false), (false, true), (true, true)] {
        assert!(!seat.request(starting, resizing));
        assert_eq!(seat.focus, Focus::Pending);
        assert!(!seat.allows_key(1, true));
        assert!(!seat.blur());
    }
    for (current, available, expected) in [
        ("same", true, true),
        ("same", false, false),
        ("new", true, false),
        ("", true, false),
    ] {
        seat.returning = Some("same".to_string());
        assert_eq!(seat.restore(current, available), expected);
        assert!(!seat.restore("same", true));
    }
}

#[test]
fn an_active_press_cannot_be_moved_or_released_by_another_client() {
    let mut seat = Input::default();
    let mut event = press();
    assert_eq!(seat.route(&event), Route::Activate);
    seat.focused(true);
    assert_eq!(seat.route(&event), Route::Client);
    let other = Slot::new(1).unwrap();
    let at = Vector2::new(92.0, 103.0);
    seat.delivered(event.slot, event.button, true, false, at, event.pixel);
    assert!(seat.capture.is_none());
    seat.delivered(event.slot, event.button, true, true, at, event.pixel);
    assert!(seat.movable(event.slot));
    let old = seat.capture;
    seat.delivered(other, event.button, false, true, at, event.pixel);
    assert_eq!(seat.capture, old);
    event.hit = Some(other);
    assert_eq!(seat.route(&event), Route::Captured);
    event.slot = other;
    assert_eq!(seat.route(&event), Route::Consume);
    assert!(!seat.movable(other));
    assert!(seat.blur());
    assert!(seat.capture.is_none());
}

#[test]
fn drag_coordinates_can_leave_native_frames_and_left_button_keeps_its_press_anchor() {
    let mut seat = Input::default();
    let mut sample = press();
    let origin = Vector2::new(100.0, 90.0);
    seat.focused(true);
    seat.delivered(sample.slot, sample.button, true, true, origin, sample.pixel);
    sample.pixel = Vector2i::new(-45, 18);
    sample.pressed = false;
    sample.button = MouseButton::NONE;
    assert_eq!(seat.route(&sample), Route::Captured);
    sample.unbounded = true;
    assert_eq!(seat.route(&sample), Route::Client);
    seat.delivered(sample.slot, sample.button, false, true, origin * 2.0, sample.pixel);
    assert_eq!(seat.capture.unwrap().press, origin);
    assert_eq!(seat.pixel, sample.pixel);
    sample.hit = None;
    assert_eq!(seat.route(&sample), Route::Captured);
    sample.button = MouseButton::RIGHT;
    assert_eq!(seat.route(&sample), Route::Consume);
    sample.button = MouseButton::LEFT;
    assert_eq!(seat.route(&sample), Route::Captured);
    seat.delivered(sample.slot, sample.button, false, false, origin, sample.pixel);
    assert!(seat.capture.is_none());
}

#[test]
fn all_chords_release_independently_and_wheel_steps_never_capture() {
    let mut seat = Input::default();
    let mut sample = press();
    seat.focused(true);
    for wheel in [
        MouseButton::WHEEL_UP,
        MouseButton::WHEEL_DOWN,
        MouseButton::WHEEL_LEFT,
        MouseButton::WHEEL_RIGHT,
    ] {
        sample.button = wheel;
        sample.pressed = true;
        assert_eq!(seat.route(&sample), Route::Client);
        seat.delivered(sample.slot, wheel, true, true, Vector2::ONE, sample.pixel);
        assert!(seat.capture.is_none());
        sample.pressed = false;
        assert_eq!(seat.route(&sample), Route::Consume);
    }
    let buttons = [
        MouseButton::LEFT,
        MouseButton::RIGHT,
        MouseButton::MIDDLE,
        MouseButton::XBUTTON1,
        MouseButton::XBUTTON2,
    ];
    for button in buttons {
        seat.delivered(sample.slot, button, true, true, Vector2::ONE, sample.pixel);
    }
    assert!(!seat.movable(sample.slot));
    assert_eq!(seat.capture.unwrap().outstanding().count(), buttons.len());
    for button in buttons.into_iter().rev() {
        sample.button = button;
        assert_eq!(seat.route(&sample), Route::Client);
        seat.delivered(sample.slot, button, false, true, Vector2::ZERO, sample.pixel);
        assert_eq!(seat.route(&sample), Route::Consume);
    }
    assert!(seat.capture.is_none());
}

#[test]
fn inactive_clients_block_clicks_and_empty_space_is_distinct_from_another_window() {
    let seat = Input::default();
    let mut event = press();
    event.live = false;
    assert_eq!(seat.route(&event), Route::Consume);
    event.hit = Slot::new(1);
    assert_eq!(seat.route(&event), Route::Select);
    event.hit = None;
    assert_eq!(seat.route(&event), Route::Outside);
    event.pressed = false;
    event.button = MouseButton::NONE;
    assert_eq!(seat.route(&event), Route::Ignore);
}
