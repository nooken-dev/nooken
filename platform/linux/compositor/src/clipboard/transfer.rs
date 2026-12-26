//! Bounded, nonblocking transfers. The game thread never waits for an application pipe.

use std::{
    os::fd::OwnedFd,
    time::{Duration, Instant},
};

use rustix::{
    fs::{OFlags, fcntl_getfl, fcntl_setfl},
    io::{self, Errno},
    pipe::{PipeFlags, fcntl_setpipe_size, pipe_with},
};
use zeroize::Zeroizing;

/// A text snapshot can hold at most one MiB, irrespective of what the client advertises.
pub(super) const TEXT_LIMIT: usize = 1024 * 1024;
/// Limit the amount of work per transfer in one game tick.
const IO_BUDGET: usize = 64 * 1024;
/// A slow or vanished application cannot keep its descriptors indefinitely.
const TIMEOUT: Duration = Duration::from_secs(10);
/// Limit simultaneous consumers of a snapshot or explicit host paste.
pub(super) const MAX_PASTES: usize = 8;

/// Private bytes are erased when replaced, disconnected or discarded.
pub(super) type Secret = Zeroizing<Vec<u8>>;

/// Preserve the existing descriptor flags while making transfers nonblocking.
///
/// # Errors
/// Returns the system error when the descriptor cannot be configured.
fn nonblocking(descriptor: &OwnedFd) -> io::Result<()> {
    fcntl_setfl(descriptor, fcntl_getfl(descriptor)? | OFlags::NONBLOCK)
}

/// Only complete, nonempty text may be advertised after the source disappears.
#[derive(Default)]
pub(super) enum Snapshot {
    /// The source is unsuitable, unavailable or the stream failed.
    #[default]
    Unavailable,
    /// The producer owns the other end of the pipe.
    Reading {
        /// Private read end. Never set the application's write end nonblocking.
        reader: OwnedFd,
        /// Discard the buffer after overflow but finish draining the writer.
        buffer: Option<Secret>,
        /// Absolute expiry, independent of how often the application is polled.
        deadline: Instant,
    },
    /// EOF arrived before expiry with the entire payload inside the limit.
    Complete(Secret),
}

impl Snapshot {
    /// Create the read half of a new cache and return the writer for the original application.
    ///
    /// # Errors
    /// Pipe allocation and descriptor setup can fail. Live forwarding still works in that case.
    pub(super) fn start(now: Instant) -> io::Result<(Self, OwnedFd)> {
        let (reader, writer) = pipe_with(PipeFlags::CLOEXEC)?;
        nonblocking(&reader)?;
        let snapshot = Self::Reading {
            reader,
            buffer: Some(Secret::default()),
            deadline: now + TIMEOUT,
        };
        Ok((snapshot, writer))
    }

    /// Drain at most one tick's budget. Report the transition to a completed snapshot exactly once.
    pub(super) fn pump(&mut self, now: Instant) -> bool {
        let Self::Reading { reader, buffer, deadline } = self else {
            return false;
        };
        if now >= *deadline {
            *self = Self::Unavailable;
            return false;
        }
        let mut chunk = Zeroizing::new([0_u8; 8192]);
        let mut remaining = IO_BUDGET;
        while remaining > 0 {
            let amount = remaining.min(chunk.len());
            match io::read(&*reader, &mut chunk[..amount]) {
                Ok(0) => {
                    *self = buffer
                        .take()
                        .filter(|bytes| !bytes.is_empty())
                        .map_or(Self::Unavailable, Self::Complete);
                    return matches!(self, Self::Complete(_));
                }
                Ok(length) => {
                    remaining -= length;
                    if let Some(bytes) = buffer {
                        if bytes.len() + length > TEXT_LIMIT || bytes.try_reserve(length).is_err() {
                            *buffer = None;
                        } else {
                            bytes.extend_from_slice(&chunk[..length]);
                        }
                    }
                }
                Err(Errno::AGAIN | Errno::INTR) => return false,
                Err(_) => {
                    *self = Self::Unavailable;
                    return false;
                }
            }
        }
        false
    }
}

