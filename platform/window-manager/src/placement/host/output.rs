//! Move a fullscreen game without tearing down the swapchain for an intermediate window.

use godot::builtin::GString;
use godot::prelude::GodotConvert;
use std::time::Duration;

/// Allow several frames for a new output to enter the surface before trying the older path.
const RETARGET_GRACE: Duration = Duration::from_millis(450);

/// Match the configure timeout used for a regular fullscreen transition.
const OUTPUT_TIMEOUT: Duration = Duration::from_millis(1800);

/// At most one direct request and one ordinary configure sequence can be in flight.
enum Phase {
    /// Older private engines consume the selected display on fullscreen entry only.
    Start {
        /// Engine support for changing outputs while fullscreen.
        direct: bool,
    },
    /// Await a surface enter on the requested output without leaving fullscreen.
    Retargeting {
        /// Time of the direct fullscreen request.
        since: Duration,
    },
    /// The caller waited for a windowed configure before changing outputs.
    Leaving,
    /// After a fullscreen configure, the output enter can arrive a few frames later.
    Entering {
        /// Time of the ordinary fullscreen request.
        since: Duration,
    },
}

/// Host operations performed by the game after releasing the Rust borrow.
#[derive(Debug, Clone, Copy, PartialEq, Eq, GodotConvert)]
#[godot(via = GString)]
pub(super) enum Action {
    /// Request the target on the current fullscreen surface.
    Retarget,
    /// Wait for the compositor to report the destination.
    Wait,
    /// Leave fullscreen for compatibility with older engines and compositors.
    Leave,
    /// Select the live output and enter fullscreen.
    Enter,
    /// The destination disappeared during a fallback. Restore on the remaining display.
    Restore,
    /// The requested output owns the fullscreen surface.
    Arrived,
    /// The host declined, timed out or lost the output.
    Failed,
}

impl Action {
    /// A restore ends the move with a failure after the scene has recovered the old mode.
    pub(super) fn finished(self) -> bool {
        matches!(self, Self::Restore | Self::Arrived | Self::Failed)
    }
}

/// One output selection in the display settings.
pub(super) struct Transfer {
    /// Live display index, validated again after each asynchronous operation.
    target: i32,
    /// Current stage of the direct request or compatibility fallback.
    phase: Phase,
}

impl Transfer {
    /// Capture the engine capability once for the entire move.
    pub(super) fn new(target: i32, direct: bool) -> Self {
        Self {
            target,
            phase: Phase::Start { direct },
        }
    }

    /// Progress on a process frame or after the current configure completes.
    pub(super) fn advance(&mut self, current: i32, count: i32, fullscreen: bool, now: Duration) -> Action {
        if !(0..count).contains(&self.target) {
            return if matches!(self.phase, Phase::Leaving) && !fullscreen {
                Action::Restore
            } else {
                Action::Failed
            };
        }
        if current == self.target && fullscreen {
            return Action::Arrived;
        }
        match self.phase {
            Phase::Start { .. } | Phase::Leaving if !fullscreen => {
                self.phase = Phase::Entering { since: now };
                Action::Enter
            }
            Phase::Start { direct: true } => {
                self.phase = Phase::Retargeting { since: now };
                Action::Retarget
            }
            Phase::Retargeting { .. } if !fullscreen => Action::Failed,
            Phase::Retargeting { since } if now.saturating_sub(since) < RETARGET_GRACE => Action::Wait,
            Phase::Start { direct: false } | Phase::Retargeting { .. } => {
                self.phase = Phase::Leaving;
                Action::Leave
            }
            Phase::Entering { since } if fullscreen && now.saturating_sub(since) < OUTPUT_TIMEOUT => Action::Wait,
            Phase::Leaving | Phase::Entering { .. } => Action::Failed,
        }
    }
}
