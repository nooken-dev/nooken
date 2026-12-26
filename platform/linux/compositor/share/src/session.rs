//! Single-threaded private stream lifecycle. A grant can link exactly one consumer.

use std::{
    cell::{Cell, OnceCell, RefCell},
    io::{self, Write},
    os::unix::net::UnixStream,
    path::Path,
    rc::Rc,
    time::Duration,
};

use pipewire::{
    context::ContextRc,
    core::CoreRc,
    keys,
    link::Link,
    loop_::Signal,
    main_loop::MainLoopRc,
    properties::properties,
    registry::{Listener, RegistryRc},
    spa::{param::ParamType, support::system::IoFlags},
    stream::{Stream, StreamRc, StreamState},
    types::ObjectType,
};
use rustix::fs::{OFlags, fcntl_getfl, fcntl_setfl};

use crate::{
    Dimensions, Error, format,
    frames::{Frames, Progress},
    output::Outputs,
};

/// The initial deadline expires only if no consumer has ever started.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Playback {
    /// Waiting for a browser to acquire the granted source.
    Waiting,
    /// Every complete input image drives a graph cycle.
    Streaming,
    /// Keep accepting input while an existing browser pauses its graph.
    Paused,
}

/// Shared main-loop controls. No callback sends frames from a real-time worker thread.
struct Control {
    /// Private event loop for the one portal grant.
    main_loop: MainLoopRc,
    /// Only a streaming consumer can request graph processing.
    playback: Cell<Playback>,
    /// Propagate errors from native callbacks after the event loop returns.
    failure: Cell<Option<Error>>,
}

impl Control {
    /// Report a callback failure through the process status and stderr.
    fn fail(&self, error: impl Into<Error>) {
        self.failure.set(Some(error.into()));
        self.main_loop.quit();
    }
}

/// An owned subscription. Its callbacks and link are dropped before their registry.
struct Consumer {
    /// Dropping this listener also drops its one retained link proxy.
    _listener: Listener,
    /// The registry must outlive its listener.
    _registry: RegistryRc,
}

impl Consumer {
    /// There is no desktop session manager on the private server. Link the first browser input directly.
    fn watch(core: &CoreRc, node: u32, control: &Rc<Control>) -> Result<Self, Error> {
        let registry = core.get_registry_rc()?;
        let core = core.clone();
        let link = Rc::new(OnceCell::<(u32, Link)>::new());
        let active = link.clone();
        let lost = control.clone();
        let failure = control.clone();
        let listener = registry
            .add_listener_local()
            .global(move |global| {
                if link.get().is_some() || global.type_ != ObjectType::Port {
                    return;
                }
                let Some(properties) = global.props else { return };
                let Some(input) = properties.get(*keys::NODE_ID) else { return };
                if properties.get(*keys::PORT_DIRECTION) != Some("in") {
                    return;
                }
                let endpoints = properties! {
                    *keys::LINK_OUTPUT_NODE => node.to_string(),
                    *keys::LINK_INPUT_NODE => input,
                    *keys::LINK_INPUT_PORT => global.id.to_string(),
                };
                match core.create_object::<Link>("link-factory", &endpoints) {
                    Ok(proxy) => {
                        let _ = link.set((global.id, proxy));
                    }
                    Err(error) => failure.fail(error),
                }
            })
            .global_remove(move |removed_port| {
                // Releasing the consumer ends the grant even if the portal connection stays open.
                if active.get().is_some_and(|(port, _)| *port == removed_port) {
                    lost.main_loop.quit();
                }
            })
            .register();
        Ok(Self {
            _listener: listener,
            _registry: registry,
        })
    }
}

/// Resources accessed by the local stream callbacks.
struct Session {
    /// Context for the shared-memory negotiation.
    dimensions: Dimensions,
    /// Connection used to create the one consumer link.
    core: CoreRc,
    /// Registered once when `PipeWire` first assigns a valid node ID.
    consumer: Option<Consumer>,
    /// Process lifecycle and graph state shared with the input source.
    control: Rc<Control>,
    /// Incomplete frames are never read by the process callback.
    frames: Rc<RefCell<Frames>>,
    /// Kept alive separately until the stream and its native callbacks have been destroyed.
    outputs: Rc<RefCell<Outputs>>,
}

impl Session {
    /// Advertise the node only after installing the one-consumer watch.
    fn transition(&mut self, stream: &Stream, state: StreamState) -> Result<(), Error> {
        match state {
            StreamState::Error(message) => return Err(Error::Stream(message)),
            StreamState::Unconnected => self.control.main_loop.quit(),
            StreamState::Connecting => {}
            StreamState::Paused => {
                if self.control.playback.get() == Playback::Streaming {
                    self.control.playback.set(Playback::Paused);
                }
                if self.consumer.is_none() {
                    let node = stream.node_id();
                    if node == 0 || node == u32::MAX {
                        return Err(Error::Stream("Invalid PipeWire node".into()));
                    }
                    self.consumer = Some(Consumer::watch(&self.core, node, &self.control)?);
                    let mut output = io::stdout().lock();
                    writeln!(output, "{node}")?;
                    output.flush()?;
                }
            }
            StreamState::Streaming => {
                self.control.playback.set(Playback::Streaming);
                if self.frames.borrow().latest().is_some() {
                    stream.trigger_process()?;
                }
            }
        }
        Ok(())
    }

