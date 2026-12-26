//! Transfers between differently scaled, offset, overlapping and missing outputs.

use godot::builtin::{Rect2, Vector2};

use super::super::displays::{Display, Drag};

fn displays() -> [Display<&'static str>; 2] {
    let left = Rect2::from_components(-1920.0, -180.0, 1920.0, 1080.0);
    [
        Display {
            connector: "main",
            monitor: Rect2::from_components(0.0, 0.0, 1920.0, 1080.0),
            window: Rect2::from_components(100.0, 50.0, 1200.0, 800.0),
            viewport: Some(Rect2::from_components(10.0, 20.0, 600.0, 400.0)),
        },
        Display {
            connector: "left",
            monitor: left,
            window: left,
            viewport: Some(Rect2::from_components(0.0, 0.0, 960.0, 540.0)),
        },
    ]
}

fn drag() -> Drag {
    Drag {
        viewport: displays()[0].viewport.unwrap(),
        point: Vector2::new(-200.0, 120.0),
        anchor: Vector2::new(0.25, 0.5),
        size: Vector2::new(200.0, 100.0),
    }
}

#[test]
fn negative_monitor_origins_and_distinct_canvas_scales_preserve_the_grab() {
    let mut outputs = displays();
    let motion = drag();
    assert_eq!(
        motion.project(&"main", &outputs),
        Some((&"left", Rect2::from_components(750.0, 165.0, 200.0, 100.0)))
    );
    outputs[1].viewport = Some(Rect2::from_components(15.0, 30.0, 1920.0, 1080.0));
    assert_eq!(
        motion.project(&"main", &outputs),
        Some((&"left", Rect2::from_components(1515.0, 360.0, 400.0, 200.0)))
    );
}

#[test]
fn returning_to_a_windowed_game_clamps_to_the_game_canvas() {
    let outputs = displays();
    let mut motion = Drag {
        viewport: outputs[1].viewport.unwrap(),
        point: Vector2::new(1030.0, 130.0),
        ..drag()
    };
    assert_eq!(
        motion.project(&"left", &outputs),
        Some((&"main", Rect2::from_components(10.0, 20.0, 200.0, 100.0)))
    );
    motion.size = Vector2::splat(5000.0);
    assert_eq!(motion.project(&"left", &outputs), Some((&"main", outputs[0].viewport.unwrap())));
}

#[test]
fn no_drop_inside_the_source_in_a_gap_or_after_an_unplug() {
    let mut outputs = displays();
    let mut motion = drag();
    motion.point = Vector2::new(15.0, 35.0);
    assert_eq!(motion.project(&"main", &outputs), None);
    motion.point = Vector2::new(650.0, 200.0);
    assert_eq!(motion.project(&"main", &outputs), None);
    let motion = drag();
    assert_eq!(motion.project(&"unknown", &outputs), None);
    assert_eq!(motion.project(&"main", &outputs[..1]), None);
    outputs[1].viewport = None;
    assert_eq!(motion.project(&"main", &outputs), None);
    outputs[1].viewport = Some(Rect2::default());
    assert_eq!(motion.project(&"main", &outputs), None);
}

#[test]
fn invalid_frames_and_non_finite_coordinates_cannot_cross_outputs() {
    let outputs = displays();
    let invalid = Vector2::new(f32::INFINITY, 20.0);
    for motion in [
        Drag {
            viewport: Rect2::default(),
            ..drag()
        },
        Drag { point: invalid, ..drag() },
        Drag { anchor: invalid, ..drag() },
        Drag { size: invalid, ..drag() },
        Drag {
            size: Vector2::ZERO,
            ..drag()
        },
    ] {
        assert_eq!(motion.project(&"main", &outputs), None);
    }
}
