//! The active selection is either live application data, its completed text snapshot,
//! or a private paste from the host. Each path advertises only what it can deliver.

use std::{
    os::fd::{AsFd, OwnedFd},
    rc::Rc,
    time::Instant,
};

use smithay::reexports::wayland_server::{Resource, protocol::wl_data_source::WlDataSource};

use super::{
    Endpoint,
    transfer::{Pastes, Secret, Snapshot, TEXT_LIMIT},
};

/// Standard aliases advertised to clients when plain text is available.
const TEXT_TYPES: [&str; 3] = ["text/plain;charset=utf-8", "text/plain", "UTF8_STRING"];
/// Password managers mark clipboard contents that must not be cached or exported.
const PRIVATE_HINT: &str = "x-kde-passwordManagerHint";

/// Match only known aliases. Other formats remain exact, opaque protocol strings.
fn plain_text(requested: &str) -> bool {
    requested == "UTF8_STRING"
        || requested.eq_ignore_ascii_case("text/plain")
        || requested.eq_ignore_ascii_case("text/plain;charset=utf-8")
        || requested.eq_ignore_ascii_case("text/plain; charset=utf-8")
}

/// Prefer an explicitly encoded text representation over unspecified plain text.
fn text_type(formats: &[String]) -> Option<&str> {
    formats
        .iter()
        .map(String::as_str)
        .filter(|name| plain_text(name))
        .min_by_key(|name| name.eq_ignore_ascii_case("text/plain"))
}

/// Preserve the exact representation when both clients speak it, translating only a missing text alias.
fn matching_type<'formats>(formats: &'formats [String], requested: &str) -> Option<&'formats str> {
    formats
        .iter()
        .map(String::as_str)
        .find(|name| *name == requested)
        .or_else(|| plain_text(requested).then(|| text_type(formats)).flatten())
}

/// Collect the original MIME types and supplement only missing text aliases.
fn with_aliases(formats: &[String]) -> Vec<String> {
    let mut advertised = formats.to_vec();
    if formats.is_empty() || text_type(formats).is_some() {
        advertised.extend(
            TEXT_TYPES
                .into_iter()
                .filter(|name| !formats.iter().any(|original| original == name))
                .map(String::from),
        );
    }
    advertised
}

/// The two formats the host is allowed to supply for an explicit paste.
#[derive(Clone, Copy)]
pub(super) enum HostFormat {
    /// Bounded plain text with common Wayland aliases.
    Text,
    /// A single image, never implicitly converted to another format.
    Png,
}

impl HostFormat {
    /// Large screenshots have a separate cap from the single plain-text cache.
    pub(super) fn limit(self) -> usize {
        match self {
            Self::Text => TEXT_LIMIT,
            Self::Png => 64 * TEXT_LIMIT,
        }
    }
}

/// The application keeps its original source. A relay forwards the actual recipient descriptor.
pub(super) enum Provider {
    /// A Wayland client can serve all its advertised formats until the resource is destroyed.
    Wayland(WlDataSource),
    /// X11 requests run on the owning display's next XWM dispatch.
    #[cfg(feature = "xwayland")]
    X11(super::x11::Requests),
}

/// A live application selection on exactly one private seat.
pub(super) struct Source {
    /// The game display owning the original clipboard source.
    pub(super) endpoint: Rc<Endpoint>,
    /// Metadata is captured at selection time and shared by all later requests.
    pub(super) formats: Vec<String>,
    /// The protocol used when a recipient asks for bytes.
    pub(super) provider: Provider,
}

impl Source {
    /// Report whether the original application can still handle requests.
    fn alive(&self) -> bool {
        match &self.provider {
            Provider::Wayland(resource) => resource.is_alive(),
            #[cfg(feature = "xwayland")]
            Provider::X11(_) => true,
        }
    }

    /// Password-manager data may be relayed within this live session but never saved or exported.
    fn private(&self) -> bool {
        self.formats.iter().any(|format| format == PRIVATE_HINT)
    }

    /// Pass the recipient's writer directly to the client, even for arbitrary binary formats.
    fn send(&mut self, requested: &str, writer: OwnedFd) -> bool {
        let Some(format) = matching_type(&self.formats, requested) else {
            return false;
        };
        match &mut self.provider {
            Provider::Wayland(resource) => {
                if !resource.is_alive() {
                    return false;
                }
                resource.send(format.to_owned(), writer.as_fd());
                drop(writer);
                // A covered source may otherwise receive no dispatch until the next input event.
                match self.endpoint.display.clone().flush_clients() {
                    Ok(()) => true,
                    Err(error) => error.kind() == std::io::ErrorKind::WouldBlock,
                }
            }
            #[cfg(feature = "xwayland")]
            Provider::X11(requests) => requests.enqueue(format, writer),
        }
    }

    /// Start a best-effort snapshot without disrupting a live offer when no pipe can be opened.
    fn snapshot(&mut self, now: Instant) -> Snapshot {
        if self.private() {
            return Snapshot::Unavailable;
        }
        let Some(format) = text_type(&self.formats).map(str::to_owned) else {
            return Snapshot::Unavailable;
        };
        let Ok((snapshot, writer)) = Snapshot::start(now) else {
            return Snapshot::Unavailable;
        };
        if self.send(&format, writer) {
            snapshot
        } else {
            Snapshot::Unavailable
        }
    }
}

/// What a single protocol endpoint should announce for this revision.
pub(super) enum Advertisement {
    /// The application itself already owns this seat and must not be cancelled by a relay.
    Original,
    /// Explicitly invalidate any previous relay on this endpoint.
    Clear,
    /// Offer exactly these MIME types through the compositor.
    Offer(Vec<String>),
}

