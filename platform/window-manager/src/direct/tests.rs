//! Exclusive presentation and frame clock invariants.

use std::time::Duration;

use godot::builtin::{Rect2, Rect2i, Vector2, Vector2i};

use super::{Clock, Desktop, Direct, Frame, Poll, Release, Slot};

fn slot(number: i64) -> Slot {
    Slot::new(number).unwrap()
}

fn image(size: Vector2i) -> Frame {
    Frame {
        output: size,
        source: Rect2i::new(Vector2i::ZERO, size),
        destination: Rect2::new(Vector2::ZERO, size.to_vector2()),
        client: size,
    }
}

#[test]
fn fullscreen_requires_a_real_matching_foreground_client_and_an_unobscured_game_window() {
    let current = Some(slot(0));
    let mut desktop = Desktop {
        fullscreen: current,
        exclusive: true,
        visible: true,
        overlay: false,
    };
    assert!(desktop.owns(current));
    assert!(!desktop.owns(Some(slot(1))));
    assert!(!desktop.owns(None));
    desktop.exclusive = false;
    assert!(!desktop.owns(current));
    desktop.exclusive = true;
    desktop.visible = false;
    assert!(!desktop.owns(current));
    desktop.visible = true;
    desktop.overlay = true;
    assert!(!desktop.owns(current));
    desktop.overlay = false;
    desktop.fullscreen = None;
    assert!(!desktop.owns(None));
}

#[test]
fn a_matching_target_cannot_bypass_pending_animation_suspension_or_client_startup() {
    let frame = image(Vector2i::new(2560, 1440));
    assert!(frame.eligible(true, false, false));
    assert!(!frame.eligible(true, false, true));
    assert!(!frame.eligible(true, true, false));
    assert!(!frame.eligible(false, false, false));
}

#[test]
fn source_client_and_output_must_match_exactly_without_scaling_or_cropping() {
    let size = Vector2i::new(3840, 2160);
    for extent in [Vector2i::ZERO, Vector2i::new(-1, 4), Vector2i::new(121, 0)] {
        assert!(!image(extent).eligible(true, false, false));
    }
    for axis in [Vector2i::RIGHT, Vector2i::DOWN] {
        let mut frame = image(size);
        frame.source.position = axis;
        assert!(!frame.eligible(true, false, false));
        frame = image(size);
        frame.source.size -= axis;
        assert!(!frame.eligible(true, false, false));
        frame = image(size);
        frame.destination.position = axis.to_vector2() * 0.25;
        assert!(!frame.eligible(true, false, false));
        frame = image(size);
        frame.destination.size -= axis.to_vector2();
        assert!(!frame.eligible(true, false, false));
        frame = image(size);
        frame.client += axis;
        assert!(!frame.eligible(true, false, false));
    }
}

#[test]
fn disabled_renderers_and_overlapping_owners_cannot_be_acquired() {
    let mut direct = Direct::default();
    assert_eq!(direct.poll(None, false, Duration::ZERO), Poll::Idle);
    assert_eq!(direct.poll(Some(slot(1)), true, Duration::ZERO), Poll::Idle);
    assert!(!direct.acquire(slot(1), false, true, Clock::new(0, 60.0, false)));
    assert_eq!(direct.release(60), None);
    assert!(!direct.complete(1, Duration::ZERO));
    assert_eq!(direct.submitted, 0);
    assert!(direct.acquire(slot(1), true, false, Clock::new(0, 60.0, false)));
    assert!(!direct.acquire(slot(2), true, true, Clock::new(0, 144.0, false)));
    assert_eq!(direct.poll(Some(slot(2)), false, Duration::ZERO), Poll::Replace);
    assert_eq!(direct.poll(Some(slot(1)), true, Duration::ZERO), Poll::Release);
    assert_eq!(direct.poll(None, false, Duration::ZERO), Poll::Release);
    assert_eq!(
        direct.release(60),
        Some(Release {
            slot: slot(1),
            limit: Some(0),
            sync: false
        })
    );
    assert_eq!(direct.release(60), None);
    assert_eq!(direct.poll(Some(slot(2)), false, Duration::ZERO), Poll::Acquire);
}

#[test]
fn retained_images_do_not_submit_extra_frames() {
    let mut direct = Direct::default();
    let slot = slot(0);
    assert_eq!(direct.poll(Some(slot), false, Duration::ZERO), Poll::Acquire);
    assert!(direct.acquire(slot, true, false, Clock::new(0, 144.0, false)));
    assert!(direct.complete(11, Duration::ZERO));
    assert!(direct.complete(0, Duration::ZERO));
    assert_eq!(direct.submitted, 1);
    assert_eq!(direct.poll(Some(slot), false, Duration::ZERO), Poll::Present);
}

#[test]
fn failed_submission_restores_the_loop_once_and_defers_all_clients_until_the_retry_instant() {
    let mut direct = Direct::default();
    let start = Duration::from_millis(120_347);
    let end = start + Duration::from_millis(1500);
    assert!(direct.acquire(slot(0), true, true, Clock::new(180, 144.0, false)));
    assert!(direct.complete(7, start));
    assert!(!direct.complete(-1, start));
    assert_eq!(direct.submitted, 1);
    assert_eq!(direct.poll(Some(slot(0)), false, start), Poll::Release);
    assert_eq!(
        direct.release(144),
        Some(Release {
            slot: slot(0),
            limit: Some(180),
            sync: true
        })
    );
    assert_eq!(direct.release(144), None);
    for candidate in [slot(0), slot(5)] {
        assert_eq!(
            direct.poll(Some(candidate), false, end.checked_sub(Duration::from_micros(1)).unwrap()),
            Poll::Idle
        );
        assert_eq!(direct.poll(Some(candidate), false, end), Poll::Acquire);
    }
    assert!(direct.acquire(slot(5), true, false, Clock::new(0, 60.0, true)));
    assert!(direct.complete(9, end));
    assert_eq!(direct.submitted, 2);
}

