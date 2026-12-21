//! Decoder thread lifecycle and recording-specific playback behavior.

use super::{
    asset::{Captions, PlaybackOptions, Recording},
    command::Adjustment,
    metadata::{RecordingMetadata, Track, TrackKind, TrackSelection},
    mpv::{Decoder, Notice, PlaylistEntry},
    publication::{Generation, PlaybackStatus, Progress, Shared},
};

use serde_json::json;

use std::{
    num::NonZeroU32,
    sync::mpsc::Receiver,
    time::{Duration, Instant},
};

/// User-facing error for a recording the decoder could not load.
const UNREADABLE: &str = "Can't play this recording. Check its format or try another copy.";

/// An action addressed to the recording generation that sent it.
pub(super) enum RecordingCommand {
    /// Load a resolved recording. The other actions do not carry its full settings.
    Open(Box<Recording>),
    /// Eject the current recording and wait for another command.
    Stop,
    /// Change a live or loading recording's playback settings.
    Adjust(Adjustment),
}

/// Messages sent to a decoder thread. Shutdown has no recording generation.
pub(super) enum WorkerMessage {
    /// Execute a recording command if its generation remains current.
    Recording(Generation, RecordingCommand),
    /// End the decoder thread independently of the current generation.
    Shutdown,
}

/// Native load progress. The most recent start event is only needed while loading.
enum LoadPhase {
    /// Waiting for libmpv to finish opening the current recording.
    Loading {
        /// Entry reported by the last native start event, if one has arrived.
        started: Option<PlaylistEntry>,
    },
    /// The recording has loaded and its initial settings have taken effect.
    Ready,
}

/// A caption attachment retains its asset identity even when display titles collide.
struct AttachedCaptions {
    /// Identifier used to distinguish files with identical display titles.
    asset: String,
    /// Track identifier assigned by the decoder.
    identifier: NonZeroU32,
}

/// One recording accepted into the native playlist, possibly still loading.
struct Session {
    /// Request that owns this recording and all published results.
    generation: Generation,
    /// Playlist entry returned after accepting this file.
    entry: PlaylistEntry,
    /// Whether the decoder is still loading or can accept live settings.
    phase: LoadPhase,
    /// Initial settings, updated if a command arrives before playback begins.
    options: PlaybackOptions,
    /// Saved or requested captions to attach once the decoder is ready.
    pending_captions: Option<Captions>,
    /// External caption files already registered with the decoder.
    attached: Vec<AttachedCaptions>,
    /// Cached tracks used to check explicit selections.
    tracks: Vec<Track>,
    /// Whether this tape is eligible to render and, after loading, has a video stream.
    video: bool,
    /// Whether the current video frame must be rendered again.
    dirty: bool,
    /// Whether to publish the next status ahead of the regular interval.
    send_status: bool,
    /// Tracks and chapters revision sent with status updates.
    revision: u64,
    /// Scheduled repaint for a paused caption change.
    redraw: Option<Instant>,
}

impl Session {
    /// Pause output and load a recording. Settings are applied after the matching native load event.
    ///
    /// # Errors
    /// Returns an error if libmpv cannot pause, open the recording, or identify the playlist entry.
    fn load(decoder: &Decoder, generation: Generation, recording: Recording) -> Result<Self, String> {
        let Recording {
            path,
            options,
            captions,
            kind,
        } = recording;

        decoder.property(c"pause", "yes")?;

        let entry = decoder.load(&path)?.ok_or(UNREADABLE)?;

        Ok(Self {
            generation,
            entry,
            phase: LoadPhase::Loading { started: None },
            options,
            pending_captions: captions,
            attached: Vec::new(),
            tracks: Vec::new(),
            video: kind.allows_video(),
            dirty: false,
            send_status: false,
            revision: 0,
            redraw: None,
        })
    }

    /// Indicate whether initial playback settings have been applied to the decoder.
    fn ready(&self) -> bool {
        matches!(self.phase, LoadPhase::Ready)
    }

    /// Refresh track and chapter metadata. Annotate attached captions with the corresponding island asset.
    fn refresh(&mut self, decoder: &Decoder, shared: &Shared) {
        let mut metadata = RecordingMetadata::read(decoder);

        for track in &mut metadata.tracks {
            if track.kind == TrackKind::Subtitle
                && let Some(captions) = self
                    .attached
                    .iter()
                    .find(|captions| i64::from(captions.identifier.get()) == track.identifier)
            {
                track.asset = Some(captions.asset.clone());
            }
        }

        let wire_metadata = json!(metadata);

        self.tracks = metadata.tracks;
        self.revision += 1;
        shared.update(self.generation, |publication| publication.metadata = wire_metadata);
        self.send_status = true;
    }

