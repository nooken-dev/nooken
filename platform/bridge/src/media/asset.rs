//! Managed recordings, caption files and their saved playback settings.

use super::{command::Quality, metadata::TrackSelection};
use crate::files;
use serde::Deserialize;
use std::{fs::File, io::Read, path::Path};

/// Maximum caption file size in bytes, including text read for validation.
const CAPTION_LIMIT: u64 = 4 * 1024 * 1024;

/// Playback settings accepted from a stored record or an `open` request.
#[derive(Deserialize, Default)]
#[serde(default)]
#[expect(
    clippy::struct_excessive_bools,
    reason = "The wire contract carries independent playback and caption switches as booleans."
)]
pub(super) struct PlaybackOptions {
    /// Identifier of the island asset to play.
    pub(super) asset: String,
    /// Route audio away from a physical device when creating the decoder.
    pub(super) silent: bool,
    /// Keep output paused when the initial settings have been applied.
    pub(super) paused: bool,
    /// Repeat the same recording at the end of playback.
    pub(super) repeat: bool,
    /// Optional playback-rate multiplier.
    pub(super) speed: Option<f64>,
    /// Optional output volume in percent.
    pub(super) volume: Option<f64>,
    /// Saved starting position in seconds.
    pub(super) resume: f64,
    /// Output resolution preset for video.
    pub(super) quality: Quality,
    /// Audio track to select when playback starts.
    pub(super) audio: TrackSelection,
    /// Embedded subtitle track to select when playback starts.
    pub(super) subtitle: TrackSelection,
    /// Caption offset relative to the recording in seconds.
    pub(super) delay: f64,
    /// Identifier of a saved external caption asset, or empty for embedded captions.
    pub(super) sidecar: String,
    /// Increase the caption text size.
    pub(super) large_text: bool,
    /// Raise captions above the playback controls.
    pub(super) raise_text: bool,
}

impl PlaybackOptions {
    /// Select a managed asset using the default playback settings.
    pub(super) fn for_asset(asset: &str) -> Self {
        Self {
            asset: asset.into(),
            ..Self::default()
        }
    }
}

/// A managed caption file whose extension and indexed size are supported.
pub(super) struct Captions {
    /// Managed island asset identifier retained when the track is attached.
    pub(super) asset: String,
    /// Full local file path to pass to the decoder.
    pub(super) path: String,
    /// Sanitized filename to use as the track title.
    pub(super) title: String,
}

impl Captions {
    /// Resolve a managed asset and choose a bounded, display-safe track title.
    ///
    /// # Errors
    /// Returns an error for a missing asset or path, an unsupported caption extension or an oversized file.
    pub(super) fn open(root: &Path, asset: &str) -> Result<Self, String> {
        let metadata = files::info(root, asset)?;
        let title = metadata["filename"].as_str().ok_or("Choose a caption file.")?;
        let extension = title.rsplit('.').next().unwrap_or_default().to_ascii_lowercase();

        if !matches!(extension.as_str(), "srt" | "vtt") || metadata["bytes"].as_u64().unwrap_or_default() > CAPTION_LIMIT {
            return Err("Choose a UTF-8 SRT or WebVTT file up to 4 MB.".into());
        }

        Ok(Self {
            asset: asset.into(),
            title: clean_label(title),
            path: metadata["path"].as_str().ok_or("Missing caption file.")?.into(),
        })
    }

    /// Check the current contents before handing the file to the decoder.
    ///
    /// # Errors
    /// Returns an error if the file cannot be read as bounded UTF-8 text, contains a NUL or lacks a timed cue.
    pub(super) fn validate(&self) -> Result<(), String> {
        let mut text = String::new();

        File::open(&self.path)
            .and_then(|file| file.take(CAPTION_LIMIT + 1).read_to_string(&mut text))
            .map_err(|_| "Could not read captions. Use UTF-8 SRT or WebVTT.")?;

        let first_cue = text.trim_start_matches('\u{feff}').trim_start();

        if u64::try_from(text.len()).map_or(true, |length| length > CAPTION_LIMIT)
            || text.contains('\0')
            || !(first_cue.starts_with("WEBVTT") || first_cue.starts_with(|character: char| character.is_ascii_digit()))
            || !first_cue.lines().take(128).any(|line| line.contains("-->") && line.contains(':'))
        {
            return Err("No timed captions found. Choose SRT or WebVTT.".into());
        }

        Ok(())
    }
}

/// Managed recording kind, determined by the island file index.
#[derive(Clone, Copy)]
pub(super) enum RecordingKind {
    /// Audio recording that should not paint video frames.
    Disc,
    /// Recording eligible to produce video frames.
    Tape,
}

impl RecordingKind {
    /// Parse the kinds the file index makes available for playback.
    fn from_asset_kind(kind: Option<&str>) -> Option<Self> {
        match kind {
            Some("disc") => Some(Self::Disc),
            Some("tape") => Some(Self::Tape),
            _ => None,
        }
    }

    /// Report whether the decoder should look for a video stream.
    pub(super) fn allows_video(self) -> bool {
        matches!(self, Self::Tape)
    }
}

/// A playable managed recording and its initial settings.
pub(super) struct Recording {
    /// Full path to the managed media file.
    pub(super) path: String,
    /// Kind indexed by the island's file store.
    pub(super) kind: RecordingKind,
    /// Playback settings to apply once the decoder loads the file.
    pub(super) options: PlaybackOptions,
    /// Saved caption file if the indexed asset was available.
    pub(super) captions: Option<Captions>,
}

impl Recording {
    /// Resolve the recording and look up any saved caption asset for a tape.
    /// The session warns about unavailable saved captions when the recording becomes playable.
    ///
    /// # Errors
    /// Returns an error when the asset is missing, is neither a disc nor a tape, or has no local path.
    pub(super) fn open(root: &Path, options: PlaybackOptions) -> Result<Self, String> {
        let metadata = files::info(root, &options.asset)?;
        let kind = RecordingKind::from_asset_kind(metadata["kind"].as_str()).ok_or("Use a record or tape.")?;
        let path = metadata["path"].as_str().ok_or("Missing recording.")?.to_owned();

        let captions = if kind.allows_video() && !options.sidecar.is_empty() {
            Captions::open(root, &options.sidecar).ok()
        } else {
            None
        };

        Ok(Self {
            path,
            kind,
            options,
            captions,
        })
    }
}

/// Bound metadata labels to 96 characters and collapse whitespace and control characters.
pub(super) fn clean_label(label: &str) -> String {
    label
        .chars()
        .map(|character| match character {
            '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}' => ' ',
            _ if character.is_control() => ' ',
            _ => character,
        })
        .take(96)
        .collect::<String>()
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}
