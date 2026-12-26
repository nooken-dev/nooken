//! Deterministic Wayland data-source tests using real `SCM_RIGHTS` transfers over private socket pairs.

use std::{io::IoSliceMut, mem::MaybeUninit, os::unix::net::UnixStream};

use rustix::{
    event::{PollFd, PollFlags, Timespec, poll},
    fs::fstat,
    io::{self, Errno},
    net::{RecvAncillaryBuffer, RecvAncillaryMessage, RecvFlags, recvmsg},
    pipe::{PipeFlags, pipe_with},
};
use smithay::{
    input::SeatState,
    reexports::wayland_server::{DataInit, Display, protocol::wl_data_source},
    wayland::{Dispatch2, selection::data_device::current_data_device_selection_userdata},
};

use super::*;

/// A concurrently spawned process can hold a duplicate descriptor until exec.
/// Wait for kernel-confirmed closure instead of racing the signal probe's fork.
fn peer_closed(descriptor: &OwnedFd) {
    let mut descriptors = [PollFd::new(descriptor, PollFlags::HUP | PollFlags::ERR)];
    let limit = Timespec { tv_sec: 1, tv_nsec: 0 };
    assert_eq!(poll(&mut descriptors, Some(&limit)).unwrap(), 1);
    assert!(descriptors[0].revents().intersects(PollFlags::HUP | PollFlags::ERR));
}

/// Wait until a parallel process spawn has released any inherited writer.
/// The next dispatch must immediately publish or discard the completed snapshot.
fn snapshot_eof(session: &Session) {
    let board = session.0.borrow();
    let (Selection::Live { snapshot, .. } | Selection::Closed { snapshot, .. }) = &board.selection else {
        panic!("Only application selections cache text");
    };
    let transfer::Snapshot::Reading { reader, .. } = snapshot else {
        panic!("The pending transfer must survive until its final dispatch");
    };
    peer_closed(reader);
}

/// An unauthorized or invalidated request must close its writer without yielding any bytes.
fn assert_empty(reader: OwnedFd) {
    peer_closed(&reader);
    assert_eq!(io::read(reader, &mut [0_u8; 1][..]).unwrap(), 0);
}

/// A test source receives server events but never issues protocol requests.
struct EventReceiver;

impl Dispatch2<WlDataSource, Shell> for EventReceiver {
    fn request(
        &self,
        _: &mut Shell,
        _: &Client,
        _: &WlDataSource,
        _: wl_data_source::Request,
        _: &DisplayHandle,
        _: &mut DataInit<'_, Shell>,
    ) {
        panic!("This test fixture only receives server events");
    }
}

/// A joined private seat and an independent application connection.
struct Guest {
    peer: Peer,
    display: Display<Shell>,
    client: Client,
    socket: UnixStream,
}

impl Guest {
    /// Connect via a private socket pair without using the host display or clipboard.
    fn new(session: &mut Session) -> Self {
        let display = Display::<Shell>::new().unwrap();
        let mut handle = display.handle();
        let (server, socket) = UnixStream::pair().unwrap();
        let client = handle.insert_client(server, Arc::new(())).unwrap();
        let seat = SeatState::<Shell>::new().new_wl_seat(&handle, "clipboard-test");
        let mut peer = Peer::default();
        assert!(peer.join(session, &handle, &seat));
        Self {
            peer,
            display,
            client,
            socket,
        }
    }

    /// Create a server-side source that accepts a real Wayland send event.
    fn source(&self) -> WlDataSource {
        self.client
            .create_resource::<_, _, Shell>(&self.display.handle(), 3, EventReceiver)
            .unwrap()
    }

    /// Issue an ordinary focused source change with the selected MIME types.
    fn select(&mut self, formats: &[&str]) -> WlDataSource {
        let source = self.source();
        assert!(
            self.peer
                .authorize(&self.client.id(), Some(&source), SERIAL_COUNTER.next_serial(), true)
        );
        self.peer.commit(Some(formats.iter().copied().map(String::from).collect()));
        source
    }

