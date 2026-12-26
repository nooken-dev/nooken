//! Route keyboard focus through the actual X11 window when a client is hosted by Xwayland.
//! A plain `wl_keyboard.enter` would leave the X server's input focus on its previous window.

use std::borrow::Cow;

use smithay::{
    backend::input::{InputTime, KeyState},
    desktop::{PopupKind, Window},
    input::{
        Seat,
        keyboard::{KeyboardTarget, KeysymHandle, ModifiersState},
    },
    reexports::wayland_server::{Resource, protocol::wl_surface::WlSurface},
    utils::{IsAlive, Serial},
    wayland::seat::WaylandFocus,
};

use crate::shell::Shell;

/// Every mapped target has a concrete surface for popup grabs and data-device focus.
#[derive(Clone, Debug, PartialEq)]
pub(crate) struct Target {
    /// The underlying client surface, including for a legacy application.
    pub(super) surface: WlSurface,
    /// Smithay implements ICCCM input models and `WM_TAKE_FOCUS` for this window.
    #[cfg(feature = "xwayland")]
    legacy: Option<smithay::xwayland::X11Surface>,
}

impl Target {
    /// Only mapped windows may receive focus.
    pub(super) fn for_window(window: &Window) -> Option<Self> {
        Some(Self {
            surface: window.wl_surface()?.into_owned(),
            #[cfg(feature = "xwayland")]
            legacy: window.x11_surface().cloned(),
        })
    }

    /// A native popup root has no X11 focus model.
    pub(crate) fn native(surface: WlSurface) -> Self {
        Self {
            surface,
            #[cfg(feature = "xwayland")]
            legacy: None,
        }
    }

    /// Forward all five keyboard operations through the same protocol target.
    fn handler(&self) -> &dyn KeyboardTarget<Shell> {
        #[cfg(feature = "xwayland")]
        if let Some(legacy) = &self.legacy {
            return legacy;
        }
        &self.surface
    }
}

impl From<PopupKind> for Target {
    fn from(popup: PopupKind) -> Self {
        Self::native(popup.wl_surface().clone())
    }
}

impl From<Target> for WlSurface {
    fn from(target: Target) -> Self {
        target.surface
    }
}

impl IsAlive for Target {
    fn alive(&self) -> bool {
        self.surface.is_alive()
    }
}

impl WaylandFocus for Target {
    fn wl_surface(&self) -> Option<Cow<'_, WlSurface>> {
        Some(Cow::Borrowed(&self.surface))
    }
}

impl KeyboardTarget<Shell> for Target {
    fn enter(&self, seat: &Seat<Shell>, shell: &mut Shell, keys: Vec<KeysymHandle<'_>>, serial: Serial) {
        self.handler().enter(seat, shell, keys, serial);
    }

    fn leave(&self, seat: &Seat<Shell>, shell: &mut Shell, serial: Serial) {
        self.handler().leave(seat, shell, serial);
    }

    fn key(&self, seat: &Seat<Shell>, shell: &mut Shell, key: KeysymHandle<'_>, state: KeyState, serial: Serial, time: InputTime) {
        self.handler().key(seat, shell, key, state, serial, time);
    }

    fn key_repeat(&self, seat: &Seat<Shell>, shell: &mut Shell, key: KeysymHandle<'_>, serial: Serial, time: InputTime) {
        self.handler().key_repeat(seat, shell, key, serial, time);
    }

    fn modifiers(&self, seat: &Seat<Shell>, shell: &mut Shell, modifiers: ModifiersState, serial: Serial) {
        self.handler().modifiers(seat, shell, modifiers, serial);
    }
}
