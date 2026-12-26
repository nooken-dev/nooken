//! Publish one user-approved RGBA source to a disposable private `PipeWire` server.

#![deny(unsafe_op_in_unsafe_fn)]

mod format;
mod frames;
mod output;
mod session;

use std::{
    env,
    ffi::OsStr,
    io::Write,
    path::{Path, PathBuf},
    process::ExitCode,
};

use frames::Dimensions;

/// Failures delivered through stderr, keeping stdout exclusively for the granted node ID.
#[derive(Debug, thiserror::Error)]
enum Error {
    /// Local I/O or allocation failed.
    #[error(transparent)]
    Io(#[from] std::io::Error),
    /// `PipeWire` rejected a setup or processing request.
    #[error(transparent)]
    PipeWire(#[from] pipewire::Error),
    /// The server reported an asynchronous stream failure.
    #[error("PipeWire stream failed: {0}")]
    Stream(String),
    /// No browser began consuming the grant before its deadline.
    #[error("Timed out waiting for a video consumer")]
    Timeout,
    /// The advertised parameter object could not be serialized.
    #[error("Cannot negotiate video buffers")]
    Negotiation,
    /// The consumer cannot import an independently mappable file.
    #[error("Video consumer does not support shared memory")]
    UnsupportedMemory,
    /// A buffer callback did not describe the negotiated plane.
    #[error("Invalid video buffer")]
    InvalidBuffer,
}

impl From<rustix::io::Errno> for Error {
    fn from(error: rustix::io::Errno) -> Self {
        Self::Io(error.into())
    }
}

/// Reject accidental launches against a logged-in user's desktop or an unrelated remote.
fn private_runtime(runtime: &OsStr, home: &OsStr, xdg: &OsStr, remote: &OsStr) -> bool {
    Path::new(runtime).is_absolute() && runtime == home && runtime == xdg && remote == "pipewire-0"
}

/// Validate the launcher's environment and dimensions before any connection attempt.
fn request() -> Option<(Dimensions, PathBuf)> {
    let runtime = env::var_os("PIPEWIRE_RUNTIME_DIR")?;
    if !private_runtime(
        &runtime,
        &env::var_os("HOME")?,
        &env::var_os("XDG_RUNTIME_DIR")?,
        &env::var_os("PIPEWIRE_REMOTE")?,
    ) {
        return None;
    }
    let mut arguments = env::args_os().skip(1);
    let width = arguments.next()?.to_str()?.parse().ok()?;
    let height = arguments.next()?.to_str()?.parse().ok()?;
    if arguments.next().is_some() {
        return None;
    }
    Some((Dimensions::new(width, height)?, Path::new(&runtime).join("pipewire-0")))
}

/// The portal distinguishes an invalid request (2), an operational failure (1), and a clean close (0).
fn main() -> ExitCode {
    let Some((dimensions, remote)) = request() else {
        return ExitCode::from(2);
    };
    pipewire::init();
    let result = session::run(dimensions, &remote);
    // SAFETY: This process owns a single session. All loop sources, streams and contexts
    // have been destroyed by the time run returns, including on setup failure.
    unsafe { pipewire::deinit() };
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            let _ = writeln!(std::io::stderr(), "puffin-share: {error}");
            ExitCode::FAILURE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_the_portals_private_remote_and_home_are_accepted() {
        let home = OsStr::new("/tmp/puffin-cast-test");
        let desktop = OsStr::new("/run/user/1000");
        let remote = OsStr::new("pipewire-0");
        assert!(private_runtime(home, home, home, remote));
        assert!(!private_runtime(home, desktop, home, remote));
        assert!(!private_runtime(home, home, desktop, remote));
        assert!(!private_runtime(home, home, home, OsStr::new("other")));
        let relative = OsStr::new("../relative");
        assert!(!private_runtime(relative, relative, relative, remote));
    }
}
