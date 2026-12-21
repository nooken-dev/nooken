//! One local player feeds the TV, cinema and floating window. The worker owns
//! libmpv. A generation number ties every status and pixel buffer to exactly
//! one recording, including quick changes made while a file is still loading.

mod asset;
mod command;
mod metadata;
mod mpv;
mod publication;
mod session;
#[cfg(test)]
mod tests;

use asset::{Captions, PlaybackOptions, Recording};
use command::{Adjustment, Request};
use publication::{Generation, PlaybackStatus, Shared};
use serde_json::{Value, json};
use session::{RecordingCommand, WorkerMessage};

use std::{
    path::Path,
    sync::{
        Arc,
        mpsc::{self, Sender},
    },
    thread::{self, JoinHandle},
};

/// Decoder thread and the command channel it receives from the game.
struct Worker {
    /// Commands for this decoder thread.
    requests: Sender<WorkerMessage>,
    /// Releases the decoder synchronously when the player shuts down.
    thread: JoinHandle<()>,
    /// Whether this decoder was initialized without an audio device.
    silent: bool,
}

impl Worker {
    /// Start a decoder thread that reports initialization and terminal rendering failures to the game.
    ///
    /// # Errors
    /// Returns an error if the operating system cannot create a thread.
    fn spawn(shared: &Arc<Shared>, silent: bool) -> Result<Self, String> {
        let (requests, receiver) = mpsc::channel();
        let shared = Arc::clone(shared);

        let thread = thread::Builder::new()
            .name("puffin-media-decoder".into())
            .spawn(move || {
                if let Err(error) = session::decode(&shared, &receiver, silent) {
                    shared.fail_worker(error);
                }
            })
            .map_err(|error| format!("The tape deck couldn't start: {error}"))?;

        Ok(Self { requests, thread, silent })
    }

    /// Queue a recording request.
    ///
    /// # Errors
    /// Returns an error if the decoder has exited and cannot receive the command.
    fn send(&self, generation: Generation, command: RecordingCommand) -> Result<(), String> {
        self.requests
            .send(WorkerMessage::Recording(generation, command))
            .map_err(|_| "The media player closed. Try opening the recording again.".into())
    }

    /// Ask the decoder to quit and wait for its native resources to be released.
    fn shutdown(self) {
        let _ = self.requests.send(WorkerMessage::Shutdown);
        let _ = self.thread.join();
    }
}

/// Game-side local playback controller with a lazily initialized decoder.
#[derive(Default)]
pub struct Media {
    /// Playback state and pixels shared with the native decoder thread.
    shared: Arc<Shared>,
    /// Lazily created decoder, retained after ejecting a recording.
    worker: Option<Worker>,
    /// Tag to send with commands addressed to the active recording.
    generation: Generation,
}

impl Media {
    /// End the decoder thread if one is running and publish idle playback state.
    fn shutdown(&mut self) {
        if let Some(worker) = self.worker.take() {
            worker.shutdown();
        }

        self.generation = self.shared.begin(PlaybackStatus::Idle);
    }

    /// Start loading the recording and reuse an existing decoder with matching audio output.
    ///
    /// # Errors
    /// Returns an error if the decoder thread cannot start or exits before accepting the recording.
    fn start(&mut self, recording: Recording) -> Result<Value, String> {
        let silent = recording.options.silent || cfg!(test);

        if self
            .worker
            .as_ref()
            .is_some_and(|worker| worker.thread.is_finished() || worker.silent != silent)
        {
            self.shutdown();
        }

        self.generation = self.shared.begin(PlaybackStatus::Loading);

        let worker = match &self.worker {
            Some(worker) => worker,

            None => match Worker::spawn(&self.shared, silent) {
                Ok(worker) => self.worker.insert(worker),

                Err(error) => {

                    self.shared.fail_worker(error.clone());
                    return Err(error);

                }
            },
        };

        worker.send(self.generation, RecordingCommand::Open(Box::new(recording)))?;
        Ok(self.shared.snapshot(false))
    }

    /// Apply a recording command to the current worker. Adjusting or stopping an idle player needs no worker.
    ///
    /// # Errors
    /// Returns an error if the worker has stopped receiving commands.
    fn send(&self, command: RecordingCommand) -> Result<Value, String> {
        if let Some(worker) = &self.worker {
            worker.send(self.generation, command)?;
        }

        Ok(self.shared.snapshot(false))
    }

    /// Process a wire command from Godot or Unreal with managed assets rooted at the given island.
    ///
    /// # Errors
    /// Returns an error for invalid input, missing managed assets, or a closed decoder channel.
    pub fn command(&mut self, root: &Path, command: &str, parameter: &str) -> Result<Value, String> {
        match Request::parse(command, parameter)? {
            Request::Open(options) => self.start(Recording::open(root, options)?),

            Request::Check(asset) => {

                Recording::open(root, PlaybackOptions::for_asset(asset))?;
                Ok(json!({"available": true}))

            }

            Request::Status => Ok(self.shared.snapshot(true)),
            Request::Tracks => Ok(self.shared.lock().metadata.clone()),

            Request::Shutdown => {

                self.shutdown();
                Ok(json!(PlaybackStatus::Idle))

            }

            Request::Stop => {

                self.generation = self.shared.begin(PlaybackStatus::Idle);
                self.send(RecordingCommand::Stop)

            }

            Request::Adjust(adjustment) => self.send(RecordingCommand::Adjust(adjustment)),

            Request::AddCaptions(asset) => {

                let captions = Captions::open(root, asset)?;

                self.send(RecordingCommand::Adjust(Adjustment::AddCaptions(captions)))

            }
        }
    }

    /// Convert the latest RGBA frame if available and return its storage to the decoder.
    pub fn take_frame<Frame: Default>(&self, convert: impl FnOnce(&[u8]) -> Frame) -> Frame {
        let Some(frame) = self.shared.lock().pixels.take() else {
            return Frame::default();
        };

        // SAFETY: initialized contiguous u32s, viewed as bytes for the duration
        // of the conversion only. PackedByteArray copies them into Godot.
        let bytes = unsafe { std::slice::from_raw_parts(frame.as_ptr().cast(), std::mem::size_of_val(frame.as_slice())) };
        let result = convert(bytes);

        self.shared.lock().spare = frame;
        result
    }
}

impl Drop for Media {
    /// Release the native decoder before dropping the playback controller.
    fn drop(&mut self) {
        self.shutdown();
    }
}
