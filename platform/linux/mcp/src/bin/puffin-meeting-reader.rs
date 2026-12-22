//! Decodes one meeting source already authorized by the Linux player.

#[path = "meeting_reader/copy.rs"]
mod copy;
#[path = "meeting_reader/decode.rs"]
mod decode;
#[path = "meeting_reader/process.rs"]
mod process;

use std::ffi::OsString;
use std::io::{self, Write};
use std::path::PathBuf;

use base64::Engine as _;
use base64::engine::general_purpose::STANDARD;
use serde::Deserialize;
use serde_json::{Map, Value, json};
use thiserror::Error;

use copy::{IslandCopy, SourceKind};

/// A meeting-source reply is an object augmented with source metadata by Godot.
type Reply = Map<String, Value>;

/// Failures sent back to the player without leaking private local paths.
#[derive(Debug, Error)]
enum ReaderError {
    /// The encoded command argument was missing or invalid.
    #[error("Could not read this island copy.")]
    InvalidRequest,
    /// File or process I/O failed.
    #[error("Could not read this island copy.")]
    Io(#[from] io::Error),
    /// A checked Linux system call failed.
    #[error("Could not read this island copy.")]
    Linux(#[from] rustix::io::Errno),
    /// The requested location was malformed.
    #[error("Invalid island copy.")]
    InvalidCopy,
    /// The copy was not a regular file with a single link.
    #[error("Choose a regular island copy.")]
    NotRegularCopy,
    /// The copy exceeded the limit for its format.
    #[error("This {} file exceeds the meeting reader limit of {} MiB.", .0.label(), .0.byte_limit() >> 20)]
    CopyTooLarge(SourceKind),
    /// Text decoding found an invalid UTF-8 sequence.
    #[error("Choose a UTF-8 text file.")]
    InvalidUtf8(#[from] std::str::Utf8Error),
    /// A text source contained a NUL byte.
    #[error("This file does not contain plain UTF-8 text.")]
    NotPlainText,
    /// The requested offset was beyond the last character.
    #[error("Offset exceeds the length of this text.")]
    OffsetOutOfBounds,
    /// A decoder program was missing from its fixed installation path.
    #[error("Install {0} on the Linux island to read this file.")]
    MissingProgram(&'static str),
    /// A read exhausted its shared wall-clock deadline.
    #[error("The meeting reader timed out. Try a smaller file.")]
    Timeout,
    /// The decoder exceeded its file-size allowance.
    #[error("This page or frame exceeds the reader limit.")]
    DecoderOutputTooLarge,
    /// The decoder returned a failure status.
    #[error("Could not decode this page or frame. Check the format and whether the file is protected.")]
    DecodeFailed,
    /// `pdfinfo` did not return a usable page count.
    #[error("Could not determine the PDF page count.")]
    MissingPageCount,
    /// The requested page was out of range.
    #[error("Choose a PDF page from 1 to {0}.")]
    PageOutOfBounds(u64),
    /// The requested timestamp reached or exceeded the video duration.
    #[error("Choose a timestamp below {0} seconds.")]
    TimestampOutOfBounds(f64),
    /// The JPEG output was incomplete or empty.
    #[error("Frame unavailable. Try an earlier timestamp or another page.")]
    InvalidFrame,
    /// The decoder produced a frame too large to fit the MCP reply.
    #[error("This frame exceeds the meeting image limit.")]
    FrameTooLarge,
}

/// File views named by the Godot source picker.
#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum WireView {
    /// Read Unicode text.
    Text,
    /// Render a still image.
    Image,
}

/// Ordered fields in the base64-encoded JSON array sent by the game.
#[derive(Deserialize)]
struct WireRequest(
    /// Absolute profile root.
    PathBuf,
    /// Asset ID from the authorized island item.
    String,
    /// Original filename stored in the item.
    String,
    /// Source content type from the item.
    SourceKind,
    /// Requested view for the source content.
    WireView,
    /// One-based page for PDF files.
    u64,
    /// Starting character for text output.
    usize,
    /// Time in seconds for a video frame.
    f64,
);

/// A PDF uses either text pagination or an image at the selected page.
#[derive(Clone, Copy)]
enum PdfView {
    /// Extract text starting at this character offset.
    Text(usize),
    /// Render a scaled JPEG of the page.
    Image,
}

/// Validated source selection with only the options needed for its view.
enum Selection {
    /// Read plain UTF-8 text at this character offset.
    Text(usize),
    /// Extract text or render one chosen PDF page.
    Pdf {
        /// One-based page checked against the document's page count.
        page: u64,
        /// What to return for the chosen page.
        view: PdfView,
    },
    /// Render one JPEG from a stored photo.
    Image,
    /// Render one frame at this finite, nonnegative offset in seconds.
    Video(f64),
}

impl Selection {
    /// Returns the source kind whose byte ceiling applies before decoding.
    const fn kind(&self) -> SourceKind {
        match self {
            Self::Text(_) => SourceKind::Text,
            Self::Pdf { .. } => SourceKind::Pdf,
            Self::Image => SourceKind::Image,
            Self::Video(_) => SourceKind::Video,
        }
    }
}

/// Decodes the sole argument and validates the source location and supported view.
///
/// # Errors
/// Returns a reader error if the argument is missing, malformed, or unsupported.
fn parse_request(mut arguments: impl Iterator<Item = OsString>) -> Result<(IslandCopy, Selection), ReaderError> {
    let encoded = arguments.next().ok_or(ReaderError::InvalidRequest)?;
    if arguments.next().is_some() {
        return Err(ReaderError::InvalidRequest);
    }
    let bytes = STANDARD
        .decode(encoded.as_encoded_bytes())
        .map_err(|_| ReaderError::InvalidRequest)?;
    let WireRequest(root, asset, filename, kind, view, page, offset, seconds) =
        serde_json::from_slice(&bytes).map_err(|_| ReaderError::InvalidRequest)?;
    let copy = IslandCopy::new(&root, asset, filename)?;
    let selection = match (kind, view) {
        (SourceKind::Text, WireView::Text) => Selection::Text(offset),
        (SourceKind::Pdf, WireView::Text) => Selection::Pdf {
            page,
            view: PdfView::Text(offset),
        },
        (SourceKind::Pdf, WireView::Image) => Selection::Pdf {
            page,
            view: PdfView::Image,
        },
        (SourceKind::Image, WireView::Image) => Selection::Image,
        (SourceKind::Video, WireView::Image) if seconds.is_finite() && (0.0..=86_400.0).contains(&seconds) => Selection::Video(seconds),
        _ => return Err(ReaderError::InvalidRequest),
    };
    Ok((copy, selection))
}

/// Reads one source and writes one JSON reply even when the source is unreadable.
///
/// # Errors
/// Returns an I/O error if the reply could not be written.
fn main() -> io::Result<()> {
    let result = process::apply_limits().and_then(|()| {
        let (copy, selection) = parse_request(std::env::args_os().skip(1))?;
        decode::read(copy.open(selection.kind())?, &selection)
    });
    let reply = match result {
        Ok(reply) => Value::Object(reply),
        Err(error) => json!({"error": error.to_string()}),
    };
    let mut output = io::stdout().lock();
    serde_json::to_writer(&mut output, &reply).map_err(io::Error::other)?;
    writeln!(output)
}