/// One selection owns its cached bytes, lifetime and outstanding writers.
#[derive(Default)]
pub(super) enum Selection {
    /// No application or host offer is available.
    #[default]
    Empty,
    /// A live provider forwards every MIME type directly.
    Live {
        /// Original application data source.
        source: Source,
        /// The only format we may retain after owner exit.
        snapshot: Snapshot,
        /// Only a recent copy shortcut may mark this revision for export.
        copied: bool,
    },
    /// An application exited. No partial snapshot or richer format may be published.
    Closed {
        /// May still be waiting for EOF from the last writer.
        snapshot: Snapshot,
        /// Preserve explicit copy intent across owner exit.
        copied: bool,
        /// Transfers all refer to this snapshot and are dropped with it.
        pastes: Pastes,
    },
    /// An explicit paste belongs only to the requested destination and cannot be exported again.
    Host {
        /// Only this peer is allowed to read the bytes.
        destination: Rc<Endpoint>,
        /// Exactly one host representation.
        format: HostFormat,
        /// The host's input is borrowed only during the original offer call.
        bytes: Secret,
        /// Outstanding readers must disappear when the offer is replaced.
        pastes: Pastes,
    },
}

impl Selection {
    /// Begin an application offer and its single optional text cache.
    pub(super) fn application(mut source: Source, copied: bool, now: Instant) -> Self {
        let snapshot = source.snapshot(now);
        Self::Live { source, snapshot, copied }
    }

    /// State exposed to the host. Only application generations are visible.
    pub(super) fn available(&self) -> bool {
        match self {
            Self::Live { source, snapshot, .. } => source.alive() || matches!(snapshot, Snapshot::Complete(_)),
            Self::Closed { snapshot, .. } => matches!(snapshot, Snapshot::Complete(_)),
            Self::Empty | Self::Host { .. } => false,
        }
    }

    /// A live password-manager selection may never be requested by the host.
    pub(super) fn readable(&self) -> bool {
        self.available() && !matches!(self, Self::Live { source, .. } if source.private())
    }

    /// Return true only for readable data from a matching, one-shot copy gesture.
    pub(super) fn copied(&self) -> bool {
        self.readable() && matches!(self, Self::Live { copied: true, .. } | Self::Closed { copied: true, .. })
    }

    /// Check the identity of the active host destination before clearing or serving it.
    pub(super) fn host_for(&self, endpoint: &Rc<Endpoint>) -> bool {
        matches!(self, Self::Host { destination, .. } if Rc::ptr_eq(destination, endpoint))
    }

    /// Return a live owner on this endpoint, excluding selections provided by the host.
    pub(super) fn owner(&self, endpoint: &Rc<Endpoint>) -> Option<&Provider> {
        match self {
            Self::Live { source, .. } if Rc::ptr_eq(&source.endpoint, endpoint) => Some(&source.provider),
            _ => None,
        }
    }

    /// Compute the offer on a *different* endpoint, including text aliases and seat isolation.
    pub(super) fn relay(&self, endpoint: &Rc<Endpoint>) -> Advertisement {
        match self {
            Self::Live { source, .. } if !source.formats.is_empty() => Advertisement::Offer(with_aliases(&source.formats)),
            Self::Closed {
                snapshot: Snapshot::Complete(_),
                ..
            } => Advertisement::Offer(with_aliases(&[])),
            Self::Host { format, .. } if self.host_for(endpoint) => Advertisement::Offer(match format {
                HostFormat::Text => with_aliases(&[]),
                HostFormat::Png => vec!["image/png".to_owned()],
            }),
            _ => Advertisement::Clear,
        }
    }

    /// Find the first compatible representation in the destination's preference order.
    pub(super) fn accepts(&self, requested: &str) -> bool {
        match self {
            Self::Live { source, .. } => matching_type(&source.formats, requested).is_some(),
            Self::Closed {
                snapshot: Snapshot::Complete(_),
                ..
            }
            | Self::Host {
                format: HostFormat::Text, ..
            } => plain_text(requested),
            Self::Host {
                format: HostFormat::Png, ..
            } => requested == "image/png",
            _ => false,
        }
    }

    /// Forward an authorized request or queue a bounded transfer of immutable bytes.
    pub(super) fn send(&mut self, requested: &str, writer: OwnedFd, now: Instant) -> bool {
        match self {
            Self::Live { source, .. } => source.send(requested, writer),
            Self::Closed {
                snapshot: Snapshot::Complete(bytes),
                pastes,
                ..
            }
            | Self::Host { bytes, pastes, .. } => pastes.queue(writer, bytes, now),
            _ => false,
        }
    }

    /// Drop the original provider without losing the final text pipe or its generation.
    pub(super) fn stop(&mut self) {
        if let Self::Live { snapshot, copied, .. } = self {
            *self = Self::Closed {
                snapshot: std::mem::take(snapshot),
                copied: *copied,
                pastes: Pastes::default(),
            };
        }
    }

    /// Advance bounded reads and writes. Signal when the set of advertised formats changes.
    pub(super) fn pump(&mut self, now: Instant) -> bool {
        match self {
            Self::Live { source, snapshot, .. } => {
                snapshot.pump(now);
                if !source.alive() {
                    self.stop();
                    return true;
                }
            }
            Self::Closed { snapshot, pastes, .. } => {
                let completed = snapshot.pump(now);
                if let Snapshot::Complete(bytes) = snapshot {
                    pastes.pump(bytes, now);
                }
                return completed;
            }
            Self::Host { bytes, pastes, .. } => pastes.pump(bytes, now),
            Self::Empty => {}
        }
        false
    }
}
