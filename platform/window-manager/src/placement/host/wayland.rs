//! Serialize `xdg_toplevel` requests while allowing F11 to reverse an unacknowledged change.

use godot::builtin::Vector2i;

/// Host state to restore after leaving fullscreen or a declined request.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Previous {
    /// A zero-sized compositor configure lets the client choose its previous dimensions.
    Windowed(Vector2i),
    /// Maximize after restoring the window frame.
    Maximized,
    /// No ordinary geometry is available.
    Other,
}

/// Decorations and mode are restored together once a non-fullscreen configure arrives.
#[derive(Debug, PartialEq, Eq)]
pub(super) struct Restore {
    /// State observed before requesting fullscreen.
    pub(super) mode: Previous,
    /// `WSLg` can retain null-buffer libdecor subsurfaces until the frame is destroyed.
    pub(super) decorations: bool,
}

/// Only one Godot frame waiter may issue requests. More key presses replace the desired mode.
#[derive(Default)]
pub(super) struct Switch {
    /// Latest intent, including reversals before the host replies.
    goal: Option<bool>,
    /// Only the mode actually sent to the compositor can be acknowledged.
    pending: Option<bool>,
    /// Keep the pre-fullscreen state through unsuccessful attempts to leave fullscreen.
    restore: Option<Restore>,
}

impl Switch {
    /// A display move must start from an acknowledged state.
    pub(super) fn busy(&self) -> bool {
        self.goal.is_some()
    }

    /// Return true only for the caller that must drive the request loop.
    pub(super) fn request(&mut self, fullscreen: bool) -> bool {
        self.goal.replace(fullscreen).is_none()
    }

    /// The shortcut handler must invert the requested mode while the compositor catches up.
    pub(super) fn requested(&self, active: bool) -> bool {
        self.goal.unwrap_or(active)
    }

    /// Start a change or finish an already satisfied request.
    pub(super) fn begin(&mut self, active: bool, mode: Previous, decorations: bool) -> Option<bool> {
        let goal = self.goal?;
        if goal == active {
            self.goal = None;
            return None;
        }
        if goal {
            self.restore = Some(Restore { mode, decorations });
        }
        self.pending = Some(goal);
        Some(goal)
    }

    /// Consume one response. A timeout stops the sequence instead of retrying every frame.
    pub(super) fn complete(&mut self, active: bool) -> Option<Restore> {
        if self.pending.take()? != active {
            self.goal = None;
        }
        if active { None } else { self.restore.take() }
    }
}
