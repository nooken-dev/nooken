//! Optional host feedback for the fullscreen application pacing suite.

use std::{env, io::Write};

use wayland_client::{Connection, Dispatch, QueueHandle, globals::GlobalList, protocol::wl_surface::WlSurface};
use wayland_protocols::wp::presentation_time::client::{wp_presentation, wp_presentation_feedback};

use super::{Damage, buffers::Events};

/// Prevent unbounded callbacks on a host that does not deliver feedback promptly.
const MAX_FEEDBACK: u8 = 16;

/// Only constructed when the test requests the host's presentation clock.
pub(super) struct Pacing {
    /// Host feedback protocol bound once per guest connection.
    clock: wp_presentation::WpPresentation,
    /// Outstanding callbacks, released on presentation or discard.
    pending: u8,
    /// Total number of damaged pixels since the last session report.
    damaged: u64,
    /// Corresponding cost of repainting entire images.
    total: u64,
}

impl Pacing {
    /// Normal gameplay never binds the timing protocol or requests per-frame feedback.
    pub(super) fn bind(globals: &GlobalList, queue: &QueueHandle<Events>) -> Option<Self> {
        env::var_os("NOOKEN_PACING_FEEDBACK")?;
        let clock = globals.bind(queue, 1..=1, ()).ok()?;
        Some(Self {
            clock,
            pending: 0,
            damaged: 0,
            total: 0,
        })
    }

    /// Emit each session's totals once, including sessions terminated during shutdown.
    fn report(&mut self) {
        if self.total > 0 {
            let _ = writeln!(std::io::stderr(), "APP_DAMAGE {} {}", self.damaged, self.total);
            self.total = 0;
            self.damaged = 0;
        }
    }
}

impl Drop for Pacing {
    fn drop(&mut self) {
        self.report();
        self.clock.destroy();
    }
}

impl Events {
    /// Submit feedback requests before commit, only during the measured interval.
    pub(super) fn measure(&mut self, surface: &WlSurface, queue: &QueueHandle<Self>, area: Damage, full: Damage) {
        if let Some(pacing) = &mut self.pacing {
            pacing.damaged += u64::from((area.size.w * area.size.h).cast_unsigned());
            pacing.total += u64::from((full.size.w * full.size.h).cast_unsigned());
            if pacing.pending < MAX_FEEDBACK && env::var_os("NOOKEN_PACING_SAMPLE").is_some() {
                pacing.clock.feedback(surface, queue, ());
                pacing.pending += 1;
            }
        }
    }

    /// End a measurement without dropping the shared clock binding.
    pub(super) fn report_damage(&mut self) {
        if let Some(pacing) = &mut self.pacing {
            pacing.report();
        }
    }
}

impl Dispatch<wp_presentation::WpPresentation, ()> for Events {
    fn event(
        _: &mut Self,
        _: &wp_presentation::WpPresentation,
        event: wp_presentation::Event,
        (): &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let wp_presentation::Event::ClockId { clk_id: clock_identifier } = event {
            let _ = writeln!(std::io::stderr(), "APP_CLOCK {clock_identifier}");
        }
    }
}

impl Dispatch<wp_presentation_feedback::WpPresentationFeedback, ()> for Events {
    fn event(
        events: &mut Self,
        _: &wp_presentation_feedback::WpPresentationFeedback,
        event: wp_presentation_feedback::Event,
        (): &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        let (timestamp, flags) = match event {
            wp_presentation_feedback::Event::Presented {
                tv_sec_hi,
                tv_sec_lo,
                tv_nsec,
                flags,
                ..
            } => {
                let seconds = (u128::from(tv_sec_hi) << 32) | u128::from(tv_sec_lo);
                (seconds * 1_000_000_000 + u128::from(tv_nsec), u32::from(flags))
            }
            wp_presentation_feedback::Event::Discarded => (0, 0),
            _ => return,
        };
        if let Some(pacing) = &mut events.pacing {
            pacing.pending = pacing.pending.saturating_sub(1);
            let _ = writeln!(std::io::stderr(), "APP_PRESENT {timestamp} {flags}");
        }
    }
}
