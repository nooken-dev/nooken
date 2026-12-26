//! Pointer routing, focus and interruption regressions for the scrolling viewport.

use godot::builtin::Vector2;
use godot::global::MouseButton;

use super::super::pan::{Action, Button};
use super::{MINIMUM, ROOM, Scrolling, layout, slot};

/// Modifier alias resolution is the desktop's responsibility.
const PRESS: Button = Button {
    index: MouseButton::MIDDLE,
    pressed: true,
    modified: true,
    shifted: false,
};

/// Releasing the modifier before the middle button is valid.
const RELEASE: Button = Button {
    modified: false,
    pressed: false,
    ..PRESS
};

/// Keep two of the four columns in view.
fn projected(focused: i64) -> Scrolling {
    let mut strip = Scrolling::default();
    layout(&mut strip, &[slot(0), slot(1), slot(2), slot(3)], focused);
    strip
}

/// Begin a drag from a known subpixel animation sample.
fn capture(strip: &mut Scrolling, displayed: f64) {
    assert_eq!(
        strip.button(PRESS, Vector2::new(320.25, 200.0), Vector2::new(1.5, 2.0), displayed, strip.focused),
        Action::Capture
    );
}

#[test]
fn capture_requires_the_modifier_and_a_press_inside_the_scaled_clip() {
    let density = Vector2::new(2.0, 4.0);
    let start = ROOM.position / density;
    let mut strip = Scrolling::default();
    assert_eq!(strip.button(PRESS, start, density, 0.0, None), Action::Ignore);
    strip = projected(0);
    for button in [
        Button { modified: false, ..PRESS },
        Button { pressed: false, ..PRESS },
        Button {
            index: MouseButton::RIGHT,
            ..PRESS
        },
    ] {
        assert_eq!(strip.button(button, start, density, 0.0, None), Action::Ignore);
    }
    for point in [start - Vector2::RIGHT, start - Vector2::DOWN, ROOM.end() / density] {
        assert_eq!(strip.button(PRESS, point, density, 0.0, None), Action::Ignore);
    }
    assert!(strip.pan.is_none());
    assert_eq!(strip.button(PRESS, start, density, 0.0, None), Action::Capture);
    assert!(strip.pan.is_some());
}

#[test]
fn interrupted_motion_tracks_the_fractional_sample_and_survives_overshoot() {
    let mut strip = projected(3);
    capture(&mut strip, 188.125);
    // The saved focus target survives a press until the first motion.
    assert!((strip.offset - 1220.0).abs() < f64::EPSILON);
    assert!((strip.pan_to(320.25, 1.5) - 188.125).abs() < f64::EPSILON);
    assert!((strip.pan_to(-900.0, 1.5) - 1220.0).abs() < f64::EPSILON);
    assert!(strip.pan_to(700.0, 1.5).abs() < f64::EPSILON);
    assert!((strip.pan_to(310.0, 2.0) - 208.625).abs() < f64::EPSILON);
    assert!((strip.pan_to(310.0, 1.5) - 203.5).abs() < f64::EPSILON);
}

#[test]
fn only_a_matching_release_ends_capture_and_selects_the_nearest_fully_visible_window() {
    let mut strip = projected(0);
    capture(&mut strip, 0.0);
    for button in [
        PRESS,
        Button {
            index: MouseButton::LEFT,
            ..RELEASE
        },
        Button {
            index: MouseButton::WHEEL_RIGHT,
            ..PRESS
        },
    ] {
        assert_eq!(strip.button(button, Vector2::ZERO, Vector2::ONE, 400.0, None), Action::Consume);
    }
    assert!((strip.pan_to(120.25, 1.5) - 300.0).abs() < f64::EPSILON);
    assert_eq!(
        strip.button(RELEASE, Vector2::ZERO, Vector2::ONE, 300.0, Some(slot(0))),
        Action::Focus(slot(1))
    );
    assert!(strip.pan.is_none());
    assert!((strip.pan_to(25.0, 1.0) - 300.0).abs() < f64::EPSILON);
    assert_eq!(strip.button(RELEASE, ROOM.center(), Vector2::ONE, 300.0, None), Action::Ignore);
    capture(&mut strip, 300.0);
    assert_eq!(
        strip.button(RELEASE, Vector2::ZERO, Vector2::ONE, 300.0, Some(slot(1))),
        Action::Reflow
    );
}

#[test]
fn cancel_uses_the_selected_projection_and_never_transfers_capture_between_workspaces() {
    let mut first = projected(0);
    let mut other = projected(3);
    capture(&mut first, 0.0);
    first.pan_to(-140.0, 2.0);
    assert!(!other.cancel_pan(Some(slot(3))));
    assert!((other.offset - 1220.0).abs() < f64::EPSILON);
    assert!(first.cancel_pan(Some(slot(1))));
    assert!((first.offset - 610.0).abs() < f64::EPSILON);
    assert!(!first.cancel_pan(Some(slot(0))));
    capture(&mut first, 610.0);
    first.pan_to(300.25, 1.0);
    assert!(!first.cancel_pan(Some(slot(9))));
    assert!(first.pan.is_none());
    assert!((first.offset - 630.0).abs() < f64::EPSILON);
}

#[test]
fn a_new_projection_drops_capture_and_an_empty_strip_has_no_focus_target() {
    let mut strip = projected(0);
    capture(&mut strip, 0.0);
    strip.layout(ROOM, &[], &[], None, 10.0, MINIMUM);
    assert!(strip.pan.is_none());
    capture(&mut strip, 0.0);
    assert_eq!(
        strip.button(RELEASE, ROOM.center(), Vector2::ONE, 0.0, Some(slot(0))),
        Action::Consume
    );
    assert!(strip.pan.is_none());
}

#[test]
fn wheel_routes_all_modifiers_and_claims_the_matching_release_without_a_second_step() {
    let mut strip = projected(0);
    for (index, direction, horizontal) in [
        (MouseButton::WHEEL_LEFT, Vector2::LEFT, true),
        (MouseButton::WHEEL_RIGHT, Vector2::RIGHT, true),
        (MouseButton::WHEEL_UP, Vector2::LEFT, false),
        (MouseButton::WHEEL_DOWN, Vector2::RIGHT, false),
    ] {
        for modified in [false, true] {
            for shifted in [false, true] {
                for pressed in [false, true] {
                    let button = Button {
                        index,
                        pressed,
                        modified,
                        shifted,
                    };
                    let expected = if horizontal || shifted {
                        Action::Wheel {
                            step: pressed.then_some(direction),
                            background_only: !modified && !shifted,
                        }
                    } else {
                        Action::Ignore
                    };
                    assert_eq!(strip.button(button, ROOM.center(), Vector2::ONE, 0.0, None), expected);
                    assert_eq!(strip.button(button, ROOM.end(), Vector2::ONE, 0.0, None), Action::Ignore);
                }
            }
        }
    }
}