    /// Obtain the transfer writer delivered by the original protocol, checking the advertised format.
    fn writer(&self, expected: &str) -> OwnedFd {
        let mut bytes = [0_u8; 1024];
        let mut control = [MaybeUninit::uninit(); rustix::cmsg_space!(ScmRights(1))];
        let mut messages = RecvAncillaryBuffer::new(&mut control);
        let received = recvmsg(
            &self.socket,
            &mut [IoSliceMut::new(&mut bytes)],
            &mut messages,
            RecvFlags::DONTWAIT | RecvFlags::CMSG_CLOEXEC,
        )
        .unwrap();
        assert!(
            bytes[..received.bytes]
                .windows(expected.len())
                .any(|window| window == expected.as_bytes())
        );
        let Some(RecvAncillaryMessage::ScmRights(mut writers)) = messages.drain().next() else {
            panic!("Expected an application transfer writer")
        };
        writers.next().unwrap()
    }

    /// Inspect the actual compositor token installed on this seat, if any.
    fn token(&self) -> Option<Arc<()>> {
        let endpoint = &self.peer.membership.as_ref().unwrap().endpoint;
        current_data_device_selection_userdata(&endpoint.seat).map(|token| token.clone())
    }

    /// Simulate a receiving client requesting an advertised representation.
    fn receive(&self, token: &Arc<()>, requested: &str) -> OwnedFd {
        let (reader, writer) = pipe_with(PipeFlags::NONBLOCK | PipeFlags::CLOEXEC).unwrap();
        let (endpoint, board) = self.peer.joined().unwrap();
        board.borrow_mut().send(endpoint, token, requested, writer);
        reader
    }

    /// Destroy the protocol resource independently of the private display.
    fn destroy(&self, source: &WlDataSource) {
        self.display
            .handle()
            .backend_handle()
            .destroy_object::<Shell>(&source.id())
            .unwrap();
    }
}

#[test]
fn a_stalled_source_is_replaced_without_waiting_and_a_background_client_cannot_reclaim_it() {
    let mut session = Session::default();
    let mut first = Guest::new(&mut session);
    let mut second = Guest::new(&mut session);
    assert_eq!(session.generation(), 0);
    first.select(&["text/plain"]);
    let stalled = first.writer("text/plain");
    second.peer.dispatch();
    let previous = session.generation();
    assert_ne!(previous, 0);
    second.select(&["text/plain"]);
    let current_writer = second.writer("text/plain");
    peer_closed(&stalled);
    assert_eq!(io::write(&stalled, b"stale"), Err(Errno::PIPE));
    let current = session.generation();
    assert_ne!(current, previous);
    assert!(
        !first
            .peer
            .authorize(&first.client.id(), Some(&first.source()), SERIAL_COUNTER.next_serial(), false)
    );
    assert!(!first.peer.authorize(&first.client.id(), None, SERIAL_COUNTER.next_serial(), false));
    assert_eq!(session.generation(), current);
    assert_eq!(session.copied(), 0);
    drop(current_writer);
}

