//! Pacing during an exclusive lease on the game surface.

use std::num::NonZeroU32;
use std::time::Duration;

/// There is no swapchain to pace input between successive letters.
const TYPING_HZ: u32 = 660;

/// Polling is either externally paced, display paced or temporarily accelerated for input.
#[derive(Debug, Clone, Copy)]
enum Pace {
    /// Work Focus has its own sleep clock.
    Quiet,
    /// Use the current monitor's refresh cap.
    Display(u32),
    /// A monotonic deadline for an uncapped typing burst.
    Typing(Duration),
}

/// An active surface changes its clock without releasing or invalidating its busy buffer.
pub(super) struct Clock {
    /// No explicit engine cap means the player selected unlimited pacing.
    saved: Option<NonZeroU32>,
    /// Exactly one timing mode is active.
    pace: Pace,
}

impl Clock {
    /// Capture the current cap before disabling ordinary rendering.
    pub(super) fn new(limit: u32, refresh: f64, quiet: bool) -> Self {
        Self {
            saved: NonZeroU32::new(limit),
            pace: if quiet { Pace::Quiet } else { Pace::Display(refresh_rate(refresh)) },
        }
    }

    /// The player preference remains visible to pacing diagnostics.
    pub(super) fn saved(&self) -> u32 {
        self.saved.map_or(0, NonZeroU32::get)
    }

    /// Compute the current engine cap without changing the saved preference.
    pub(super) fn limit(&self) -> u32 {
        match self.pace {
            Pace::Quiet => self.saved(),
            Pace::Display(refresh) => self.saved.map_or(refresh, |limit| limit.get().min(refresh)),
            Pace::Typing(_) => TYPING_HZ,
        }
    }

    /// Re-read the monitor and any external cap edit whenever focus or burst pacing changes.
    pub(super) fn focus(&mut self, current: u32, refresh: f64, quiet: bool) -> u32 {
        let saved = if current == self.limit() { self.saved() } else { current };
        *self = Self::new(saved, refresh, quiet);
        self.limit()
    }

    /// Accelerate only a still-owned, uncapped clock.
    pub(super) fn burst(&mut self, current: u32, until: Duration) -> Option<u32> {
        if self.saved.is_some() || current != self.limit() || until.is_zero() {
            return None;
        }
        self.pace = Pace::Typing(until);
        Some(self.limit())
    }

    /// A deadline exists only during a typing burst.
    pub(super) fn deadline(&self) -> Option<Duration> {
        match self.pace {
            Pace::Typing(until) => Some(until),
            Pace::Quiet | Pace::Display(_) => None,
        }
    }

    /// Resume display pacing on the first tick at or after the deadline.
    pub(super) fn expired(&self, now: Duration) -> bool {
        self.deadline().is_some_and(|deadline| now >= deadline)
    }

    /// Leave a newly selected external cap untouched during release.
    pub(super) fn restore(&self, current: u32) -> Option<u32> {
        (current == self.limit()).then_some(self.saved())
    }
}

/// Invalid and unavailable display rates retain the default 60 Hz simulation clock.
#[expect(
    clippy::cast_possible_truncation,
    clippy::cast_sign_loss,
    reason = "A finite, positive refresh is rounded and bounded to the engine's signed 32-bit FPS property"
)]
fn refresh_rate(refresh_hertz: f64) -> u32 {
    if refresh_hertz.is_finite() && refresh_hertz >= 30.0 {
        refresh_hertz.round().min(f64::from(i32::MAX)) as u32
    } else {
        60
    }
}
