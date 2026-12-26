//! X11 window policy for the same scenes, seat and size limits as native Wayland clients.

mod process;

pub(super) use process::Compatibility;

use std::os::fd::OwnedFd;

use smithay::{
    desktop::Window,
    reexports::wayland_server::{DisplayHandle, backend::ClientId, protocol::wl_surface::WlSurface},
    utils::{Logical, Rectangle, Size},
    wayland::{
        selection::SelectionTarget,
        xwayland_shell::{XWaylandShellHandler, XWaylandShellState},
    },
    xwayland::{
        X11Surface, X11Wm, XwmHandler,
        xwm::{Reorder, ResizeEdge, WmWindowProperty, XwmId},
    },
};

use crate::{
    frame::Dimensions,
    shell::Shell,
    windows::{PRIMARY, View, ViewId},
};

/// One XWM is installed before the first event and retained until all callbacks stop.
struct Manager {
    /// The sole Xwayland Wayland client, also used to authorize delayed copies.
    client: ClientId,
    /// Owns X11 properties, surface matching, stacking and input models.
    manager: X11Wm,
}

/// The global is visible only to Smithay's authenticated Xwayland client.
pub(super) struct Legacy {
    /// Matches Xwayland serials regardless of which connection announces a surface first.
    protocol: XWaylandShellState,
    /// Absent until the private child's display-ready notification.
    manager: Option<Manager>,
}

impl Legacy {
    /// Register only protocol state. The actual X server remains lazy.
    pub(super) fn new(display: &DisplayHandle) -> Self {
        Self {
            protocol: XWaylandShellState::new::<Shell>(display),
            manager: None,
        }
    }
}

/// Apply an ICCCM dimension, ignoring stale upper bounds that contradict a newer minimum.
fn constrain(requested: i32, minimum: i32, maximum: i32) -> i32 {
    let lower = minimum.max(1);
    if maximum >= lower {
        requested.clamp(lower, maximum)
    } else {
        requested.max(lower)
    }
}

/// Keep the requested monitor size independent from a client's changing size hints.
pub(super) fn resize(surface: &X11Surface, dimensions: Dimensions, ignore_maximum: bool) {
    let minimum = surface.min_size().unwrap_or_default();
    let maximum = surface.max_size().filter(|_| !ignore_maximum).unwrap_or_default();
    let size: Size<i32, Logical> = dimensions.size();
    let width = constrain(size.w, minimum.w, maximum.w);
    let height = constrain(size.h, minimum.h, maximum.h);
    if let Some(size) = Dimensions::new(width, height)
        && let Err(error) = surface.configure(Rectangle::from_size(size.size()))
    {
        eprintln!("X11 configure failed: {error}");
    }
}

impl Shell {
    /// Resolve a managed X window through its current Wayland surface.
    fn x11_owner(&self, surface: &X11Surface) -> Option<ViewId> {
        self.views.owner(&surface.wl_surface()?)
    }

    /// Keyboard focus changes raise only the active X window, never a background resize.
    pub(super) fn raise_active(&mut self) {
        let Some(active) = self
            .views
            .active
            .and_then(|identifier| self.views.get(identifier))
            .and_then(View::top)
            .and_then(Window::x11_surface)
        else {
            return;
        };
        if let Some(state) = &mut self.legacy.manager
            && let Err(error) = state.manager.raise_window(active)
        {
            eprintln!("X11 raise failed: {error}");
        }
    }

    /// Focus travels over the XWM connection while key events travel over Wayland.
    /// Wait for Xwayland to process the change once, before forwarding the first key.
    pub(super) fn confirm_x11_focus(&self) {
        if self.x11_focused()
            && let Some(state) = &self.legacy.manager
            && let Err(error) = state.manager.sync_input_focus()
        {
            eprintln!("Could not confirm X11 keyboard focus: {error}");
        }
    }

    /// Mirror only explicit session selections and queued reads onto this X server.
    pub(super) fn sync_x11(&mut self) {
        if let Some(state) = &mut self.legacy.manager {
            self.clipboard.sync_x11(&mut state.manager);
        }
    }

    /// An X client cannot read the private selection while a native window owns the keyboard.
    fn x11_focused(&self) -> bool {
        self.views
            .active
            .and_then(|identifier| self.views.get(identifier))
            .and_then(View::top)
            .is_some_and(Window::is_x11)
    }

