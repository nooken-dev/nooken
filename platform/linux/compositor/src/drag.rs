//! The game can be a copy destination on a private seat. Application-to-application
//! drag negotiation and delivery remain with Smithay.

use std::{
    any::Any,
    ffi::{CString, c_char},
    os::fd::OwnedFd,
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering},
    },
};

use smithay::{
    backend::input::InputTime,
    input::{
        Seat,
        dnd::{DnDGrab, DndAction, DndGrabHandler, DndTarget, GrabType, Source, SourceMetadata},
        pointer::Focus,
    },
    reexports::wayland_server::protocol::wl_surface::WlSurface,
    utils::{IsAlive, Logical, Point, SERIAL_COUNTER, Serial},
    wayland::selection::data_device::WaylandDndGrabHandler,
};

use crate::{shell::Shell, windows::ViewId};

/// The same client data source is used by the grab and the game-side copy destination.
struct Transfer {
    /// The original protocol source remains alive through a deferred read.
    source: Box<dyn Source>,
    /// The current application target accepted an offered format.
    accepted: AtomicBool,
    /// An action other than None was negotiated by that target.
    negotiated: AtomicBool,
    /// Once the island accepts the drop, cancellation on releasing the pointer must be suppressed.
    delivered: AtomicBool,
}

/// Cloneable protocol delegate, usable across Smithay's Send + Sync offer callbacks.
#[derive(Clone)]
struct Tracked(Arc<Transfer>);

impl IsAlive for Tracked {
    fn alive(&self) -> bool {
        self.0.source.alive()
    }
}

impl Source for Tracked {
    fn is_client_local(&self, target: &dyn Any) -> bool {
        self.0.source.is_client_local(target)
    }

    fn metadata(&self) -> Option<SourceMetadata> {
        self.0.source.metadata()
    }

    fn accepted(&self, mime_type: Option<String>) {
        self.0.accepted.store(mime_type.is_some(), Ordering::Relaxed);
        self.0.source.accepted(mime_type);
    }

    fn choose_action(&self, action: DndAction) {
        self.0.negotiated.store(action != DndAction::None, Ordering::Relaxed);
        if !self.0.delivered.load(Ordering::Relaxed) {
            self.0.source.choose_action(action);
        }
    }

    fn send(&self, mime_type: &str, destination: OwnedFd) {
        self.0.source.send(mime_type, destination);
    }

    fn drop_performed(&self) {
        self.0.source.drop_performed();
    }

    fn cancel(&self) {
        if !self.0.delivered.load(Ordering::Relaxed) {
            self.0.source.cancel();
        }
    }

    fn finished(&self) {
        self.0.source.finished();
    }
}

/// Own the strings for as long as their ABI pointer array can be borrowed.
struct Offer {
    /// Shared protocol source for this drag.
    tracked: Tracked,
    /// Only copy-compatible MIME types may leave the seat.
    formats: Vec<CString>,
    /// Pointers into the immutable `CString` allocations above.
    pointers: Vec<*const c_char>,
}

impl Offer {
    /// Snapshot client metadata exactly once when starting a validated grab.
    fn new(source: impl Source) -> Self {
        let formats: Vec<_> = source
            .metadata()
            .filter(|metadata| metadata.dnd_actions.is_empty() || metadata.dnd_actions.contains(&DndAction::Copy))
            .into_iter()
            .flat_map(|metadata| metadata.mime_types)
            .filter_map(|mime| CString::new(mime).ok())
            .collect();
        let pointers = formats.iter().map(|format| format.as_ptr()).collect();
        let tracked = Tracked(Arc::new(Transfer {
            source: Box::new(source),
            accepted: AtomicBool::new(false),
            negotiated: AtomicBool::new(false),
            delivered: AtomicBool::new(false),
        }));
        Self {
            tracked,
            formats,
            pointers,
        }
    }
}

/// An asynchronous island copy outlives its pointer grab, but never its display.
#[derive(Default)]
pub(super) struct Drag {
    /// Live grab and format list.
    offer: Option<Offer>,
    /// Source retained until the consumer has finished reading the pipe.
    pending: Option<Tracked>,
}

