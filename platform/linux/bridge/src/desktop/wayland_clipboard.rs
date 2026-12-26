//! Observe offers on the outer seat. Only a paste into a focused app requests
//! bytes. Never claim the host selection or read the primary (mouse) selection.
//! Superwhisper uses the password-manager hint to suppress history. We can
//! paste it, but must not persist it or relay it to any other seat.
use std::{io::ErrorKind, os::fd::AsFd, os::unix::net::UnixStream};
use wayland_client::{
    Connection, Dispatch, EventQueue, QueueHandle,
    backend::WaylandError,
    delegate_noop, event_created_child,
    globals::{GlobalListContents, registry_queue_init},
    protocol::{wl_registry, wl_seat::WlSeat},
};
use wayland_protocols::ext::data_control::v1::client::{
    ext_data_control_device_v1 as ext_device, ext_data_control_manager_v1::ExtDataControlManagerV1,
    ext_data_control_offer_v1 as ext_offer,
};
use wayland_protocols_wlr::data_control::v1::client::{
    zwlr_data_control_device_v1 as wlr_device, zwlr_data_control_manager_v1::ZwlrDataControlManagerV1,
    zwlr_data_control_offer_v1 as wlr_offer,
};

pub(super) struct WaylandClipboard {
    queue: EventQueue<Selection>,
    selection: Selection,
    generation: u64,
}

impl WaylandClipboard {
    pub(super) fn connect() -> Option<Self> {
        // A WAYLAND_SOCKET fd belongs to the engine. Never take it over.
        if std::env::var_os("WAYLAND_DISPLAY").is_none()
            || std::env::var_os("WAYLAND_SOCKET").is_some()
            || std::env::var_os("WSL_DISTRO_NAME").is_some()
        {
            return None;
        }
        let connection = Connection::connect_to_env().ok()?;
        let (globals, queue) = registry_queue_init::<Selection>(&connection).ok()?;
        let handle = queue.handle();
        let seat: WlSeat = globals.bind(&handle, 1..=1, ()).ok()?;
        if let Ok(manager) = globals.bind::<ExtDataControlManagerV1, _, _>(&handle, 1..=1, ()) {
            manager.get_data_device(&seat, &handle, ());
            manager.destroy();
        } else {
            let manager: ZwlrDataControlManagerV1 = globals.bind(&handle, 1..=1, ()).ok()?;
            manager.get_data_device(&seat, &handle, ());
            manager.destroy();
        }
        queue.flush().ok()?;
        Some(Self {
            queue,
            selection: Selection::default(),
            generation: 0,
        })
    }

    pub(super) fn dispatch(&mut self, generation: u64) {
        // The Rust Wayland backend reads a nonblocking socket. The only
        // round trip is registry discovery at startup, never on a keystroke.
        if let Some(guard) = self.queue.prepare_read()
            && let Err(error) = guard.read()
            && !matches!(error, WaylandError::Io(ref e) if e.kind() == ErrorKind::WouldBlock)
        {
            self.selection.current = None;
            return;
        }
        if self.queue.dispatch_pending(&mut self.selection).is_err() {
            self.selection.current = None;
        }
        // A new private copy wins until the outer compositor announces a
        // new selection, even if the two texts happen to be identical.
        if generation != 0 && generation != self.generation {
            self.generation = generation;
            self.selection.clear();
        }
        let _ = self.queue.flush();
    }

    pub(super) fn local_offer(&mut self) {
        self.dispatch(0);
        self.selection.clear();
    }

    pub(super) fn request(&mut self, generation: u64) -> Option<UnixStream> {
        self.dispatch(generation);
        let (offer, mime) = self.selection.current.as_ref()?;
        let (reader, writer) = UnixStream::pair().ok()?;
        match offer {
            Offer::Ext(id) => id.receive(mime.clone(), writer.as_fd()),
            Offer::Wlr(id) => id.receive(mime.clone(), writer.as_fd()),
        }
        self.queue.flush().ok()?;
        Some(reader)
    }
}

