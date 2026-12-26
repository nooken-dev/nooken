//! A socketpair host that records real requests and withholds each release until instructed.

use std::{
    fs::File,
    os::unix::{fs::FileExt, net::UnixStream},
    sync::{
        Arc,
        atomic::{AtomicUsize, Ordering},
        mpsc::Sender,
    },
};

use rustix::event::{PollFd, PollFlags, poll};
use smithay::reexports::wayland_protocols::wp::presentation_time::server::{wp_presentation, wp_presentation_feedback};
use smithay::reexports::wayland_server::{
    Client, DataInit, Dispatch, Display, DisplayHandle, GlobalDispatch, New, Resource, WEnum,
    protocol::{wl_buffer, wl_compositor, wl_shm, wl_shm_pool, wl_surface},
};

use super::{Damage, HEIGHT, WIDTH};

/// Captured after the host received attach, damage and commit in protocol order.
pub(super) struct Commit {
    /// Retained resource allows release events in arbitrary order.
    pub(super) buffer: wl_buffer::WlBuffer,
    /// First pixel of a verified monotonic image pattern.
    pub(super) pixel: u32,
    /// Received damage rectangle and coordinate domain.
    pub(super) damage: (Damage, bool),
}

/// Per-connection host state. The test creates one active surface at a time.
struct Server {
    /// First attachment waiting for a commit.
    attached: Option<wl_buffer::WlBuffer>,
    /// Exactly one damage request is expected per commit.
    damage: Option<(Damage, bool)>,
    /// Timing callback associated with this commit, if requested by the pacing suite.
    feedback: Option<wp_presentation_feedback::WpPresentationFeedback>,
    /// Alternate between completed and discarded frames for deterministic diagnostics.
    discard: bool,
    /// Number of times a registry bound shared memory.
    bindings: Arc<AtomicUsize>,
    /// Reports completed protocol transactions back to the test thread.
    commits: Sender<Commit>,
}

/// Block on the mock display and shutdown socket without timers or ambient desktop resources.
pub(super) fn run(
    socket: UnixStream,
    shutdown: &UnixStream,
    version: u32,
    memory: bool,
    bindings: Arc<AtomicUsize>,
    commits: Sender<Commit>,
) {
    let mut display = Display::<Server>::new().unwrap();
    let mut handle = display.handle();
    handle.create_global::<Server, wl_compositor::WlCompositor, _>(version, ());
    handle.create_global::<Server, wp_presentation::WpPresentation, _>(1, ());
    if memory {
        handle.create_global::<Server, wl_shm::WlShm, _>(1, ());
    }
    handle.insert_client(socket, Arc::new(())).unwrap();
    let mut server = Server {
        attached: None,
        damage: None,
        feedback: None,
        discard: false,
        bindings,
        commits,
    };
    loop {
        let mut descriptors = [PollFd::new(&display, PollFlags::IN), PollFd::new(shutdown, PollFlags::IN)];
        if let Err(error) = poll(&mut descriptors, None) {
            assert_eq!(error, rustix::io::Errno::INTR);
            continue;
        }
        if !descriptors[1].revents().is_empty() {
            break;
        }
        display.dispatch_clients(&mut server).unwrap();
        display.flush_clients().unwrap();
    }
}

impl GlobalDispatch<wp_presentation::WpPresentation, ()> for Server {
    fn bind(
        _: &mut Self,
        _: &DisplayHandle,
        _: &Client,
        resource: New<wp_presentation::WpPresentation>,
        (): &(),
        init: &mut DataInit<'_, Self>,
    ) {
        init.init(resource, ()).clock_id(1);
    }
}

impl Dispatch<wp_presentation::WpPresentation, ()> for Server {
    fn request(
        server: &mut Self,
        _: &Client,
        _: &wp_presentation::WpPresentation,
        request: wp_presentation::Request,
        (): &(),
        _: &DisplayHandle,
        init: &mut DataInit<'_, Self>,
    ) {
        if let wp_presentation::Request::Feedback { callback, .. } = request {
            assert!(server.feedback.replace(init.init(callback, ())).is_none());
        }
    }
}

impl Dispatch<wp_presentation_feedback::WpPresentationFeedback, ()> for Server {
    fn request(
        _: &mut Self,
        _: &Client,
        _: &wp_presentation_feedback::WpPresentationFeedback,
        _: wp_presentation_feedback::Request,
        (): &(),
        _: &DisplayHandle,
        _: &mut DataInit<'_, Self>,
    ) {
        unreachable!("presentation feedback has no requests")
    }
}

impl GlobalDispatch<wl_compositor::WlCompositor, ()> for Server {
    fn bind(
        _: &mut Self,
        _: &DisplayHandle,
        _: &Client,
        resource: New<wl_compositor::WlCompositor>,
        (): &(),
        init: &mut DataInit<'_, Self>,
    ) {
        init.init(resource, ());
    }
}

