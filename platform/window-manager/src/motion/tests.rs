//! Deterministic samples of the same geometry and clock entry points called by Godot.

use super::{LandsideScrollMotion, LandsideWindowMotion, Transition};
use godot::prelude::{Rect2, Vector2};

fn frame(left: f32, top: f32, width: f32, height: f32) -> Rect2 {
    Rect2::new(Vector2::new(left, top), Vector2::new(width, height))
}

#[test]
fn display_time_is_independent_of_frame_rate_and_dropped_frames() {
    let first = frame(8.0, 16.0, 640.0, 480.0);
    let target = frame(408.0, 400.0, 320.0, 240.0);
    let mut motion = LandsideWindowMotion::default();
    assert!(motion.begin_frame(first, target, 2_000_000, 0.2));
    assert_eq!(motion.frame_at(1_999_999, target), first);
    assert_eq!(motion.frame_at(2_000_000, target), first);
    let midpoint = frame(358.0, 352.0, 360.0, 270.0);
    assert_eq!(motion.frame_at(2_100_000, target), midpoint);
    for interval in [6_944, 8_333, 16_667, 33_333] {
        for tick in (2_000_000..2_100_000).step_by(interval) {
            let sample = motion.frame_at(tick, target);
            assert!(sample.position.x >= first.position.x && sample.position.x <= midpoint.position.x);
        }
        assert_eq!(motion.frame_at(2_100_000, target), midpoint);
    }
    assert_eq!(motion.frame_at(2_200_000, target), target);
    assert_eq!(motion.frame_at(i64::MAX, target), target);
}

#[test]
fn no_motion_for_instant_invalid_or_unmapped_frames() {
    let first = frame(4.0, 8.0, 400.0, 200.0);
    let target = frame(12.0, 16.0, 200.0, 100.0);
    let mut motion = LandsideWindowMotion::default();
    for seconds in [0.0, -0.1, f64::NAN, f64::INFINITY] {
        assert!(motion.begin_frame(first, target, 0, 0.22));
        assert!(!motion.begin_frame(first, target, 50_000, seconds));
        assert_eq!(motion.frame_at(50_000, target), target);
    }
    assert!(!motion.begin_frame(first, first, 0, 0.22));
    assert!(!motion.begin_frame(Rect2::default(), target, 0, 0.22));
    assert!(!motion.begin_frame(first, Rect2::default(), 0, 0.22));
    assert!(!motion.begin_frame(frame(f32::NAN, 16.0, 200.0, 100.0), target, 0, 0.22));
}

#[test]
fn panning_moves_an_in_flight_animation_without_resetting_its_clock() {
    let first = frame(650.0, 24.0, 640.0, 480.0);
    let target = frame(960.0, 56.0, 960.0, 800.0);
    let mut motion = LandsideWindowMotion::default();
    assert!(motion.begin_frame(first, target, 0, 0.2));
    let delta = Vector2::new(-480.0, 15.0);
    let translated = Rect2::new(target.position + delta, target.size);
    let visible = motion.frame_at(100_000, target);
    let panned = motion.frame_at(100_000, translated);
    assert_eq!(panned.position, visible.position + delta);
    assert_eq!(panned.size, visible.size);
    assert_eq!(motion.frame_at(200_000, translated), translated);
    motion.stop();
    assert_eq!(motion.frame_at(100_000, target), target);
}

#[test]
fn late_client_buffers_and_interrupted_letterboxing_share_the_outer_deadline() {
    let first = frame(8.0, 12.0, 640.0, 360.0);
    let target = frame(0.0, 0.0, 1920.0, 1080.0);
    let initial_texture = frame(8.0, 40.0, 640.0, 332.0);
    let letterbox = frame(640.0, 374.0, 640.0, 332.0);
    let mut motion = LandsideWindowMotion::default();
    assert!(motion.begin_frame(first, target, 0, 0.2));
    motion.begin_content(initial_texture, letterbox, 0);
    assert_eq!(motion.content_at(0, letterbox), initial_texture);
    let before_commit = motion.content_at(60_000, letterbox);
    assert_eq!(before_commit.size, initial_texture.size);
    motion.begin_content(before_commit, target, 60_000);
    assert_eq!(motion.content_at(60_000, target), before_commit);
    assert_eq!(motion.content_at(200_000, target), target);
    let drawn_frame = motion.frame_at(79_123, target);
    let drawn_texture = motion.content_at(79_123, target);
    assert!(motion.begin_frame(drawn_frame, first, 79_123, 0.2));
    motion.begin_content(drawn_texture, initial_texture, 79_123);
    assert_eq!(motion.frame_at(79_123, first), drawn_frame);
    assert_eq!(motion.content_at(79_123, initial_texture), drawn_texture);
    assert_eq!(motion.content_at(279_123, initial_texture), initial_texture);
    motion.stop();
    assert_eq!(motion.content_at(80_000, initial_texture), initial_texture);
}

#[test]
fn reversing_fullscreen_starts_at_the_presented_frame_and_cannot_overshoot() {
    let floating = frame(240.0, 96.0, 800.0, 500.0);
    let fullscreen = frame(0.0, 0.0, 1920.0, 1080.0);
    let mut motion = LandsideWindowMotion::default();
    assert!(motion.begin_frame(floating, fullscreen, 0, 0.2));
    let visible = motion.frame_at(50_000, fullscreen);
    assert!(motion.begin_frame(visible, floating, 50_000, 0.2));
    assert_eq!(motion.frame_at(50_000, floating), visible);
    let mut previous = visible;
    for time in (50_000..=250_000).step_by(1_000) {
        let sample = motion.frame_at(time, floating);
        assert!(sample.position.x >= previous.position.x && sample.position.x <= floating.position.x);
        assert!(sample.position.y >= previous.position.y && sample.position.y <= floating.position.y);
        assert!(sample.size.x <= previous.size.x && sample.size.x >= floating.size.x);
        assert!(sample.size.y <= previous.size.y && sample.size.y >= floating.size.y);
        previous = sample;
    }
    assert_eq!(previous, floating);
}