    /// Select an available track of the requested kind or restore the kind's source default.
    ///
    /// # Errors
    /// Returns an error if an explicit track is absent or the decoder rejects the change.
    fn select(&self, decoder: &Decoder, kind: TrackKind, selection: TrackSelection) -> Result<(), String> {
        match selection {
            TrackSelection::SourceDefault => decoder.property(kind.selection_property(), kind.default_selection()),

            TrackSelection::Explicit(identifier) => {

                if !self
                    .tracks
                    .iter()
                    .any(|track| track.kind == kind && track.identifier == i64::from(identifier.get()))
                {
                    return Err("That track is not in this recording.".into());
                }

                decoder.property(kind.selection_property(), &identifier.to_string())

            }
        }
    }

    /// Refresh the paused sample after a caption change so the decoder paints the current cue.
    ///
    /// # Errors
    /// Returns an error if seeking to the current sample fails.
    fn redraw_captions(&self, decoder: &Decoder) -> Result<(), String> {
        if self.video && decoder.flag(c"pause") && decoder.flag(c"seekable") && !decoder.flag(c"eof-reached") && !decoder.flag(c"seeking") {
            decoder.seek(decoder.number(c"time-pos").max(0.))?;
        }

        Ok(())
    }

    /// Select an existing external caption track or validate, attach and select a new one.
    ///
    /// # Errors
    /// Returns an error when the recording has no video, the attachment limit is reached, the file is invalid or libmpv rejects it.
    fn attach(&mut self, decoder: &Decoder, shared: &Shared, captions: Captions) -> Result<(), String> {
        if !self.video {
            return Err("Load a video before choosing captions.".into());
        }

        if let Some(attached) = self.attached.iter().find(|attached| attached.asset == captions.asset) {
            return self.select(decoder, TrackKind::Subtitle, TrackSelection::Explicit(attached.identifier));
        }

        if self.attached.len() >= 16 {
            return Err("Reopen this tape before adding more caption files.".into());
        }

        captions.validate()?;
        decoder.attach_captions(&captions.path, &captions.title)?;

        let identifier = decoder
            .integer(c"current-tracks/sub/id")
            .and_then(|identifier| u32::try_from(identifier).ok())
            .and_then(NonZeroU32::new)
            .filter(|_| decoder.flag(c"current-tracks/sub/external"))
            .ok_or("Unable to display these captions.")?;

        self.attached.push(AttachedCaptions {
            asset: captions.asset,
            identifier,
        });

        self.refresh(decoder, shared);
        Ok(())
    }

    /// Apply saved settings before playback starts, falling back from unavailable saved tracks.
    ///
    /// # Errors
    /// Returns an error if libmpv rejects a required setting or the initial seek. Missing saved captions produce a warning.
    fn loaded(&mut self, decoder: &Decoder, shared: &Shared) -> Result<(), String> {
        self.refresh(decoder, shared);
        self.video = self.video && decoder.integer(c"current-tracks/video/id").is_some();
        decoder.property(c"volume", &self.options.volume.unwrap_or(54.).clamp(0., 100.).to_string())?;
        decoder.property(c"speed", &self.options.speed.unwrap_or(1.).clamp(0.25, 3.).to_string())?;
        decoder.property(c"loop-file", if self.options.repeat { "inf" } else { "no" })?;
        self.select(decoder, TrackKind::Audio, self.options.audio)
            .or_else(|_| self.select(decoder, TrackKind::Audio, TrackSelection::SourceDefault))?;
        self.select(decoder, TrackKind::Subtitle, self.options.subtitle)
            .or_else(|_| self.select(decoder, TrackKind::Subtitle, TrackSelection::SourceDefault))?;
        decoder.property(c"sub-delay", &self.options.delay.clamp(-10., 10.).to_string())?;
        decoder.property(c"sub-scale", if self.options.large_text { "1.32" } else { "1" })?;
        decoder.property(c"sub-pos", if self.options.raise_text { "82" } else { "100" })?;

        if let Some(captions) = self.pending_captions.take() {
            if let Err(warning) = self.attach(decoder, shared, captions) {
                shared.update(self.generation, |publication| publication.warning = Some(warning));
            }
        } else if !self.options.sidecar.is_empty() {
            shared.update(self.generation, |publication| {
                publication.warning = Some("Saved captions are unavailable.".into());
            });
        }

        let offset = self.options.resume;

        if offset > 0. && offset < decoder.number(c"duration") - 0.05 && decoder.flag(c"seekable") {
            decoder.seek(offset)?;
        }

        decoder.property(c"pause", if self.options.paused { "yes" } else { "no" })?;
        self.phase = LoadPhase::Ready;
        self.dirty = true;
        Ok(())
    }

