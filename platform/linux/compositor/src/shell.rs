//! Wayland protocol globals and lifetime of the seat shared by all views of a launch.

mod xdg;

use smithay::{
    backend::renderer::utils::{on_commit_buffer_handler, with_renderer_surface_state},
    desktop::{PopupManager, find_popup_root_surface},
    input::{Seat, SeatState, keyboard::XkbConfig},
    output::{Mode, Output, PhysicalProperties, Subpixel},
    reexports::wayland_server::{
        Client, DisplayHandle,
        backend::ClientData,
        protocol::{wl_buffer::WlBuffer, wl_surface::WlSurface},
    },
    utils::Transform,
    wayland::{
        buffer::BufferHandler,
        compositor::{CompositorClientState, CompositorHandler, CompositorState, get_parent, is_sync_subsurface},
        cursor_shape::CursorShapeManagerState,
        output::{OutputHandler, OutputManagerState},
        selection::data_device::DataDeviceState,
        shell::kde::decoration::{KdeDecorationHandler, KdeDecorationState},
        shell::xdg::{XdgShellState, decoration::XdgDecorationState, dialog::XdgDialogState},
        shm::{ShmHandler, ShmState},
        viewporter::ViewporterState,
    },
};
use std::{io, sync::LazyLock};

use crate::{
    clock::Refresh,
    frame::{Dimensions, PixelOrder},
    input::Input,
    windows::Views,
};

/// Each private socket connection owns its own compositor transaction queue.
#[derive(Default)]
pub(super) struct Guest(CompositorClientState);

impl ClientData for Guest {}

/// Follow subsurfaces until the managed root or a popup is reached.
pub(super) fn root_of(surface: &WlSurface) -> WlSurface {
    let mut root = surface.clone();
    while let Some(parent) = get_parent(&root) {
        root = parent;
    }
    root
}

/// State passed to each Smithay callback. There is no global compositor or ambient seat.
pub(super) struct Shell {
    /// Lazily initialized legacy X clients share the Wayland seat.
    #[cfg(feature = "xwayland")]
    pub(super) legacy: crate::x11::Legacy,
    /// Allows selection, X11 and seat handlers to address only this display.
    pub(super) display: DisplayHandle,
    /// Surface transactions, including synchronized child buffers.
    compositor: CompositorState,
    /// Native toplevel and popup roles.
    xdg: XdgShellState,
    /// GTK3 still negotiates server-side decorations through the KDE protocol.
    decorations: KdeDecorationState,
    /// Shared memory buffers for the software and accelerated backends.
    memory: ShmState,
    /// Keyboard and pointer protocol objects.
    pub(super) seats: SeatState<Self>,
    /// Single keyboard and pointer shared by all sibling views.
    pub(super) seat: Seat<Self>,
    /// Current input state and outstanding grabs.
    pub(super) input: Input,
    /// Private per-launch selection and drag protocol.
    pub(super) devices: DataDeviceState,
    /// Explicitly joined session, separate from the user's host clipboard.
    pub(super) clipboard: crate::clipboard::Peer,
    /// The sole logical monitor advertised to this process.
    pub(super) output: Output,
    /// Popup tree shared by composition and hit testing.
    pub(super) popups: PopupManager,
    /// Host window lifetime and ownership.
    pub(super) views: Views,
    /// Drop the view textures before releasing the optional GLES context.
    #[cfg(feature = "gpu")]
    pub(super) graphics: crate::gpu::Graphics,
}