#[test]
fn retarget_preserves_current_velocity_with_a_different_duration() {
    let movement = Transition::begin(None, [-800.0, 0.0], 0, 0.2).unwrap();
    let next = Transition::begin(Some(&movement), [-400.0, 50.0], 100_000, 0.1).unwrap();
    let old_speed = movement.velocity(0, 0.5) / movement.duration.as_secs_f64();
    let new_speed = next.velocity(0, 0.0) / next.duration.as_secs_f64();
    assert!((old_speed - new_speed).abs() < f64::EPSILON);
    assert!(next.velocity(1, 0.0) < 0.0);
}

#[test]
fn rapid_scrolling_converges_after_reversals_and_stops_for_direct_gestures() {
    let mut motion = LandsideScrollMotion::default();
    let mut visible = 0.0;
    let mut now = 0;
    for target in [800.0, 1600.0, 1601.0, 801.0, 0.0, 2400.0] {
        assert!(motion.begin_scroll(visible, target, now, 0.2));
        assert!((motion.offset_at(now) - visible).abs() < 1e-9);
        for tick in (now..=now + 200_000).step_by(1_000) {
            let position = motion.offset_at(tick);
            assert!((visible.min(target)..=visible.max(target)).contains(&position));
        }
        assert_eq!(motion.offset_at(now + 200_000).to_bits(), target.to_bits());
        now += 25_000;
        visible = motion.offset_at(now);
    }
    motion.stop();
    assert_eq!(motion.offset_at(now).to_bits(), 2400.0_f64.to_bits());
    assert!(!motion.begin_scroll(visible, 2000.0, now, 0.0));
    assert_eq!(motion.offset_at(now).to_bits(), 2000.0_f64.to_bits());
}

#[test]
fn input_round_trips_during_motion_and_preserves_outside_grabs() {
    let actual = frame(500.0, 16.0, 1000.0, 800.0);
    let visible = frame(250.0, 4.0, 500.0, 200.0);
    for point in [actual.position, actual.end(), Vector2::new(-200.0, 900.0)] {
        let drawn = LandsideWindowMotion::map_point(actual, visible, point);
        assert_eq!(LandsideWindowMotion::map_point(visible, actual, drawn), point);
    }
    assert_eq!(
        LandsideWindowMotion::anchor(visible, Vector2::new(500.0, 104.0)),
        Vector2::splat(0.5)
    );
    assert_eq!(
        LandsideWindowMotion::anchor(visible, Vector2::new(0.0, 500.0)),
        Vector2::new(0.0, 1.0)
    );
    assert_eq!(LandsideWindowMotion::anchor(Rect2::default(), Vector2::ONE), Vector2::ZERO);
}

#[test]
fn floating_windows_stay_in_the_room_and_align_to_physical_pixels() {
    let room = frame(8.0, 80.0, 800.0, 480.0);
    let size = Vector2::new(640.0, 400.0);
    assert_eq!(
        LandsideWindowMotion::clamp_position(Vector2::new(7.0, 150.6), size, room),
        Vector2::new(8.0, 151.0)
    );
    assert_eq!(LandsideWindowMotion::clamp_position(room.end(), size, room), room.end() - size);
    assert_eq!(LandsideWindowMotion::clamp_position(room.end(), size * 2.0, room), room.position);
}

#[test]
fn resize_respects_every_edge_and_the_client_minimum_even_in_a_tiny_room() {
    let original = frame(120.0, 160.0, 400.0, 240.0);
    let room = frame(8.0, 80.0, 800.0, 480.0);
    let minimum = Vector2::new(160.0, 90.0);
    for horizontal in [-1.0, 0.0, 1.0] {
        for vertical in [-1.0, 0.0, 1.0] {
            let edge = Vector2::new(horizontal, vertical);
            for distance in [-2000.0, -16.0, 0.0, 16.0, 2000.0] {
                let resized = LandsideWindowMotion::resize_frame(original, edge, edge * distance, room, minimum);
                assert_eq!(resized.size.coord_max(minimum), resized.size);
                assert_eq!(resized.position.coord_max(room.position), resized.position);
                assert_eq!(resized.end().coord_min(room.end()), resized.end());
                if horizontal >= 0.0 {
                    assert_eq!(resized.position.x.to_bits(), original.position.x.to_bits());
                }
                if horizontal <= 0.0 {
                    assert_eq!(resized.end().x.to_bits(), original.end().x.to_bits());
                }
                if vertical >= 0.0 {
                    assert_eq!(resized.position.y.to_bits(), original.position.y.to_bits());
                }
                if vertical <= 0.0 {
                    assert_eq!(resized.end().y.to_bits(), original.end().y.to_bits());
                }
            }
        }
    }
    let tiny = frame(20.0, 40.0, 80.0, 40.0);
    let resized = LandsideWindowMotion::resize_frame(original, Vector2::ONE, Vector2::ZERO, tiny, minimum);
    assert_eq!(resized, tiny);
    let invalid = frame(f32::NAN, 0.0, 100.0, 100.0);
    assert_eq!(
        LandsideWindowMotion::resize_frame(original, Vector2::ONE, Vector2::ONE, invalid, minimum),
        original
    );
    assert_eq!(
        LandsideWindowMotion::clamp_position(original.position, original.size, invalid),
        original.position
    );
}