    /// Read the current playhead, tracks and video state without querying full metadata.
    fn progress(&self, decoder: &Decoder) -> Progress {
        let subtitle = decoder
            .integer(c"current-tracks/sub/id")
            .and_then(|identifier| u32::try_from(identifier).ok())
            .unwrap_or_default();
        let sidecar = self
            .attached
            .iter()
            .find(|captions| captions.identifier.get() == subtitle)
            .map(|captions| captions.asset.clone());

        Progress {
            position: decoder.number(c"time-pos"),
            duration: decoder.number(c"duration"),
            volume: decoder.number(c"volume"),
            paused: decoder.flag(c"pause"),
            ended: decoder.flag(c"eof-reached"),
            speed: decoder.number(c"speed"),
            width: decoder.number(c"width"),
            height: decoder.number(c"height"),
            seekable: decoder.flag(c"seekable"),
            seeking: decoder.flag(c"seeking"),
            video: self.video,
            revision: self.revision,
            audio: decoder.integer(c"current-tracks/audio/id").unwrap_or_default(),
            subtitle,
            delay: decoder.number(c"sub-delay"),
            sidecar: sidecar.unwrap_or_default(),
        }
    }

    /// Update a recording's settings. An adjustment received during loading is applied before the first sample.
    ///
    /// # Errors
    /// Returns an error if the loaded decoder rejects the adjustment or the requested track or caption is unavailable.
    fn apply(&mut self, decoder: &Decoder, shared: &Shared, adjustment: Adjustment) -> Result<(), String> {
        self.send_status = true;

        match adjustment {
            Adjustment::Pause(paused) => {

                self.options.paused = paused;

                if self.ready() {
                    decoder.property(c"pause", if paused { "yes" } else { "no" })?;
                }

            }

            Adjustment::Seek(position) => {

                // A user seek already re-renders text at the new position.
                self.redraw = None;
                self.options.resume = position;

                if self.ready() {
                    decoder.seek(position)?;
                }

            }

            Adjustment::Volume(volume) => {

                self.options.volume = Some(volume);

                if self.ready() {
                    decoder.property(c"volume", &volume.to_string())?;
                }

            }

            Adjustment::Speed(speed) => {

                self.options.speed = Some(speed);

                if self.ready() {
                    decoder.property(c"speed", &speed.to_string())?;
                }

            }

            Adjustment::Repeat(repeat) => {

                self.options.repeat = repeat;

                if self.ready() {
                    decoder.property(c"loop-file", if repeat { "inf" } else { "no" })?;
                }

            }

            Adjustment::LargeCaptions(large) => {

                self.options.large_text = large;

                if self.ready() {
                    decoder.property(c"sub-scale", if large { "1.32" } else { "1" })?;
                }

            }

            Adjustment::RaiseCaptions(raised) => {

                self.options.raise_text = raised;

                if self.ready() {
                    decoder.property(c"sub-pos", if raised { "82" } else { "100" })?;
                }

            }

            Adjustment::Delay(delay) => {

                self.options.delay = delay;

                if self.ready() {

                    decoder.property(c"sub-delay", &delay.to_string())?;
                    self.schedule_caption_redraw();

                }

            }

            Adjustment::SelectTrack { kind, selection } => {

                match kind {
                    TrackKind::Audio => self.options.audio = selection,

                    TrackKind::Subtitle => {

                        self.options.subtitle = selection;
                        self.pending_captions = None;
                        self.options.sidecar.clear();

                    }
                }

                if self.ready() {

                    self.select(decoder, kind, selection)?;

                    if kind == TrackKind::Subtitle {
                        self.schedule_caption_redraw();
                    }

                }

            }

            Adjustment::AddCaptions(captions) => {
                if self.ready() {

                    self.attach(decoder, shared, captions)?;
                    self.schedule_caption_redraw();

                } else {
                    self.pending_captions = Some(captions);
                }
            }

            Adjustment::Quality(quality) => {
                if self.options.quality != quality {

                    self.options.quality = quality;
                    self.dirty = true;

                }
            }
        }

        Ok(())
    }

    /// Schedule a paused-frame refresh after libmpv processes pending caption changes.
    fn schedule_caption_redraw(&mut self) {
        self.redraw = Some(Instant::now() + Duration::from_millis(105));
    }