/// Progress into the *current* immutable host offer or snapshot.
struct Paste {
    /// Owned by this request and closed at EOF, on timeout, or when the selection changes.
    writer: OwnedFd,
    /// Bytes already accepted by the receiver.
    sent: usize,
    /// A full pipe must not pin a transfer indefinitely.
    deadline: Instant,
}

impl Paste {
    /// Write once and report whether the consumer still needs more data.
    ///
    /// # Errors
    /// A broken pipe or failed thread-local signal setup aborts this consumer only.
    fn advance(&mut self, bytes: &[u8]) -> io::Result<bool> {
        let end = bytes.len().min(self.sent + IO_BUDGET);
        match write_pipe(&self.writer, &bytes[self.sent..end]) {
            Ok(0) => Err(Errno::IO),
            Ok(length) => {
                self.sent += length;
                Ok(self.sent < bytes.len())
            }
            Err(Errno::AGAIN | Errno::INTR) => Ok(true),
            Err(error) => Err(error),
        }
    }
}

/// Each immutable selection owns its readers so replacement drops every old descriptor.
#[derive(Default)]
pub(super) struct Pastes(Vec<Paste>);

impl Pastes {
    /// Accept a bounded transfer. A rejected or immediately completed writer closes here.
    pub(super) fn queue(&mut self, writer: OwnedFd, bytes: &[u8], now: Instant) -> bool {
        if self.0.len() >= MAX_PASTES || nonblocking(&writer).is_err() {
            return false;
        }
        if bytes.len() > IO_BUDGET {
            // A smaller pipe is also valid when the kernel refuses the larger capacity.
            let _ = fcntl_setpipe_size(&writer, IO_BUDGET);
        }
        let mut paste = Paste {
            writer,
            sent: 0,
            deadline: now + TIMEOUT,
        };
        match paste.advance(bytes) {
            Ok(true) => self.0.push(paste),
            Ok(false) => {}
            Err(_) => return false,
        }
        true
    }

    /// Advance each consumer at most once, freeing finished and expired descriptors.
    pub(super) fn pump(&mut self, bytes: &[u8], now: Instant) {
        self.0
            .retain_mut(|paste| now < paste.deadline && matches!(paste.advance(bytes), Ok(true)));
    }
}

/// Write without changing the host's process-wide signal handlers or consuming a pending pipe signal.
///
/// # Errors
/// Returns the system error from setting up the thread-local mask, writing, or restoring the mask.
fn write_pipe(writer: &OwnedFd, bytes: &[u8]) -> io::Result<usize> {
    // SAFETY: Linux signal sets consist of integer words and every pointer below refers to
    // live, correctly sized storage. No other thread can mutate this thread's signal mask.
    unsafe {
        let mut blocked: libc::sigset_t = std::mem::zeroed();
        let mut original: libc::sigset_t = std::mem::zeroed();
        let mut pending: libc::sigset_t = std::mem::zeroed();
        if libc::sigemptyset(&raw mut blocked) != 0 || libc::sigaddset(&raw mut blocked, libc::SIGPIPE) != 0 {
            return Err(Errno::from_raw_os_error(libc::EINVAL));
        }
        let status = libc::pthread_sigmask(libc::SIG_BLOCK, &raw const blocked, &raw mut original);
        if status != 0 {
            return Err(Errno::from_raw_os_error(status));
        }
        let result = if libc::sigpending(&raw mut pending) == 0 {
            let written = io::write(writer, bytes);
            if written == Err(Errno::PIPE) && libc::sigismember(&raw const pending, libc::SIGPIPE) == 0 {
                let zero = libc::timespec { tv_sec: 0, tv_nsec: 0 };
                while libc::sigtimedwait(&raw const blocked, std::ptr::null_mut(), &raw const zero) < 0
                    && std::io::Error::last_os_error().kind() == std::io::ErrorKind::Interrupted
                {}
            }
            written
        } else {
            Err(Errno::IO)
        };
        let restored = libc::pthread_sigmask(libc::SIG_SETMASK, &raw const original, std::ptr::null_mut());
        if restored == 0 {
            result
        } else {
            Err(Errno::from_raw_os_error(restored))
        }
    }
}
