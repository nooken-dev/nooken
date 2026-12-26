//! Placement and fullscreen regressions for the native game and video windows.

use super::output::{Action, Transfer};
use super::wayland::{Previous, Switch};
use super::{Placement, WorkArea, screen_slot};
use std::time::Duration;

use godot::builtin::{Rect2i, Vector2i};

#[test]
fn direct_output_changes_do_not_issue_a_windowed_configure() {
    let mut transfer = Transfer::new(1, true);
    assert_eq!(transfer.advance(0, 2, true, Duration::ZERO), Action::Retarget);
    assert_eq!(transfer.advance(0, 2, true, Duration::from_millis(20)), Action::Wait);
    assert_eq!(transfer.advance(1, 2, true, Duration::from_millis(51)), Action::Arrived);
    assert_eq!(Transfer::new(0, true).advance(0, 2, true, Duration::ZERO), Action::Arrived);
    assert_eq!(Transfer::new(0, true).advance(0, 2, false, Duration::ZERO), Action::Enter);
}

#[test]
fn ignoring_a_direct_move_falls_back_once_and_respects_delayed_output_enter() {
    let mut transfer = Transfer::new(1, true);
    assert_eq!(transfer.advance(0, 2, true, Duration::ZERO), Action::Retarget);
    assert_eq!(transfer.advance(0, 2, true, Duration::from_secs(1)), Action::Leave);
    assert_eq!(transfer.advance(0, 2, false, Duration::from_secs(2)), Action::Enter);
    assert_eq!(transfer.advance(0, 2, true, Duration::from_secs(3)), Action::Wait);
    assert_eq!(transfer.advance(1, 2, true, Duration::from_secs(3)), Action::Arrived);
}

#[test]
fn output_removal_during_a_legacy_move_restores_the_original_mode() {
    let mut transfer = Transfer::new(1, false);
    assert_eq!(transfer.advance(0, 2, true, Duration::ZERO), Action::Leave);
    assert_eq!(transfer.advance(0, 1, false, Duration::from_millis(80)), Action::Restore);
    assert!(Action::Restore.finished());
    assert_eq!(Transfer::new(1, true).advance(0, 1, true, Duration::ZERO), Action::Failed);
}

#[test]
fn a_declined_move_terminates_after_one_attempt() {
    let mut transfer = Transfer::new(1, false);
    assert_eq!(transfer.advance(0, 2, true, Duration::ZERO), Action::Leave);
    assert_eq!(transfer.advance(0, 2, true, Duration::from_secs(1)), Action::Failed);
    let mut transfer = Transfer::new(1, false);
    assert_eq!(transfer.advance(0, 2, false, Duration::ZERO), Action::Enter);
    assert_eq!(transfer.advance(0, 2, true, Duration::from_secs(2)), Action::Failed);
    let mut transfer = Transfer::new(1, true);
    assert_eq!(transfer.advance(0, 2, true, Duration::ZERO), Action::Retarget);
    assert_eq!(transfer.advance(0, 2, false, Duration::from_millis(8)), Action::Failed);
}

/// Include an asymmetric Windows title bar in every restore.
fn framed(work: Rect2i) -> WorkArea {
    WorkArea::new(work, Rect2i::from_components(8, 31, 16, 39))
}

#[test]
fn saved_pixels_survive_a_monitor_on_the_left_and_an_unplug() {
    let work = Rect2i::from_components(-2560, -309, 2560, 1392);
    let outer = Rect2i::from_components(-861, -182, 586, 422);
    let size = Vector2i::new(570, 383);
    let record = Placement::capture(1, work, outer, size);
    assert_eq!(screen_slot(Some(&record), 0, 2), 1);
    assert_eq!(screen_slot(Some(&record), 0, 1), 0);
    assert_eq!(screen_slot(None, 9, 2), 1);
    assert_eq!(screen_slot(None, -1, 0), 0);
    let expected = Rect2i::new(outer.position + Vector2i::new(8, 31), size);
    let restored = framed(work).fit(size, Rect2i::default(), Some(&record));
    assert_eq!(restored, expected);
}