impl Dispatch<wl_compositor::WlCompositor, ()> for Server {
    fn request(
        _: &mut Self,
        _: &Client,
        _: &wl_compositor::WlCompositor,
        request: wl_compositor::Request,
        (): &(),
        _: &DisplayHandle,
        init: &mut DataInit<'_, Self>,
    ) {
        if let wl_compositor::Request::CreateSurface { id: surface } = request {
            init.init(surface, ());
        }
    }
}

impl GlobalDispatch<wl_shm::WlShm, ()> for Server {
    fn bind(server: &mut Self, _: &DisplayHandle, _: &Client, resource: New<wl_shm::WlShm>, (): &(), init: &mut DataInit<'_, Self>) {
        server.bindings.fetch_add(1, Ordering::Relaxed);
        let memory = init.init(resource, ());
        memory.format(wl_shm::Format::Xrgb8888);
        memory.format(wl_shm::Format::Argb8888);
    }
}

impl Dispatch<wl_shm::WlShm, ()> for Server {
    fn request(
        _: &mut Self,
        _: &Client,
        _: &wl_shm::WlShm,
        request: wl_shm::Request,
        (): &(),
        _: &DisplayHandle,
        init: &mut DataInit<'_, Self>,
    ) {
        if let wl_shm::Request::CreatePool {
            id: pool,
            fd: descriptor,
            size,
        } = request
        {
            assert_eq!(size, WIDTH * HEIGHT * 4);
            init.init(pool, Arc::new(File::from(descriptor)));
        }
    }
}

impl Dispatch<wl_shm_pool::WlShmPool, Arc<File>> for Server {
    fn request(
        _: &mut Self,
        _: &Client,
        _: &wl_shm_pool::WlShmPool,
        request: wl_shm_pool::Request,
        file: &Arc<File>,
        _: &DisplayHandle,
        init: &mut DataInit<'_, Self>,
    ) {
        if let wl_shm_pool::Request::CreateBuffer {
            id: buffer,
            offset,
            width,
            height,
            stride,
            format,
        } = request
        {
            assert_eq!((offset, width, height, stride), (0, WIDTH, HEIGHT, WIDTH * 4));
            assert_eq!(format, WEnum::Value(wl_shm::Format::Xrgb8888));
            init.init(buffer, file.clone());
        }
    }
}

impl Dispatch<wl_buffer::WlBuffer, Arc<File>> for Server {
    fn request(
        _: &mut Self,
        _: &Client,
        _: &wl_buffer::WlBuffer,
        request: wl_buffer::Request,
        _: &Arc<File>,
        _: &DisplayHandle,
        _: &mut DataInit<'_, Self>,
    ) {
        assert!(matches!(request, wl_buffer::Request::Destroy));
    }
}

impl Dispatch<wl_surface::WlSurface, ()> for Server {
    fn request(
        server: &mut Self,
        _: &Client,
        _: &wl_surface::WlSurface,
        request: wl_surface::Request,
        (): &(),
        _: &DisplayHandle,
        _: &mut DataInit<'_, Self>,
    ) {
        match request {
            wl_surface::Request::Attach {
                buffer: Some(buffer),
                x: 0,
                y: 0,
            } => {
                assert!(server.attached.replace(buffer).is_none());
            }
            wl_surface::Request::DamageBuffer {
                x: left,
                y: top,
                width,
                height,
            }
            | wl_surface::Request::Damage {
                x: left,
                y: top,
                width,
                height,
            } => {
                assert!(server.attached.is_some() && width > 0 && height > 0);
                let area = Damage::new((left, top).into(), (width, height).into());
                let physical = matches!(request, wl_surface::Request::DamageBuffer { .. });
                assert!(server.damage.replace((area, physical)).is_none());
            }
            wl_surface::Request::Commit => {
                let buffer = server.attached.take().unwrap();
                let damage = server.damage.take().unwrap();
                let mut bytes = [0; (WIDTH * HEIGHT * 4) as usize];
                buffer.data::<Arc<File>>().unwrap().read_exact_at(&mut bytes, 0).unwrap();
                let pixel = u32::from_ne_bytes(bytes[..4].try_into().unwrap());
                for (index, chunk) in bytes.chunks_exact(4).enumerate() {
                    assert_eq!(u32::from_ne_bytes(chunk.try_into().unwrap()), pixel + u32::try_from(index).unwrap());
                }
                if let Some(feedback) = server.feedback.take() {
                    if server.discard {
                        feedback.discarded();
                    } else {
                        feedback.presented(0, 1, 2, 16_666_667, 0, 1, wp_presentation_feedback::Kind::Vsync);
                    }
                    server.discard = !server.discard;
                }
                server.commits.send(Commit { buffer, pixel, damage }).unwrap();
            }
            wl_surface::Request::Destroy => {}
            other => panic!("unexpected host request {other:?}"),
        }
    }
}