enum Offer {
    Ext(ext_offer::ExtDataControlOfferV1),
    Wlr(wlr_offer::ZwlrDataControlOfferV1),
}

impl Offer {
    fn destroy(self) {
        match self {
            Self::Ext(id) => id.destroy(),
            Self::Wlr(id) => id.destroy(),
        }
    }
}

#[derive(Default)]
struct Selection {
    current: Option<(Offer, String)>,
    pending: Option<String>,
}

impl Selection {
    fn clear(&mut self) {
        if let Some((offer, _)) = self.current.take() {
            offer.destroy();
        }
    }

    fn advertise(&mut self, mime: String) {
        if mime.eq_ignore_ascii_case("text/plain;charset=utf-8")
            || mime.eq_ignore_ascii_case("text/plain; charset=utf-8")
            || self.pending.is_none() && matches!(mime.as_str(), "text/plain" | "UTF8_STRING")
        {
            self.pending = Some(mime);
        }
    }
}

delegate_noop!(Selection: ignore WlSeat);
delegate_noop!(Selection: ignore ExtDataControlManagerV1);
delegate_noop!(Selection: ignore ZwlrDataControlManagerV1);

impl Dispatch<wl_registry::WlRegistry, GlobalListContents> for Selection {
    fn event(
        _: &mut Self,
        _: &wl_registry::WlRegistry,
        _: wl_registry::Event,
        _: &GlobalListContents,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

// ext-data-control and its predecessor use the same offer lifecycle.
macro_rules! data_control {
    ($device:ident, $device_type:ident, $offer:ident, $offer_type:ident, $variant:ident) => {
        impl Dispatch<$device::$device_type, ()> for Selection {
            event_created_child!(Selection, $device::$device_type, [
                $device::EVT_DATA_OFFER_OPCODE => ($offer::$offer_type, ())
            ]);

            fn event(state: &mut Self, _: &$device::$device_type, event: $device::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {
                match event {
                    $device::Event::DataOffer { .. } => {
                        state.pending = None;
                    }
                    $device::Event::Selection { id } => {
                        state.clear();
                        if let Some(id) = id {
                            if let Some(mime) = state.pending.take() {
                                state.current = Some((Offer::$variant(id), mime));
                            } else {
                                id.destroy();
                            }
                        }
                    }
                    $device::Event::PrimarySelection { id: Some(id) } => id.destroy(),
                    $device::Event::Finished => state.clear(),
                    _ => {}
                }
            }
        }

        impl Dispatch<$offer::$offer_type, ()> for Selection {
            fn event(state: &mut Self, _: &$offer::$offer_type, event: $offer::Event, _: &(), _: &Connection, _: &QueueHandle<Self>) {
                if let $offer::Event::Offer { mime_type } = event {
                    state.advertise(mime_type);
                }
            }
        }
    };
}

data_control!(ext_device, ExtDataControlDeviceV1, ext_offer, ExtDataControlOfferV1, Ext);
data_control!(wlr_device, ZwlrDataControlDeviceV1, wlr_offer, ZwlrDataControlOfferV1, Wlr);

#[cfg(test)]
mod tests {
    use super::Selection;

    #[test]
    fn only_plain_text_is_eligible_and_utf8_wins() {
        let mut selection = Selection::default();
        for mime in ["image/png", "text/html", "text/uri-list", "x-kde-passwordManagerHint"] {
            selection.advertise(mime.into());
        }
        assert!(selection.pending.is_none());
        selection.advertise("UTF8_STRING".into());
        assert_eq!(selection.pending.as_deref(), Some("UTF8_STRING"));
        selection.advertise("text/plain; charset=UTF-8".into());
        selection.advertise("text/plain".into());
        selection.advertise("x-kde-passwordManagerHint".into());
        assert_eq!(selection.pending.as_deref(), Some("text/plain; charset=UTF-8"));
    }
}
