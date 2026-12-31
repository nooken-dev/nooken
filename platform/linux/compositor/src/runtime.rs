//! Nonblocking game-thread dispatch of a private Wayland display.

use std::{
    ffi::CString,
    fs::Permissions,
    io,
    os::unix::{ffi::OsStrExt, fs::PermissionsExt, net::UnixListener},
    path::PathBuf,
    sync::Arc,
    time::{Duration, Instant},
};

use rustix::event::{PollFd, PollFlags, Timespec, poll};
use smithay::{
    backend::renderer::pixman::PixmanRenderer,
    reexports::wayland_server::{Display, backend::DisconnectReason},
};

use crate::{
    clock::{Refresh, Visibility},
    frame::{Dimensions, PixelOrder},
    shell::{Guest, Shell},
    windows::{FrameRequest, PRIMARY, View, ViewId},
};

/// The filesystem socket and any compatibility authority live in a private 0700 directory.
/// Destruction order keeps the directory alive until its child and all clients are gone.
pub(super) struct Runtime {
    /// Optional X11 endpoint. Neither an X server nor an X socket exists by default.
    #[cfg(feature = "xwayland")]
    pub(super) legacy: Option<crate::x11::Compatibility>,
    /// Wayland globals and independent window scenes.
    pub(super) shell: Shell,
    /// Client connections. The compositor never changes the process-wide Wayland display.
    display: Display<Shell>,
    /// The software path is also used for custom pointer bitmaps.
    pub(super) renderer: PixmanRenderer,
    /// The advertised refresh rate is fixed for the life of this private display.
    refresh: Refresh,
    /// Frame callback timestamps share one monotonic epoch per display.
    start: Instant,
    /// New connections are accepted once per dispatch with a bounded work budget.
    listener: UnixListener,
    /// Stable storage for the launcher's `WAYLAND_DISPLAY` string.
    pub(super) socket: CString,
    /// Removed automatically on every creation failure or normal shutdown.
    pub(super) directory: tempfile::TempDir,
}

