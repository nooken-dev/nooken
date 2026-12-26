//! Session-local clipboard for independent Smithay displays.
//!
//! The host owns the session. Each display joins once, holds a weak session link,
//! and keeps its own seat. Replacing an offer invalidates all old relay tokens.

mod selection;
#[cfg(test)]
mod tests;
mod transfer;
#[cfg(feature = "xwayland")]
mod x11;

use std::{
    cell::RefCell,
    os::fd::OwnedFd,
    rc::{Rc, Weak},
    sync::Arc,
    time::{Duration, Instant},
};

use smithay::{
    input::Seat,
    reexports::wayland_server::{Client, DisplayHandle, Resource, backend::ClientId, protocol::wl_data_source::WlDataSource},
    utils::{SERIAL_COUNTER, Serial},
    wayland::selection::{
        SelectionHandler, SelectionSource, SelectionTarget,
        data_device::{DataDeviceHandler, DataDeviceState, clear_data_device_selection, set_data_device_selection},
    },
};

use self::{
    selection::{Advertisement, HostFormat, Provider, Selection, Source},
    transfer::{Pastes, Secret},
};
use crate::shell::Shell;

/// A single originating client may finish an already-delivered copy shortly after losing focus.
const COPY_WINDOW: Duration = Duration::from_millis(350);

/// One private display. The seat is never shared between applications.
struct Endpoint {
    /// Where to send protocol events for this seat.
    display: DisplayHandle,
    /// The sole seat managed by the private display.
    seat: Seat<Shell>,
}

impl Endpoint {
    /// Invalidate the current client selection, including previous compositor relays.
    fn clear(&self) {
        clear_data_device_selection(&self.display, &self.seat);
    }
}

/// A one-shot proof of input issued while this client held the keyboard.
struct Shortcut {
    /// Client IDs are scoped to one display, so both identities are required.
    endpoint: Rc<Endpoint>,
    /// The process that received the triggering key event.
    client: ClientId,
    /// Prevent an older, delayed selection from being mistaken for this copy.
    serial: Serial,
    /// The grace period lasts only long enough to process the key.
    deadline: Instant,
}

impl Shortcut {
    /// Check the original display, client and deadline before considering a protocol serial.
    fn matches(&self, endpoint: &Rc<Endpoint>, client: &ClientId, now: Instant) -> bool {
        Rc::ptr_eq(&self.endpoint, endpoint) && &self.client == client && now <= self.deadline
    }

    /// Accept the key's serial or a subsequent event, including across a counter wrap.
    fn permits(&self, endpoint: &Rc<Endpoint>, client: &ClientId, serial: Serial, now: Instant) -> bool {
        self.matches(endpoint, client, now) && serial >= self.serial && serial <= SERIAL_COUNTER.next_serial()
    }
}

/// Shared only by peers explicitly joined to the same host session on the game thread.
#[derive(Default)]
struct Board {
    /// Joined endpoints remain distinct even when different displays reuse client IDs.
    endpoints: Vec<Rc<Endpoint>>,
    /// No clipboard history is retained.
    selection: Selection,
    /// Revision for the host reader. Zero is reserved for "no readable generation".
    generation: u64,
    /// Unforgeable local identity, also invalidated on owner exit or cache completion.
    token: Arc<()>,
    /// At most one pending user copy or cut across this session.
    shortcut: Option<Shortcut>,
}

impl Board {
    /// Install one relay per seat, leaving the client's original Wayland source untouched.
    fn announce(&self, endpoint: &Rc<Endpoint>) {
        let advertisement = if matches!(self.selection.owner(endpoint), Some(Provider::Wayland(_))) {
            Advertisement::Original
        } else {
            self.selection.relay(endpoint)
        };
        match advertisement {
            Advertisement::Offer(formats) => set_data_device_selection(&endpoint.display, &endpoint.seat, formats, self.token.clone()),
            Advertisement::Clear => endpoint.clear(),
            Advertisement::Original => {}
        }
    }

    /// Invalidate outstanding data offers before advertising an updated set of formats.
    fn publish(&mut self) {
        self.token = Arc::new(());
        for endpoint in &self.endpoints {
            self.announce(endpoint);
        }
    }

    /// A new selection consumes any pending shortcut and closes all prior transfer descriptors.
    fn replace(&mut self, selection: Selection) {
        self.shortcut = None;
        if !matches!(selection, Selection::Empty) {
            self.generation = self.generation.wrapping_add(1).max(1);
        }
        self.selection = selection;
        self.publish();
    }

    /// Drain bounded transfers and propagate an owner exit or newly completed text cache.
    fn dispatch(&mut self, now: Instant) {
        if self.selection.pump(now) {
            self.publish();
        }
    }

