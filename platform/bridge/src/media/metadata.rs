//! Typed decoder tracks and chapters exposed through the existing JSON fields.

use super::mpv::Decoder;
use serde::{Deserialize, Deserializer, Serialize};

use std::{
    ffi::{CStr, CString},
    num::NonZeroU32,
};

/// Track kinds that can be selected through the player.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub(super) enum TrackKind {
    /// Audio streams can use the decoder's automatic choice.
    Audio,
    /// Subtitle streams can be selected or disabled.
    #[serde(rename = "sub")]
    Subtitle,
}

impl TrackKind {
    /// Interpret the decoder's track kind. The video stream is selected by the decoder.
    fn from_decoder(kind: &str) -> Option<Self> {
        match kind {
            "audio" => Some(Self::Audio),
            "sub" => Some(Self::Subtitle),
            _ => None,
        }
    }

    /// Return the libmpv property that selects a track of this kind.
    pub(super) fn selection_property(self) -> &'static CStr {
        match self {
            Self::Audio => c"aid",
            Self::Subtitle => c"sid",
        }
    }

    /// Return the decoder's default audio selection or suspend subtitles.
    pub(super) fn default_selection(self) -> &'static str {
        match self {
            Self::Audio => "auto",
            Self::Subtitle => "no",
        }
    }
}

/// A user-selected track or the default behavior corresponding to wire value zero.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(super) enum TrackSelection {
    /// Use automatic audio selection or disable subtitles.
    #[default]
    SourceDefault,
    /// Select a specific positive decoder track identifier.
    Explicit(NonZeroU32),
}

impl From<u32> for TrackSelection {
    /// Interpret zero as the source default and any nonzero value as a track identifier.
    fn from(identifier: u32) -> Self {
        NonZeroU32::new(identifier).map_or(Self::SourceDefault, Self::Explicit)
    }
}

impl<'deserialize> Deserialize<'deserialize> for TrackSelection {
    /// Read the unsigned identifier used by the playback settings.
    fn deserialize<Reader: Deserializer<'deserialize>>(reader: Reader) -> Result<Self, Reader::Error> {
        u32::deserialize(reader).map(Self::from)
    }
}

/// One selectable audio or subtitle track in a managed recording.
#[derive(Serialize)]
pub(super) struct Track {
    /// Kind of stream to which the identifier belongs.
    pub(super) kind: TrackKind,
    /// Decoder-provided track identifier returned on the wire as `id`.
    #[serde(rename = "id")]
    pub(super) identifier: i64,
    /// Language tag supplied by the recording.
    language: String,
    /// Decoder-supplied title for the track.
    title: String,
    /// Decoder-reported codec name.
    codec: String,
    /// Whether this track was attached from an external file.
    external: bool,
    /// Audio channel description where available.
    channels: String,
    /// Managed asset identifier for an attached caption track.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub(super) asset: Option<String>,
}

impl Track {
    /// Read a selectable track from an indexed decoder row, skipping unknown kinds and rows without identifiers.
    fn read(decoder: &Decoder, index: i64) -> Option<Self> {
        let property = |field| CString::new(format!("track-list/{index}/{field}")).ok();
        let kind = TrackKind::from_decoder(&decoder.text(&property("type")?))?;
        let identifier = decoder.integer(&property("id")?)?;

        Some(Self {
            kind,
            identifier,
            language: decoder.text(&property("lang")?),
            title: decoder.text(&property("title")?),
            codec: decoder.text(&property("codec")?),
            external: decoder.flag(&property("external")?),
            channels: decoder.text(&property("demux-channels")?),
            asset: None,
        })
    }
}

/// A chapter marker on the recording's timeline.
#[derive(Serialize)]
struct Chapter {
    /// Start of the chapter in seconds from the beginning of the recording.
    time: f64,
    /// Display label stored in the recording's chapter metadata.
    title: String,
}

impl Chapter {
    /// Read a chapter's position in seconds and its display title.
    fn read(decoder: &Decoder, index: i64) -> Option<Self> {
        let time = CString::new(format!("chapter-list/{index}/time")).ok()?;
        let title = CString::new(format!("chapter-list/{index}/title")).ok()?;

        Some(Self {
            time: decoder.number(&time),
            title: decoder.text(&title),
        })
    }
}

/// Metadata cached separately from playback progress to keep status polling small.
#[derive(Serialize)]
pub(super) struct RecordingMetadata {
    /// Selectable tracks, including attached captions.
    pub(super) tracks: Vec<Track>,
    /// Chapter markers in the order returned by the decoder.
    chapters: Vec<Chapter>,
    /// Display title from the recording's metadata.
    title: String,
    /// Artist label from the recording's metadata.
    artist: String,
    /// Album title from the recording's metadata.
    album: String,
}

impl RecordingMetadata {
    /// Query a bounded set of chapters and tracks after loading or adding a caption file.
    pub(super) fn read(decoder: &Decoder) -> Self {
        let track_count = decoder.integer(c"track-list/count").unwrap_or_default().clamp(0, 128);
        let chapter_count = decoder.integer(c"chapter-list/count").unwrap_or_default().clamp(0, 256);

        Self {
            tracks: (0..track_count).filter_map(|index| Track::read(decoder, index)).collect(),
            chapters: (0..chapter_count).filter_map(|index| Chapter::read(decoder, index)).collect(),
            title: decoder.text(c"metadata/title"),
            artist: decoder.text(c"metadata/artist"),
            album: decoder.text(c"metadata/album"),
        }
    }
}
