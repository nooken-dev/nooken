//! Native job workers own their inputs while the main thread drains their updates.
mod operation;
#[cfg(test)]
mod tests;

use operation::Operation;
use serde::Serialize;
use serde_json::{Value, json};

use std::{
    path::{Path, PathBuf},
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering},
        mpsc::{self, Receiver, Sender},
    },
    thread::{self, JoinHandle},
};

/// Temporary admission failure. No worker or job ID was created.
pub(crate) const BUSY: &str = "The workbench is busy. Please try again in a moment.";

/// Configures a Windows child process to start without a console window.
#[cfg(any(windows, target_os = "linux", test))]
pub fn hidden(command: &mut std::process::Command) -> &mut std::process::Command {
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;

        command.creation_flags(0x0800_0000);
    }

    command
}

/// An update in the Godot job protocol. A failure carries its error in the data object.
#[derive(Serialize)]
#[serde(tag = "phase", content = "data", rename_all = "snake_case")]
enum Update {
    /// Intermediate data while the worker is active.
    Progress(Value),
    /// The worker's final result.
    Complete(Value),
    /// The worker's failure message.
    Failed {
        /// A user-facing error describing why the worker stopped.
        error: String,
    },
}

/// Wraps a worker update with the identifier and name that Godot uses to route it.
#[derive(Serialize)]
struct Event<'name> {
    /// Identifier returned by submission.
    #[serde(rename = "id")]
    identifier: u64,
    /// Original job name as supplied by its caller.
    job: &'name str,
    /// Phase and data at the top level of the JSON object.
    #[serde(flatten)]
    update: Update,
}

/// Cancellation and progress for a background operation.
#[derive(Clone)]
pub struct Context {
    /// Publishes worker updates to the queue.
    sender: Sender<Value>,
    /// Shared cooperative cancellation flag.
    cancelled: Arc<AtomicBool>,
    /// Identifier used to route updates.
    identifier: u64,
    /// Job name retained for wire updates and delegated plugin/file operations.
    wire_name: String,
}

impl Context {
    /// Creates an unqueued context for a test.
    #[cfg(test)]
    pub fn isolated() -> Self {
        Self::standalone()
    }

    /// Creates a context for a caller that owns the result and does not consume progress events.
    #[cfg(any(test, not(feature = "godot")))]
    pub fn standalone() -> Self {
        Self {
            sender: mpsc::channel().0,
            cancelled: Arc::default(),
            identifier: 0,
            wire_name: "test".into(),
        }
    }

    /// Returns whether the worker should stop at its next cancellation point.
    pub fn cancelled(&self) -> bool {
        self.cancelled.load(Ordering::Relaxed)
    }

    /// Requests cooperative cancellation.
    fn stop(&self) {
        self.cancelled.store(true, Ordering::Relaxed);
    }

    /// Publishes progress data to the main thread.
    pub fn progress(&self, data: Value) {
        self.send(Update::Progress(data));
    }

    /// Publishes the wire event while a queue is listening.
    fn send(&self, update: Update) {
        let _ = self.sender.send(json!(Event {
            identifier: self.identifier,
            job: &self.wire_name,
            update,
        }));
    }
}

/// Coordinates bounded background work for one game runtime.
pub struct Jobs {
    /// Sender cloned into new workers.
    sender: Sender<Value>,
    /// Source of progress and results on the main thread.
    receiver: Receiver<Value>,
    /// Live or newly finished workers.
    workers: Vec<(Context, JoinHandle<()>)>,
    /// Identifier reserved for the next successfully submitted job.
    next_identifier: u64,
}

impl Default for Jobs {
    /// Initializes an empty queue and reserves zero for unqueued work.
    fn default() -> Self {
        let (sender, receiver) = mpsc::channel();

        Self {
            sender,
            receiver,
            workers: Vec::new(),
            next_identifier: 1,
        }
    }
}

impl Drop for Jobs {
    /// Cancels and joins outstanding workers before shutting down the tray integration.
    fn drop(&mut self) {
        for (context, _) in &self.workers {
            context.stop();
        }

        for (_, worker) in self.workers.drain(..) {
            let _ = worker.join();
        }

        #[cfg(all(target_os = "linux", feature = "godot"))]
        crate::system::status_tray::shutdown();
        #[cfg(all(target_os = "linux", feature = "godot"))]
        crate::wireless::bluetooth::shutdown();
    }
}

impl Jobs {
    /// Queues a native operation and returns its identifier.
    ///
    /// # Errors
    /// Returns an error if a worker cannot be started. Operation errors appear in polled updates.
    pub fn start(&mut self, root: &Path, name: String, arguments: Value) -> Result<Value, String> {
        self.prune_finished();

        let operation = Operation::from_wire(&name);

        self.submit(root, name, move |context, root| operation.run(context, root, &arguments))
    }

    /// Queues an import from the current Wayland clipboard offer.
    ///
    /// # Errors
    /// Returns an error if the queue is full or the worker cannot be started.
    #[cfg(all(target_os = "linux", feature = "godot"))]
    pub(crate) fn paste(&mut self, root: &Path, source: crate::desktop::paste::Paste) -> Result<Value, String> {
        self.prune_finished();
        self.submit(root, "paste".into(), move |context, root| source.receive(context, root))
    }

    #[cfg(all(target_os = "linux", feature = "godot"))]
    pub(crate) fn import_drop(&mut self, root: &Path, source: crate::desktop::file_drop::Transfer) -> Result<Value, String> {
        self.prune_finished();
        self.submit(root, "app_drop".into(), move |context, root| source.receive(context, root))
    }

