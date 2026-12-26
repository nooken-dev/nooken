//! Replay the same pointer samples with the deferred, live and Mac resize protocols.

use godot::builtin::{Rect2, Rect2i, Vector2, Vector2i};
use godot::global::MouseButton;

use super::super::grab::{Grab, Press, Release, Request, Route, Step};
use super::super::resize::{Backend, Expired};
use super::{Fit, LandsideWindowInteraction, layout, window};

/// A secondary-button gesture can start inside the client with a keyboard modifier.
fn press(at: Vector2, edge: Vector2) -> Press {
    Press {
        at,
        edge,
        button: MouseButton::RIGHT,
    }
}

#[test]
fn translation_crosses_the_physical_threshold_only_once_without_incremental_drift() {
    let (frame, mut client) = window(Backend::Nested);
    let point = frame.bounds.center();
    let mut grab = Grab::begin(press(point, Vector2::ZERO), Route::Floating, &frame, frame.bounds, &mut client);
    assert_eq!(grab.advance(point + Vector2::new(2.0, 2.0), 1, &frame, &mut client), Step::Idle);
    assert_eq!(grab.advance(point + Vector2::new(3.0, 0.0), 2, &frame, &mut client), Step::Move);
    for now in 3..40 {
        assert_eq!(grab.advance(point + Vector2::new(1.3, -1.8), now, &frame, &mut client), Step::Move);
    }
    assert_eq!(grab.preview.position, frame.bounds.position + Vector2::new(1.0, -2.0));
    assert_eq!(grab.anchor(), Vector2::ONE * 0.5);
    assert!(matches!(
        grab.release(&frame, &client),
        Release::Title {
            moved: true,
            tile: false,
            unpin: true,
            ..
        }
    ));
}

#[test]
fn a_tile_exchange_never_moves_the_grabbed_tile() {
    let (frame, mut client) = window(Backend::Nested);
    let point = frame.bounds.center();
    let mut grab = Grab::begin(press(point, Vector2::ZERO), Route::Tile, &frame, frame.bounds, &mut client);
    assert_eq!(grab.advance(point + Vector2::ONE * 80.0, 10, &frame, &mut client), Step::Swap);
    assert_eq!(grab.preview, frame.bounds);
    assert!(matches!(
        grab.release(&frame, &client),
        Release::Title {
            tile: true,
            unpin: false,
            ..
        }
    ));
}

#[test]
fn a_restore_starts_at_the_presented_frame_and_never_owns_a_live_timer() {
    let (mut frame, mut client) = window(Backend::Nested);
    let shown = Rect2::from_components(101.0, 102.0, 608.0, 224.0);
    frame.output.allocated = frame.room;
    let point = shown.position + shown.size * Vector2::new(0.75, 0.25);
    let mut grab = Grab::begin(press(point, Vector2::ONE), Route::Restore, &frame, shown, &mut client);
    assert_eq!(grab.anchor(), Vector2::new(0.75, 0.25));
    assert_eq!(grab.delay(2000), None);
    assert_eq!(grab.advance(point + Vector2::ONE, 10, &frame, &mut client), Step::Idle);
    assert_eq!(grab.advance(point + Vector2::ONE * 4.0, 11, &frame, &mut client), Step::Restore);
    let rollback = grab.cancel(&frame, &mut client);
    assert_eq!(rollback.allocated, frame.room);
    assert_eq!(rollback.at, frame.room.position);
    assert_eq!(rollback.request, None);
}

#[test]
fn a_stationary_press_during_zoom_does_not_detach_or_resize_the_application() {
    let (mut frame, mut client) = window(Backend::Nested);
    let shown = frame.bounds;
    frame.output.allocated = frame.room;
    frame.fit(&layout(), &mut client);
    assert_ne!(frame.bounds, shown);
    let edge = Grab::begin(press(shown.end(), Vector2::ONE), Route::Restore, &frame, shown, &mut client);
    assert_eq!(edge.release(&frame, &client), Release::Unchanged);
    let title = Grab::begin(press(shown.center(), Vector2::ZERO), Route::Restore, &frame, shown, &mut client);
    assert!(matches!(
        title.release(&frame, &client),
        Release::Title {
            moved: false,
            unpin: false,
            ..
        }
    ));
}

#[test]
fn delayed_wayland_frames_keep_the_current_preview_and_initial_crop() {
    let (mut frame, mut client) = window(Backend::Nested);
    let point = frame.bounds.end();
    let mut grab = Grab::begin(press(point, Vector2::ONE), Route::Floating, &frame, frame.bounds, &mut client);
    assert_eq!(grab.advance(point + Vector2::ONE * 20.0, 100, &frame, &mut client), Step::Live);
    assert_eq!(grab.delay(100), Some(0));
    let initial = grab.pixels(&frame, &client);
    client.accepted(initial, true, 100);
    assert_eq!(grab.advance(point + Vector2::ONE * 20.0, 105, &frame, &mut client), Step::Idle);
    assert_eq!(grab.advance(point + Vector2::ONE * 30.0, 108, &frame, &mut client), Step::Live);
    assert_eq!(grab.delay(108), Some(25));
    assert_eq!(grab.delay(132), Some(1));
    assert_eq!(grab.delay(133), Some(0));
    let newer = grab.pixels(&frame, &client);
    client.accepted(newer, true, 133);
    client.received(initial, Rect2i::from_components(8, 10, 330, 210), true);
    assert_eq!(client.requested(), Some(newer));
    frame.fit(
        &Fit {
            retain: grab.retain(),
            ..layout()
        },
        &mut client,
    );
    assert_eq!(frame.bounds, grab.preview);
    assert_eq!(grab.pixels(&frame, &client), newer);
    assert_eq!(grab.advance(point + Vector2::ONE * 41.0, 134, &frame, &mut client), Step::Live);
    assert_eq!(grab.delay(134), Some(32));
    assert_eq!(
        grab.release(&frame, &client),
        Release::Resize(
            frame.bounds.position,
            Request {
                pixels: Vector2i::new(367, 276),
                live: true
            }
        )
    );
}

