//! Client deadlines follow output time, independently of how often Godot polls.

use std::time::{Duration, Instant};

/// The desktop continues to service covered applications at ten frames per second.
const HIDDEN_PERIOD: Duration = Duration::from_millis(100);
/// Accommodate a poll just before the nominal deadline at high refresh.
const TOLERANCE: Duration = Duration::from_micros(500);

/// Refresh frequency in the range supported by the game and virtual monitor.
#[derive(Clone, Copy)]
pub(super) struct Refresh(u32);

impl Refresh {
    /// Read an optional host override. Invalid values use the normal 60 Hz output.
    pub(super) fn from_environment() -> Self {
        Self::parse(std::env::var("PUFFIN_APP_HZ").ok().as_deref())
    }

    /// Validate an untrusted setting before deriving frame intervals or output modes.
    fn parse(value: Option<&str>) -> Self {
        Self(
            value
                .and_then(|text| text.parse().ok())
                .filter(|rate| (30..=240).contains(rate))
                .unwrap_or(60),
        )
    }

    /// Supply Wayland's millihertz unit for the virtual output.
    pub(super) fn millihertz(self) -> i32 {
        self.0.cast_signed() * 1_000
    }

    /// Return one monitor interval to the nearest nanosecond.
    fn period(self) -> Duration {
        Duration::from_secs_f64(1.0 / f64::from(self.0))
    }
}

/// Whether the game currently needs full-rate updates from this view.
#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum Visibility {
    /// The view can contribute to the current scene.
    Visible,
    /// The view is minimized, detached or under opaque windows.
    Covered,
}

/// A per-view clock keeps animation callbacks and expensive paints in step.
#[derive(Default)]
pub(super) struct FrameClock {
    /// Time the last visible or hidden frame was delivered.
    last: Option<Instant>,
    /// Phase of the next visible tick. Cleared on coverage and modesets.
    next: Option<Instant>,
}

impl FrameClock {
    /// Permit the first frame immediately and wake covered applications on exposure.
    pub(super) fn due(&self, now: Instant, visibility: Visibility) -> bool {
        match visibility {
            Visibility::Visible => self.next.is_none_or(|deadline| now + TOLERANCE >= deadline),
            Visibility::Covered => self.last.is_none_or(|last| now.duration_since(last) >= HIDDEN_PERIOD),
        }
    }

    /// Advance from the previous deadline to prevent drift. Discard missed ticks after a pause.
    pub(super) fn delivered(&mut self, now: Instant, visibility: Visibility, rate: Refresh) {
        self.last = Some(now);
        self.next = match visibility {
            Visibility::Covered => None,
            Visibility::Visible => {
                let period = rate.period();
                let phase = self
                    .next
                    .filter(|deadline| now < *deadline + period && *deadline <= now + TOLERANCE);
                Some(phase.unwrap_or(now) + period)
            }
        };
    }
}

/// A printable key may produce a response during the same game frame.
#[derive(Default)]
pub(super) struct KeyDeadline {
    /// Budget for the next poll, fixed at the instant of key delivery.
    pending: Option<Instant>,
    /// Last time a visible view used its bounded wait.
    last_wait: Option<Instant>,
}

impl KeyDeadline {
    /// Coalesce keystrokes, capping all attempts for one game frame at four milliseconds.
    pub(super) fn arm(&mut self, now: Instant) {
        if self
            .last_wait
            .is_none_or(|last| now.duration_since(last) >= Duration::from_millis(24))
        {
            self.pending.get_or_insert(now + Duration::from_millis(4));
        }
    }

    /// Consume at most one wait per key burst, cancelling when the app loses visibility.
    pub(super) fn take(&mut self, now: Instant, visible: bool) -> Option<Instant> {
        let deadline = self.pending.take()?;
        if visible && deadline > now {
            self.last_wait = Some(now);
            Some(deadline)
        } else {
            None
        }
    }

    /// Drop an unspent wait when keyboard focus moves away.
    pub(super) fn cancel(&mut self) {
        self.pending = None;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn refresh_rejects_malformed_and_out_of_range_overrides() {
        for value in [None, Some(""), Some("240000"), Some("29"), Some("90x")] {
            assert_eq!(Refresh::parse(value).millihertz(), 60_000);
        }
        assert_eq!(Refresh::parse(Some("160")).millihertz(), 160_000);
    }

    #[test]
    fn sixty_hertz_retains_its_phase_on_a_sixty_eight_hertz_host() {
        let mut clock = FrameClock::default();
        let start = Instant::now();
        let mut delivered = 0;
        for tick in 0..680 {
            let now = start + Duration::from_secs_f64(f64::from(tick) / 68.0);
            if clock.due(now, Visibility::Visible) {
                clock.delivered(now, Visibility::Visible, Refresh(60));
                delivered += 1;
            }
        }
        assert_eq!(delivered, 600);
    }

    #[test]
    fn a_covered_view_wakes_immediately_and_never_owes_a_burst() {
        let mut clock = FrameClock::default();
        let start = Instant::now();
        clock.delivered(start, Visibility::Covered, Refresh(144));
        assert!(!clock.due(start + Duration::from_millis(99), Visibility::Covered));
        assert!(clock.due(start + Duration::from_millis(1), Visibility::Visible));
        clock.delivered(start + Duration::from_secs(1), Visibility::Visible, Refresh(144));
        assert!(!clock.due(start + Duration::from_secs(1), Visibility::Visible));
    }

    #[test]
    fn a_key_burst_has_one_deadline_and_a_cooldown() {
        let mut typing = KeyDeadline::default();
        let now = Instant::now();
        typing.arm(now);
        typing.arm(now + Duration::from_millis(2));
        assert_eq!(typing.take(now, true), Some(now + Duration::from_millis(4)));
        typing.arm(now + Duration::from_millis(23));
        assert_eq!(typing.take(now, true), None);
        typing.arm(now + Duration::from_millis(24));
        assert_eq!(typing.take(now + Duration::from_millis(25), false), None);
    }
}
