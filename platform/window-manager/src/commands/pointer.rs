//! Modifier drags and wheel navigation use the same ownership model as desktop shortcuts.

use godot::builtin::{GString, Rect2, Vector2};
use godot::prelude::GodotConvert;

use super::{Commands, MouseButton};

/// Pointer commands can cycle pages from the empty launcher but cannot start a drag there.
#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum Surface {
    /// Visible desktop without a game panel.
    Desktop,
    /// Launcher with an empty query.
    Launcher,
    /// World, game menu or populated search.
    Other,
}

/// The desktop handles the mouse only after the editor has declined capture.
pub(super) struct PointerContext {
    /// Current game or desktop surface.
    pub(super) surface: Surface,
    /// An unrelated drag, modal interaction or camera movement blocks new operations.
    pub(super) busy: bool,
    /// An open palette can use unclaimed wheel events for navigation.
    pub(super) palette: bool,
}

/// A modifier press has either a custom binding or the stock button mapping.
#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum Binding<'a> {
    /// No desktop shortcut matched the button.
    None,
    /// Choose direction or drag mode from the physical button.
    Stock,
    /// Use the configured action even if wheel direction or drag buttons are swapped.
    Custom(&'a str),
}

/// Effects are committed by the scene after a hit test or a palette update.
#[derive(Debug, PartialEq, Eq, GodotConvert)]
#[godot(via = GString)]
pub(super) enum Pointer {
    /// Continue normal pointer dispatch.
    Ignore,
    /// Consume a wheel release without repeating its step.
    Consume,
    /// Send the final release to any live frame or divider drag.
    Release,
    /// Cycle backward through occupied workspaces.
    PreviousPage,
    /// Cycle forward through occupied workspaces.
    NextPage,
    /// Move the palette highlight upward.
    PreviousRow,
    /// Move the palette highlight downward.
    NextRow,
    /// Hit test before starting a frame move.
    Move,
    /// Hit test before resizing a tile or a floating frame.
    Resize,
}

impl Commands {
    /// Capture only after hit testing. A missed press must leave its release unclaimed.
    pub(super) fn capture(&mut self, button: MouseButton) {
        if matches!(button, MouseButton::LEFT | MouseButton::RIGHT) {
            self.mouse = Some(button);
        }
    }

    /// A drag release takes precedence over the current prefix or a newly opened menu.
    pub(super) fn pointer(&mut self, button: MouseButton, pressed: bool, binding: Binding<'_>, context: &PointerContext) -> Pointer {
        if matches!(button, MouseButton::WHEEL_UP | MouseButton::WHEEL_DOWN) {
            return wheel(button, pressed, binding, context);
        }
        if !pressed && self.mouse == Some(button) {
            self.mouse = None;
            return Pointer::Release;
        }
        if !pressed
            || context.busy
            || context.palette
            || context.surface != Surface::Desktop
            || !matches!(button, MouseButton::LEFT | MouseButton::RIGHT)
        {
            return Pointer::Ignore;
        }
        match binding {
            Binding::None => Pointer::Ignore,
            Binding::Stock if button == MouseButton::RIGHT => Pointer::Resize,
            Binding::Custom("size") => Pointer::Resize,
            Binding::Stock | Binding::Custom(_) => Pointer::Move,
        }
    }
}

/// The palette follows physical scrolling, regardless of remapped workspace navigation.
fn wheel(button: MouseButton, pressed: bool, binding: Binding<'_>, context: &PointerContext) -> Pointer {
    let up = button == MouseButton::WHEEL_UP;
    let route = if binding != Binding::None && !context.busy && context.surface != Surface::Other {
        let previous = match binding {
            Binding::Custom(action) => action == "wheel_prev",
            Binding::None | Binding::Stock => up,
        };
        if previous { Pointer::PreviousPage } else { Pointer::NextPage }
    } else if context.palette {
        if up { Pointer::PreviousRow } else { Pointer::NextRow }
    } else {
        return Pointer::Ignore;
    };
    if pressed { route } else { Pointer::Consume }
}

/// Select the corner of the presented frame nearest the physical pointer.
pub(super) fn edge(frame: Rect2, point: Vector2) -> Vector2 {
    let center = frame.center();
    Vector2::new(
        if point.x < center.x { -1.0 } else { 1.0 },
        if point.y < center.y { -1.0 } else { 1.0 },
    )
}
