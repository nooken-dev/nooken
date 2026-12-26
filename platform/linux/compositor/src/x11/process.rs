//! Lazy, authenticated Xwayland for one private display. The abstract socket works
//! on `WSLg` where the host owns a read-only `/tmp/.X11-unix`.

use std::{
    ffi::{CStr, CString, c_char},
    fs::OpenOptions,
    io::{self, Read, Write},
    os::{
        fd::{AsRawFd, RawFd},
        linux::net::SocketAddrExt,
        unix::{
            ffi::OsStrExt,
            fs::OpenOptionsExt,
            net::{SocketAddr, UnixListener, UnixStream},
            process::CommandExt,
        },
    },
    path::Path,
    process::{Child, Command, Stdio},
    sync::Arc,
    time::Duration,
};

use rustix::event::{PollFd, PollFlags, Timespec, poll};
use smithay::{
    reexports::{calloop::EventLoop, wayland_server::Client},
    xwayland::{X11Wm, XWaylandClientData},
};
use zeroize::Zeroizing;

use super::Manager;
use crate::{runtime::Runtime, shell::Shell};

/// Do not resolve the server executable against a client-supplied PATH.
const EXECUTABLE: &str = "/usr/bin/Xwayland";

/// Endpoint strings are borrowed by the launcher and remain stable through startup.
pub(crate) struct Compatibility {
    /// Abstract X socket number, in DISPLAY syntax.
    name: CString,
    /// Private 0600 authority inside the per-app runtime directory.
    authority: CString,
    /// The child process is not created until a real X client connects.
    phase: Phase,
}

/// When a phase ends, every descriptor owned by it is closed unless explicitly handed off.
enum Phase {
    /// No X process, GPU context or event loop allocated yet.
    Reserved(UnixListener),
    /// Child exists, still negotiating its private Wayland connection.
    Starting(Startup),
    /// Driver for the X11 WM connection and selection events.
    Running {
        /// Dropped before the process to detach x11rb event sources.
        events: EventLoop<'static, Shell>,
        /// Synchronous shutdown guarantees that no child server outlives the session.
        process: Process,
    },
    /// The owner saw an exit or setup error. Do not respawn a dead app.
    Finished,
}

/// Kill and reap even when startup fails after spawn.
struct Process(Child);

impl Drop for Process {
    fn drop(&mut self) {
        if !matches!(self.0.try_wait(), Ok(Some(_))) {
            let _ = self.0.kill();
            if let Err(error) = self.0.wait() {
                eprintln!("Could not reap private Xwayland: {error}");
            }
        }
    }
}

/// Preserve the WM channel until Xwayland confirms its X socket is ready.
struct Startup {
    /// Child lifetime, including startup failure.
    process: Process,
    /// Xwayland writes its display number and a newline here.
    ready: UnixStream,
    /// X11 connection reserved for Smithay.
    manager: UnixStream,
    /// The only Wayland client allowed to bind `xwayland_shell_v1`.
    client: Client,
}

impl Runtime {
    /// Repeated launcher queries yield the same authority and display.
    pub(crate) fn reserve_x11(&mut self) -> *const c_char {
        if self.legacy.is_none() {
            match Compatibility::reserve(self.directory.path()) {
                Ok(endpoint) => self.legacy = Some(endpoint),
                Err(error) => {
                    eprintln!("Cannot reserve a private X11 display: {error}");
                    return std::ptr::null();
                }
            }
        }
        self.legacy.as_ref().map_or(std::ptr::null(), |endpoint| endpoint.name.as_ptr())
    }
}

impl Compatibility {
    /// Reserve a high-numbered unused Linux abstract socket and a fresh MIT cookie.
    fn reserve(directory: &Path) -> io::Result<Self> {
        if !Path::new(EXECUTABLE).is_file() {
            return Err(io::Error::new(io::ErrorKind::NotFound, EXECUTABLE));
        }
        for _ in 0..32 {
            let number = 1000 + getrandom::u32().map_err(random_error)? % 9000;
            let address = format!("/tmp/.X11-unix/X{number}");
            if Path::new(&address).try_exists()? {
                continue;
            }
            let socket = SocketAddr::from_abstract_name(address.as_bytes())?;
            let listener = match UnixListener::bind_addr(&socket) {
                Ok(listener) => listener,
                Err(error) if error.kind() == io::ErrorKind::AddrInUse => continue,
                Err(error) => return Err(error),
            };
            let name = CString::new(format!(":{number}"))?;
            let path = directory.join("Xauthority");
            let mut file = OpenOptions::new().create_new(true).write(true).mode(0o600).open(&path)?;
            let mut secret = Zeroizing::new([0_u8; 16]);
            getrandom::fill(&mut *secret).map_err(random_error)?;
            write_cookie(&mut file, number, &secret)?;
            return Ok(Self {
                name,
                authority: CString::new(path.as_os_str().as_bytes())?,
                phase: Phase::Reserved(listener),
            });
        }
        Err(io::Error::new(io::ErrorKind::AddrInUse, "no free private X11 socket"))
    }

    /// Path to pass alongside DISPLAY, never the host's own X authority.
    pub(crate) fn authority(&self) -> &CStr {
        &self.authority
    }

    /// Service startup and X11 events without blocking the game waiting for a new client.
    pub(crate) fn dispatch(&mut self, shell: &mut Shell) -> io::Result<()> {
        match &mut self.phase {
            Phase::Reserved(listener) => {
                let mut descriptors = [PollFd::new(listener, PollFlags::IN)];
                if poll(&mut descriptors, Some(&Timespec::default()))? > 0 {
                    self.phase = Phase::Starting(Startup::launch(listener, shell, &self.name, &self.authority)?);
                }
            }
            Phase::Starting(startup) => {
                if startup.is_ready()?
                    && let Phase::Starting(startup) = std::mem::replace(&mut self.phase, Phase::Finished)
                {
                    self.phase = startup.connect(shell)?;
                }
            }
            Phase::Running { events, process } => {
                events
                    .dispatch(Duration::ZERO, shell)
                    .map_err(|error| io::Error::other(error.to_string()))?;
                if process.0.try_wait()?.is_some() {
                    self.phase = Phase::Finished;
                    shell.clipboard.x11_stopped();
                }
            }
            Phase::Finished => {}
        }
        Ok(())
    }
}

