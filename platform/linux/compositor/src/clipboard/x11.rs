//! X11 clipboard operations run on the display that owns the XWM.
//! A sibling display may queue a request but never borrows the other display's shell.

use std::{os::fd::OwnedFd, sync::Arc, time::Instant};

use smithay::{reexports::wayland_server::backend::ClientId, wayland::selection::SelectionTarget, xwayland::X11Wm};

use super::{
    Peer,
    selection::{Advertisement, Provider, Selection, Source},
    transfer::MAX_PASTES,
};

/// Unsent descriptors belong to one live X11 source and close when it is replaced.
#[derive(Default)]
pub(super) struct Requests(Vec<(String, OwnedFd)>);

impl Requests {
    /// Hold at most one cache reader and the same bounded number of pastes as on Wayland.
    pub(super) fn enqueue(&mut self, format: &str, writer: OwnedFd) -> bool {
        if self.0.len() > MAX_PASTES {
            return false;
        }
        self.0.push((format.to_owned(), writer));
        true
    }

    /// Give a pending request to the XWM. A failed request drops the writer and signals EOF.
    fn flush(&mut self, manager: &mut X11Wm) {
        for (format, writer) in self.0.drain(..) {
            if let Err(error) = manager.send_selection(SelectionTarget::Clipboard, format, writer) {
                eprintln!("X11 clipboard request failed: {error}");
            }
        }
    }
}

impl Peer {
    /// Record new X11 application formats only from the focused server or an authorized recent key.
    pub(crate) fn x11_selection(&mut self, client: &ClientId, mime_types: Vec<String>, focused: bool) {
        let Some((endpoint, board)) = self.joined() else { return };
        let mut board = board.borrow_mut();
        let now = Instant::now();
        let copied = board
            .shortcut
            .as_ref()
            .is_some_and(|shortcut| shortcut.matches(endpoint, client, now));
        if !focused && !copied {
            return;
        }
        let source = Source {
            endpoint: endpoint.clone(),
            formats: mime_types,
            provider: Provider::X11(Requests::default()),
        };
        board.replace(Selection::application(source, copied, now));
    }

    /// Ignore delayed `XFixes` clear notifications after a newer source has taken ownership.
    pub(crate) fn x11_clear(&mut self) {
        let Some((endpoint, board)) = self.joined() else { return };
        let mut board = board.borrow_mut();
        if matches!(board.selection.owner(endpoint), Some(Provider::X11(_))) {
            board.replace(Selection::Empty);
        }
    }

    /// The shell verifies active X11 keyboard focus separately. Never reflect an X11 source into itself.
    pub(crate) fn x11_access(&self) -> bool {
        let Some((endpoint, board)) = self.joined() else { return false };
        let board = board.borrow();
        self.x11_token.as_ref().is_some_and(|token| Arc::ptr_eq(token, &board.token))
            && !matches!(board.selection.owner(endpoint), Some(Provider::X11(_)))
            && (board.selection.available() || board.selection.host_for(endpoint))
    }

    /// Transfer the advertised format only while the XWM's offer matches this session revision.
    pub(crate) fn x11_send(&mut self, mime_type: &str, writer: OwnedFd) {
        if self.x11_access()
            && let Some((endpoint, board)) = self.joined()
            && let Some(token) = &self.x11_token
        {
            board.borrow_mut().send(endpoint, token, mime_type, writer);
        }
    }

    /// Announce changed relay formats and send pending reads on this XWM's own dispatch tick.
    pub(crate) fn sync_x11(&mut self, manager: &mut X11Wm) {
        let Some((endpoint, board)) = self.joined() else {
            if self.x11_token.take().is_some() {
                let _ = manager.new_selection(SelectionTarget::Clipboard, None);
            }
            return;
        };
        let mut board = board.borrow_mut();
        if matches!(board.selection.owner(endpoint), Some(Provider::X11(_))) {
            if let Selection::Live {
                source: Source {
                    provider: Provider::X11(requests),
                    ..
                },
                ..
            } = &mut board.selection
            {
                requests.flush(manager);
            }
        } else if self.x11_token.as_ref().is_none_or(|previous| !Arc::ptr_eq(previous, &board.token)) {
            let formats = match board.selection.relay(endpoint) {
                Advertisement::Offer(formats) => Some(formats),
                Advertisement::Clear | Advertisement::Original => None,
            };
            if let Err(error) = manager.new_selection(SelectionTarget::Clipboard, formats) {
                eprintln!("X11 clipboard update failed: {error}");
                return;
            }
        }
        self.x11_token = Some(board.token.clone());
    }

    /// Revoke the server's active provider, preserving only completed cached text for surviving peers.
    pub(crate) fn x11_stopped(&mut self) {
        self.x11_token = None;
        let Some((endpoint, board)) = self.joined() else { return };
        let mut board = board.borrow_mut();
        if matches!(board.selection.owner(endpoint), Some(Provider::X11(_))) {
            board.selection.stop();
            board.selection.pump(Instant::now());
            board.publish();
        }
    }
}
