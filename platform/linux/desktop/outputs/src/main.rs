//! Dedicated Sway display monitor and one-shot keyboard commands for Landside.

mod background;
mod seat;
mod shortcut;
mod snapshot;
mod watch;

use std::env;
use std::ffi::OsString;
use std::fs::{self, DirBuilder};
use std::io::{self, Write};
use std::os::unix::fs::DirBuilderExt;
use std::path::{Path, PathBuf};
use std::time::SystemTime;

use puffin_outputs::{Request, exchange};
use serde::{Deserialize, Serialize};
use tempfile::NamedTempFile;

use seat::Seat;
use shortcut::Shortcut;

/// One acknowledgement per operation in a Sway command.
#[derive(Deserialize)]
struct Acknowledgement {
    /// A rejected command can be retried in the next sample.
    success: bool,
}

/// Files and IPC connections are scoped to a single compositor instance.
struct Session {
    /// Seat selected by the dedicated launcher.
    socket: PathBuf,
    /// Private runtime folder read by the game.
    folder: PathBuf,
}

impl Session {
    /// Use the Sway socket stem so simultaneous sessions cannot consume each other's commands.
    ///
    /// # Errors
    /// Returns a missing seat environment variable or a runtime directory error.
    fn open() -> io::Result<Self> {
        let socket = PathBuf::from(required("SWAYSOCK")?);
        let mut name = OsString::from("puffin-bay-");
        name.push(socket.file_stem().ok_or_else(|| io::Error::other("Invalid SWAYSOCK"))?);
        let folder = PathBuf::from(required("XDG_RUNTIME_DIR")?).join(name);
        if let Err(error) = DirBuilder::new().mode(0o700).create(&folder)
            && !(error.kind() == io::ErrorKind::AlreadyExists && folder.is_dir())
        {
            return Err(error);
        }
        Ok(Self { socket, folder })
    }

    /// Submit a compositor command. A negative acknowledgement is a normal race with hotplug.
    ///
    /// # Errors
    /// Returns a connection or reply decoding error.
    fn command(&self, command: &str) -> io::Result<bool> {
        let responses: Vec<Acknowledgement> = exchange(&self.socket, Request::Command(command))?;
        Ok(responses.iter().all(|response| response.success))
    }

    /// Publish a complete document by renaming a private temporary file in the same directory.
    ///
    /// # Errors
    /// Propagates serialization, file creation, write and rename failures.
    fn publish(&self, name: &str, value: &impl Serialize) -> io::Result<()> {
        let mut temporary = NamedTempFile::new_in(&self.folder)?;
        temporary.write_all(&serde_json::to_vec(value)?)?;
        temporary.persist(self.folder.join(name))?;
        Ok(())
    }

    /// Write one file per key press. The game consumes filenames in chronological order.
    ///
    /// # Errors
    /// Returns a missing system clock, IPC or message publication failure.
    fn send(&self, shortcut: Shortcut<'_>) -> io::Result<()> {
        let seat = Seat::read(&self.socket)?;
        if let Some(message) = shortcut.route(&seat, |command| self.command(command))? {
            let timestamp = SystemTime::now()
                .duration_since(SystemTime::UNIX_EPOCH)
                .map_err(io::Error::other)?
                .as_nanos();
            self.publish(&format!("command-{timestamp}-{}.json", std::process::id()), &message)?;
        }
        Ok(())
    }

    /// Discard unconsumed presses from a previous game instance on this same seat.
    ///
    /// # Errors
    /// Reports an inaccessible runtime directory or stale command file.
    fn clear_commands(&self) -> io::Result<()> {
        for entry in fs::read_dir(&self.folder)? {
            let entry = entry?;
            let name = entry.file_name();
            let name = name.as_encoded_bytes();
            if name.starts_with(b"command-") && name.ends_with(b".json") {
                remove(&entry.path())?;
            }
        }
        Ok(())
    }
}

/// Remove an ephemeral file, tolerating a racing consumer.
///
/// # Errors
/// Reports filesystem failures other than an already-removed path.
fn remove(path: &Path) -> io::Result<()> {
    match fs::remove_file(path) {
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(()),
        result => result,
    }
}

/// Read a mandatory path without converting arbitrary Unix filenames to UTF-8.
///
/// # Errors
/// Returns a descriptive failure for a missing seat environment variable.
fn required(variable: &str) -> io::Result<OsString> {
    env::var_os(variable)
        .filter(|value| !value.is_empty())
        .ok_or_else(|| io::Error::other(format!("Missing {variable}")))
}

/// Both the service and the hotkey helper pass exactly two arguments, including an empty argument for some keys.
///
/// # Errors
/// Returns a command-line, session or runtime failure to the launching process.
fn main() -> io::Result<()> {
    let mut arguments = env::args_os().skip(1);
    let (Some(command), Some(argument), None) = (arguments.next(), arguments.next(), arguments.next()) else {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "Usage: puffin-outputs COMMAND ARGUMENT",
        ));
    };
    let session = Session::open()?;
    if command == "watch" {
        watch::run(&session, Path::new(&argument))
    } else if let Some(shortcut) = Shortcut::parse(&command, &argument) {
        session.send(shortcut)
    } else {
        Ok(())
    }
}