    /// Serve only the exact advertisement still installed on this seat.
    fn send(&mut self, endpoint: &Rc<Endpoint>, token: &Arc<()>, requested: &str, writer: OwnedFd) {
        if Arc::ptr_eq(token, &self.token)
            && (self.selection.available() || self.selection.host_for(endpoint))
            && self.selection.accepts(requested)
        {
            self.selection.send(requested, writer, Instant::now());
        }
    }

    /// Remove the display before updating survivors. No pending gesture remains tied to it.
    fn leave(&mut self, endpoint: &Rc<Endpoint>) {
        self.endpoints.retain(|member| !Rc::ptr_eq(member, endpoint));
        if self
            .shortcut
            .as_ref()
            .is_some_and(|shortcut| Rc::ptr_eq(&shortcut.endpoint, endpoint))
        {
            self.shortcut = None;
        }
        endpoint.clear();
        if self.selection.host_for(endpoint) {
            self.replace(Selection::Empty);
        } else if self.selection.owner(endpoint).is_some() {
            self.selection.stop();
            self.selection.pump(Instant::now());
            self.publish();
        }
    }
}

impl Drop for Board {
    /// Session teardown immediately cancels selections even if displays outlive their host.
    fn drop(&mut self) {
        for endpoint in &self.endpoints {
            endpoint.clear();
        }
    }
}

/// The host's sole strong reference to the clipboard. Closing it detaches all peers.
#[derive(Default)]
pub(super) struct Session(Rc<RefCell<Board>>);

impl Session {
    /// Return the current application revision, excluding host pastes and incomplete snapshots.
    pub(super) fn generation(&self) -> u64 {
        let board = self.0.borrow();
        if board.selection.available() { board.generation } else { 0 }
    }

    /// Only a copy or cut shortcut from the actual origin may authorize automatic export.
    pub(super) fn copied(&self) -> u64 {
        let board = self.0.borrow();
        if board.selection.copied() { board.generation } else { 0 }
    }

    /// Request the first supported format in host preference order.
    /// Return its one-based index on acceptance, otherwise close the owned writer and return zero.
    pub(super) fn read(&mut self, types: &[&str], writer: OwnedFd) -> usize {
        let mut board = self.0.borrow_mut();
        if !board.selection.readable() {
            return 0;
        }
        let Some((index, format)) = types.iter().enumerate().find(|(_, format)| board.selection.accepts(format)) else {
            return 0;
        };
        if board.selection.send(format, writer, Instant::now()) {
            index + 1
        } else {
            0
        }
    }
}

/// Attached displays do not retain the session when the host goes away.
struct Membership {
    /// Weak to avoid keeping clipboard bytes alive beyond their game session.
    board: Weak<RefCell<Board>>,
    /// Identity of this peer across source and focus changes.
    endpoint: Rc<Endpoint>,
}

/// Approved Wayland input awaiting Smithay's source metadata callback in the same dispatch.
enum Proposal {
    /// A focused client or the actual owner requested an explicit clear.
    Clear,
    /// An accepted application source and the matched user gesture.
    Install {
        /// The actual resource, needed to detect destruction and deliver transfer descriptors.
        source: WlDataSource,
        /// Whether the accepted request completed a real user gesture.
        copied: bool,
    },
}

/// A display starts standalone and may join one session before a client takes ownership.
#[derive(Default)]
pub(super) struct Peer {
    /// Dropping the session invalidates the weak link without touching the peer's storage.
    membership: Option<Membership>,
    /// Existing standalone sources must not be adopted into a new session.
    standalone: Option<WlDataSource>,
    /// Only the Smithay authorization callback may populate this pending proposal.
    proposal: Option<Proposal>,
    /// Last advertisement delivered to the running X11 manager.
    #[cfg(feature = "xwayland")]
    x11_token: Option<Arc<()>>,
}

impl Peer {
    /// Resolve the two halves of a live membership together.
    fn joined(&self) -> Option<(&Rc<Endpoint>, Rc<RefCell<Board>>)> {
        let membership = self.membership.as_ref()?;
        Some((&membership.endpoint, membership.board.upgrade()?))
    }

    /// Join an empty private seat exactly once and advertise any existing selection.
    pub(super) fn join(&mut self, session: &mut Session, display: &DisplayHandle, seat: &Seat<Shell>) -> bool {
        if self.joined().is_some() || self.standalone.as_ref().is_some_and(Resource::is_alive) {
            return false;
        }
        let endpoint = Rc::new(Endpoint {
            display: display.clone(),
            seat: seat.clone(),
        });
        let mut board = session.0.borrow_mut();
        board.announce(&endpoint);
        board.endpoints.push(endpoint.clone());
        self.membership = Some(Membership {
            board: Rc::downgrade(&session.0),
            endpoint,
        });
        true
    }

    /// Arm a one-shot copy token with the focused client and the exact keyboard input serial.
    pub(super) fn shortcut(&mut self, client: ClientId, serial: Serial) {
        if let Some((endpoint, board)) = self.joined() {
            board.borrow_mut().shortcut = Some(Shortcut {
                endpoint: endpoint.clone(),
                client,
                serial,
                deadline: Instant::now() + COPY_WINDOW,
            });
        }
    }

