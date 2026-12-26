//! Persistent columns, focus and viewport regressions in physical pixels.

mod pan;

use godot::builtin::{RealConv, Rect2, Vector2, Vector2Axis as Axis, real};

use super::super::geometry::Slot;
use super::Scrolling;

/// Two 600-pixel columns and a ten-pixel gutter fit exactly.
const ROOM: Rect2 = Rect2::from_components(10.0, 20.0, 1210.0, 810.0);
/// Default client preference for this desktop.
const MINIMUM: Vector2 = Vector2::new(208.0, 134.0);

/// Create a valid slot for a known window number.
fn slot(number: i64) -> Slot {
    Slot::new(number).unwrap()
}

/// Reproject a normal workspace with all members shown.
fn layout(strip: &mut Scrolling, windows: &[Slot], focused: i64) {
    strip.layout(ROOM, windows, windows, Some(slot(focused)), 10.0, MINIMUM);
}

#[test]
fn focus_reveals_only_the_missing_pixels() {
    let mut strip = Scrolling::default();
    let windows = [slot(0), slot(1), slot(2), slot(3)];
    layout(&mut strip, &windows, 3);
    assert!((strip.offset - 1220.0).abs() < f64::EPSILON);
    assert!(strip.visible(strip.offset).eq(windows[2..].iter().copied()));
    layout(&mut strip, &windows, 2);
    assert!((strip.offset - 1220.0).abs() < f64::EPSILON);
    layout(&mut strip, &windows, 1);
    assert!((strip.offset - 610.0).abs() < f64::EPSILON);
    layout(&mut strip, &windows, 0);
    assert!(strip.offset.abs() < f64::EPSILON);
    assert!(strip.visible(10.49).eq([slot(0), slot(1)]));
    assert!(strip.visible(10.5).eq([slot(0), slot(1), slot(2)]));
    assert!(strip.visible(600.0).eq([slot(1), slot(2)]));
}

#[test]
fn changing_or_hiding_a_preceding_column_preserves_the_focused_screen_position() {
    let mut strip = Scrolling::default();
    let windows = [slot(0), slot(1), slot(2), slot(3)];
    layout(&mut strip, &windows, 3);
    let screen_position = |strip: &Scrolling| f64::from(strip.frames.bounds(slot(3)).unwrap().position.x) - strip.offset;
    let original = screen_position(&strip);
    assert!(strip.resize(slot(1), Axis::X, 130.0));
    layout(&mut strip, &windows, 3);
    assert!((screen_position(&strip) - original).abs() < f64::EPSILON);
    strip.layout(ROOM, &windows, &windows[1..], None, 10.0, MINIMUM);
    assert!((screen_position(&strip) - original).abs() < f64::EPSILON);
    layout(&mut strip, &windows, 3);
    assert!((screen_position(&strip) - original).abs() < f64::EPSILON);
    assert_eq!(
        strip.frames.bounds(slot(1)),
        Some(Rect2::from_components(620.0, 20.0, 730.0, 810.0))
    );
}

#[test]
fn replacement_focus_uses_the_last_projection_until_reflow() {
    let mut strip = Scrolling::default();
    let windows = [slot(0), slot(1), slot(2), slot(3)];
    layout(&mut strip, &windows, 2);
    strip.remove(slot(2));
    let candidates = [slot(0), slot(1), slot(3)];
    assert_eq!(strip.nearest_visible(Some(slot(2)), &candidates), Some(slot(1)));
    strip.offset = 920.0;
    assert_eq!(strip.nearest_visible(Some(slot(2)), &candidates), Some(slot(3)));
    assert_eq!(strip.nearest_visible(None, &[slot(7)]), None);
    strip.layout(ROOM, &windows, &windows, None, 10.0, MINIMUM);
    // The window returned before reflow, now at the end of the strip.
    assert!((strip.offset - 1220.0).abs() < f64::EPSILON);
    assert!(strip.visible(strip.offset).eq([slot(3), slot(2)]));
}

#[test]
fn opening_after_focus_and_moving_a_whole_column_preserve_its_stack_and_width() {
    let mut strip = Scrolling::default();
    let windows = [slot(0), slot(1), slot(2), slot(3)];
    layout(&mut strip, &windows[..3], 0);
    assert!(strip.toggle_stack(slot(1)));
    layout(&mut strip, &windows[..3], 1);
    assert!(strip.resize(slot(1), Axis::X, -100.0));
    layout(&mut strip, &windows, 1);
    assert!(
        strip
            .frames
            .entries
            .iter()
            .map(|(slot, _)| *slot)
            .eq([slot(0), slot(1), slot(3), slot(2)])
    );
    strip.move_column(slot(0), slot(2));
    layout(&mut strip, &windows, 1);
    assert_eq!(
        strip.frames.bounds(slot(0)),
        Some(Rect2::from_components(1230.0, 20.0, 500.0, 400.0))
    );
    assert_eq!(
        strip.frames.bounds(slot(1)),
        Some(Rect2::from_components(1230.0, 430.0, 500.0, 400.0))
    );
    assert!(strip.toggle_stack(slot(0)));
    layout(&mut strip, &windows, 0);
    assert_eq!(
        strip.frames.bounds(slot(0)),
        Some(Rect2::from_components(1740.0, 20.0, 500.0, 810.0))
    );
}

