//! Direct, unscaled presentation of a private Pixman image on Godot's Wayland surface.
//! The host connection outlives each fullscreen session. Only startup can block on a round trip.

mod buffers;
mod pacing;

use std::{ffi::c_void, io::ErrorKind, ptr::NonNull, rc::Rc};

use wayland_backend::client::{Backend, ObjectId, WaylandError};
use wayland_client::{
    Connection, EventQueue, Proxy,
    globals::registry_queue_init,
    protocol::{wl_shm::WlShm, wl_surface::WlSurface},
};

use crate::frame::{Damage, Dimensions, Pixels};
use buffers::Events;
use pacing::Pacing;

/// Preserve the direct path's pixel budget independently of the larger normal rendering budget.
const MAX_DIRECT_PIXELS: i32 = 4096 * 2304;
/// A busy host can skip five submissions before Godot resumes ordinary presentation.
const MAX_RETRIES: u8 = 5;
/// The compositor API distinguishes a new commit from a retained image or a request to fall back.
#[repr(i32)]
enum Submission {
    /// The host now owns a loan on the submitted frame.
    Committed = 1,
    /// Keep displaying the previous image without blocking the local compositor.
    Pending = 0,
    /// Return to Godot drawing and retire any outstanding loans.
    Fallback = -1,
}

/// Bound to a single Godot display for the lifetime of the private compositor.
#[derive(Default)]
pub(super) struct Presenter {
    /// Initialized lazily on the first eligible fullscreen image.
    host: Option<Host>,
}

impl Presenter {
    /// Try to present a complete BGRA frame. Return 1 on commit, 0 while pending, or -1 for fallback.
    ///
    /// # Safety
    ///
    /// Non-null pointers must be live shared-libwayland handles for the same connection.
    /// Godot must keep the display alive until this presenter is dropped and the surface
    /// alive throughout this call. Only the owning thread may submit, while Godot's normal
    /// renderer is paused. The producer must stop painting before dropping the presenter.
    pub(super) unsafe fn submit(&mut self, display: *mut c_void, surface: *mut c_void, frame: Rc<Pixels>, damage: Option<Damage>) -> i32 {
        let (Some(display), Some(surface)) = (NonNull::new(display), NonNull::new(surface)) else {
            return Submission::Fallback as i32;
        };
        if frame.serial == 0 || frame.dimensions.length() / 4 > MAX_DIRECT_PIXELS {
            return Submission::Fallback as i32;
        }
        if self.host.is_none() {
            // SAFETY: Godot retains its display for the entire presenter lifetime.
            let backend = unsafe { Backend::from_foreign_display(display.as_ptr().cast()) };
            self.host = Host::connect(Connection::from_backend(backend));
        }
        let Some(host) = &mut self.host else {
            return Submission::Fallback as i32;
        };
        if host.connection.backend().display_ptr().cast::<c_void>() != display.as_ptr() {
            return Submission::Fallback as i32;
        }
        // SAFETY: Godot guarantees a live proxy until return. The typed proxy is never
        // stored or destroyed. Session identity below only compares the pointer value.
        let identifier = unsafe { ObjectId::from_ptr(WlSurface::interface(), surface.as_ptr().cast()) };
        let Ok(proxy) = identifier.and_then(|identifier| WlSurface::from_id(&host.connection, identifier)) else {
            return Submission::Fallback as i32;
        };
        host.submit(surface, &proxy, frame, damage) as i32
    }

    /// Dispatch only our own queued releases and retry blocked writes before the next local paint.
    pub(super) fn poll(&mut self) {
        if let Some(host) = &mut self.host {
            host.poll();
        }
    }

    /// Stop attaching buffers immediately. A later poll can complete retirement without blocking.
    pub(super) fn retire(&mut self) {
        if let Some(host) = &mut self.host {
            host.events.report_damage();
            if matches!(host.phase, Phase::Active(_)) {
                host.phase = Phase::Retiring;
            }
            host.poll();
        }
    }
}

impl Drop for Presenter {
    fn drop(&mut self) {
        if let Some(host) = &mut self.host {
            // The local producer has stopped. The host keeps independent file descriptors
            // for any unread pages. Destroy only the proxies owned by this private queue.
            host.events.finish();
        }
    }
}

/// One eligible presentation session, reset whenever Godot takes over the surface.
struct Session {
    /// Opaque identity only. Never dereferenced across submissions.
    surface: NonNull<c_void>,
    /// All cached buffer shapes stay fixed until retirement completes.
    dimensions: Dimensions,
    /// Zero forces a complete first repaint after reactivation.
    serial: u64,
    /// Consecutive requests deferred because both available loans remain held.
    stalled: u8,
}

/// Only a fully retired session can rebind to a new size or surface.
enum Phase {
    /// The queue and globals are reusable without another registry round trip.
    Idle,
    /// The surface is under exclusive presentation.
    Active(Session),
    /// Await the last releases and any buffered writes before reusing the display.
    Retiring,
    /// A fatal host error forbids new loans until shutdown.
    Failed,
}

