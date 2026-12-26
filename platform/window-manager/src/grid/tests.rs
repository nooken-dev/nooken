//! Grid, edge and corner regressions independent of Godot initialization.

use godot::builtin::{Rect2, Vector2, Vector2Axis};

use super::{WorkArea, primary_axis};

/// Odd dimensions with a nonzero origin expose residual-pixel and offset errors.
const ROOM: Rect2 = Rect2::from_components(11.0, 15.0, 1581.0, 879.0);
/// The desktop's stock requested pane size in physical pixels.
const MINIMUM: Vector2 = Vector2::new(208.0, 134.0);

#[test]
fn ultrawide_and_portrait_thresholds_disable_primary_dragging() {
    for (width, height, expected) in [
        (2200.0, 1000.0, None),
        (2199.0, 1000.0, Some(Vector2Axis::X)),
        (640.0, 1000.0, None),
        (641.0, 1000.0, Some(Vector2Axis::Y)),
    ] {
        assert_eq!(primary_axis(Rect2::from_components(0.0, 0.0, width, height), 3), expected);
    }
}

#[test]
fn invalid_ratio_preserves_the_default_odd_pixel_split() {
    let grid = WorkArea::new(ROOM, 10.0, MINIMUM).unwrap();
    let mut frames = Vec::new();
    grid.layout(3, f64::NAN, |frame| frames.push(frame));
    assert_eq!(
        frames,
        [
            Rect2::from_components(11.0, 15.0, 786.0, 879.0),
            Rect2::from_components(807.0, 15.0, 785.0, 435.0),
            Rect2::from_components(807.0, 460.0, 785.0, 434.0)
        ]
    );
}

#[test]
fn margin_snaps_corners_before_maximizing() {
    let grid = WorkArea::new(ROOM, 10.0, MINIMUM).unwrap();
    assert_eq!(
        grid.snap(Vector2::new(-13.0, -9.0), 24.0),
        Some(Rect2::from_components(11.0, 15.0, 786.0, 435.0))
    );
    assert_eq!(grid.snap(Vector2::new(300.0, -9.0), 24.0), Some(ROOM));
    assert_eq!(grid.snap(Vector2::new(300.0, -10.0), 24.0), None);
    assert_eq!(grid.snap(Vector2::new(f32::NAN, 10.0), 24.0), None);
}

#[test]
fn changing_tile_size_changes_the_drag_limit_on_the_next_projection() {
    let normal = WorkArea::new(ROOM, 10.0, MINIMUM).unwrap();
    let wide = WorkArea::new(ROOM, 10.0, Vector2::new(600.0, 200.0)).unwrap();
    let pointer = Vector2::new(200.0, 400.0);
    assert!(normal.split_ratio(2, pointer) < wide.split_ratio(2, pointer));
    let mut frames = Vec::new();
    wide.layout(2, wide.split_ratio(2, pointer), |frame| frames.push(frame));
    assert_eq!(frames[0], Rect2::from_components(11.0, 15.0, 600.0, 879.0));
}

#[test]
fn rows_spend_each_pixel_once_with_zero_gap() {
    for room in [
        ROOM,
        Rect2::from_components(-101.0, 0.0, 991.0, 1081.0),
        Rect2::from_components(0.0, 0.0, 4511.0, 612.0),
    ] {
        let grid = WorkArea::new(room, -25.0, MINIMUM).unwrap();
        for count in 1..=31 {
            let mut frames = Vec::new();
            grid.layout(count, 0.67, |frame| {
                assert!(room.encloses(frame) && frame.has_area());
                assert!(frames.iter().all(|previous| !frame.intersects_exclude_borders(*previous)));
                frames.push(frame);
            });
            assert_eq!(u32::try_from(frames.len()), Ok(count));
            let covered: f32 = frames.into_iter().map(Rect2::area).sum();
            assert_eq!(covered.total_cmp(&room.area()), std::cmp::Ordering::Equal);
        }
    }
}

#[test]
fn enormous_gaps_still_leave_a_usable_pane_on_small_displays() {
    let room = Rect2::from_components(0.0, 0.0, 80.0, 120.0);
    let grid = WorkArea::new(room, 100_000.0, MINIMUM).unwrap();
    let mut frames = Vec::new();
    grid.layout(10, 0.5, |frame| frames.push(frame));
    assert_eq!(frames.len(), 10);
    assert!(frames.iter().all(|frame| frame.has_area() && room.encloses(*frame)));
}
