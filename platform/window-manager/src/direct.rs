//! Exclusive, one-to-one fullscreen presentation on the engine's Wayland surface.
//!
//! Only the renderer adapter touches the host surface. A retained frame keeps the
//! existing lease. A failed commit must release it before ordinary drawing resumes.

use std::time::Duration;

use godot::builtin::{Rect2, Rect2i, Vector2, Vector2i};

use super::geometry::Slot;

mod bindings;
mod clock;

#[cfg(test)]
mod tests;

use clock::Clock;

/// Wait for the compositor to retire the rejected buffer pool before trying again.
const RETRY_DELAY: Duration = Duration::from_millis(1500);

/// A fullscreen candidate must be the only visible owner of the output.
struct Desktop {
    /// The desktop's currently fullscreen window.
    fullscreen: Option<Slot>,
    /// The game covers the host's fullscreen output.
    exclusive: bool,
    /// The game is initialized, visible and showing the desktop.
    visible: bool,
    /// Some other content needs the game canvas.
    overlay: bool,
}

impl Desktop {
    /// A stale slot or anything drawn over the client requires ordinary composition.
    fn owns(&self, candidate: Option<Slot>) -> bool {
        candidate.is_some() && candidate == self.fullscreen && self.exclusive && self.visible && !self.overlay
    }
}

/// Pixel geometry at all three boundaries of an unscaled presentation.
struct Frame {
    /// Physical output size.
    output: Vector2i,
    /// The sampled region in the client image.
    source: Rect2i,
    /// Last settled destination in the game window.
    destination: Rect2,
    /// Current buffer size from the active feed.
    client: Vector2i,
}

impl Frame {
    /// A pending animation or game overlay needs drawing even when the final geometry already matches.
    fn eligible(&self, live: bool, suspended: bool, drawing: bool) -> bool {
        live && !suspended
            && !drawing
            && self.output.x > 0
            && self.output.y > 0
            && self.client == self.output
            && self.source == Rect2i::new(Vector2i::ZERO, self.output)
            && self.destination == Rect2::new(Vector2::ZERO, self.output.to_vector2())
    }
}

/// Next operation selected before collecting the more expensive scene visibility probes.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(i64)]
enum Poll {
    /// No eligible active client or still waiting after a failed commit.
    Idle,
    /// Retire a surface whose client no longer owns the output.
    Release,
    /// Retire the former owner before considering another client in the same tick.
    Replace,
    /// Check the scene, then acquire the renderer if it is running.
    Acquire,
    /// End a typing burst on the same surface without restarting the renderer.
    Refresh,
    /// The current surface can continue if its scene remains unobstructed.
    Present,
}

/// State captured only after a running render loop can be suspended.
struct Lease {
    /// The original slot, retained until the native client releases its buffers.
    slot: Slot,
    /// Only restore enabled `VSync` if the game itself requested mailbox mode.
    changed_sync: bool,
    /// Current pacing and any player-selected frame limit.
    clock: Clock,
}

/// Renderer and clock restoration are decided before any scene callback can reenter the adapter.
#[derive(Debug, PartialEq, Eq)]
struct Release {
    /// Slot whose native buffers must be retired.
    slot: Slot,
    /// A user edit supersedes the limit saved at acquisition.
    limit: Option<u32>,
    /// Whether the adapter should restore synchronization if mailbox mode is still active.
    sync: bool,
}

/// The presentation state never contains a borrowed engine window or a native handle.
#[derive(Default)]
struct Direct {
    /// Only a live lease can suppress normal rendering.
    lease: Option<Lease>,
    /// Monotonic retry deadline, independent of the selected client.
    retry: Duration,
    /// Number of newly committed frames, excluding unchanged and failed submissions.
    submitted: i64,
}

impl Direct {
    /// Skip all scene probes when there is no live target or the retry clock is still running.
    fn poll(&self, candidate: Option<Slot>, covered: bool, now: Duration) -> Poll {
        let Some(slot) = candidate.filter(|_| !covered && now >= self.retry) else {
            return if self.lease.is_some() { Poll::Release } else { Poll::Idle };
        };
        match &self.lease {
            None => Poll::Acquire,
            Some(lease) if lease.slot != slot => Poll::Replace,
            Some(lease) if lease.clock.expired(now) => Poll::Refresh,
            Some(_) => Poll::Present,
        }
    }

    /// A disabled renderer belongs to another subsystem. Never take it over or re-enable it.
    fn acquire(&mut self, slot: Slot, running: bool, synchronized: bool, clock: Clock) -> bool {
        if !running || self.lease.is_some() {
            return false;
        }
        self.lease = Some(Lease {
            slot,
            changed_sync: synchronized,
            clock,
        });
        true
    }

    /// A zero serial means the host retained the same image. Only negative results require fallback.
    fn complete(&mut self, serial: i64, now: Duration) -> bool {
        if self.lease.is_none() {
            return false;
        }
        if serial < 0 {
            self.retry = now.saturating_add(RETRY_DELAY);
            return false;
        }
        if serial > 0 {
            self.submitted = self.submitted.saturating_add(1);
        }
        true
    }

    /// Returning ownership is idempotent across blur, suspension and scene shutdown.
    fn release(&mut self, current: u32) -> Option<Release> {
        let lease = self.lease.take()?;
        Some(Release {
            slot: lease.slot,
            limit: lease.clock.restore(current),
            sync: lease.changed_sync,
        })
    }
}