    /// Register a local listener. All its callbacks run serially on the main loop.
    fn listen(self, stream: &Stream) -> Result<pipewire::stream::StreamListener<Self>, Error> {
        let listener = stream
            .add_local_listener_with_user_data(self)
            .state_changed(|stream, session, _, next| {
                if let Err(error) = session.transition(stream, next) {
                    session.control.fail(error);
                }
            })
            .param_changed(|stream, session, parameter_id, parameter| {
                if parameter_id == ParamType::Format.as_raw()
                    && parameter.is_some()
                    && let Err(error) = format::negotiate(stream, session.dimensions)
                {
                    session.control.fail(error);
                }
            })
            .add_buffer(|_, session, buffer| {
                // SAFETY: This is PipeWire's add-buffer callback. Storage is retained by
                // the output pool until remove-buffer or destruction of the entire stream.
                if let Err(error) = unsafe { session.outputs.borrow_mut().add(buffer) } {
                    session.control.fail(error);
                }
            })
            .remove_buffer(|_, session, buffer| session.outputs.borrow_mut().remove(buffer))
            .process(|stream, session| {
                if let Some(pixels) = session.frames.borrow().latest()
                    && let Err(error) = session.outputs.borrow_mut().send(stream, pixels)
                {
                    session.control.fail(error);
                }
            })
            .register()?;
        Ok(listener)
    }
}

/// Run one approved capture until stdin closes, the consumer releases its port or the portal terminates it.
pub(super) fn run(dimensions: Dimensions, remote: &Path) -> Result<(), Error> {
    // Open the portal's exact socket. PipeWire's normal remote discovery must never fall back
    // to a desktop daemon when the disposable server has already stopped.
    let socket = UnixStream::connect(remote)?;
    let main_loop = MainLoopRc::new(None)?;
    // Install the main loop's signal mask before the context starts worker threads.
    // Otherwise SIGTERM can hit an unblocked worker and bypass stream cleanup.
    let stop = main_loop.clone();
    let _signal = main_loop.loop_().add_signal_local(Signal::TERM, move || stop.quit());
    let context = ContextRc::new(&main_loop, None)?;
    let core = context.connect_fd_rc(socket.into(), None)?;
    let control = Rc::new(Control {
        main_loop: main_loop.clone(),
        playback: Cell::new(Playback::Waiting),
        failure: Cell::new(None),
    });
    let frames = Rc::new(RefCell::new(Frames::new(dimensions)?));
    // Keep mappings alive through the final stream destruction, even if negotiation fails.
    let outputs = Rc::new(RefCell::new(Outputs::new(dimensions)));
    let properties = properties! {
        *keys::MEDIA_TYPE => "Video",
        *keys::MEDIA_CATEGORY => "Capture",
        *keys::MEDIA_CLASS => "Video/Source",
        *keys::MEDIA_ROLE => "Screen",
        *keys::NODE_NAME => "puffin.share",
    };
    let stream = StreamRc::new(core.clone(), "Landside", properties)?;
    let session = Session {
        dimensions,
        core,
        consumer: None,
        control: control.clone(),
        frames: frames.clone(),
        outputs: outputs.clone(),
    };
    let _listener = session.listen(&stream)?;
    let deadline = control.clone();
    let timer = main_loop.loop_().add_timer(move |_| {
        if deadline.playback.get() == Playback::Waiting {
            deadline.fail(Error::Timeout);
        }
    });
    timer
        .update_timer(Some(Duration::from_secs(30)), None)
        .into_result()
        .map_err(pipewire::Error::from)?;
    let input = io::stdin();
    fcntl_setfl(&input, fcntl_getfl(&input)? | OFlags::NONBLOCK)?;
    let source = stream.clone();
    let reader = control.clone();
    let _input = main_loop
        .loop_()
        .add_io(input, IoFlags::IN | IoFlags::ERR | IoFlags::HUP, move |input| {
            let progress = frames.borrow_mut().receive(input);
            match progress {
                Ok(Progress::Closed) => reader.main_loop.quit(),
                Ok(Progress::Complete) if reader.playback.get() == Playback::Streaming => {
                    if let Err(error) = source.trigger_process() {
                        reader.fail(error);
                    }
                }
                Ok(Progress::Complete | Progress::Partial) => {}
                Err(error) => reader.fail(error),
            }
        });
    format::connect(&stream, dimensions)?;
    main_loop.run();
    let _ = stream.disconnect();
    control.failure.take().map_or(Ok(()), Err)
}