#[test]
fn cancellation_keeps_an_earlier_in_flight_target_instead_of_the_last_old_buffer() {
    let (frame, mut client) = window(Backend::Nested);
    let original = Vector2i::new(384, 240);
    client.accepted(original, true, 1);
    let point = frame.bounds.end();
    let mut grab = Grab::begin(press(point, Vector2::ONE), Route::Floating, &frame, frame.bounds, &mut client);
    grab.advance(point + Vector2::ONE * 14.0, 5, &frame, &mut client);
    client.accepted(grab.pixels(&frame, &client), true, 5);
    let rollback = grab.cancel(&frame, &mut client);
    assert!(rollback.refit);
    assert_eq!(
        rollback.request,
        Some(Request {
            pixels: original,
            live: true
        })
    );
}

#[test]
fn releasing_back_at_the_original_size_rolls_back_only_an_actual_live_configure() {
    let (frame, mut client) = window(Backend::Nested);
    let point = frame.bounds.end();
    let event = press(point, Vector2::ONE);
    let unchanged = Grab::begin(event, Route::Floating, &frame, frame.bounds, &mut client);
    assert_eq!(unchanged.release(&frame, &client), Release::Revert(None));
    let mut grab = Grab::begin(event, Route::Floating, &frame, frame.bounds, &mut client);
    grab.advance(point + Vector2::ONE * 20.0, 10, &frame, &mut client);
    client.accepted(grab.pixels(&frame, &client), true, 10);
    grab.advance(point, 11, &frame, &mut client);
    assert_eq!(grab.release(&frame, &client), Release::Revert(Some(client.full)));
}

#[test]
fn deferred_resize_clamps_the_client_and_only_commits_on_release() {
    let (frame, mut client) = window(Backend::Deferred);
    let point = frame.bounds.end();
    let mut grab = Grab::begin(press(point, Vector2::ONE), Route::Standalone, &frame, frame.bounds, &mut client);
    assert_eq!(grab.advance(point - Vector2::ONE * 500.0, 10, &frame, &mut client), Step::Outline);
    assert_eq!(frame.content(grab.preview).size, Vector2::new(160.0, 90.0));
    assert_eq!(client.requested(), None);
    assert_eq!(grab.delay(15), None);
    assert_eq!(
        grab.release(&frame, &client),
        Release::Resize(
            frame.bounds.position,
            Request {
                pixels: Vector2i::new(166, 125),
                live: false
            }
        )
    );
}

#[test]
fn mac_preview_keeps_moving_between_updates_and_cancellation_restores_the_original() {
    let (frame, mut client) = window(Backend::Mac);
    let point = frame.bounds.end();
    let mut grab = Grab::begin(press(point, Vector2::ONE), Route::Standalone, &frame, frame.bounds, &mut client);
    assert_eq!(grab.advance(point + Vector2::ONE * 12.0, 10, &frame, &mut client), Step::MacSend);
    client.accepted(client.local.unwrap(), false, 10);
    assert_eq!(grab.advance(point + Vector2::ONE * 15.0, 59, &frame, &mut client), Step::Mac);
    assert_ne!(client.local, client.sent);
    assert_eq!(grab.advance(point + Vector2::ONE * 15.0, 60, &frame, &mut client), Step::MacSend);
    let rollback = grab.cancel(&frame, &mut client);
    assert_eq!(
        rollback.request,
        Some(Request {
            pixels: client.full,
            live: false
        })
    );
    assert_eq!(client.local, None);
    assert_eq!(client.requested(), None);
}

#[test]
fn configure_deadline_handles_replies_to_cancelled_requests() {
    let (mut frame, mut client) = window(Backend::Nested);
    frame.output.allocated = frame.bounds;
    let larger = client.full + Vector2i::ONE;
    assert!(!client.needs_request(client.full, false, false));
    assert!(client.needs_request(larger, false, true));
    client.accepted(larger, true, 100);
    assert!(!client.needs_request(larger, false, true));
    assert!(client.needs_request(client.full, false, true));
    client.accepted(client.full, true, 110);
    assert_eq!(client.expire(1910, &frame, true), None);
    assert_eq!(client.expire(1911, &frame, true), Some(Expired { refit: true, warn: false }));
    client.accepted(larger, false, 2000);
    assert_eq!(client.expire(3801, &frame, true), Some(Expired { refit: false, warn: true }));
    assert_eq!(client.expire(3802, &frame, true), None);
}

#[test]
fn only_the_initiating_button_can_finish_a_grab_and_an_idle_timer_never_fires() {
    let mut view = LandsideWindowInteraction::default();
    view.set_backend(false, true);
    view.set_buffer(Vector2i::new(320, 200), Rect2i::from_components(0, 0, 320, 200), true);
    assert_eq!(view.resize_delay(0), -1);
    view.begin_drag(Vector2::ZERO, Vector2::ONE, MouseButton::RIGHT, true, false, false);
    assert!(view.dragging() && view.live_drag());
    assert!(!view.release_matches(MouseButton::LEFT));
    assert!(view.release_matches(MouseButton::RIGHT));
    assert_eq!(view.resize_delay(500), 0);
    view.set_buffer(Vector2i::ZERO, Rect2i::default(), false);
    assert_eq!(view.resize_delay(510), -1);
}
