//! Client metadata and size constraints at the protocol / scene boundary.

use super::{View, ViewId, Views};
use crate::frame::Dimensions;
use smithay::{
    desktop::Window,
    reexports::wayland_server::DisplayHandle,
    utils::{Logical, Size},
    wayland::{
        compositor::with_states,
        shell::xdg::{SurfaceCachedState, XdgToplevelSurfaceData, dialog::ToplevelDialogHint},
    },
};
use std::ffi::{CStr, CString};

/// Stable C ABI bits. These values are shared with the game extension.
const GONE: i32 = 1;
/// A client whose minimum and maximum dimensions match.
const FIXED: i32 = 2;
/// A transient that needs to precede its parent in focus order.
const MODAL: i32 = 4;
/// Two distinct finite limits on each axis.
const BOUNDED: i32 = 8;
/// Native xdg toplevel.
const XDG: i32 = 16;
/// Managed X11 window.
#[cfg(feature = "xwayland")]
const XWAYLAND: i32 = 32;
/// The native recipient of an explicit close request has disconnected.
const CLOSE_CONFIRMED: i32 = 64;

/// Check the explicit client geometry separately from Smithay's clamped bounding box.
pub(super) fn awaiting_buffer(window: &Window, dimensions: Dimensions) -> bool {
    let Some(toplevel) = window.toplevel() else { return false };
    let geometry = with_states(toplevel.wl_surface(), |states| {
        states.cached_state.get::<SurfaceCachedState>().current().geometry
    });
    geometry.is_some_and(|requested| requested.size == dimensions.size() && requested.size != window.geometry().size)
}

/// Convert a pair of size hints into the documented game flags.
fn constraints(minimum: Size<i32, Logical>, maximum: Size<i32, Logical>) -> i32 {
    if minimum.w <= 0 || minimum.h <= 0 {
        return 0;
    }
    if minimum == maximum {
        FIXED
    } else if maximum.w > minimum.w && maximum.h > minimum.h {
        BOUNDED
    } else {
        0
    }
}

/// Distinguish the title of the top window from the identity of the application underneath.
#[derive(Clone, Copy)]
enum Property {
    /// User-visible description of the focused window.
    Title,
    /// Native Wayland app ID or legacy X11 class.
    Application,
}

/// Update a borrowed C string only when the actual value has changed.
fn update(storage: &mut CString, value: &str) {
    if storage.as_bytes() != value.as_bytes() {
        *storage = CString::new(value).unwrap_or_default();
    }
}

/// Read through the role lock without copying unchanged xdg titles on every host poll.
fn read(window: Option<&Window>, property: Property, storage: &mut CString) {
    if let Some(toplevel) = window.and_then(Window::toplevel) {
        with_states(toplevel.wl_surface(), |states| {
            let attributes = states.data_map.get::<XdgToplevelSurfaceData>().and_then(|data| data.lock().ok());
            let text = attributes.as_ref().and_then(|data| match property {
                Property::Title => data.title.as_deref(),
                Property::Application => data.app_id.as_deref(),
            });
            update(storage, text.unwrap_or_default());
        });
        return;
    }
    #[cfg(feature = "xwayland")]
    if let Some(surface) = window.and_then(Window::x11_surface) {
        let text = match property {
            Property::Title => surface.title(),
            Property::Application => surface.class(),
        };
        update(storage, &text);
        return;
    }
    update(storage, "");
}

impl View {
    /// Title remains borrowed until the next dispatch of the owning display.
    pub(crate) fn title(&mut self) -> &CStr {
        let top = self.top().cloned();
        read(top.as_ref(), Property::Title, &mut self.title);
        &self.title
    }

    /// Identity remains borrowed until the next dispatch of the owning display.
    pub(crate) fn app_id(&mut self) -> &CStr {
        let main = self.main().cloned();
        read(main.as_ref(), Property::Application, &mut self.application_identifier);
        &self.application_identifier
    }
}

impl Views {
    /// Resolve current flags at read time, including hints which changed after map.
    pub(crate) fn flags(&self, identifier: ViewId, display: &DisplayHandle) -> i32 {
        let Some(view) = self.get(identifier).filter(|_| self.split) else {
            return 0;
        };
        let Some(main) = view.main() else {
            if self.roles.values().any(|role| role.owner == identifier) {
                return 0;
            }
            // A hidden client, a save dialog and a destroyed connection have
            // different lifetimes. Only the last one can skip tray recovery.
            let disconnected = view
                .closing
                .as_ref()
                .is_some_and(|owner| display.backend_handle().get_client_data(owner.clone()).is_err());
            return GONE | (i32::from(disconnected) * CLOSE_CONFIRMED);
        };
        if let Some(toplevel) = main.toplevel() {
            return with_states(toplevel.wl_surface(), |states| {
                let sizes = *states.cached_state.get::<SurfaceCachedState>().current();
                let hints = constraints(sizes.min_size, sizes.max_size);
                let dialog = states
                    .data_map
                    .get::<XdgToplevelSurfaceData>()
                    .and_then(|data| data.lock().ok())
                    .map(|data| data.dialog_hint)
                    .unwrap_or_default();
                let modal = view.parent.is_some()
                    && match dialog {
                        ToplevelDialogHint::Modal => true,
                        ToplevelDialogHint::Dialog => false,
                        ToplevelDialogHint::Unknown => hints == FIXED,
                    };
                XDG | hints | (i32::from(modal) * MODAL)
            });
        }
        #[cfg(feature = "xwayland")]
        if let Some(surface) = main.x11_surface() {
            let fixed = if self.ignore_maximum && view.parent.is_none() {
                0
            } else {
                constraints(surface.min_size().unwrap_or_default(), surface.max_size().unwrap_or_default()) & FIXED
            };
            return XWAYLAND | fixed | (i32::from(surface.is_modal()) * MODAL);
        }
        0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn incomplete_and_conflicting_limits_are_never_fixed() {
        for (minimum, maximum, expected) in [
            ((0, 10), (0, 10), 0),
            ((100, 20), (90, 20), 0),
            ((10, 20), (10, 20), FIXED),
            ((10, 20), (11, 20), 0),
            ((10, 20), (11, 21), BOUNDED),
        ] {
            assert_eq!(constraints(minimum.into(), maximum.into()), expected);
        }
    }
}