#[test]
fn a_shortcut_can_complete_after_focus_moves_but_cannot_be_replayed() {
    let mut session = Session::default();
    let mut guest = Guest::new(&mut session);
    let mut neighbor = Guest::new(&mut session);
    let serial = SERIAL_COUNTER.next_serial();
    guest.peer.shortcut(guest.client.id(), serial);
    let older = Serial::from(u32::from(serial).wrapping_sub(1));
    assert!(!guest.peer.authorize(&guest.client.id(), Some(&guest.source()), older, false));
    assert!(
        !neighbor
            .peer
            .authorize(&neighbor.client.id(), Some(&neighbor.source()), serial, false)
    );
    let (server, unrelated_socket) = UnixStream::pair().unwrap();
    let _ = &unrelated_socket;
    let unrelated = guest.display.handle().insert_client(server, Arc::new(())).unwrap();
    assert!(!guest.peer.authorize(&unrelated.id(), Some(&guest.source()), serial, false));
    let source = guest.source();
    assert!(guest.peer.authorize(&guest.client.id(), Some(&source), serial, false));
    guest.peer.commit(Some(vec!["image/png".into()]));
    assert_ne!(session.copied(), 0);
    assert_eq!(session.copied(), session.generation());
    assert!(!guest.peer.authorize(&guest.client.id(), Some(&guest.source()), serial, false));
    assert!(guest.peer.authorize(&guest.client.id(), None, SERIAL_COUNTER.next_serial(), false));
    guest.peer.commit(None);
    assert_eq!(session.copied(), 0);
    assert_eq!(session.generation(), 0);
}

#[test]
fn an_expired_shortcut_authorizes_neither_background_copy_nor_automatic_export() {
    let mut session = Session::default();
    let mut guest = Guest::new(&mut session);
    let serial = SERIAL_COUNTER.next_serial();
    guest.peer.shortcut(guest.client.id(), serial);
    session.0.borrow_mut().shortcut.as_mut().unwrap().deadline = Instant::now().checked_sub(COPY_WINDOW).unwrap();
    assert!(!guest.peer.authorize(&guest.client.id(), Some(&guest.source()), serial, false));
    guest.select(&["image/png"]);
    assert_ne!(session.generation(), 0);
    assert_eq!(session.copied(), 0);
}

#[test]
fn an_active_source_receives_the_actual_descriptor_then_only_complete_text_survives() {
    let mut session = Session::default();
    let mut receiver = Guest::new(&mut session);
    let mut owner = Guest::new(&mut session);
    owner.peer.shortcut(owner.client.id(), SERIAL_COUNTER.next_serial());
    let source = owner.select(&["text/plain", "text/html"]);
    let cache = owner.writer("text/plain");
    let revision = session.generation();
    let block = [7_u8; 4096];
    for _ in 0..40 {
        assert_eq!(io::write(&cache, &block).unwrap(), block.len());
        receiver.peer.dispatch();
    }
    drop(cache);
    snapshot_eof(&session);
    owner.peer.dispatch();

    let wanted = ["image/png", "text/plain;charset=utf-8"];
    let (reader, writer) = pipe_with(PipeFlags::CLOEXEC | PipeFlags::NONBLOCK).unwrap();
    let pipe = fstat(&writer).unwrap().st_ino;
    assert_eq!(session.read(&wanted, writer), 2);
    let forwarded = owner.writer("text/plain");
    assert_eq!(fstat(&forwarded).unwrap().st_ino, pipe);
    assert_eq!(io::write(&forwarded, b"yes").unwrap(), 3);
    let mut reply = [0_u8; 3];
    assert_eq!(io::read(&reader, &mut reply[..]).unwrap(), 3);
    assert_eq!(&reply, b"yes");

    let token = receiver.token().unwrap();
    let rich = receiver.receive(&token, "text/html");
    let rich_writer = owner.writer("text/html");
    assert_eq!(fstat(&rich_writer).unwrap().st_ino, fstat(&rich).unwrap().st_ino);
    owner.destroy(&source);
    receiver.peer.dispatch();
    assert_eq!(session.generation(), revision);
    assert_eq!(session.copied(), revision);
    let (cached, writer) = pipe_with(PipeFlags::CLOEXEC | PipeFlags::NONBLOCK).unwrap();
    assert_eq!(session.read(&wanted, writer), 2);
    assert_eq!(io::read(&cached, &mut reply[..]).unwrap(), 3);
    assert_eq!(reply, [7; 3]);
    drop(cached);
    receiver.peer.dispatch();
    assert_empty(receiver.receive(&token, "text/plain"));
    let current = receiver.token().unwrap();
    assert_empty(receiver.receive(&current, "text/html"));
}