impl Drag {
    /// Do not expose a drag after its source disconnects.
    pub(super) fn active(&self) -> bool {
        self.offer.as_ref().is_some_and(|offer| offer.tracked.alive())
    }

    /// Report only negotiated application destinations to the game.
    fn accepted(&self) -> bool {
        self.offer
            .as_ref()
            .is_some_and(|offer| offer.tracked.0.negotiated.load(Ordering::Relaxed) && offer.tracked.0.accepted.load(Ordering::Relaxed))
    }

    /// Borrow the immutable array until the next dispatch on this display.
    pub(super) fn types(&self) -> &[*const c_char] {
        self.offer
            .as_ref()
            .filter(|offer| offer.tracked.alive())
            .map_or(&[], |offer| &offer.pointers)
    }

    /// Complete at most one asynchronous transfer. A crashed source needs no reply.
    pub(super) fn finish(&mut self) {
        if let Some(pending) = self.pending.take().filter(IsAlive::alive) {
            pending.finished();
        }
    }
}

impl Shell {
    /// Feed motion to an independently framed target sharing this seat.
    pub(super) fn drag_hover(&mut self, origin: ViewId, target: ViewId, point: Point<f64, Logical>) -> i32 {
        if self.views.active != Some(origin)
            || !self.input.drag.active()
            || self.views.get(target).and_then(crate::windows::View::main).is_none()
        {
            return 0;
        }
        self.hover(target, point);
        1 + i32::from(self.input.drag.accepted())
    }

    /// Advertise a format or deliver a copy. Withdrawing the old target prevents a double drop.
    pub(super) fn drag_copy(&mut self, origin: ViewId, mime: &str, writer: Option<OwnedFd>) -> bool {
        if self.views.active != Some(origin) {
            return false;
        }
        let Some(offer) = self.input.drag.offer.as_ref() else {
            return false;
        };
        if !offer.tracked.alive() || !offer.formats.iter().any(|format| format.as_bytes() == mime.as_bytes()) {
            return false;
        }
        let tracked = offer.tracked.clone();
        self.clear_pointer_target();
        tracked.accepted(Some(mime.to_owned()));
        tracked.choose_action(DndAction::Copy);
        if let Some(writer) = writer {
            tracked.0.delivered.store(true, Ordering::Relaxed);
            tracked.drop_performed();
            tracked.send(mime, writer);
            self.input.drag.pending = Some(tracked);
            if let Some(pointer) = self.seat.get_pointer() {
                pointer.unset_grab(self, SERIAL_COUNTER.next_serial(), InputTime::now());
            }
            self.end_drag();
        }
        true
    }

    /// Reset only gesture state. Keep a pending island writer alive until finish.
    fn end_drag(&mut self) {
        self.input.drag.offer = None;
        self.input.images.set_drag(None);
    }
}

impl DndGrabHandler for Shell {
    fn dropped(&mut self, _target: Option<DndTarget<'_, Self>>, _validated: bool, _seat: Seat<Self>, _location: Point<f64, Logical>) {
        self.end_drag();
    }

    fn cancelled(&mut self, _seat: Seat<Self>, _location: Point<f64, Logical>) {
        self.end_drag();
    }
}

impl WaylandDndGrabHandler for Shell {
    fn dnd_requested<Origin: Source>(&mut self, source: Origin, icon: Option<WlSurface>, seat: Seat<Self>, serial: Serial, kind: GrabType) {
        let Some(pointer) = seat.get_pointer() else {
            source.cancel();
            return;
        };
        let Some(start) = pointer.grab_start_data() else {
            source.cancel();
            return;
        };
        if kind != GrabType::Pointer || self.views.active.is_none() || !pointer.has_grab(serial) || !self.input.exclusive_left() {
            source.cancel();
            return;
        }
        self.input.drag.finish();
        let offer = Offer::new(source);
        let grab = DnDGrab::new_pointer(&self.display, start, offer.tracked.clone(), seat);
        self.input.drag.offer = Some(offer);
        self.input.images.set_drag(icon);
        pointer.set_grab(self, grab, serial, Focus::Keep);
    }
}
