//! Decode the host packet and write a bounded response.

mod path;

use crate::{API, Area, ContributionId, Event, FileOpen, Input, Metrics, Plugin, Reply, WalkingPath};
use serde::Deserialize;
use std::borrow::Cow;

/// Byte limit the host applies to each request and reply.
const MESSAGE_BYTES: usize = 16 * 1024;
/// The guest's input region in Wasm linear memory.
#[cfg(target_arch = "wasm32")]
static mut INPUT: [u8; MESSAGE_BYTES] = [0; MESSAGE_BYTES];
/// The guest's reply region in Wasm linear memory.
#[cfg(target_arch = "wasm32")]
static mut OUTPUT: [u8; MESSAGE_BYTES] = [0; MESSAGE_BYTES];

/// The host's event discriminant.
#[derive(Deserialize)]
#[serde(rename_all = "snake_case")]
enum EventKind {
    /// The plugin became active.
    Enabled,
    /// A manifest command was run.
    Command,
    /// A file was opened in a manifest viewer.
    FileOpen,
    /// The player changed areas.
    AreaEntered,
    /// An island item was used.
    ItemUsed,
    /// The host's periodic tick.
    Interval,
    /// The host completed a loopback status request.
    LocalResponse,
    /// A completed walking drag.
    WalkingPathDrawn,
}

/// Borrow a JSON string when it needs no escape decoding.
#[derive(Deserialize)]
struct Text<'event>(#[serde(borrow)] Cow<'event, str>);

/// The fields shared by the wire shapes for `data`.
#[derive(Default, Deserialize)]
#[serde(default)]
struct EventData<'event> {
    /// Manifest ID for a command.
    #[serde(borrow)]
    command: Option<Text<'event>>,
    /// Manifest ID for a file viewer.
    #[serde(borrow)]
    viewer: Option<Text<'event>>,
    /// File display name.
    #[serde(borrow)]
    filename: Option<Text<'event>>,
    /// Lowercase file extension.
    #[serde(borrow)]
    extension: Option<Text<'event>>,
    /// Complete file size in bytes.
    size: Option<u64>,
    /// Base64 prefix, borrowed for an ordinary host packet.
    #[serde(borrow)]
    base64: Option<Text<'event>>,
    /// Whether the host truncated the sample.
    truncated: bool,
    /// Whether the new area is indoors.
    indoors: Option<bool>,
    /// The interacted-with item's kind.
    #[serde(borrow)]
    kind: Option<Text<'event>>,
    /// Body of a loopback JSON response, when available.
    #[serde(borrow)]
    body: Option<Text<'event>>,
    /// Marker substituted when the actual points were decoded separately.
    points: bool,
}

/// A complete wire packet, prior to requiring event-specific fields.
#[derive(Deserialize)]
struct Envelope<'event> {
    /// Event API version.
    api: u32,
    /// The host event type.
    event: EventKind,
    /// Event-dependent JSON fields.
    #[serde(borrow)]
    data: EventData<'event>,
    /// Locale, included for plugins with translations.
    #[serde(borrow)]
    locale: Option<Text<'event>>,
    /// Readings, included when the plugin has permission.
    metrics: Option<Metrics>,
}

impl<'event> Envelope<'event> {
    /// Resolve plugin-specific IDs and require the fields for this event.
    fn into_input<Implementation: Plugin>(
        self,
        path: Option<WalkingPath>,
    ) -> Option<Input<'event, Implementation::Command, Implementation::Viewer>> {
        if self.api != API {
            return None;
        }
        let data = self.data;
        let event = match self.event {
            EventKind::Enabled => Event::Enabled,
            EventKind::Command => Event::Command(Implementation::Command::from_id(data.command?.0.as_ref())?),
            EventKind::FileOpen => Event::FileOpen(FileOpen {
                viewer: Implementation::Viewer::from_id(data.viewer?.0.as_ref())?,
                filename: data.filename?.0,
                extension: data.extension?.0,
                size: data.size?,
                encoded: data.base64?.0,
                host_truncated: data.truncated,
            }),
            EventKind::AreaEntered => Event::AreaEntered(if data.indoors? { Area::Indoor } else { Area::Outdoor }),
            EventKind::ItemUsed => Event::ItemUsed { kind: data.kind?.0 },
            EventKind::Interval => Event::Interval,
            EventKind::LocalResponse => Event::LocalResponse {
                body: data.body.map(|body| body.0),
            },
            EventKind::WalkingPathDrawn if data.points => Event::WalkingPathDrawn(path?),
            EventKind::WalkingPathDrawn => return None,
        };
        Some(Input {
            event,
            locale: self.locale.map(|locale| locale.0),
            metrics: self.metrics,
        })
    }
}

/// Decode a host request and call the plugin once. Unknown IDs and invalid
/// packets produce no reply, just like a handler that returns `None`.
fn dispatch<Implementation: Plugin>(request: &[u8]) -> Option<Reply> {
    if request.len() > MESSAGE_BYTES {
        return None;
    }
    let (compact, path) = path::extract(request).map_or((None, None), |(compact, path)| (Some(compact), Some(path)));
    let envelope: Envelope<'_> = serde_json::from_slice(compact.as_deref().unwrap_or(request)).ok()?;
    Implementation::on_event(envelope.into_input::<Implementation>(path)?)
}

/// Serialize into the supplied memory region, returning no length if it
/// cannot fit the encoded reply.
fn encode(reply: &Reply, output: &mut [u8; MESSAGE_BYTES]) -> Option<usize> {
    let mut remaining = output.as_mut_slice();
    serde_json::to_writer(&mut remaining, reply).ok()?;
    Some(MESSAGE_BYTES - remaining.len())
}

/// Return the input address, or an out-of-bounds address for an oversized request.
#[cfg(target_arch = "wasm32")]
#[must_use]
pub fn allocate(length: u32) -> u32 {
    if length as usize > MESSAGE_BYTES {
        return u32::MAX;
    }
    (&raw mut INPUT).cast::<u8>() as u32
}

/// Decode the event and return its reply address and length to the host.
///
/// # Safety
///
/// The guest must run single-threaded and the host must finish writing the
/// input before this call. No other invocation may touch the two buffers
/// until this call returns.
#[cfg(target_arch = "wasm32")]
#[must_use]
pub unsafe fn invoke<Implementation: Plugin>(address: u32, length: u32) -> u64 {
    let input = (&raw const INPUT).cast::<u8>();
    if address != input as u32 || length as usize > MESSAGE_BYTES {
        return 0;
    }
    // SAFETY: The validated range is within INPUT and the host has finished writing it.
    let request = unsafe { std::slice::from_raw_parts(input, length as usize) };
    let Some(reply) = dispatch::<Implementation>(request) else {
        return 0;
    };
    let output_address = &raw mut OUTPUT;
    // SAFETY: The exclusive borrow is limited to serialization after the handler returns.
    let output = unsafe { &mut *output_address };
    let Some(size) = encode(&reply, output) else {
        return 0;
    };
    ((output.as_ptr() as u64) << u32::BITS) | size as u64
}

#[cfg(test)]
mod tests;
