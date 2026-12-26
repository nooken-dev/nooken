//! The engine owns a separate libwayland client queue and lends its handles to each submission.

use std::{
    net::Shutdown,
    os::unix::net::UnixStream,
    sync::{
        Arc,
        atomic::{AtomicUsize, Ordering},
        mpsc::{self, Receiver},
    },
    thread::{self, JoinHandle},
};

use wayland_client::{
    Connection, Dispatch, EventQueue, Proxy, QueueHandle, delegate_noop,
    protocol::{wl_callback, wl_compositor, wl_registry, wl_surface},
};

use super::{Damage, Pixels, Presenter, Rc, partial, server};

/// Host-owned callback state must only change when the engine explicitly dispatches.
#[derive(Default)]
struct Callbacks {
    /// Handle used to create the borrowed surface.
    compositor: Option<wl_compositor::WlCompositor>,
    /// Number of delivered engine sync callbacks.
    delivered: usize,
}

impl Dispatch<wl_registry::WlRegistry, ()> for Callbacks {
    fn event(
        state: &mut Self,
        registry: &wl_registry::WlRegistry,
        event: wl_registry::Event,
        (): &(),
        _: &Connection,
        queue: &QueueHandle<Self>,
    ) {
        if let wl_registry::Event::Global { name, interface, version } = event
            && interface == "wl_compositor"
        {
            state.compositor = Some(registry.bind(name, version, queue, ()));
        }
    }
}

impl Dispatch<wl_callback::WlCallback, ()> for Callbacks {
    fn event(state: &mut Self, _: &wl_callback::WlCallback, _: wl_callback::Event, (): &(), _: &Connection, _: &QueueHandle<Self>) {
        state.delivered += 1;
    }
}

delegate_noop!(Callbacks: ignore wl_surface::WlSurface);
delegate_noop!(Callbacks: ignore wl_compositor::WlCompositor);

/// In-process engine connection and a real server thread with independently controlled releases.
pub(super) struct Engine {
    /// Foreign connection whose raw display remains valid throughout presenter shutdown.
    connection: Connection,
    /// Only explicit test round trips dispatch this queue.
    queue: EventQueue<Callbacks>,
    /// Single test surface.
    surface: wl_surface::WlSurface,
    /// Observed engine events.
    callbacks: Callbacks,
    /// Number of host shared memory bindings.
    bindings: Arc<AtomicUsize>,
    /// Real server-side commit records.
    commits: Receiver<server::Commit>,
    /// Signal for deterministic host shutdown.
    shutdown: UnixStream,
    /// Join the thread to propagate any protocol assertions to the test.
    worker: Option<JoinHandle<()>>,
}

impl Engine {
    /// Set up an isolated socketpair with a chosen surface version and optional shared memory support.
    pub(super) fn new(version: u32, memory: bool) -> Self {
        let (server, client) = UnixStream::pair().unwrap();
        let (shutdown, stop) = UnixStream::pair().unwrap();
        let (sender, commits) = mpsc::channel();
        let bindings = Arc::new(AtomicUsize::new(0));
        let counter = bindings.clone();
        let worker = thread::spawn(move || server::run(server, &stop, version, memory, counter, sender));
        let connection = Connection::from_socket(client).unwrap();
        let mut queue = connection.new_event_queue::<Callbacks>();
        let mut callbacks = Callbacks::default();
        connection.display().get_registry(&queue.handle(), ());
        queue.roundtrip(&mut callbacks).unwrap();
        let surface = callbacks.compositor.as_ref().unwrap().create_surface(&queue.handle(), ());
        Self {
            connection,
            queue,
            surface,
            callbacks,
            bindings,
            commits,
            shutdown,
            worker: Some(worker),
        }
    }

    /// Establish an outstanding callback before presenter creation.
    pub(super) fn mark(&self) {
        self.connection.display().sync(&self.queue.handle(), ());
    }

    /// Verify that presentation did not dispatch engine callbacks.
    pub(super) fn delivered(&self) -> usize {
        self.callbacks.delivered
    }

    /// Count resources allocated on the server across multiple activations.
    pub(super) fn bindings(&self) -> usize {
        self.bindings.load(Ordering::Relaxed)
    }

    /// Run the same main-thread submission as the game.
    pub(super) fn submit(&self, presenter: &mut Presenter, frame: &Rc<Pixels>) -> i32 {
        // SAFETY: The test drops the presenter before this engine and never paints during a loan.
        unsafe {
            presenter.submit(
                self.connection.backend().display_ptr().cast(),
                self.surface.id().as_ptr().cast(),
                frame.clone(),
                Some(partial()),
            )
        }
    }

    /// Synchronize through the engine's own queue to prove exactly one expected commit arrived.
    pub(super) fn check(&mut self, frame: &Rc<Pixels>, pixel: u32, damage: Damage) -> server::Commit {
        self.queue.roundtrip(&mut self.callbacks).unwrap();
        let record = self.commits.try_recv().unwrap();
        assert_eq!(record.pixel, pixel);
        assert_eq!(record.damage, (damage, self.surface.version() >= 4));
        assert_eq!(Rc::strong_count(frame), 2);
        assert!(self.commits.try_recv().is_err());
        record
    }

    /// Synchronize without an expected surface commit.
    pub(super) fn idle(&mut self) {
        self.queue.roundtrip(&mut self.callbacks).unwrap();
        assert!(self.commits.try_recv().is_err());
    }

    /// Let the host enqueue a release. An engine round trip may read it but cannot return the loan.
    pub(super) fn release(&mut self, commit: &server::Commit, frame: &Rc<Pixels>) {
        commit.buffer.release();
        self.idle();
        assert_eq!(Rc::strong_count(frame), 2);
    }
}

impl Drop for Engine {
    fn drop(&mut self) {
        self.surface.destroy();
        self.shutdown.shutdown(Shutdown::Write).unwrap();
        if let Some(worker) = self.worker.take() {
            worker.join().unwrap();
        }
    }
}
