//! Bounded Sway IPC for the dedicated display watcher and the game's native display requests.

use std::io::{self, Read, Write};
use std::os::unix::net::UnixStream;
use std::path::Path;
use std::time::Duration;

use rustix::net::{self, AddressFamily, SocketAddrUnix, SocketFlags, SocketType};
use serde::de::DeserializeOwned;

/// Sway implements the little-endian i3 protocol on Linux.
const MAGIC: &[u8; 6] = b"i3-ipc";
/// Limit allocations before trusting a compositor-supplied byte count.
const MAX_REPLY: usize = 8 * 1024 * 1024;
/// Hotkey processes must return even if the session stalls during shutdown.
const TIMEOUT: Duration = Duration::from_secs(2);

/// Titles used by current and earlier players, shared by Sway routing and window detection.
/// The previous player used a different title on a dedicated desktop.
/// Keep these literal prefixes free of regular expression metacharacters.
pub const COMPANION_PREFIXES: [&str; 3] = ["Nooken workspace · ", "Landside workspace · ", "Puffin Bay workspace · "];

/// Check the title of a `GameOS` surface for a companion workspace prefix.
#[must_use]
pub fn is_companion_title(title: &str) -> bool {
    COMPANION_PREFIXES.iter().any(|prefix| title.starts_with(prefix))
}

/// Read-only requests cannot carry a command string.
///
/// ```compile_fail
/// use nooken_outputs::Request;
/// let request = Request::Outputs("focus");
/// ```
#[derive(Clone, Copy, Debug)]
pub enum Request<'message> {
    /// Execute a Sway command and receive one success record per operation.
    Command(&'message str),
    /// List physical and virtual monitors, including inactive outputs.
    Outputs,
    /// Read the nested output, workspace and container tree.
    Tree,
}

impl Request<'_> {
    /// Encode the message type and matching payload as one complete IPC packet.
    ///
    /// # Errors
    /// Returns a write failure or invalid input if a command exceeds the 32-bit length field.
    fn send(self, channel: &mut UnixStream) -> io::Result<[u8; 4]> {
        let (kind, message) = match self {
            Self::Command(command) => (0_u32, command),
            Self::Outputs => (3, ""),
            Self::Tree => (4, ""),
        };
        let size = u32::try_from(message.len()).map_err(|error| io::Error::new(io::ErrorKind::InvalidInput, error))?;
        let kind = kind.to_le_bytes();
        let mut header = [0; 14];
        header[..6].copy_from_slice(MAGIC);
        header[6..10].copy_from_slice(&size.to_le_bytes());
        header[10..].copy_from_slice(&kind);
        channel.write_all(&header)?;
        channel.write_all(message.as_bytes())?;
        Ok(kind)
    }
}

/// Decode exactly one frame, including short reads on a busy seat.
///
/// # Errors
/// Rejects truncated, oversized, mismatched and malformed replies.
fn receive<Reply: DeserializeOwned>(channel: &mut UnixStream, kind: [u8; 4]) -> io::Result<Reply> {
    let mut header = [0; 14];
    channel.read_exact(&mut header)?;
    let size = u32::from_le_bytes([header[6], header[7], header[8], header[9]]) as usize;
    if &header[..6] != MAGIC || header[10..] != kind || size > MAX_REPLY {
        return Err(io::Error::new(io::ErrorKind::InvalidData, "Invalid Sway reply"));
    }
    let mut payload = vec![0; size];
    channel.read_exact(&mut payload)?;
    Ok(serde_json::from_slice(&payload)?)
}

/// Exchange a typed request on a fresh connection to the supplied Sway socket.
///
/// # Errors
/// Returns connection, timeout, framing or JSON decoding failures to the caller.
///
/// ```no_run
/// use std::path::Path;
/// use nooken_outputs::{Request, exchange};
/// # fn main() -> std::io::Result<()> {
/// let socket = std::env::var_os("SWAYSOCK").ok_or_else(|| std::io::Error::other("no seat"))?;
/// let outputs: Vec<serde_json::Value> = exchange(Path::new(&socket), Request::Outputs)?;
/// # Ok(())
/// # }
/// ```
pub fn exchange<Reply: DeserializeOwned>(socket: &Path, request: Request<'_>) -> io::Result<Reply> {
    // A Unix socket with a full accept queue can block in connect before read or write timeouts apply.
    let descriptor = net::socket_with(
        AddressFamily::UNIX,
        SocketType::STREAM,
        SocketFlags::NONBLOCK | SocketFlags::CLOEXEC,
        None,
    )?;
    net::connect(&descriptor, &SocketAddrUnix::new(socket)?)?;
    let mut channel = UnixStream::from(descriptor);
    channel.set_nonblocking(false)?;
    channel.set_read_timeout(Some(TIMEOUT))?;
    channel.set_write_timeout(Some(TIMEOUT))?;
    let kind = request.send(&mut channel)?;
    receive(&mut channel, kind)
}

/// Accept only literal connector names safe to include in a Sway output command.
///
/// ```
/// use nooken_outputs::connector;
/// assert!(connector("eDP-1.2"));
/// assert!(!connector("__i3"));
/// assert!(!connector("DP-1, focus"));
/// ```
#[must_use]
pub fn connector(value: &str) -> bool {
    (1..=80).contains(&value.len())
        && value != "__i3"
        && value
            .bytes()
            .all(|character| character.is_ascii_alphanumeric() || matches!(character, b'-' | b'_' | b'.'))
}

#[cfg(test)]
mod protocol_tests;