#[test]
fn full_work_area_restores_in_the_middle_and_keeps_decorations_on_screen() {
    let work = Rect2i::from_components(40, 40, 600, 440);
    let size = Vector2i::new(584, 401);
    let saved = Placement::capture(0, work, work, size);
    let bounds = framed(Rect2i::from_components(0, 0, 1000, 840));
    assert_eq!(bounds.fit(size, work, Some(&saved)), Rect2i::new(Vector2i::new(208, 231), size));
    assert_eq!(
        framed(work).fit(Vector2i::new(1000, 654), work, None),
        Rect2i::new(Vector2i::new(48, 71), size)
    );
    assert_eq!(framed(Rect2i::default()).minimum(size), Vector2i::ONE);
}

#[test]
fn partial_offscreen_frames_use_the_nearest_edge_without_storing_absolute_coordinates() {
    let work = Rect2i::from_components(1200, 0, 1600, 900);
    let outer = Rect2i::from_components(1100, 800, 800, 500);
    let size = Vector2i::new(784, 461);
    let saved = Placement::capture(0, work, outer, size);
    let new = framed(Rect2i::from_components(-1200, 0, 1200, 720));
    assert_eq!(new.fit(size, work, Some(&saved)), Rect2i::new(Vector2i::new(-1192, 251), size));
}

#[test]
fn maximizing_preserves_the_last_normal_bounds_or_centers_the_default_size() {
    let work = Rect2i::from_components(0, 0, 1920, 1080);
    let outer = Rect2i::from_components(120, 50, 1336, 839);
    let size = Vector2i::new(1320, 800);
    let ordinary = Placement::capture(0, work, outer, size);
    let offset = ordinary.offset;
    let maximized = Placement::maximize(Some(ordinary), 1, work.size);
    assert_eq!(maximized.size, size);
    assert_eq!(maximized.offset.map(f64::to_bits), offset.map(f64::to_bits));
    assert!(maximized.maximized);
    assert_eq!(maximized.screen, 1);
    let first = Placement::maximize(None, 1, size);
    assert_eq!(first.size, size);
    assert_eq!(first.offset.map(f64::to_bits), [0.5_f64.to_bits(); 2]);
}

#[test]
fn three_toggles_in_one_frame_need_only_a_single_request() {
    let mut switch = Switch::default();
    assert!(switch.request(true));
    assert_eq!(switch.begin(false, Previous::Other, false), Some(true));
    assert!(!switch.request(false));
    assert!(!switch.request(true));
    assert_eq!(switch.complete(true), None);
    assert_eq!(switch.begin(true, Previous::Other, false), None);
    assert!(switch.request(true));
    assert_eq!(switch.begin(true, Previous::Other, false), None);
}

#[test]
fn a_pending_fullscreen_reversal_waits_for_the_first_configure_and_restores_once() {
    let mut switch = Switch::default();
    assert!(switch.request(true));
    assert!(switch.requested(false));
    let old = Previous::Windowed(Vector2i::new(900, 654));
    assert_eq!(switch.begin(false, old, true), Some(true));
    assert!(!switch.request(false));
    assert!(!switch.requested(true));
    assert_eq!(switch.complete(true), None);
    assert_eq!(switch.begin(true, Previous::Other, false), Some(false));
    let restored = switch.complete(false).unwrap();
    assert_eq!(restored.mode, old);
    assert!(restored.decorations);
    assert_eq!(switch.begin(false, old, false), None);
    assert!(switch.request(true));
}

#[test]
fn a_declined_configure_does_not_spin_or_forget_a_maximized_window() {
    let mut switch = Switch::default();
    assert!(switch.request(true));
    assert_eq!(switch.begin(false, Previous::Maximized, false), Some(true));
    assert_eq!(switch.complete(false).unwrap().mode, Previous::Maximized);
    assert_eq!(switch.begin(false, Previous::Other, false), None);
    assert!(!switch.requested(false));
    assert!(switch.request(true));
    assert_eq!(switch.begin(false, Previous::Maximized, false), Some(true));
    assert_eq!(switch.complete(true), None);
    assert_eq!(switch.begin(true, Previous::Other, false), None);
    assert!(switch.request(false));
    assert_eq!(switch.begin(true, Previous::Other, false), Some(false));
    assert_eq!(switch.complete(true), None);
    assert_eq!(switch.begin(true, Previous::Other, false), None);
    assert!(switch.requested(true));
    assert!(switch.request(false));
    assert_eq!(switch.begin(true, Previous::Other, false), Some(false));
    assert_eq!(switch.complete(false).unwrap().mode, Previous::Maximized);
}