    /// Unmap notifications can arrive after the Wayland counterpart has been dissociated.
    fn remove_legacy(&mut self, surface: &X11Surface) {
        if let Some(root) = self.views.x11_root(surface) {
            self.remove_window(&root);
        }
    }
}

impl XWaylandShellHandler for Shell {
    fn xwayland_shell_state(&mut self) -> &mut XWaylandShellState {
        &mut self.legacy.protocol
    }

    fn surface_associated(&mut self, _manager: XwmId, surface: WlSurface, window: X11Surface) {
        self.remove_legacy(&window);
        self.views.register(
            surface.clone(),
            Window::new_x11_window(window.clone()),
            window.is_override_redirect(),
        );
        self.commit_window(&surface);
    }
}

impl XwmHandler for Shell {
    fn xwm_state(&mut self, _identifier: XwmId) -> &mut X11Wm {
        // Smithay calls this only from a registered X11Wm event source or its
        // associated client. Startup installs the manager before either source
        // can dispatch, and we retain it even after an abnormal disconnect.
        let Some(state) = &mut self.legacy.manager else {
            unreachable!("an XWM callback requires a registered manager");
        };
        &mut state.manager
    }

    fn new_window(&mut self, _manager: XwmId, _window: X11Surface) {
        // A newly created window can remain unmapped for its entire lifetime.
    }

    fn new_override_redirect_window(&mut self, _manager: XwmId, _window: X11Surface) {
        // Menus are placed when their Wayland tree is associated.
    }

    fn map_window_request(&mut self, _manager: XwmId, window: X11Surface) {
        if let Err(error) = window.set_mapped(true) {
            eprintln!("Unable to map X11 window: {error}");
            return;
        }
        if let Some(primary) = self.views.get(PRIMARY)
            && primary.main().is_none()
            && window.is_transient_for().is_none()
        {
            resize(&window, primary.requested, self.views.ignore_maximum);
        } else {
            let dimensions = Dimensions::from_logical(window.last_configure().size);
            if let Some(size) = dimensions {
                resize(&window, size, self.views.ignore_maximum && window.is_transient_for().is_none());
            }
        }
    }

    fn mapped_override_redirect_window(&mut self, _manager: XwmId, window: X11Surface) {
        if let Some(surface) = window.wl_surface() {
            self.commit_window(&surface);
        }
    }

    fn unmapped_window(&mut self, _manager: XwmId, window: X11Surface) {
        self.remove_legacy(&window);
        if !window.is_override_redirect()
            && let Err(error) = window.set_mapped(false)
        {
            eprintln!("Unable to unmap X11 window: {error}");
        }
    }

    fn destroyed_window(&mut self, _manager: XwmId, window: X11Surface) {
        self.remove_legacy(&window);
    }

    fn configure_request(
        &mut self,
        _manager: XwmId,
        window: X11Surface,
        _left: Option<i32>,
        _top: Option<i32>,
        width: Option<u32>,
        height: Option<u32>,
        _reorder: Option<Reorder>,
    ) {
        let current = window.last_configure().size;
        let width = width.and_then(|value| i32::try_from(value).ok()).unwrap_or(current.w);
        let height = height.and_then(|value| i32::try_from(value).ok()).unwrap_or(current.h);
        if let Some(dimensions) = Dimensions::new(width, height) {
            resize(
                &window,
                dimensions,
                self.views.ignore_maximum && window.is_transient_for().is_none(),
            );
        }
    }

    fn configure_notify(&mut self, _manager: XwmId, window: X11Surface, _geometry: Rectangle<i32, Logical>, _above: Option<u32>) {
        if window.is_override_redirect()
            && let Some(surface) = window.wl_surface()
        {
            self.commit_window(&surface);
        }
    }

    fn property_notify(&mut self, _manager: XwmId, window: X11Surface, property: WmWindowProperty) {
        if matches!(property, WmWindowProperty::NormalHints)
            && let Some(view) = self.x11_owner(&window).and_then(|identifier| self.views.get(identifier))
            && view.main().and_then(Window::x11_surface) == Some(&window)
        {
            resize(&window, view.requested, self.views.ignore_maximum && view.parent.is_none());
        }
    }

    fn resize_request(&mut self, _manager: XwmId, window: X11Surface, _button: u32, _edges: ResizeEdge) {
        // Host resize grips own geometry. Acknowledge the current client size.
        if let Err(error) = window.configure(None) {
            eprintln!("X11 resize acknowledgment failed: {error}");
        }
    }