#[test]
fn a_resized_row_keeps_its_share_when_hidden_or_exchanged() {
    let mut strip = Scrolling::default();
    let windows = [slot(0), slot(1), slot(2)];
    layout(&mut strip, &windows, 1);
    assert!(strip.toggle_stack(slot(1)));
    layout(&mut strip, &windows, 1);
    assert!(strip.resize(slot(0), Axis::Y, 75.0));
    layout(&mut strip, &windows, 1);
    let original = strip.frames.entries.clone();
    assert_eq!(strip.frames.bounds(slot(0)), Some(Rect2::from_components(10.0, 20.0, 600.0, 475.0)));
    strip.layout(ROOM, &windows, &windows[1..], Some(slot(1)), 10.0, MINIMUM);
    assert_eq!(strip.frames.bounds(slot(1)), Some(Rect2::from_components(10.0, 20.0, 600.0, 810.0)));
    assert!(!strip.resize(slot(1), Axis::Y, 20.0));
    layout(&mut strip, &windows, 1);
    assert_eq!(strip.frames.entries, original);
    strip.swap(slot(0), slot(1));
    layout(&mut strip, &windows, 0);
    assert_eq!(
        strip.frames.bounds(slot(0)),
        Some(Rect2::from_components(10.0, 355.0, 600.0, 475.0))
    );
    strip.swap(slot(0), slot(2));
    layout(&mut strip, &windows, 2);
    assert_eq!(
        strip.frames.bounds(slot(2)),
        Some(Rect2::from_components(10.0, 430.0, 600.0, 400.0))
    );
}

#[test]
fn navigation_skips_hidden_rows_and_columns_and_chooses_the_closest_height() {
    let mut strip = Scrolling::default();
    let windows: Vec<_> = (0..6).map(slot).collect();
    layout(&mut strip, &windows, 0);
    for number in [1, 2, 5] {
        assert!(strip.toggle_stack(slot(number)));
        layout(&mut strip, &windows, 0);
    }
    let shown = [slot(0), slot(2), slot(4), slot(5)];
    strip.layout(ROOM, &windows, &shown, None, 10.0, MINIMUM);
    assert_eq!(strip.neighbor(slot(0), Vector2::DOWN), Some(slot(2)));
    assert_eq!(strip.neighbor(slot(2), Vector2::UP), Some(slot(0)));
    assert_eq!(strip.neighbor(slot(2), Vector2::RIGHT), Some(slot(5)));
    assert_eq!(strip.neighbor(slot(4), Vector2::LEFT), Some(slot(0)));
    assert_eq!(strip.neighbor(slot(2), Vector2::DOWN), None);
    assert_eq!(strip.neighbor(slot(3), Vector2::RIGHT), None);
    assert_eq!(strip.neighbor(slot(2), Vector2::ZERO), None);
    assert!(!strip.toggle_stack(slot(1)));
}

#[test]
fn binary_visibility_matches_a_full_scan_including_partial_pixels_and_stacked_columns() {
    let mut strip = Scrolling::default();
    let windows: Vec<_> = (0..32).map(slot).collect();
    layout(&mut strip, &windows, 0);
    for number in [1, 2, 14, 24, 28] {
        assert!(strip.toggle_stack(slot(number)));
        layout(&mut strip, &windows, 0);
    }
    for room in [
        ROOM,
        Rect2::from_components(-1310.4, -25.6, 1420.5, 831.0),
        Rect2::from_components(0.0, 0.0, 27.0, 1.0),
    ] {
        for gap in [0.0, 10.0, 37.5] {
            strip.layout(room, &windows, &windows, None, gap, MINIMUM);
            let viewport = strip.viewport.as_ref().unwrap();
            for sample in -1..=501 {
                let offset = f64::from(sample) * viewport.travel / 500.0;
                let shift = real::from_f64(viewport.clamp_offset(offset).round());
                let expected = strip.frames.entries.iter().filter_map(|&(slot, mut frame)| {
                    frame.position.x -= shift;
                    (frame.has_area() && frame.intersects_exclude_borders(room)).then_some(slot)
                });
                assert!(strip.visible(offset).eq(expected), "{room:?} at {offset} with gap {gap}");
            }
        }
    }
}

#[test]
fn empty_viewports_and_invalid_operations_do_not_corrupt_the_workspace() {
    let mut strip = Scrolling::default();
    let windows = [slot(0), slot(2), slot(4)];
    layout(&mut strip, &windows, 4);
    let original = strip.frames.entries.clone();
    assert!(!strip.resize(slot(0), Axis::X, f64::NAN));
    assert!(!strip.resize(slot(1), Axis::X, 10.0));
    strip.swap(slot(1), slot(4));
    strip.move_column(slot(0), slot(5));
    strip.layout(Rect2::default(), &windows, &windows, None, 10.0, MINIMUM);
    assert!(strip.visible(1000.0).next().is_none());
    assert!(strip.offset.abs() < f64::EPSILON);
    assert!(!strip.resize(slot(0), Axis::X, 10.0));
    strip.layout(ROOM, &windows, &[], None, 10.0, MINIMUM);
    assert_eq!(strip.frames.entries, []);
    assert_eq!(strip.nearest_visible(None, &[]), None);
    layout(&mut strip, &windows, 4);
    assert_eq!(strip.frames.entries, original);
}