    /// Queues a preview or import from the Windows host clipboard, when available.
    ///
    /// # Errors
    /// Returns an error if the queue is full or the worker cannot be started.
    #[cfg(all(target_os = "linux", feature = "godot"))]
    pub(crate) fn paste_windows(
        &mut self,
        root: &Path,
        clipboard: Option<crate::desktop::host_clipboard::WindowsClipboard>,
        preview: bool,
    ) -> Result<Value, String> {
        self.prune_finished();

        self.submit(root, "clipboard_host".into(), move |context, root| match clipboard {
            Some(clipboard) => clipboard.paste(context, root, preview),
            None => Ok(json!({})),
        })
    }

    /// Queues an approved RGB or RGBA page crop for encoding and managed PNG import.
    /// The worker receives only the cropped pixels, dimensions, and approved filename.
    ///
    /// # Errors
    /// Rejects oversized crops, mismatched pixel data, invalid filenames, and workers that cannot be started.
    #[expect(
        clippy::case_sensitive_file_extension_comparisons,
        reason = "The page-crop wire contract requires the exact .png suffix."
    )]
    pub(crate) fn print_photo(&mut self, root: &Path, filename: String, dimensions: [i32; 2], data: &[u8]) -> Result<Value, String> {
        let [Ok(width), Ok(height)] = dimensions.map(u32::try_from) else {
            return Err("Choose a smaller area of the page.".into());
        };

        if !(1..=10_000).contains(&width) || !(1..=5_760).contains(&height) || width * height > 24_000_000 {
            return Err("Choose a smaller area of the page.".into());
        }

        let pixel_count = width * height;
        let byte_count = u32::try_from(data.len()).map_err(|_| "Incomplete picture data.")?;

        let color = match byte_count {
            count if count == pixel_count * 3 => image::ExtendedColorType::Rgb8,
            count if count == pixel_count * 4 => image::ExtendedColorType::Rgba8,
            _ => return Err("Incomplete picture data.".into()),
        };

        if !filename.ends_with(".png") || !crate::files::safe_leaf(&filename) || filename.len() > 200 {
            return Err("Give the picture a short, valid file name.".into());
        }

        let pixels = data.to_owned();

        self.prune_finished();

        self.submit(root, "print_photo".into(), move |context, root| {

            use image::ImageEncoder;

            let mut png_bytes = Vec::new();

            image::codecs::png::PngEncoder::new(&mut png_bytes)
                .write_image(&pixels, width, height, color)
                .map_err(|error| error.to_string())?;
            crate::files::bring(context, root, &filename, png_bytes.as_slice(), png_bytes.len() as u64)

        })
    }

    /// Starts a worker.
    ///
    /// # Errors
    /// Returns an error if the queue is full, identifiers are exhausted, or the system cannot spawn a thread.
    fn submit(
        &mut self,
        root: &Path,
        name: String,
        work: impl FnOnce(&Context, &Path) -> Result<Value, String> + Send + std::panic::UnwindSafe + 'static,
    ) -> Result<Value, String> {
        if self.workers.len() >= 16 {
            return Err(BUSY.into());
        }

        let next_identifier = self
            .next_identifier
            .checked_add(1)
            .ok_or("The workbench ran out of job identifiers.")?;

        let context = Context {
            sender: self.sender.clone(),
            identifier: self.next_identifier,
            cancelled: Arc::default(),
            wire_name: name,
        };

        let identifier = context.identifier;
        let root = root.to_owned();
        let worker_context = context.clone();

        let worker = thread::Builder::new()
            .spawn(move || {

                let result =
                    std::panic::catch_unwind(|| work(&worker_context, &root)).unwrap_or_else(|_| Err("The background job stopped.".into()));

                match result {
                    Ok(data) => worker_context.send(Update::Complete(data)),
                    Err(error) => worker_context.send(Update::Failed { error }),
                }

            })
            .map_err(|error| format!("Could not start the background job: {error}"))?;

        self.next_identifier = next_identifier;
        self.workers.push((context, worker));
        Ok(json!({"id":identifier}))
    }

    /// Requests cooperative cancellation for an active identifier.
    pub fn cancel(&mut self, identifier: u64) {
        if let Some((context, _)) = self.workers.iter().find(|(context, _)| context.identifier == identifier) {
            context.stop();
        }
    }

    /// Drains up to 256 pending events in arrival order.
    pub fn poll(&mut self) -> Value {
        self.prune_finished();
        Value::Array(self.receiver.try_iter().take(256).collect())
    }

    /// Releases finished workers' queue slots.
    fn prune_finished(&mut self) {
        self.workers.retain(|(_, worker)| !worker.is_finished());
    }
}

/// Resolves the supplied project directory, creating the island's Studio when no project is supplied.
///
/// # Errors
/// Returns an error when creating the Studio fails or the selected path is relative or missing.
pub fn folder(root: &Path, arguments: &Value) -> Result<PathBuf, String> {
    let path = if let Some(path) = arguments["project"].as_str().filter(|path| !path.is_empty()) {
        PathBuf::from(path)
    } else {

        let directory = root.join("Studio");

        std::fs::create_dir_all(&directory).map_err(|error| error.to_string())?;
        directory

    };

    if !path.is_absolute() || !path.is_dir() {
        return Err("Choose an existing project directory.".into());
    }

    Ok(path)
}