#[test]
fn oversized_snapshots_are_drained_but_never_published_after_owner_exit() {
    let mut session = Session::default();
    let mut owner = Guest::new(&mut session);
    let mut neighbor = Guest::new(&mut session);
    let source = owner.select(&["text/plain"]);
    let writer = owner.writer("text/plain");
    for _ in 0..300 {
        assert_eq!(io::write(&writer, &[17; 4096]).unwrap(), 4096);
        neighbor.peer.dispatch();
    }
    assert!(neighbor.token().is_some());
    drop(writer);
    snapshot_eof(&session);
    owner.destroy(&source);
    neighbor.peer.dispatch();
    assert_eq!(session.generation(), 0);
    assert!(neighbor.token().is_none());
}

#[test]
fn a_password_manager_offer_is_never_requested_for_cache_or_export() {
    let mut session = Session::default();
    let mut guest = Guest::new(&mut session);
    guest.peer.shortcut(guest.client.id(), SERIAL_COUNTER.next_serial());
    let source = guest.select(&["text/plain", "x-kde-passwordManagerHint"]);
    let (reader, writer) = pipe_with(PipeFlags::NONBLOCK | PipeFlags::CLOEXEC).unwrap();
    assert_eq!(session.copied(), 0);
    assert_eq!(session.read(&["text/plain"], writer), 0);
    assert_empty(reader);
    guest.socket.set_nonblocking(true).unwrap();
    assert_eq!(io::read(&guest.socket, &mut [0_u8; 1][..]), Err(Errno::AGAIN));
    guest.destroy(&source);
    guest.peer.dispatch();
    assert_eq!(session.generation(), 0);
}

#[test]
fn host_pastes_are_confined_to_the_destination_and_old_tokens_cannot_read_replacements() {
    let mut session = Session::default();
    let mut target = Guest::new(&mut session);
    let mut bystander = Guest::new(&mut session);
    let png = [0x89, b'P', b'N', b'G', 0, 0xff];
    assert!(target.peer.offer(true, &png));
    assert!(bystander.token().is_none());
    assert_eq!(session.generation(), 0);
    assert_eq!(session.copied(), 0);
    let token = target.token().unwrap();
    let mut received = [0_u8; 6];
    assert_eq!(io::read(target.receive(&token, "image/png"), &mut received[..]).unwrap(), 6);
    assert_eq!(received, png);
    assert_empty(bystander.receive(&token, "image/png"));
    assert_empty(target.receive(&token, "text/plain"));
    let (reader, writer) = pipe_with(PipeFlags::NONBLOCK | PipeFlags::CLOEXEC).unwrap();
    assert_eq!(session.read(&["image/png"], writer), 0);
    assert_empty(reader);
    assert!(bystander.peer.offer(false, &[]));
    assert!(target.token().is_some());
    assert!(target.peer.offer(true, b"fresh!"));
    assert_empty(target.receive(&token, "image/png"));
    assert!(target.peer.offer(false, &[]));
    assert!(target.token().is_none());
}

#[test]
fn session_teardown_closes_pending_reads_and_detaches_live_seats() {
    let mut session = Session::default();
    let mut owner = Guest::new(&mut session);
    let neighbor = Guest::new(&mut session);
    let seat = owner.peer.membership.as_ref().unwrap().endpoint.seat.clone();
    assert!(!owner.peer.join(&mut session, &owner.display.handle(), &seat));
    owner.select(&["text/plain"]);
    let pending = owner.writer("text/plain");
    assert!(neighbor.token().is_some());
    drop(session);
    assert!(owner.peer.joined().is_none() && neighbor.peer.joined().is_none());
    assert!(neighbor.token().is_none());
    peer_closed(&pending);
    assert_eq!(io::write(pending, b"late"), Err(Errno::PIPE));
    assert!(!owner.peer.offer(false, b"late"));
    assert!(owner.peer.join(&mut Session::default(), &owner.display.handle(), &seat));
}

