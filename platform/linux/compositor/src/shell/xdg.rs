//! Native desktop shell policy. Host placement is authoritative for every view.

use smithay::{
    desktop::{
        PopupKeyboardGrab, PopupKind, PopupPointerGrab, PopupUngrabStrategy, Window, find_popup_root_surface, get_popup_toplevel_coords,
    },
    input::{Seat, pointer::Focus},
    reexports::{
        wayland_protocols::xdg::{decoration::zv1::server::zxdg_toplevel_decoration_v1::Mode, shell::server::xdg_toplevel::State},
        wayland_server::{
            Resource,
            protocol::{wl_output::WlOutput, wl_seat::WlSeat, wl_surface::WlSurface},
        },
    },
    utils::{Rectangle, Serial},
    wayland::shell::xdg::{
        PopupSurface, PositionerState, ToplevelSurface, XdgShellHandler, XdgShellState, decoration::XdgDecorationHandler,
        dialog::XdgDialogHandler,
    },
};

use super::{Shell, root_of};
use crate::{frame::Dimensions, windows::ViewId};

impl Shell {
    /// A role is created before its first bufferless commit. Configure it only on that commit.
    pub(super) fn configure_initial(&self, root: &WlSurface) {
        let Some(toplevel) = self.views.window(root).and_then(Window::toplevel) else {
            return;
        };
        if toplevel.is_initial_configure_sent() {
            return;
        }
        let Some(identifier) = self.views.owner(root) else { return };
        let Some(view) = self.views.get(identifier) else { return };
        let first = view.main().is_none() && toplevel.parent().is_none();
        toplevel.with_pending_state(|pending| {
            if first {
                pending.size = Some(view.requested.size());
            }
            for edge in [State::TiledLeft, State::TiledTop, State::TiledRight, State::TiledBottom] {
                pending.states.set(edge);
            }
            if self.views.active == Some(identifier) {
                pending.states.set(State::Activated);
            }
        });
        toplevel.send_configure();
    }

    /// Clip popups in their immediate parent's coordinate system, including nested menus.
    fn position_popup(&self, surface: &PopupSurface, positioner: PositionerState) {
        let kind = PopupKind::Xdg(surface.clone());
        let Ok(root) = find_popup_root_surface(&kind) else { return };
        let Some(view) = self.views.owner(&root).and_then(|identifier| self.views.get(identifier)) else {
            return;
        };
        let Some(window) = self.views.window(&root) else { return };
        let Some(layer) = view.layers.iter().find(|layer| layer.window == *window) else {
            return;
        };
        let mut target = Rectangle::from_size(view.canvas.size());
        target.loc -= layer.origin + window.geometry().loc;
        target.loc -= get_popup_toplevel_coords(&kind);
        surface.with_pending_state(|pending| {
            pending.geometry = positioner.get_unconstrained_geometry(target);
            pending.positioner = positioner;
        });
    }

    /// A popup may already have been destroyed before its initial configure.
    pub(super) fn configure_popup(&self, kind: &PopupKind) {
        if let PopupKind::Xdg(surface) = kind
            && !surface.is_initial_configure_sent()
        {
            let positioner = surface.with_pending_state(|state| state.positioner);
            self.position_popup(surface, positioner);
            if let Err(error) = surface.send_configure() {
                eprintln!("Unable to configure client popup: {error}");
                surface.send_popup_done();
            }
        }
    }

    /// A resize is a request. Publish pixels only at the subsequently committed size.
    pub(crate) fn resize(&mut self, identifier: ViewId, dimensions: Dimensions) {
        #[cfg(feature = "xwayland")]
        let ignore_maximum = self.views.ignore_maximum;
        let Some(view) = self.views.get_mut(identifier) else { return };
        view.requested = dimensions;
        let Some(window) = view.main() else { return };
        if let Some(toplevel) = window.toplevel() {
            toplevel.with_pending_state(|pending| pending.size = Some(dimensions.size()));
            toplevel.send_pending_configure();
        }
        #[cfg(feature = "xwayland")]
        if let Some(surface) = window.x11_surface() {
            crate::x11::resize(surface, dimensions, ignore_maximum && view.parent.is_none());
        }
    }

    /// Request a graceful close, leaving the connection open for save dialogs.
    pub(crate) fn close(&mut self, identifier: ViewId) {
        let Some(view) = self.views.get_mut(identifier) else { return };
        let Some(window) = view.top() else { return };
        #[cfg(feature = "xwayland")]
        if let Some(surface) = window.x11_surface()
            && let Err(error) = surface.close()
        {
            eprintln!("Unable to send close request to X11 window: {error}");
        }
        if let Some(toplevel) = window.toplevel() {
            let owner = toplevel.wl_surface().client().map(|client| client.id());
            toplevel.send_close();
            view.closing = owner;
        }
    }
}

/// Inform clients that the host supplies the frame and title controls.
fn server_frame(toplevel: &ToplevelSurface) {
    toplevel.with_pending_state(|pending| pending.decoration_mode = Some(Mode::ServerSide));
    if toplevel.is_initial_configure_sent() {
        toplevel.send_pending_configure();
    }
}

