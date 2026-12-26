//! Client and frame capture, release ordering and keyboard ownership.

use godot::builtin::{Vector2, Vector2i};
use godot::global::{Key, MouseButton};
use godot::obj::EngineEnum;

use super::super::input::{KeyRoute, PointerRoute, Seat};
use super::slot;

#[test]
fn wheel_hover_and_rejected_presses_never_take_the_seat() {
    let mut seat = Seat::default();
    let client = slot(2);
    assert_eq!(seat.route(client, false), PointerRoute::Frame);
    assert_eq!(seat.route(client, true), PointerRoute::Focus);
    for (button, pressed, sent) in [
        (MouseButton::WHEEL_UP, true, true),
        (MouseButton::NONE, false, true),
        (MouseButton::LEFT, true, false),
        (MouseButton::RIGHT, false, true),
    ] {
        seat.delivered(client, button, pressed, sent, Vector2::ZERO, Vector2i::ZERO);
        assert_eq!(seat.grabbed(), None);
        assert!(!seat.can_take_move());
    }
}

#[test]
fn a_chord_retains_its_owner_until_the_last_release() {
    let mut seat = Seat::default();
    let original = slot(2);
    let neighbor = slot(3);
    seat.delivered(original, MouseButton::LEFT, true, true, Vector2::ONE, Vector2i::ZERO);
    assert_eq!(seat.route(original, true), PointerRoute::Client);
    assert_eq!(seat.route(neighbor, true), PointerRoute::Ignore);
    seat.frame(neighbor, true);
    seat.delivered(neighbor, MouseButton::LEFT, false, true, Vector2::ZERO, Vector2i::ZERO);
    assert_eq!(seat.grabbed(), Some(original));
    seat.delivered(original, MouseButton::RIGHT, true, true, Vector2::ZERO, Vector2i::ZERO);
    assert!(!seat.can_take_move());
    assert_eq!(seat.take_move(original), None);
    seat.delivered(original, MouseButton::LEFT, false, false, Vector2::ZERO, Vector2i::ONE);
    assert_eq!(seat.grabbed(), Some(original));
    seat.delivered(original, MouseButton::RIGHT, false, true, Vector2::ZERO, Vector2i::ONE);
    assert_eq!(seat.grabbed(), None);
    assert_eq!(seat.release(), None);
}

#[test]
fn a_native_move_transfers_the_grip_and_releases_at_the_last_client_pixel() {
    let mut seat = Seat::default();
    let client = slot(2);
    let grip = Vector2::new(42.0, 63.0);
    let last = Vector2i::new(225, 88);
    seat.delivered(client, MouseButton::LEFT, true, true, grip, Vector2i::ONE);
    seat.delivered(client, MouseButton::NONE, false, true, Vector2::ZERO, last);
    assert!(seat.can_take_move());
    assert_eq!(seat.take_move(slot(3)), None);
    let capture = seat.take_move(client).unwrap();
    assert_eq!(capture.press, grip);
    assert_eq!(capture.pixel, last);
    assert_eq!(capture.outstanding().collect::<Vec<_>>(), [MouseButton::LEFT]);
    assert_eq!(seat.route(client, false), PointerRoute::Frame);
    assert_eq!(seat.client(), None);
    seat.frame(client, false);
    assert_eq!(seat.grabbed(), None);
}

#[test]
fn losing_an_output_releases_all_buttons_once_and_discards_stale_claims() {
    let mut seat = Seat::default();
    let client = slot(0);
    let buttons = [
        MouseButton::LEFT,
        MouseButton::RIGHT,
        MouseButton::MIDDLE,
        MouseButton::XBUTTON1,
        MouseButton::XBUTTON2,
    ];
    for button in buttons {
        seat.delivered(client, button, true, true, Vector2::ZERO, Vector2i::ONE);
    }
    assert_eq!(seat.key(client, Some(client), 20, true, false, "close"), KeyRoute::Close);
    let capture = seat.release().unwrap();
    assert_eq!(capture.outstanding().collect::<Vec<_>>(), buttons);
    assert_eq!(seat.grabbed(), None);
    assert_eq!(seat.release(), None);
    assert_eq!(seat.key(client, Some(client), 20, true, false, ""), KeyRoute::Client);
}

#[test]
fn shortcuts_fire_once_and_consume_matching_releases_despite_focus_changes() {
    let mut seat = Seat::default();
    let client = slot(0);
    for (action, route) in [
        ("next", KeyRoute::Next),
        ("cycle", KeyRoute::Next),
        ("focus_right", KeyRoute::Next),
        ("prev", KeyRoute::Previous),
        ("reverse", KeyRoute::Previous),
        ("focus_left", KeyRoute::Previous),
        ("page_next", KeyRoute::NextPage),
        ("page_prev", KeyRoute::PreviousPage),
        ("close", KeyRoute::Close),
        ("close_q", KeyRoute::Close),
        ("minimize", KeyRoute::Minimize),
        ("maximize", KeyRoute::Maximize),
        ("fill", KeyRoute::Fullscreen),
        ("desktop_screens", KeyRoute::Launcher),
        ("launcher", KeyRoute::Launcher),
        ("quick_find", KeyRoute::Launcher),
    ] {
        assert_eq!(seat.key(client, Some(client), 20, true, false, action), route);
        assert_eq!(seat.key(client, Some(client), 20, true, true, ""), KeyRoute::Handled);
        assert_eq!(seat.key(client, None, 20, false, false, ""), KeyRoute::Handled);
    }
    assert_eq!(seat.key(client, Some(slot(3)), 20, true, false, ""), KeyRoute::Ignore);
    assert_eq!(seat.key(client, Some(client), 20, true, true, ""), KeyRoute::Client);
    assert_eq!(seat.key(client, Some(client), 20, false, false, ""), KeyRoute::Client);
}

#[test]
fn changing_focus_between_press_and_release_cannot_send_shortcut_fragments() {
    let mut seat = Seat::default();
    let original = slot(1);
    let neighbor = slot(2);
    let right = i64::from(Key::RIGHT.ord());
    let meta = i64::from(Key::META.ord());
    assert_eq!(seat.key(original, Some(original), meta, true, false, ""), KeyRoute::Handled);
    assert_eq!(
        seat.key(original, Some(original), right, true, false, "focus_right"),
        KeyRoute::Next
    );
    seat.release();
    for code in [meta, right] {
        assert_eq!(seat.key(neighbor, Some(neighbor), code, false, false, ""), KeyRoute::Handled);
    }
    assert_eq!(seat.key(neighbor, Some(neighbor), right, true, false, ""), KeyRoute::Client);
    assert_eq!(seat.key(neighbor, Some(neighbor), right, false, false, ""), KeyRoute::Client);
}

#[test]
fn escape_cancels_only_the_owners_frame_drag() {
    let mut seat = Seat::default();
    let client = slot(0);
    let escape = i64::from(Key::ESCAPE.ord());
    seat.frame(client, true);
    assert_eq!(seat.key(slot(2), Some(client), escape, true, false, ""), KeyRoute::Ignore);
    assert_eq!(seat.grabbed(), Some(client));
    assert_eq!(seat.key(client, Some(client), escape, true, false, ""), KeyRoute::Cancel);
    assert_eq!(seat.grabbed(), None);
    assert_eq!(seat.key(client, Some(client), escape, false, false, ""), KeyRoute::Handled);
    assert_eq!(seat.key(client, Some(client), escape, true, false, ""), KeyRoute::Client);
}