#[test]
fn a_stopped_owner_is_readable_only_after_the_last_writer_finishes() {
    let mut session = Session::default();
    let mut owner = Guest::new(&mut session);
    let mut receiver = Guest::new(&mut session);
    owner.select(&["text/plain", "text/plain; charset=utf-8"]);
    let writer = owner.writer("text/plain; charset=utf-8");
    assert_eq!(io::write(&writer, b"start").unwrap(), 5);
    drop(owner);
    assert!(receiver.token().is_none());
    assert_eq!(session.generation(), 0);
    assert_eq!(io::write(&writer, b"end").unwrap(), 3);
    drop(writer);
    snapshot_eof(&session);
    receiver.peer.dispatch();
    let mut result = [0_u8; 8];
    assert_eq!(
        io::read(receiver.receive(&receiver.token().unwrap(), "UTF8_STRING"), &mut result[..]).unwrap(),
        8
    );
    assert_eq!(&result, b"startend");
}

#[test]
fn a_timed_out_snapshot_is_discarded_even_when_the_source_later_exits() {
    let mut session = Session::default();
    let mut owner = Guest::new(&mut session);
    let receiver = Guest::new(&mut session);
    let source = owner.select(&["text/plain"]);
    let writer = owner.writer("text/plain");
    assert_eq!(io::write(&writer, b"truncated").unwrap(), 9);
    owner.peer.dispatch();
    session.0.borrow_mut().dispatch(Instant::now() + Duration::from_secs(11));
    peer_closed(&writer);
    assert_eq!(io::write(writer, b"late"), Err(Errno::PIPE));
    assert_ne!(session.generation(), 0);
    owner.destroy(&source);
    owner.peer.dispatch();
    assert!(receiver.token().is_none());
    assert_eq!(session.generation(), 0);
}

#[test]
fn the_host_size_limit_preserves_the_previous_offer_on_rejection() {
    let mut session = Session::default();
    let mut target = Guest::new(&mut session);
    let mut bytes = vec![19; transfer::TEXT_LIMIT + 1];
    assert!(target.peer.offer(false, &bytes[..transfer::TEXT_LIMIT]));
    let token = target.token().unwrap();
    bytes[0] = 7;
    assert!(!target.peer.offer(false, &bytes));
    assert!(Arc::ptr_eq(&token, &target.token().unwrap()));
    let mut result = [0_u8; 1];
    assert_eq!(io::read(target.receive(&token, "text/plain"), &mut result[..]).unwrap(), 1);
    assert_eq!(result, [19]);
}

#[test]
fn full_consumers_are_bounded_and_timeout_without_blocking_other_requests() {
    let now = Instant::now();
    let payload = vec![5; 160 * 1024];
    let mut pastes = Pastes::default();
    let mut stalled = Vec::new();
    let (abandoned, first) = pipe_with(PipeFlags::CLOEXEC).unwrap();
    let probe = first.try_clone().unwrap();
    assert!(pastes.queue(first, &payload, now));
    for _ in 1..transfer::MAX_PASTES {
        let (reader, writer) = pipe_with(PipeFlags::CLOEXEC).unwrap();
        assert!(pastes.queue(writer, &payload, now));
        stalled.push(reader);
    }
    for _ in 0..20 {
        pastes.pump(&payload, now);
    }
    let (reader, writer) = pipe_with(PipeFlags::NONBLOCK | PipeFlags::CLOEXEC).unwrap();
    assert!(!pastes.queue(writer, &payload, now));
    assert_empty(reader);
    drop(abandoned);
    peer_closed(&probe);
    drop(probe);
    pastes.pump(&payload, now);
    let (reader, writer) = pipe_with(PipeFlags::NONBLOCK | PipeFlags::CLOEXEC).unwrap();
    assert!(pastes.queue(writer, &payload, now));
    stalled.push(reader);
    pastes.pump(&payload, now + Duration::from_secs(11));
    for reader in &stalled {
        peer_closed(reader);
    }
}