impl Startup {
    /// Pass four explicit channels. No credentials travel through arguments or inherited environment.
    fn launch(listener: &UnixListener, shell: &mut Shell, name: &CStr, authority: &CStr) -> io::Result<Self> {
        use std::ffi::OsStr;
        let (guest, wayland_child) = UnixStream::pair()?;
        let (manager, manager_child) = UnixStream::pair()?;
        let (ready, ready_child) = UnixStream::pair()?;
        ready.set_nonblocking(true)?;
        guest.set_nonblocking(true)?;
        let descriptors = [
            listener.as_raw_fd(),
            wayland_child.as_raw_fd(),
            manager_child.as_raw_fd(),
            ready_child.as_raw_fd(),
        ];
        let mut command = Command::new(EXECUTABLE);
        command
            .env_clear()
            .env("PATH", "/usr/bin:/bin")
            .env("LANG", "C.UTF-8")
            .env("WAYLAND_SOCKET", descriptors[1].to_string())
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .arg(OsStr::from_bytes(name.to_bytes()))
            .args(["-rootless", "-shm", "-noreset", "-nolisten", "tcp", "-listenfd"])
            .arg(descriptors[0].to_string())
            .arg("-wm")
            .arg(descriptors[2].to_string())
            .arg("-displayfd")
            .arg(descriptors[3].to_string())
            .arg("-auth")
            .arg(OsStr::from_bytes(authority.to_bytes()));
        if std::env::var_os("PUFFIN_XWAYLAND_DEBUG").is_none() {
            command.stderr(Stdio::null());
        }
        // SAFETY: Runs in the forked child and performs only async-signal-safe
        // descriptor syscalls. All captured descriptors stay open through spawn.
        unsafe { command.pre_exec(move || export_channels(descriptors)) };
        let process = Process(command.spawn()?);
        let client = shell
            .display
            .insert_client(guest, Arc::new(XWaylandClientData::externally_managed()))?;
        Ok(Self {
            process,
            ready,
            manager,
            client,
        })
    }

    /// Xwayland's readiness message is smaller than a single atomic local socket write.
    fn is_ready(&mut self) -> io::Result<bool> {
        let mut buffer = [0_u8; 32];
        match self.ready.read(&mut buffer) {
            Ok(0) => Err(io::Error::new(io::ErrorKind::UnexpectedEof, "Xwayland stopped during startup")),
            Ok(length) => Ok(buffer[..length].contains(&b'\n')),
            Err(error) if error.kind() == io::ErrorKind::WouldBlock => Ok(false),
            Err(error) => Err(error),
        }
    }

    /// Install the manager before dispatching any event from its private event loop.
    fn connect(self, shell: &mut Shell) -> io::Result<Phase> {
        let events = EventLoop::try_new().map_err(|error| io::Error::other(error.to_string()))?;
        let client = self.client.id();
        let manager = X11Wm::start_wm(events.handle(), &shell.display, self.manager, self.client)
            .map_err(|error| io::Error::other(error.to_string()))?;
        shell.legacy.manager = Some(Manager { client, manager });
        Ok(Phase::Running {
            events,
            process: self.process,
        })
    }
}

/// Mark all inherited non-stdio descriptors close-on-exec, then grant exactly the four channels.
fn export_channels(descriptors: [RawFd; 4]) -> io::Result<()> {
    // SAFETY: close_range with CLOEXEC affects only this child descriptor table.
    if unsafe { libc::syscall(libc::SYS_close_range, 3_u32, u32::MAX, libc::CLOSE_RANGE_CLOEXEC) } < 0 {
        return Err(io::Error::last_os_error());
    }
    for descriptor in descriptors {
        // SAFETY: F_SETFD takes only integer arguments and does not change ownership.
        if unsafe { libc::fcntl(descriptor, libc::F_SETFD, 0) } < 0 {
            return Err(io::Error::last_os_error());
        }
    }
    Ok(())
}

/// Keep failure to obtain entropy a setup failure, never an unauthenticated fallback.
fn random_error(error: getrandom::Error) -> io::Error {
    io::Error::other(error.to_string())
}

/// Xauthority stores the family and each byte-string length in network order.
fn write_cookie(mut writer: impl Write, number: u32, secret: &[u8; 16]) -> io::Result<()> {
    writer.write_all(&u16::MAX.to_be_bytes())?;
    for field in [
        b"".as_slice(),
        number.to_string().as_bytes(),
        b"MIT-MAGIC-COOKIE-1".as_slice(),
        secret,
    ] {
        let length = u16::try_from(field.len()).map_err(io::Error::other)?;
        writer.write_all(&length.to_be_bytes())?;
        writer.write_all(field)?;
    }
    writer.flush()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn authorization_record_is_private_and_uses_standard_lengths() {
        let mut encoded = Vec::new();
        write_cookie(&mut encoded, 5123, &[42; 16]).unwrap();
        assert_eq!(&encoded[..12], b"\xff\xff\0\0\0\x045123\0\x12");
        assert_eq!(&encoded[12..30], b"MIT-MAGIC-COOKIE-1");
        assert_eq!(&encoded[30..32], &[0, 16]);
        assert_eq!(&encoded[32..], &[42; 16]);
    }
}