impl Shell {
    /// Register the globals needed by desktop clients and an output at the host refresh rate.
    pub(super) fn new(display: DisplayHandle, dimensions: Dimensions, order: PixelOrder, refresh: Refresh) -> io::Result<Self> {
        let compositor = CompositorState::new::<Self>(&display);
        let xdg = XdgShellState::new::<Self>(&display);
        let memory = ShmState::new::<Self>(&display, Vec::new());
        let devices = DataDeviceState::new::<Self>(&display);
        XdgDecorationState::new::<Self>(&display);
        let decorations = KdeDecorationState::new::<Self>(
            &display,
            smithay::reexports::wayland_protocols_misc::server_decoration::server::org_kde_kwin_server_decoration_manager::Mode::Server,
        );
        XdgDialogState::new::<Self>(&display);
        CursorShapeManagerState::new::<Self>(&display);
        ViewporterState::new::<Self>(&display);
        OutputManagerState::new_with_xdg_output::<Self>(&display);
        let mut seats = SeatState::new();
        let mut seat = seats.new_wl_seat(&display, "landside");
        seat.add_keyboard(XkbConfig::default(), 440, 30)
            .map_err(|error| io::Error::other(error.to_string()))?;
        seat.add_pointer();
        let output = Output::new(
            "Landside-1".into(),
            PhysicalProperties {
                size: (0, 0).into(),
                subpixel: Subpixel::Unknown,
                make: "Landside".into(),
                model: "Private monitor".into(),
                serial_number: String::new(),
            },
        );
        let mode = Mode {
            size: dimensions.size(),
            refresh: refresh.millihertz(),
        };
        output.change_current_state(Some(mode), Some(Transform::Normal), None, Some((0, 0).into()));
        output.set_preferred(mode);
        output.create_global::<Self>(&display);
        Ok(Self {
            #[cfg(feature = "gpu")]
            graphics: crate::gpu::Graphics::new(&display),
            #[cfg(feature = "xwayland")]
            legacy: crate::x11::Legacy::new(&display),
            display,
            compositor,
            xdg,
            memory,
            devices,
            seats,
            seat,
            output,
            decorations,
            input: Input::default(),
            clipboard: crate::clipboard::Peer::default(),
            popups: PopupManager::default(),
            views: Views::new(dimensions, order),
        })
    }

    /// Update the shared output only for changes to the original monitor.
    pub(super) fn set_mode(&self, dimensions: Dimensions, refresh: Refresh) {
        let mode = Mode {
            size: dimensions.size(),
            refresh: refresh.millihertz(),
        };
        let previous = self.output.current_mode();
        if previous != Some(mode) {
            self.output.change_current_state(Some(mode), None, None, None);
            self.output.set_preferred(mode);
            if let Some(previous) = previous {
                self.output.delete_mode(previous);
            }
        }
    }

    /// A frame can map during the same dispatch that destroyed its predecessor.
    pub(super) fn commit_window(&mut self, root: &WlSurface) {
        let mapped = with_renderer_surface_state(root, |state| state.buffer().is_some()).unwrap_or(false);
        if self.views.commit(root, mapped, &self.output) {
            self.sync_focus();
        }
    }

    /// Drop a role even if the client never sent its final null-buffer commit.
    pub(super) fn remove_window(&mut self, surface: &WlSurface) {
        if self.views.destroy(surface, &self.output) {
            self.sync_focus();
        }
    }
}

impl CompositorHandler for Shell {
    fn compositor_state(&mut self) -> &mut CompositorState {
        &mut self.compositor
    }

    fn client_compositor_state<'client>(&self, client: &'client Client) -> &'client CompositorClientState {
        static UNKNOWN: LazyLock<CompositorClientState> = LazyLock::new(CompositorClientState::default);
        #[cfg(feature = "xwayland")]
        if let Some(data) = client.get_data::<smithay::xwayland::XWaylandClientData>() {
            return &data.compositor_state;
        }
        if let Some(guest) = client.get_data::<Guest>() {
            return &guest.0;
        }
        // Only Guest and Smithay's Xwayland client can connect. Preserve the
        // callback's lifetime contract even if a future backend adds another type.
        eprintln!("Landside compositor received an unregistered client type");
        &UNKNOWN
    }

    fn commit(&mut self, surface: &WlSurface) {
        on_commit_buffer_handler::<Self>(surface);
        if is_sync_subsurface(surface) {
            return;
        }
        let root = root_of(surface);
        self.popups.commit(&root);
        if let Some(popup) = self.popups.find_popup(&root) {
            if let Ok(parent) = find_popup_root_surface(&popup) {
                self.views.damage(&parent);
                self.output.enter(&root);
            }
            self.configure_popup(&popup);
        } else if self.views.window(&root).is_some() {
            self.configure_initial(&root);
            self.commit_window(&root);
        } else {
            self.input.image_committed(&root);
        }
    }

    fn destroyed(&mut self, surface: &WlSurface) {
        if self.views.window(surface).is_some() {
            self.remove_window(surface);
        }
        self.input.image_destroyed(surface);
    }
}

impl BufferHandler for Shell {
    fn buffer_destroyed(&mut self, _buffer: &WlBuffer) {}
}

impl ShmHandler for Shell {
    fn shm_state(&self) -> &ShmState {
        &self.memory
    }
}

impl OutputHandler for Shell {}

impl KdeDecorationHandler for Shell {
    fn kde_decoration_state(&self) -> &KdeDecorationState {
        &self.decorations
    }
}

smithay::delegate_dispatch2!(Shell);