    /// Process a decoder notice, ignoring load completions from other playlist entries.
    ///
    /// # Errors
    /// Returns an error if the current recording could not be opened, redirected to a playlist, or failed during setup.
    fn event(&mut self, decoder: &Decoder, shared: &Shared, notice: Notice) -> Result<(), String> {
        match notice {
            Notice::Start(entry) => {
                if let LoadPhase::Loading { started } = &mut self.phase {
                    *started = Some(entry);
                }
            }

            Notice::End { entry, reason } if entry == self.entry && reason.rejected_recording() => return Err(UNREADABLE.into()),

            Notice::Loaded if matches!(self.phase, LoadPhase::Loading { started: Some(entry) } if entry == self.entry) => {
                self.loaded(decoder, shared)?;
            }

            Notice::Restart if self.ready() => self.send_status = true,
            Notice::End { .. } | Notice::Loaded | Notice::Restart | Notice::Shutdown | Notice::Other => {}
        }

        Ok(())
    }

    /// Publish a fresh frame when needed and send progress at the regular interval or after a change.
    ///
    /// # Errors
    /// Returns an error if the decoder cannot render a requested video frame.
    fn publish(&mut self, decoder: &Decoder, shared: &Shared, last_status: &mut Instant) -> Result<(), String> {
        if self.redraw.is_some_and(|deadline| Instant::now() >= deadline) {

            self.redraw = None;

            if let Err(warning) = self.redraw_captions(decoder) {
                shared.update(self.generation, |publication| publication.warning = Some(warning));
            }

        }

        let repaint = decoder.changed() || self.dirty;

        if !self.ready() {
            return Ok(());
        }

        if self.video && repaint {

            self.dirty = false;

            let mut buffer = std::mem::take(&mut shared.lock().spare);

            decoder.frame(&mut buffer, self.options.quality)?;

            shared.update(self.generation, |publication| {
                if let Some(previous) = publication.pixels.replace(buffer) {
                    publication.spare = previous;
                }
            });

        }

        if self.send_status || last_status.elapsed() >= Duration::from_millis(62) {

            let progress = self.progress(decoder);

            shared.update(self.generation, |publication| publication.status = PlaybackStatus::Ready(progress));
            *last_status = Instant::now();
            self.send_status = false;

        }

        Ok(())
    }

    /// Choose the decoder polling interval in seconds based on the cadence of moving video.
    fn poll_interval(&self) -> f64 {
        if self.ready() && self.video && !self.options.paused {
            0.003
        } else {
            0.013
        }
    }
}

/// Stop a failed recording and report its error only to the generation that opened it.
fn fail_recording(decoder: &Decoder, shared: &Shared, generation: Generation, error: String) {
    // The decoder can already be stopping after a native failure.
    let _ = decoder.stop();

    shared.update(generation, |publication| {

        publication.pixels = None;
        publication.status = PlaybackStatus::Error { error };

    });
}

/// Run the decoder while it owns at least one sender. Ejected recordings leave the decoder warm.
///
/// # Errors
/// Returns a terminal error if libmpv cannot initialize or render. Recording-specific failures are published to the game.
pub(super) fn decode(shared: &Shared, requests: &Receiver<WorkerMessage>, silent: bool) -> Result<(), String> {
    let decoder = Decoder::new(silent)?;
    let mut active: Option<Session> = None;
    let mut last_status = Instant::now();

    loop {

        let first = if active.is_none() {

            let Ok(message) = requests.recv() else { return Ok(()) };

            Some(message)

        } else {
            None
        };

        for message in first.into_iter().chain(requests.try_iter()) {

            let WorkerMessage::Recording(generation, command) = message else {
                return Ok(());
            };

            if !shared.is_current(generation) {
                continue;
            }

            match command {
                RecordingCommand::Stop => {

                    active = None;

                    // A stopped player has no recording that can surface a warning.
                    let _ = decoder.stop();

                }

                RecordingCommand::Open(recording) => {
                    active = match Session::load(&decoder, generation, *recording) {
                        Ok(session) => Some(session),

                        Err(error) => {

                            fail_recording(&decoder, shared, generation, error);
                            None

                        }
                    };
                }

                RecordingCommand::Adjust(adjustment) => {
                    if let Some(session) = active.as_mut().filter(|session| session.generation == generation)
                        && let Err(warning) = session.apply(&decoder, shared, adjustment)
                    {
                        shared.update(generation, |publication| publication.warning = Some(warning));
                    }
                }
            }

        }

        let Some(session) = active.as_mut() else { continue };
        let notice = decoder.poll(session.poll_interval());

        if matches!(notice, Notice::Shutdown) {
            return Ok(());
        }

        if let Err(error) = session.event(&decoder, shared, notice) {

            fail_recording(&decoder, shared, session.generation, error);
            active = None;
            continue;

        }

        session.publish(&decoder, shared, &mut last_status)?;

    }
}
