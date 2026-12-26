//! Scalar Godot calls for the frame loop. Only retirement constructs a scene command.

use std::time::Duration;

use godot::builtin::{Rect2, Rect2i, VarDictionary, Vector2i, vdict};
use godot::prelude::{GodotClass, godot_api};

use super::{Clock, Desktop, Direct, Frame, Poll, Slot};

/// The main viewport has one exclusive presenter, independent of companion outputs.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct LandsideDirectDisplay {
    /// Authoritative clock and surface ownership.
    direct: Direct,
}

#[godot_api]
impl LandsideDirectDisplay {
    /// Native fallback remains active.
    #[constant]
    const IDLE: i64 = Poll::Idle as i64;

    /// Stop the previous presentation without selecting a new client.
    #[constant]
    const RELEASE: i64 = Poll::Release as i64;

    /// Stop the previous owner, then check the new target.
    #[constant]
    const REPLACE: i64 = Poll::Replace as i64;

    /// Acquire a running renderer for the active client.
    #[constant]
    const ACQUIRE: i64 = Poll::Acquire as i64;

    /// Recompute a frame limit after its typing burst.
    #[constant]
    const REFRESH: i64 = Poll::Refresh as i64;

    /// Current native owner, independent of the scene's newly selected slot.
    #[func]
    fn slot(&self) -> i64 {
        self.direct.lease.as_ref().map_or(-1, |lease| lease.slot.number())
    }

    /// Lifetime commit count used by the existing pacing probes.
    #[func]
    fn submitted(&self) -> i64 {
        self.direct.submitted
    }

    /// Existing diagnostics expose the retry deadline in milliseconds.
    #[func]
    fn retry(&self) -> i64 {
        i64::try_from(self.direct.retry.as_millis()).unwrap_or(i64::MAX)
    }

    /// Current user preference before the presentation cap.
    #[func]
    fn saved_limit(&self) -> u32 {
        self.direct.lease.as_ref().map_or(0, |lease| lease.clock.saved())
    }

    /// FPS applied by this presenter.
    #[func]
    fn active_limit(&self) -> u32 {
        self.direct.lease.as_ref().map_or(0, |lease| lease.clock.limit())
    }

    /// Monotonic microseconds matching the shared Work Focus timer.
    #[func]
    fn typing_until(&self) -> i64 {
        self.direct
            .lease
            .as_ref()
            .and_then(|lease| lease.clock.deadline())
            .map_or(0, |until| i64::try_from(until.as_micros()).unwrap_or(i64::MAX))
    }

    /// An external mailbox mode never belongs to this presenter.
    #[func]
    fn restore_sync(&self) -> bool {
        self.direct.lease.as_ref().is_some_and(|lease| lease.changed_sync)
    }

    /// The common retained-image path returns a scalar with no temporary dictionary or array.
    #[func]
    fn poll(&self, number: i64, covered: bool, now_usec: i64) -> i64 {
        self.direct.poll(
            Slot::new(number),
            covered,
            Duration::from_micros(u64::try_from(now_usec).unwrap_or_default()),
        ) as i64
    }

    /// The engine supplies current visibility and UI facts, including software cursor visibility.
    #[func]
    fn fullscreen(number: i64, front: i64, exclusive: bool, visible: bool, overlay: bool) -> bool {
        Desktop {
            fullscreen: Slot::new(front),
            exclusive,
            visible,
            overlay,
        }
        .owns(Slot::new(number))
    }

    /// Geometry is checked before issuing any native surface operation.
    #[func]
    fn eligible(
        output: Vector2i,
        source: Rect2i,
        destination: Rect2,
        client: Vector2i,
        live: bool,
        suspended: bool,
        drawing: bool,
    ) -> bool {
        Frame {
            output,
            source,
            destination,
            client,
        }
        .eligible(live, suspended, drawing)
    }

    /// Capture the existing renderer and engine limit before the scene changes either one.
    #[func]
    fn acquire(&mut self, number: i64, running: bool, synchronized: bool, limit: u32, refresh: f64, quiet: bool) -> bool {
        Slot::new(number).is_some_and(|slot| self.direct.acquire(slot, running, synchronized, Clock::new(limit, refresh, quiet)))
    }

    /// Recompute the current cap without releasing the busy Wayland buffer.
    #[func]
    fn focus_changed(&mut self, current: u32, refresh: f64, quiet: bool) -> i64 {
        self.direct
            .lease
            .as_mut()
            .map_or(-1, |lease| i64::from(lease.clock.focus(current, refresh, quiet)))
    }

    /// A negative result leaves the engine cap untouched.
    #[func]
    fn typing_burst(&mut self, current: u32, until_usec: i64) -> i64 {
        self.direct
            .lease
            .as_mut()
            .and_then(|lease| {
                lease
                    .clock
                    .burst(current, Duration::from_micros(u64::try_from(until_usec).unwrap_or_default()))
            })
            .map_or(-1, i64::from)
    }

    /// A negative bridge serial arms the fallback timer. The scene then immediately calls stop.
    #[func]
    fn complete(&mut self, serial: i64, now_msec: i64) -> bool {
        self.direct
            .complete(serial, Duration::from_millis(u64::try_from(now_msec).unwrap_or_default()))
    }

    /// Detach ownership before any renderer callback can attempt to stop the same slot again.
    #[func]
    fn release(&mut self, current: u32) -> VarDictionary {
        let Some(release) = self.direct.release(current) else {
            return VarDictionary::new();
        };
        let mut result = vdict! { "slot" => release.slot.number(), "sync" => release.sync };
        if let Some(limit) = release.limit {
            result.set("limit", limit);
        }
        result
    }
}
