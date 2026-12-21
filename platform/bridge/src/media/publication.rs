//! Playback state and buffers shared between the game and the decoder thread.

use serde::Serialize;
use serde_json::{Value, json};
use std::sync::{Mutex, MutexGuard};

/// Identifies which open or stop request owns a decoder update.
#[derive(Clone, Copy, Default, PartialEq, Eq)]
pub(super) struct Generation(u64);

/// Playback status serialized with the discriminator expected by game clients.
#[derive(Default, Serialize)]
#[serde(tag = "state", rename_all = "lowercase")]
pub(super) enum PlaybackStatus {
    /// No recording is in the player.
    #[default]
    Idle,
    /// The current recording is waiting for the decoder to finish loading it.
    Loading,
    /// Live progress for a successfully loaded recording.
    Ready(Progress),
    /// Playback stopped because the recording or decoder failed.
    Error {
        /// Display message sent to the game.
        error: String,
    },
}

/// Snapshot of a loaded recording. Time and caption delay are in seconds, size in pixels and volume in percent.
#[derive(Serialize)]
#[expect(
    clippy::struct_excessive_bools,
    reason = "The legacy status response has flat, independently observed decoder flags."
)]
pub(super) struct Progress {
    /// Playhead position in seconds.
    pub(super) position: f64,
    /// Recording duration in seconds.
    pub(super) duration: f64,
    /// Current volume in percent.
    pub(super) volume: f64,
    /// Whether the decoder is paused.
    pub(super) paused: bool,
    /// Whether playback reached the end of the recording.
    pub(super) ended: bool,
    /// Playback speed relative to the recording's original rate.
    pub(super) speed: f64,
    /// Width of the source video in pixels.
    pub(super) width: f64,
    /// Height of the source video in pixels.
    pub(super) height: f64,
    /// Whether this source supports moving the playhead.
    pub(super) seekable: bool,
    /// Whether a seek is still in progress.
    pub(super) seeking: bool,
    /// Whether the decoder has an eligible video stream.
    pub(super) video: bool,
    /// Metadata revision for the player's track and chapter cache.
    pub(super) revision: u64,
    /// Current audio track identifier, or zero if unavailable.
    pub(super) audio: i64,
    /// Current subtitle track identifier, or zero if subtitles are off.
    pub(super) subtitle: u32,
    /// Caption delay relative to the recording in seconds.
    pub(super) delay: f64,
    /// Managed asset identifier of the selected external subtitle file, if any.
    pub(super) sidecar: String,
}

/// Latest state for the active generation and the reusable decoder output buffer.
#[derive(Default)]
pub(super) struct Published {
    /// Most recent open or stop request.
    generation: Generation,
    /// Last playback state offered to the game.
    pub(super) status: PlaybackStatus,
    /// Serialized track and chapter cache for the current recording.
    pub(super) metadata: Value,
    /// Latest unclaimed video frame.
    pub(super) pixels: Option<Vec<u32>>,
    /// Reusable frame storage returned by a reader or replaced publication.
    pub(super) spare: Vec<u32>,
    /// Message consumed on the next explicit status request.
    pub(super) warning: Option<String>,
}

/// Coordinates playback updates with the game thread across recording changes.
#[derive(Default)]
pub(super) struct Shared(Mutex<Published>);

impl Shared {
    /// Access the current publication. If a producer panicked while updating it, report the interruption and clear its data.
    pub(super) fn lock(&self) -> MutexGuard<'_, Published> {
        match self.0.lock() {
            Ok(publication) => publication,

            Err(poisoned) => {

                let mut publication = poisoned.into_inner();

                publication.status = PlaybackStatus::Error {
                    error: "Playback was interrupted. Try opening the recording again.".into(),
                };

                publication.metadata = Value::Null;
                publication.pixels = None;
                publication.warning = None;
                self.0.clear_poison();
                publication

            }
        }
    }

    /// Begin an open or stop request, invalidating results from the previous generation.
    pub(super) fn begin(&self, status: PlaybackStatus) -> Generation {
        let mut publication = self.lock();

        publication.generation.0 = publication.generation.0.wrapping_add(1);
        publication.status = status;
        publication.metadata = Value::Null;
        publication.warning = None;

        if let Some(frame) = publication.pixels.take() {
            publication.spare = frame;
        }

        publication.generation
    }

    /// Check whether a queued command still belongs to the active recording or stop request.
    pub(super) fn is_current(&self, generation: Generation) -> bool {
        self.lock().generation == generation
    }

    /// Publish a decoder result only if the originating request remains active.
    pub(super) fn update(&self, generation: Generation, publish: impl FnOnce(&mut Published)) {
        let mut publication = self.lock();

        if publication.generation == generation {
            publish(&mut publication);
        }
    }

    /// Return playback status. Explicit status polling also consumes the pending one-time warning.
    pub(super) fn snapshot(&self, consume_warning: bool) -> Value {
        let mut publication = self.lock();
        let mut reply = json!(publication.status);

        if consume_warning && let Some(warning) = publication.warning.take() {
            reply["warning"] = json!(warning);
        }

        reply
    }

    /// Report that the decoder thread failed, leaving an already-stopped player idle.
    pub(super) fn fail_worker(&self, error: String) {
        let mut publication = self.lock();

        if matches!(publication.status, PlaybackStatus::Loading | PlaybackStatus::Ready(_)) {

            publication.status = PlaybackStatus::Error { error };
            publication.pixels = None;

        }
    }
}
