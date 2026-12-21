//! Decode the commands shared by Godot and the Unreal bridge.

use super::{
    asset::{Captions, PlaybackOptions},
    metadata::{TrackKind, TrackSelection},
};

use serde::{Deserialize, Deserializer};

/// Render presets accepted by the playback settings and the quality command.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(super) enum Quality {
    /// 640 × 360 output for smaller playback surfaces.
    Low,
    /// 1280 × 720 output used when no supported preset is requested.
    #[default]
    Normal,
    /// 1920 × 1080 output for larger playback surfaces.
    High,
}

impl Quality {
    /// Interpret the existing wire values; all other strings use normal quality.
    fn from_parameter(parameter: &str) -> Self {
        match parameter {
            "low" => Self::Low,
            "high" => Self::High,
            _ => Self::Normal,
        }
    }

    /// Return the output width in pixels. All presets have a 16:9 aspect ratio.
    pub(super) fn width(self) -> u16 {
        match self {
            Self::Low => 640,
            Self::Normal => 1280,
            Self::High => 1920,
        }
    }
}

impl<'deserialize> Deserialize<'deserialize> for Quality {
    /// Read a string setting and apply the quality command's fallback for unfamiliar names.
    fn deserialize<Reader: Deserializer<'deserialize>>(reader: Reader) -> Result<Self, Reader::Error> {
        String::deserialize(reader).map(|parameter| Self::from_parameter(&parameter))
    }
}

/// An adjustment to the current recording, without worker lifecycle operations.
pub(super) enum Adjustment {
    /// Change the video render dimensions.
    Quality(Quality),
    /// Pause playback or resume it from the current position.
    Pause(bool),
    /// Move to an absolute position in seconds.
    Seek(f64),
    /// Set output volume in percent.
    Volume(f64),
    /// Set the multiplier applied to normal playback speed.
    Speed(f64),
    /// Enable or disable repeating the recording when it ends.
    Repeat(bool),
    /// Restore the default for a track kind or select a specific track.
    SelectTrack {
        /// Which kind of track the decoder should change.
        kind: TrackKind,
        /// Track choice requested by the player.
        selection: TrackSelection,
    },
    /// Shift captions by the given seconds relative to the playhead.
    Delay(f64),
    /// Attach a resolved caption asset to the recording.
    AddCaptions(Captions),
    /// Use the larger caption text size.
    LargeCaptions(bool),
    /// Raise captions above the playback controls.
    RaiseCaptions(bool),
}

/// A validated wire command. Asset lookups and worker communication happen after parsing.
pub(super) enum Request<'parameter> {
    /// Load a recording using the parsed settings or the legacy asset-only defaults.
    Open(PlaybackOptions),
    /// Check that an asset is available for playback without loading it.
    Check(&'parameter str),
    /// Return playback progress and consume a pending warning.
    Status,
    /// Return cached tracks and chapters.
    Tracks,
    /// Close the decoder and release its native resources.
    Shutdown,
    /// Eject the current recording while keeping the decoder available.
    Stop,
    /// Change a setting on the current recording.
    Adjust(Adjustment),
    /// Resolve and attach the given managed caption asset.
    AddCaptions(&'parameter str),
}

impl<'parameter> Request<'parameter> {
    /// Decode a wire command and validate arguments that can be checked without the island index.
    ///
    /// # Errors
    /// Returns an error for an unknown command, invalid playback settings, nonfinite values or invalid track identifiers.
    pub(super) fn parse(command: &str, parameter: &'parameter str) -> Result<Self, String> {
        // Only the exact legacy affirmative value enables a switch.
        let enabled = parameter == "yes";

        let adjustment = match command {
            "open" => {
                return serde_json::from_str(parameter)
                    .map(Self::Open)
                    .map_err(|_| "Check the playback settings.".into());
            }

            "play" => return Ok(Self::Open(PlaybackOptions::for_asset(parameter))),
            "check" => return Ok(Self::Check(parameter)),
            "status" => return Ok(Self::Status),
            "tracks" => return Ok(Self::Tracks),
            "shutdown" => return Ok(Self::Shutdown),
            "stop" => return Ok(Self::Stop),
            "sidecar" => return Ok(Self::AddCaptions(parameter)),
            "quality" => Adjustment::Quality(Quality::from_parameter(parameter)),
            "pause" => Adjustment::Pause(enabled),
            "loop" => Adjustment::Repeat(enabled),
            "seek" => Adjustment::Seek(parse_number(parameter)?.max(0.)),
            "speed" => Adjustment::Speed(parse_number(parameter)?.clamp(0.25, 3.)),
            "volume" => Adjustment::Volume(parse_number(parameter)?.clamp(0., 100.)),
            "delay" => Adjustment::Delay(parse_number(parameter)?.clamp(-10., 10.)),

            "audio" => Adjustment::SelectTrack {
                kind: TrackKind::Audio,
                selection: parse_track(parameter)?,
            },

            "subtitle" => Adjustment::SelectTrack {
                kind: TrackKind::Subtitle,
                selection: parse_track(parameter)?,
            },

            "large" => Adjustment::LargeCaptions(enabled),
            "raise" => Adjustment::RaiseCaptions(enabled),
            _ => return Err("Unknown playback command.".into()),
        };

        Ok(Self::Adjust(adjustment))
    }
}

/// Parse a finite number supplied independently of the JSON playback settings.
///
/// # Errors
/// Returns an error when the parameter is malformed or nonfinite.
fn parse_number(parameter: &str) -> Result<f64, String> {
    parameter
        .parse::<f64>()
        .ok()
        .filter(|value| value.is_finite())
        .ok_or_else(|| "Invalid playback value.".into())
}

/// Parse an unsigned track identifier, including the zero sentinel for the source default.
///
/// # Errors
/// Returns an error for a malformed identifier or one outside the unsigned 32-bit range.
fn parse_track(parameter: &str) -> Result<TrackSelection, String> {
    parameter
        .parse::<u32>()
        .map(TrackSelection::from)
        .map_err(|_| "Choose a track in this recording.".into())
}