    fn move_request(&mut self, _manager: XwmId, window: X11Surface, button: u32) {
        if button == 1
            && self.input.exclusive_left()
            && let Some(identifier) = self.x11_owner(&window).filter(|identifier| Some(*identifier) == self.views.active)
            && let Some(view) = self.views.get_mut(identifier)
            && view.main().and_then(Window::x11_surface) == Some(&window)
        {
            view.requests.moving = true;
        }
    }

    fn minimize_request(&mut self, _manager: XwmId, window: X11Surface) {
        if let Some(identifier) = self.x11_owner(&window)
            && let Some(view) = self.views.get_mut(identifier)
        {
            view.requests.minimize = true;
            if let Err(error) = window.set_hidden(false) {
                eprintln!("Unable to retain minimized X11 window: {error}");
            }
        }
    }

    fn fullscreen_request(&mut self, _manager: XwmId, window: X11Surface) {
        if let Err(error) = window.set_fullscreen(true) {
            eprintln!("X11 fullscreen request failed: {error}");
        }
    }

    fn unfullscreen_request(&mut self, _manager: XwmId, window: X11Surface) {
        if let Err(error) = window.set_fullscreen(false) {
            eprintln!("X11 fullscreen exit failed: {error}");
        }
    }

    fn modal_request(&mut self, _manager: XwmId, window: X11Surface) {
        if let Err(error) = window.set_modal(true) {
            eprintln!("X11 modal request failed: {error}");
        }
    }

    fn unmodal_request(&mut self, _manager: XwmId, window: X11Surface) {
        if let Err(error) = window.set_modal(false) {
            eprintln!("X11 modal exit failed: {error}");
        }
    }

    fn allow_selection_access(&mut self, _manager: XwmId, selection: SelectionTarget) -> bool {
        selection == SelectionTarget::Clipboard && self.x11_focused() && self.clipboard.x11_access()
    }

    fn send_selection(&mut self, _manager: XwmId, selection: SelectionTarget, mime_type: String, writer: OwnedFd) {
        if selection == SelectionTarget::Clipboard && self.x11_focused() {
            self.clipboard.x11_send(&mime_type, writer);
        }
    }

    fn new_selection(&mut self, _manager: XwmId, selection: SelectionTarget, mime_types: Vec<String>) {
        if selection == SelectionTarget::Clipboard
            && let Some(state) = &self.legacy.manager
        {
            self.clipboard.x11_selection(&state.client, mime_types, self.x11_focused());
        }
    }

    fn cleared_selection(&mut self, _manager: XwmId, selection: SelectionTarget) {
        if selection == SelectionTarget::Clipboard {
            self.clipboard.x11_clear();
        }
    }

    fn disconnected(&mut self, _manager: XwmId) {
        self.clipboard.x11_stopped();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Godot leaves SIGPIPE at its default action. Rust test binaries normally
    /// ignore it, so exercise a broken WM connection in a dedicated process.
    #[test]
    fn xwayland_disconnect_returns_broken_pipe() -> std::io::Result<()> {
        use smithay::reexports::x11rb::rust_connection::{DefaultStream, Stream};
        use std::{env, io, os::unix::net::UnixStream, process::Command};

        const CHILD: &str = "LANDSIDE_X11_DISCONNECT_CHILD";
        if env::var_os(CHILD).is_none() {
            let status = Command::new(env::current_exe()?)
                .args(["--exact", "x11::tests::xwayland_disconnect_returns_broken_pipe"])
                .env(CHILD, "1")
                .status()?;
            assert!(status.success(), "host exited on a disconnected Xwayland socket: {status}");
            return Ok(());
        }

        let (socket, peer) = UnixStream::pair()?;
        let (stream, _) = DefaultStream::from_unix_stream(socket)?;
        drop(peer);
        // SAFETY: Only this child runs the test with the default signal disposition.
        let previous = unsafe { libc::signal(libc::SIGPIPE, libc::SIG_DFL) };
        assert_ne!(previous, libc::SIG_ERR);
        let result = stream.write(&[0; 4], &mut Vec::new());
        assert!(matches!(result, Err(error) if error.kind() == io::ErrorKind::BrokenPipe));
        Ok(())
    }

    #[test]
    fn conflicting_authentication_dialog_maximum_does_not_constrain_the_main_window() {
        assert_eq!(constrain(700, 280, 280), 280);
        assert_eq!(constrain(700, 420, 280), 700);
        assert_eq!(constrain(360, 420, 280), 420);
        assert_eq!(constrain(700, 420, 0), 700);
    }
}