/// A guest connection using libwayland's own private event queue on Godot's display.
struct Host {
    /// Buffer leases and optional timing callbacks, owned by this queue alone.
    events: Events,
    /// Separate from Godot's reader and handler queue.
    queue: EventQueue<Events>,
    /// Shared memory global bound once, including across toast and overlay interruptions.
    memory: WlShm,
    /// Guest mode never disconnects the borrowed display.
    connection: Connection,
    /// Surface lifetime independent of the longer-lived registry binding.
    phase: Phase,
    /// Zero means the connection has no pending retry.
    blocked: u8,
    /// Deterministic socket pressure for the isolated host test.
    #[cfg(test)]
    writes: tests::Writes,
}

impl Host {
    /// Discover globals once. The system backend assigns its event queue before creating each proxy.
    fn connect(connection: Connection) -> Option<Self> {
        let (globals, queue) = registry_queue_init::<Events>(&connection).ok()?;
        let memory = globals.bind(&queue.handle(), 1..=1, ()).ok()?;
        let pacing = Pacing::bind(&globals, &queue.handle());
        Some(Self {
            events: Events::new(pacing),
            queue,
            memory,
            connection,
            phase: Phase::Idle,
            blocked: 0,
            #[cfg(test)]
            writes: tests::Writes::default(),
        })
    }

    /// A transient full socket defers the next image. Permanent errors keep existing loans frozen.
    fn flush(&mut self) {
        #[cfg(not(test))]
        let result = self.connection.flush();
        #[cfg(test)]
        let result = self.writes.flush(&self.connection);
        match result {
            Ok(()) => self.blocked = 0,
            Err(WaylandError::Io(error)) if error.kind() == ErrorKind::WouldBlock => {
                self.blocked = self.blocked.saturating_add(1);
            }
            Err(_) => self.phase = Phase::Failed,
        }
    }

    /// Process events already read by Godot. Reading the host socket here could stall its reader.
    fn poll(&mut self) {
        if matches!(self.phase, Phase::Failed) {
            return;
        }
        if self.blocked != 0 {
            self.flush();
        }
        if self.queue.dispatch_pending(&mut self.events).is_err() || self.connection.backend().last_error().is_some() {
            self.phase = Phase::Failed;
        }
        if matches!(self.phase, Phase::Retiring) && self.blocked == 0 && self.events.pending() == 0 {
            self.events.clear();
            self.phase = Phase::Idle;
        }
    }

    /// Reuse the last image when possible and take the most recent one when the host catches up.
    fn submit(&mut self, surface: NonNull<c_void>, proxy: &WlSurface, frame: Rc<Pixels>, damage: Option<Damage>) -> Submission {
        if matches!(self.phase, Phase::Idle) {
            self.phase = Phase::Active(Session {
                surface,
                dimensions: frame.dimensions,
                serial: 0,
                stalled: 0,
            });
        }
        let Phase::Active(session) = &self.phase else {
            return Submission::Fallback;
        };
        if surface != session.surface || frame.dimensions != session.dimensions || self.blocked > MAX_RETRIES {
            return Submission::Fallback;
        }
        if self.blocked != 0 {
            return Submission::Pending;
        }
        if session.serial == frame.serial {
            // Godot no longer flushes cursor requests at the end of its normal render loop.
            self.flush();
            return if matches!(self.phase, Phase::Failed) {
                Submission::Fallback
            } else {
                Submission::Pending
            };
        }
        if self.events.busy() {
            // A release may have arrived while Smithay painted the next image.
            self.poll();
        }
        let Phase::Active(session) = &mut self.phase else {
            return Submission::Fallback;
        };
        if self.events.busy() {
            session.stalled = session.stalled.saturating_add(1);
            return if session.stalled <= MAX_RETRIES {
                Submission::Pending
            } else {
                Submission::Fallback
            };
        }
        let serial = frame.serial;
        let Some(buffer) = self.events.borrow(&self.memory, &self.queue.handle(), frame) else {
            return Submission::Fallback;
        };
        proxy.attach(Some(&buffer), 0, 0);
        let full = Damage::from_size(session.dimensions.size());
        let damaged = if proxy.version() >= 4 {
            let area = damage_for(full, session.serial, serial, damage);
            proxy.damage_buffer(area.loc.x, area.loc.y, area.size.w, area.size.h);
            area
        } else {
            proxy.damage(0, 0, full.size.w, full.size.h);
            full
        };
        self.events.measure(proxy, &self.queue.handle(), damaged, full);
        proxy.commit();
        session.serial = serial;
        session.stalled = 0;
        self.flush();
        if matches!(self.phase, Phase::Failed) {
            Submission::Fallback
        } else {
            Submission::Committed
        }
    }
}

/// Partial damage is relative to the immediately preceding image only.
fn damage_for(full: Damage, previous: u64, serial: u64, damage: Option<Damage>) -> Damage {
    if previous != 0 && previous.checked_add(1) == Some(serial) {
        damage
            .filter(|area| area.size.w > 0 && area.size.h > 0 && full.contains_rect(*area))
            .unwrap_or(full)
    } else {
        full
    }
}

#[cfg(test)]
mod tests;