    /// Install one explicitly requested host paste. Empty input clears only this peer's prior offer.
    pub(super) fn offer(&mut self, png: bool, bytes: &[u8]) -> bool {
        let Some((endpoint, board)) = self.joined() else { return false };
        let mut board = board.borrow_mut();
        if bytes.is_empty() {
            if board.selection.host_for(endpoint) {
                board.replace(Selection::Empty);
            }
            return true;
        }
        let format = if png { HostFormat::Png } else { HostFormat::Text };
        let mut owned = Secret::default();
        if bytes.len() > format.limit() || owned.try_reserve_exact(bytes.len()).is_err() {
            return false;
        }
        owned.extend_from_slice(bytes);
        board.replace(Selection::Host {
            destination: endpoint.clone(),
            format,
            bytes: owned,
            pastes: Pastes::default(),
        });
        true
    }

    /// Any joined display can advance transfers, including while the owner is covered.
    pub(super) fn dispatch(&mut self) {
        if let Some((_, board)) = self.joined() {
            board.borrow_mut().dispatch(Instant::now());
        }
    }

    /// Reject background requests except completion of an in-flight copy or the actual owner clearing its data.
    fn authorize(&mut self, client: &ClientId, source: Option<&WlDataSource>, serial: Serial, focused: bool) -> bool {
        let Some((endpoint, board)) = self.joined() else {
            if focused {
                self.standalone = source.cloned();
            }
            return focused;
        };
        let mut board = board.borrow_mut();
        let owner = board.selection.owner(endpoint);
        let clearing = source.is_none()
            && matches!(owner, Some(Provider::Wayland(resource)) if resource.client().is_some_and(|owner| owner.id() == *client));
        let copied = source.is_some()
            && board
                .shortcut
                .as_ref()
                .is_some_and(|shortcut| shortcut.permits(endpoint, client, serial, Instant::now()));
        if matches!(owner, Some(Provider::Wayland(resource)) if Some(resource) == source) {
            if copied {
                board.shortcut = None;
            }
            return false;
        }
        if !focused && !copied && !clearing {
            if let Some(rejected) = source {
                rejected.cancelled();
            }
            return false;
        }
        self.proposal = Some(
            source
                .cloned()
                .map_or(Proposal::Clear, |source| Proposal::Install { source, copied }),
        );
        true
    }

    /// Pair a single authorized change with its metadata. An unrelated protocol cannot clear this session.
    fn commit(&mut self, formats: Option<Vec<String>>) {
        let proposal = self.proposal.take();
        let Some((endpoint, board)) = self.joined() else { return };
        let next = match (proposal, formats) {
            (Some(Proposal::Install { source, copied }), Some(formats)) => Selection::application(
                Source {
                    endpoint: endpoint.clone(),
                    formats,
                    provider: Provider::Wayland(source),
                },
                copied,
                Instant::now(),
            ),
            (Some(Proposal::Clear), None) => Selection::Empty,
            _ => return,
        };
        board.borrow_mut().replace(next);
    }
}

impl Drop for Peer {
    /// Detach this seat and keep just the owner's completed text for surviving peers.
    fn drop(&mut self) {
        if let Some((endpoint, board)) = self.joined() {
            board.borrow_mut().leave(endpoint);
        }
    }
}

impl DataDeviceHandler for Shell {
    /// Return the data device state registered on this private display.
    fn data_device_state(&mut self) -> &mut DataDeviceState {
        &mut self.devices
    }

    /// Check serial and origin before Smithay cancels the previous client source.
    fn allow_selection(&mut self, client: &Client, source: Option<&WlDataSource>, serial: Serial, focused: bool) -> bool {
        self.clipboard.authorize(&client.id(), source, serial, focused)
    }
}

impl SelectionHandler for Shell {
    /// Compositor data offers retain only a revision token and no private bytes.
    type SelectionUserData = Arc<()>;

    /// Install the accepted client's formats before Smithay gives the original source to its seat.
    fn new_selection(&mut self, target: SelectionTarget, selection: Option<SelectionSource>, seat: Seat<Self>) {
        if target != SelectionTarget::Clipboard || seat != self.seat {
            return;
        }
        self.clipboard.commit(selection.map(|selection| selection.mime_types()));
    }

    /// Service a Wayland relay only when the request still matches its original seat and token.
    fn send_selection(
        &mut self,
        target: SelectionTarget,
        mime_type: String,
        writer: OwnedFd,
        seat: Seat<Self>,
        token: &Self::SelectionUserData,
    ) {
        if target == SelectionTarget::Clipboard
            && seat == self.seat
            && let Some((endpoint, board)) = self.clipboard.joined()
        {
            board.borrow_mut().send(endpoint, token, &mime_type, writer);
        }
    }
}