impl Runtime {
    /// Validate the socket base, then allocate and advertise the initial output and seat.
    pub(super) fn new(dimensions: Dimensions, order: PixelOrder) -> io::Result<Self> {
        let runtime = std::env::var_os("XDG_RUNTIME_DIR")
            .map(PathBuf::from)
            .filter(|path| path.is_absolute())
            .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "XDG_RUNTIME_DIR must be absolute"))?;
        let directory = tempfile::Builder::new()
            .prefix("nooken-")
            .rand_bytes(6)
            .permissions(Permissions::from_mode(0o700))
            .tempdir_in(runtime)?;
        let path = directory.path().join("wayland");
        let socket = CString::new(path.as_os_str().as_bytes())?;
        let listener = UnixListener::bind(&path)?;
        listener.set_nonblocking(true)?;
        let display = Display::<Shell>::new().map_err(io::Error::other)?;
        let refresh = Refresh::from_environment();
        let shell = Shell::new(display.handle(), dimensions, order, refresh)?;
        let renderer = PixmanRenderer::new().map_err(io::Error::other)?;
        Ok(Self {
            #[cfg(feature = "xwayland")]
            legacy: None,
            shell,
            display,
            renderer,
            refresh,
            start: Instant::now(),
            listener,
            socket,
            directory,
        })
    }

    /// Bound setup work so a launch burst cannot monopolize a frame.
    fn accept(&mut self) -> io::Result<()> {
        for _ in 0..32 {
            match self.listener.accept() {
                Ok((stream, _)) => {
                    stream.set_nonblocking(true)?;
                    self.shell.display.insert_client(stream, Arc::new(Guest::default()))?;
                }
                Err(error) if error.kind() == io::ErrorKind::WouldBlock => break,
                Err(error) if error.kind() == io::ErrorKind::Interrupted => {}
                Err(error) => return Err(error),
            }
        }
        Ok(())
    }

    /// Deliver input now so the client can start drawing before the game's next poll.
    pub(super) fn flush(&mut self) {
        if let Err(error) = self.display.flush_clients()
            && error.kind() != io::ErrorKind::WouldBlock
        {
            eprintln!("Private display failed to flush: {error}");
        }
    }

    /// Wait only within the remaining typing budget and only if the first dispatch found no reply.
    fn collect_reply(&mut self, identifier: ViewId, visibility: Visibility) -> io::Result<bool> {
        let focused = self.shell.views.active == Some(identifier);
        let Some(view) = self.shell.views.get_mut(identifier) else {
            return Ok(false);
        };
        let Some(deadline) = view.typing.take(Instant::now(), focused && visibility == Visibility::Visible) else {
            return Ok(false);
        };
        if view.pending != FrameRequest::Idle {
            return Ok(true);
        }
        self.flush();
        let timeout = Timespec::try_from(deadline.saturating_duration_since(Instant::now())).map_err(io::Error::other)?;
        let mut descriptors = [PollFd::new(&self.display, PollFlags::IN)];
        match poll(&mut descriptors, Some(&timeout)) {
            Ok(0) | Err(rustix::io::Errno::INTR) => Ok(false),
            Err(error) => Err(error.into()),
            Ok(_) => {
                self.display.dispatch_clients(&mut self.shell)?;
                Ok(true)
            }
        }
    }

    /// Dispatch every sibling's protocol work, but paint only this view and only when due.
    pub(super) fn dispatch(&mut self, identifier: ViewId, visibility: Visibility) -> io::Result<i32> {
        self.accept()?;
        #[cfg(feature = "xwayland")]
        if let Some(legacy) = &mut self.legacy {
            legacy.dispatch(&mut self.shell)?;
        }
        self.display.dispatch_clients(&mut self.shell)?;
        let typing = self.collect_reply(identifier, visibility)?;
        self.shell.popups.cleanup();
        self.shell.output.cleanup();
        self.shell.clipboard.dispatch();
        #[cfg(feature = "xwayland")]
        self.shell.sync_x11();
        let now = Instant::now();
        let time = now.duration_since(self.start);
        let status = self.paint(identifier, visibility, now, time, typing)?;
        if visibility == Visibility::Visible {
            self.shell.input.images.dispatch(&self.shell.output, time);
        }
        self.flush();
        Ok(status)
    }

    /// Share a single published image between texture uploads and direct presentation.
    pub(super) fn host_view(&mut self, identifier: ViewId, split: bool) -> Option<&mut View> {
        let view = self.shell.views.get_mut(identifier)?;
        #[cfg(not(feature = "gpu"))]
        let _ = split;
        #[cfg(feature = "gpu")]
        if !view.failed()
            && let Some(renderer) = &mut self.shell.graphics.renderer
            && let Err(error) = view.frames.acquire(renderer, split)
        {
            eprintln!("Could not publish a completed window image: {error}");
            view.fail();
        }
        Some(view)
    }

    /// Each scheduled tick sends callbacks even when only a callback, with no pixel damage, was committed.
    fn paint(&mut self, identifier: ViewId, visibility: Visibility, now: Instant, time: Duration, typing: bool) -> io::Result<i32> {
        let Some(view) = self.shell.views.get_mut(identifier) else {
            return Ok(-1);
        };
        view.presenter.poll();
        view.visibility = visibility;
        #[cfg(feature = "gpu")]
        if let Some(renderer) = &mut self.shell.graphics.renderer
            && !view.frames.complete(renderer, false)?
        {
            return Ok(view.status());
        }
        if !view.failed() && view.pending != FrameRequest::Idle && view.main().is_some() && (typing || view.clock.due(now, visibility)) {
            if view.pending == FrameRequest::Repaint {
                #[cfg(feature = "gpu")]
                if let Some(renderer) = &mut self.shell.graphics.renderer
                    && crate::frame::accelerated::needs_gpu(&view.layers)
                {
                    view.frames.paint_accelerated(renderer, view.canvas, &view.layers)?;
                } else {
                    view.frames.paint(&mut self.renderer, view.canvas, &view.layers)?;
                }
                #[cfg(not(feature = "gpu"))]
                view.frames.paint(&mut self.renderer, view.canvas, &view.layers)?;
            }
            for layer in &view.layers {
                layer
                    .window
                    .send_frame(&self.shell.output, time, None, |_, _| Some(self.shell.output.clone()));
            }
            view.clock.delivered(now, visibility, self.refresh);
            view.pending = FrameRequest::Idle;
        }
        let canvas = view.canvas;
        let status = view.status();
        if identifier == PRIMARY && status == 1 {
            self.shell.set_mode(canvas, self.refresh);
        }
        Ok(status)
    }
}

impl Drop for Runtime {
    fn drop(&mut self) {
        // Refuse fresh connections while draining the existing clients.
        if let Err(error) = std::fs::remove_file(self.directory.path().join("wayland"))
            && error.kind() != io::ErrorKind::NotFound
        {
            eprintln!("Failed to retire the private Wayland socket: {error}");
        }
        // Applications may exit between the final poll and destroy. Explicitly
        // dispatch destructors while Smithay can release surface buffers and
        // cursor pools. Dropping Display alone skips these protocol callbacks.
        let backend = self.shell.display.backend_handle();
        let mut clients = Vec::new();
        backend.with_all_clients(|client| clients.push(client));
        for client in &clients {
            backend.kill_client(client.clone(), DisconnectReason::ConnectionClosed);
        }
        if let Some(client) = clients.pop() {
            // A disconnected peer returns InvalidInput. The backend still drains
            // every pending destructor, including peers with no readable socket.
            let _ = self.display.backend().dispatch_single_client(&mut self.shell, client);
        }
    }
}
