//! Event payloads a guest can receive from Nooked.

use base64::{Engine, engine::general_purpose::STANDARD};
use std::{borrow::Cow, fmt};

/// The most file data Nooked sends with a preview request.
const FILE_SAMPLE_BYTES: usize = 8 * 1024;

/// The input to a plugin invocation.
#[derive(Debug)]
pub struct Input<'event, Command, Viewer> {
    /// The event and its event-specific data.
    pub event: Event<'event, Command, Viewer>,
    /// The language selected in Nooked, when supplied.
    pub locale: Option<Cow<'event, str>>,
    /// Aggregate system readings when the plugin has permission.
    pub metrics: Option<Metrics>,
}

/// Every event a ZIP plugin can receive under the current package API.
#[derive(Debug)]
pub enum Event<'event, Command, Viewer> {
    /// The plugin became active.
    Enabled,
    /// The player ran a declared command.
    Command(Command),
    /// The player explicitly opened a file with a declared viewer.
    FileOpen(FileOpen<'event, Viewer>),
    /// The player entered an area.
    AreaEntered(Area),
    /// The player interacted with an item.
    ItemUsed {
        /// Nooked's item kind, which may come from another plugin.
        kind: Cow<'event, str>,
    },
    /// A host tick, delivered about every two seconds when subscribed.
    Interval,
    /// Result of reading this plugin's approved loopback status path.
    LocalResponse {
        /// A UTF-8 JSON body up to 2048 bytes, or None when unavailable.
        body: Option<Cow<'event, str>>,
    },
    /// A completed walking drag, delivered when subscribed and permitted.
    WalkingPathDrawn(WalkingPath),
}

/// The kind of area the player entered.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Area {
    /// An indoor area.
    Indoor,
    /// An outdoor area.
    Outdoor,
}

/// Aggregate readings from the machine running Nooked.
///
/// A missing reading means the host could not measure it.
#[derive(Clone, Copy, Debug, Default, PartialEq, serde::Deserialize)]
pub struct Metrics {
    /// CPU utilization on a scale from 0 to 100.
    pub cpu_percent: Option<f64>,
    /// Total memory in bytes.
    pub memory_total_bytes: Option<f64>,
    /// Available memory in bytes.
    pub memory_available_bytes: Option<f64>,
    /// Total disk space in bytes.
    pub disk_total_bytes: Option<f64>,
    /// Available disk space in bytes.
    pub disk_available_bytes: Option<f64>,
}

/// A sampled offset in screen pixels from the start of a walking drag.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Point {
    /// Horizontal offset. Positive values point right.
    pub x: i32,
    /// Vertical offset. Positive values point down.
    pub y: i32,
}

/// The ordered pointer offsets of a completed walking drag.
#[derive(Debug, Eq, PartialEq)]
pub struct WalkingPath(pub(crate) Vec<Point>);

impl WalkingPath {
    /// Borrow all of the pointer offsets supplied by the host, up to 256.
    #[must_use]
    pub fn points(&self) -> &[Point] {
        &self.0
    }

    /// Return the first and last offsets when the path contains any points.
    #[must_use]
    pub fn endpoints(&self) -> Option<(Point, Point)> {
        Some((*self.0.first()?, *self.0.last()?))
    }
}

/// Metadata and a bounded byte sample of the file selected for preview.
#[derive(Debug)]
pub struct FileOpen<'event, Viewer> {
    /// The chosen manifest viewer.
    pub viewer: Viewer,
    /// Display name of the imported file.
    pub filename: Cow<'event, str>,
    /// Lowercase extension without a leading dot.
    pub extension: Cow<'event, str>,
    /// Total size of the imported file in bytes.
    pub size: u64,
    /// The base64 payload, kept encoded until the plugin asks for a prefix.
    pub(crate) encoded: Cow<'event, str>,
    /// Whether the host supplied only the beginning of the file.
    pub(crate) host_truncated: bool,
}

impl<Viewer> FileOpen<'_, Viewer> {
    /// Decode at most `limit` bytes from the file, up to the host's 8 KiB sample.
    ///
    /// Choose a short prefix when possible so the preview fits the per-event
    /// work limit. The returned flag records either host or local clipping.
    ///
    /// # Errors
    ///
    /// Returns [`FileSampleError`] when the selected prefix is invalid base64.
    pub fn sample_prefix(&self, limit: usize) -> Result<FileSample, FileSampleError> {
        let limit = limit.min(FILE_SAMPLE_BYTES);
        let end = self.encoded.len().min(limit.div_ceil(3) * 4);
        let prefix = self.encoded.get(..end).ok_or(FileSampleError::InvalidEncoding)?;
        let mut bytes = STANDARD.decode(prefix).map_err(|_| FileSampleError::InvalidEncoding)?;
        let truncated = self.host_truncated || end < self.encoded.len() || bytes.len() > limit;
        bytes.truncate(limit);
        Ok(FileSample { bytes, truncated })
    }
}

/// Decoded data from the start of the selected file.
#[derive(Debug, Eq, PartialEq)]
pub struct FileSample {
    /// The requested prefix.
    pub bytes: Vec<u8>,
    /// Whether the prefix omits bytes from the file's end.
    pub truncated: bool,
}

/// The host sample could not be decoded.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum FileSampleError {
    /// A requested block was not valid base64.
    InvalidEncoding,
}

impl fmt::Display for FileSampleError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        formatter.write_str("invalid base64 file sample")
    }
}

impl std::error::Error for FileSampleError {}
