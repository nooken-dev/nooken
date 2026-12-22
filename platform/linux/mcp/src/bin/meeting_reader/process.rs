//! Runs fixed decoder programs on file descriptors within a shared deadline.

use std::fs::File;
use std::io::{self, Read, Seek};
use std::os::unix::process::CommandExt;
use std::process::{Child, Command, ExitStatus, Stdio};
use std::thread;
use std::time::{Duration, Instant};

use rustix::process::{Pid, Resource, Rlimit, Signal, getrlimit, kill_process_group, setrlimit};

use super::ReaderError;

/// Maximum bytes captured from any decoder command.
const MAX_OUTPUT: u64 = 2 * 1024 * 1024;
/// Whole-read wall time shared by metadata and content decoders.
const READ_TIME: Duration = Duration::from_secs(3);
/// Frequency of subprocess exit checks while a decoder is running.
const EXIT_INTERVAL: Duration = Duration::from_millis(5);

/// Approved executable paths and their package names in installation errors.
#[derive(Clone, Copy)]
pub(super) enum Program {
    /// Poppler page metadata command.
    PdfInfo,
    /// Poppler text extraction command.
    PdfText,
    /// Poppler page rendering command.
    PdfImage,
    /// `FFmpeg` media duration command.
    MediaProbe,
    /// `FFmpeg` still or video frame rendering command.
    MediaFrame,
}

impl Program {
    /// Gets the fixed executable path and its Linux package name.
    const fn installation(self) -> (&'static str, &'static str) {
        match self {
            Self::PdfInfo => ("/usr/bin/pdfinfo", "poppler-utils"),
            Self::PdfText => ("/usr/bin/pdftotext", "poppler-utils"),
            Self::PdfImage => ("/usr/bin/pdftoppm", "poppler-utils"),
            Self::MediaProbe => ("/usr/bin/ffprobe", "ffmpeg"),
            Self::MediaFrame => ("/usr/bin/ffmpeg", "ffmpeg"),
        }
    }
}

/// Caps CPU time, address space, output file size, and core dumps for the decoder process tree.
///
/// # Errors
/// Returns a system error if any of the limits could not be set.
pub(super) fn apply_limits() -> Result<(), ReaderError> {
    for (resource, limit) in [
        (Resource::Cpu, 4),
        (Resource::As, 1024 << 20),
        (Resource::Fsize, MAX_OUTPUT),
        (Resource::Core, 0),
    ] {
        let inherited = getrlimit(resource);
        let maximum = inherited.maximum.map_or(limit, |existing| existing.min(limit));
        let current = inherited.current.map_or(maximum, |existing| existing.min(maximum));
        setrlimit(
            resource,
            Rlimit {
                current: Some(current),
                maximum: Some(maximum),
            },
        )?;
    }
    Ok(())
}

/// A decoder borrows the opened copy and shares one deadline across all subprocesses.
pub(super) struct Decoder<'source> {
    /// Seekable input already opened under the authorized island root.
    file: &'source mut File,
    /// Shared wall-clock limit for subprocess work.
    deadline: Instant,
}

impl<'source> Decoder<'source> {
    /// Sets the deadline before the first decoding operation on this copy.
    pub(super) fn new(file: &'source mut File) -> Self {
        Self {
            file,
            deadline: Instant::now() + READ_TIME,
        }
    }

    /// Starts a fixed decoder with rewound input, a clean environment, and private bounded output.
    ///
    /// # Errors
    /// Returns an error for an unavailable decoder, I/O failure, timeout, excess output, or decoder failure.
    pub(super) fn run(&mut self, program: Program, arguments: &[&str]) -> Result<Vec<u8>, ReaderError> {
        if Instant::now() >= self.deadline {
            return Err(ReaderError::Timeout);
        }
        self.file.rewind()?;
        let mut output = tempfile::tempfile()?;
        let (executable, package) = program.installation();
        let mut child = Command::new(executable)
            .args(arguments)
            .stdin(Stdio::from(self.file.try_clone()?))
            .stdout(Stdio::from(output.try_clone()?))
            .stderr(Stdio::null())
            .current_dir("/")
            .env_clear()
            .env("LANG", "C.UTF-8")
            .env("HOME", "/nonexistent")
            .process_group(0)
            .spawn()
            .map_err(|error| {
                if error.kind() == io::ErrorKind::NotFound {
                    ReaderError::MissingProgram(package)
                } else {
                    ReaderError::Io(error)
                }
            })?;
        let status = wait_for_decoder(&mut child, self.deadline);
        if status.is_err() {
            let _ = kill_process_group(Pid::from_child(&child), Signal::KILL);
            let _ = child.wait();
        }
        let status = status?;
        if output.metadata()?.len() >= MAX_OUTPUT {
            return Err(ReaderError::DecoderOutputTooLarge);
        }
        if !status.success() {
            return Err(ReaderError::DecodeFailed);
        }
        output.rewind()?;
        let mut data = Vec::new();
        output.take(MAX_OUTPUT).read_to_end(&mut data)?;
        Ok(data)
    }
}

/// Checks for child exit without extending the deadline across decoder runs.
///
/// # Errors
/// Returns an error for timeout or if the process status cannot be read. The caller owns termination and reaping in those cases.
fn wait_for_decoder(child: &mut Child, deadline: Instant) -> Result<ExitStatus, ReaderError> {
    loop {
        if let Some(status) = child.try_wait()? {
            return Ok(status);
        }
        let remaining = deadline.saturating_duration_since(Instant::now());
        if remaining.is_zero() {
            return Err(ReaderError::Timeout);
        }
        thread::sleep(remaining.min(EXIT_INTERVAL));
    }
}