/// Even ignored maximize requests require a configure reply after initial setup.
fn acknowledge(toplevel: &ToplevelSurface) {
    if toplevel.is_initial_configure_sent() {
        toplevel.send_configure();
    }
}

impl XdgDialogHandler for Shell {}

impl XdgDecorationHandler for Shell {
    fn new_decoration(&mut self, toplevel: ToplevelSurface) {
        server_frame(&toplevel);
    }

    fn request_mode(&mut self, toplevel: ToplevelSurface, _mode: Mode) {
        server_frame(&toplevel);
    }

    fn unset_mode(&mut self, toplevel: ToplevelSurface) {
        server_frame(&toplevel);
    }

    fn decoration_destroyed(&mut self, toplevel: ToplevelSurface) {
        self.views.damage(toplevel.wl_surface());
    }
}

impl XdgShellHandler for Shell {
    fn xdg_shell_state(&mut self) -> &mut XdgShellState {
        &mut self.xdg
    }

    fn new_toplevel(&mut self, surface: ToplevelSurface) {
        self.views
            .register(surface.wl_surface().clone(), Window::new_wayland_window(surface), false);
    }

    fn toplevel_destroyed(&mut self, surface: ToplevelSurface) {
        self.remove_window(surface.wl_surface());
    }

    fn new_popup(&mut self, surface: PopupSurface, positioner: PositionerState) {
        self.position_popup(&surface, positioner);
        if self.popups.track_popup(PopupKind::Xdg(surface.clone())).is_err() {
            surface.send_popup_done();
        }
    }

    fn popup_destroyed(&mut self, surface: PopupSurface) {
        self.output.leave(surface.wl_surface());
        if let Ok(parent) = find_popup_root_surface(&PopupKind::Xdg(surface)) {
            self.views.damage(&parent);
        }
    }

    fn reposition_request(&mut self, surface: PopupSurface, positioner: PositionerState, token: u32) {
        self.position_popup(&surface, positioner);
        surface.send_repositioned(token);
    }

    fn grab(&mut self, surface: PopupSurface, resource: WlSeat, serial: Serial) {
        let Some(seat) = Seat::<Self>::from_resource(&resource) else {
            return;
        };
        let kind = PopupKind::Xdg(surface);
        let Ok(root) = find_popup_root_surface(&kind) else { return };
        if self.views.keyboard_target().as_ref() != Some(&root) {
            return;
        }
        let Ok(mut grab) = self.popups.grab_popup(crate::input::Target::native(root), kind, &seat, serial) else {
            return;
        };
        let previous = grab.previous_serial().unwrap_or(serial);
        let Some(keyboard) = seat.get_keyboard() else { return };
        let Some(pointer) = seat.get_pointer() else { return };
        if (keyboard.is_grabbed() && !keyboard.has_grab(serial) && !keyboard.has_grab(previous))
            || (pointer.is_grabbed() && !pointer.has_grab(serial) && !pointer.has_grab(previous))
        {
            grab.ungrab(PopupUngrabStrategy::All);
            return;
        }
        keyboard.set_focus(self, grab.current_grab(), serial);
        keyboard.set_grab(self, PopupKeyboardGrab::new(&grab), serial);
        pointer.set_grab(self, PopupPointerGrab::new(&grab), serial, Focus::Keep);
    }

    fn move_request(&mut self, surface: ToplevelSurface, resource: WlSeat, serial: Serial) {
        let Some(seat) = Seat::<Self>::from_resource(&resource) else {
            return;
        };
        let Some(pointer) = seat.get_pointer() else { return };
        let Some(identifier) = self.views.active else { return };
        let Some(view) = self.views.get_mut(identifier) else { return };
        if self.input.exclusive_left()
            && pointer.has_grab(serial)
            && view.main().and_then(Window::toplevel) == Some(&surface)
            && pointer
                .grab_start_data()
                .and_then(|start| start.focus)
                .is_some_and(|(focused, _)| root_of(&focused) == *surface.wl_surface())
        {
            view.requests.moving = true;
        }
    }

    fn minimize_request(&mut self, surface: ToplevelSurface) {
        if let Some(identifier) = self.views.owner(surface.wl_surface())
            && let Some(view) = self.views.get_mut(identifier)
            && [view.main(), view.top()]
                .into_iter()
                .flatten()
                .any(|window| window.toplevel() == Some(&surface))
        {
            view.requests.minimize = true;
        }
    }

    fn maximize_request(&mut self, surface: ToplevelSurface) {
        acknowledge(&surface);
    }

    fn unmaximize_request(&mut self, surface: ToplevelSurface) {
        acknowledge(&surface);
    }

    fn fullscreen_request(&mut self, surface: ToplevelSurface, _output: Option<WlOutput>) {
        surface.with_pending_state(|pending| pending.states.set(State::Fullscreen));
        acknowledge(&surface);
    }

    fn unfullscreen_request(&mut self, surface: ToplevelSurface) {
        surface.with_pending_state(|pending| pending.states.unset(State::Fullscreen));
        acknowledge(&surface);
    }
}