#[test]
fn display_rates_round_to_whole_frames_and_invalid_values_use_sixty_hertz() {
    for (refresh_hertz, limit) in [
        (f64::NAN, 60),
        (f64::INFINITY, 60),
        (-1.0, 60),
        (29.97, 60),
        (30.0, 30),
        (59.94, 60),
        (89.5, 90),
        (143.8, 144),
        (239.9, 240),
        (360.4, 360),
        (480.0, 480),
    ] {
        let clock = Clock::new(0, refresh_hertz, false);
        assert_eq!(clock.saved(), 0);
        assert_eq!(clock.limit(), limit);
        assert_eq!(clock.restore(limit), Some(0));
    }
}

#[test]
fn quiet_focus_has_its_own_pacing_and_caps_survive_refresh_changes() {
    for requested in [0, 24, 60, 120, 144, 360] {
        let mut clock = Clock::new(requested, 144.0, false);
        let limit = if requested == 0 { 144 } else { requested.min(144) };
        assert_eq!(clock.limit(), limit);
        assert_eq!(clock.focus(limit, 144.0, true), requested);
        let new_limit = if requested == 0 { 90 } else { requested.min(90) };
        assert_eq!(clock.focus(requested, 90.0, false), new_limit);
        assert_eq!(clock.restore(new_limit), Some(requested));
        if requested != 0 {
            assert_eq!(clock.burst(new_limit, Duration::from_secs(2)), None);
        }
    }
}

#[test]
fn consecutive_letters_extend_an_uncapped_burst_without_reacquiring_the_renderer() {
    let mut direct = Direct::default();
    assert!(direct.acquire(slot(3), true, true, Clock::new(0, 144.0, false)));
    let first = Duration::from_millis(157);
    let next = Duration::from_micros(171_125);
    let clock = &mut direct.lease.as_mut().unwrap().clock;
    assert_eq!(clock.burst(144, Duration::ZERO), None);
    assert_eq!(clock.burst(144, first), Some(660));
    assert_eq!(clock.burst(660, next), Some(660));
    assert_eq!(direct.poll(Some(slot(3)), false, first), Poll::Present);
    assert_eq!(
        direct.poll(Some(slot(3)), false, next.checked_sub(Duration::from_micros(1)).unwrap()),
        Poll::Present
    );
    assert_eq!(direct.poll(Some(slot(3)), false, next), Poll::Refresh);
    let clock = &mut direct.lease.as_mut().unwrap().clock;
    assert_eq!(clock.focus(660, 240.0, false), 240);
    assert_eq!(clock.deadline(), None);
    assert_eq!(direct.poll(Some(slot(3)), false, next), Poll::Present);
    assert_eq!(
        direct.release(240),
        Some(Release {
            slot: slot(3),
            limit: Some(0),
            sync: true
        })
    );
}

#[test]
fn explicit_fps_changes_win_during_a_burst_at_focus_changes_and_on_release() {
    let mut clock = Clock::new(0, 144.0, false);
    let deadline = Duration::from_millis(61);
    assert_eq!(clock.burst(48, deadline), None);
    assert_eq!(clock.restore(48), None);
    assert_eq!(clock.burst(144, deadline), Some(660));
    assert_eq!(clock.restore(48), None);
    assert_eq!(clock.focus(48, 240.0, false), 48);
    assert_eq!(clock.saved(), 48);
    assert_eq!(clock.deadline(), None);
    assert_eq!(clock.burst(48, deadline), None);
    assert_eq!(clock.focus(240, 60.0, false), 60);
    assert_eq!(clock.saved(), 240);
    assert_eq!(clock.restore(60), Some(240));
    assert_eq!(clock.restore(30), None);
    assert_eq!(clock.focus(0, 120.0, false), 120);
    assert_eq!(clock.saved(), 0);
}

#[test]
fn releasing_or_changing_owners_during_a_burst_cannot_restore_the_old_input_clock() {
    let mut direct = Direct::default();
    let deadline = Duration::from_millis(23);
    assert!(direct.acquire(slot(0), true, true, Clock::new(0, 90.0, false)));
    assert_eq!(direct.lease.as_mut().unwrap().clock.burst(90, deadline), Some(660));
    assert_eq!(direct.poll(Some(slot(2)), false, deadline), Poll::Replace);
    assert_eq!(
        direct.release(660),
        Some(Release {
            slot: slot(0),
            limit: Some(0),
            sync: true
        })
    );
    assert!(direct.acquire(slot(2), true, false, Clock::new(40, 60.0, false)));
    assert_eq!(direct.poll(Some(slot(2)), false, deadline), Poll::Present);
    assert_eq!(
        direct.release(24),
        Some(Release {
            slot: slot(2),
            limit: None,
            sync: false
        })
    );
}
