//! Pointer capture and remapped wheel and drag dispatch.

use godot::builtin::{Rect2, Vector2};

use super::super::pointer::{Binding, Pointer, PointerContext, Surface, edge};
use super::super::{Commands, MouseButton};

fn desktop() -> PointerContext {
    PointerContext {
        surface: Surface::Desktop,
        busy: false,
        palette: false,
    }
}

#[test]
fn a_missed_press_never_captures_a_later_release() {
    let mut seat = Commands::default();
    for (button, route) in [(MouseButton::LEFT, Pointer::Move), (MouseButton::RIGHT, Pointer::Resize)] {
        assert_eq!(seat.pointer(button, true, Binding::Stock, &desktop()), route);
        assert_eq!(seat.pointer(button, false, Binding::None, &desktop()), Pointer::Ignore);
        assert_eq!(seat.mouse, None);
    }
}

#[test]
fn releasing_super_first_or_opening_a_palette_cannot_steal_the_end_of_a_drag() {
    let mut seat = Commands::default();
    let menu = PointerContext {
        palette: true,
        busy: true,
        ..desktop()
    };
    seat.capture(MouseButton::LEFT);
    assert_eq!(seat.pointer(MouseButton::RIGHT, false, Binding::Stock, &menu), Pointer::Ignore);
    assert_eq!(seat.pointer(MouseButton::LEFT, false, Binding::None, &menu), Pointer::Release);
    assert_eq!(seat.pointer(MouseButton::LEFT, false, Binding::None, &menu), Pointer::Ignore);
    assert_eq!(seat.pointer(MouseButton::LEFT, true, Binding::Stock, &menu), Pointer::Ignore);
}

#[test]
fn remapped_buttons_move_and_resize_only_on_the_desktop() {
    let mut seat = Commands::default();
    for (button, binding, route) in [
        (MouseButton::LEFT, Binding::Custom("size"), Pointer::Resize),
        (MouseButton::RIGHT, Binding::Custom("drag"), Pointer::Move),
        (MouseButton::MIDDLE, Binding::Stock, Pointer::Ignore),
        (MouseButton::LEFT, Binding::None, Pointer::Ignore),
    ] {
        assert_eq!(seat.pointer(button, true, binding, &desktop()), route);
        for surface in [Surface::Launcher, Surface::Other] {
            assert_eq!(
                seat.pointer(button, true, binding, &PointerContext { surface, ..desktop() }),
                Pointer::Ignore
            );
        }
    }
}

#[test]
fn launcher_and_desktop_allow_remapped_wheel_steps_but_never_repeat_on_release() {
    let mut seat = Commands::default();
    for surface in [Surface::Desktop, Surface::Launcher] {
        let context = PointerContext { surface, ..desktop() };
        let button = MouseButton::WHEEL_UP;
        assert_eq!(seat.pointer(button, true, Binding::Stock, &context), Pointer::PreviousPage);
        assert_eq!(
            seat.pointer(button, true, Binding::Custom("wheel_next"), &context),
            Pointer::NextPage
        );
        assert_eq!(
            seat.pointer(button, false, Binding::Custom("wheel_next"), &context),
            Pointer::Consume
        );
        assert_eq!(seat.pointer(button, false, Binding::None, &context), Pointer::Ignore);
    }
}

#[test]
fn palette_uses_physical_wheel_direction_when_the_desktop_is_busy() {
    let mut seat = Commands::default();
    let context = PointerContext {
        busy: true,
        palette: true,
        ..desktop()
    };
    let action = Binding::Custom("wheel_prev");
    let down = MouseButton::WHEEL_DOWN;
    assert_eq!(seat.pointer(down, true, action, &context), Pointer::NextRow);
    assert_eq!(
        seat.pointer(MouseButton::WHEEL_UP, true, Binding::None, &context),
        Pointer::PreviousRow
    );
    assert_eq!(seat.pointer(down, false, action, &context), Pointer::Consume);
}

#[test]
fn floating_resize_selects_the_nearest_presented_corner_and_breaks_center_ties_consistently() {
    let frame = Rect2::from_components(-672.0, 22.0, 644.0, 304.0);
    assert_eq!(edge(frame, frame.position), -Vector2::ONE);
    assert_eq!(edge(frame, frame.center()), Vector2::ONE);
    assert_eq!(edge(frame, frame.end()), Vector2::ONE);
    assert_eq!(edge(frame, frame.position + Vector2::RIGHT * frame.size.x), Vector2::new(1.0, -1.0));
    assert_eq!(edge(frame, frame.position + Vector2::DOWN * frame.size.y), Vector2::new(-1.0, 1.0));
}