#[test]
fn broken_paste_pipes_preserve_the_host_signal_mask_and_pending_signal() {
    const PROBE: &str = "LANDSIDE_CLIPBOARD_SIGPIPE_PROBE";
    if std::env::var_os(PROBE).is_none() {
        // Rust's test runner ignores SIGPIPE. Only the isolated subprocess uses the host default.
        let output = std::process::Command::new(std::env::current_exe().unwrap())
            .args([
                "--exact",
                "clipboard::tests::broken_paste_pipes_preserve_the_host_signal_mask_and_pending_signal",
            ])
            .env(PROBE, "1")
            .output()
            .unwrap();
        assert!(
            output.status.success() && String::from_utf8_lossy(&output.stdout).contains("1 passed"),
            "{output:?}"
        );
        return;
    }
    // SAFETY: The probe is a dedicated child process with valid Linux signal-set storage.
    unsafe {
        libc::alarm(5);
        assert_ne!(libc::signal(libc::SIGPIPE, libc::SIG_DFL), libc::SIG_ERR);
        let mut signal: libc::sigset_t = std::mem::zeroed();
        let mut saved: libc::sigset_t = std::mem::zeroed();
        assert_eq!(libc::sigemptyset(&raw mut signal), 0);
        assert_eq!(libc::sigaddset(&raw mut signal, libc::SIGPIPE), 0);
        assert_eq!(libc::pthread_sigmask(libc::SIG_UNBLOCK, &raw const signal, std::ptr::null_mut()), 0);

        let now = Instant::now();
        let mut pastes = Pastes::default();
        let bytes = vec![9; 160 * 1024];
        let (reader, writer) = pipe_with(PipeFlags::CLOEXEC).unwrap();
        assert!(pastes.queue(writer, &bytes, now));
        drop(reader);
        pastes.pump(&bytes, now);
        let (reader, writer) = pipe_with(PipeFlags::CLOEXEC).unwrap();
        drop(reader);
        assert!(!pastes.queue(writer, &bytes, now));

        assert_eq!(libc::pthread_sigmask(libc::SIG_BLOCK, &raw const signal, &raw mut saved), 0);
        assert_eq!(libc::sigismember(&raw const saved, libc::SIGPIPE), 0);
        assert_eq!(libc::raise(libc::SIGPIPE), 0);
        let (reader, writer) = pipe_with(PipeFlags::CLOEXEC).unwrap();
        drop(reader);
        assert!(!pastes.queue(writer, &bytes, now));
        assert_eq!(libc::sigpending(&raw mut saved), 0);
        assert_eq!(libc::sigismember(&raw const saved, libc::SIGPIPE), 1);
        assert_eq!(libc::signal(libc::SIGPIPE, libc::SIG_IGN), libc::SIG_DFL);
        libc::alarm(0);
    }
}

#[cfg(feature = "xwayland")]
#[test]
fn an_x11_copy_follows_the_same_focus_grace_and_cannot_clear_a_newer_wayland_offer() {
    let mut session = Session::default();
    let mut server = Guest::new(&mut session);
    let mut receiver = Guest::new(&mut session);
    server.peer.x11_selection(&server.client.id(), vec!["text/plain".into()], false);
    assert_eq!(session.generation(), 0);
    server.peer.shortcut(server.client.id(), SERIAL_COUNTER.next_serial());
    server.peer.x11_selection(&server.client.id(), vec!["text/plain".into()], false);
    assert_ne!(session.copied(), 0);
    assert!(receiver.token().is_some());
    server.peer.x11_stopped();
    assert_eq!(session.generation(), 0);
    receiver.select(&["text/html"]);
    let revision = session.generation();
    server.peer.x11_clear();
    assert_ne!(revision, 0);
    assert_eq!(session.generation(), revision);
}
