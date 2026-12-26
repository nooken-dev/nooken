//! Paste into the focused app on native Wayland and WSL. Only WSL exports
//! explicit app copies, through the Windows clipboard helper.
use super::{Client, Desktop, clipboard::Clipboard, paste::read_offer};
use crate::{files, jobs::Context};
use base64::{Engine as _, engine::general_purpose::STANDARD};
use image::{ImageDecoder, codecs::png::PngDecoder};
use serde_json::{Value, json};

use std::{
    io::{self, Cursor, Read, Write},
    net::Shutdown,
    os::{
        fd::{AsFd, OwnedFd},
        unix::net::UnixStream,
    },
    path::Path,
    process::{Child, Command, Stdio},
    sync::{
        Arc, Mutex,
        atomic::{AtomicBool, Ordering},
        mpsc::{self, Receiver, TryRecvError},
    },
    thread,
    time::{Duration, Instant},
};

const POWERSHELL: &str = "/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe";
const HELPER: &str = include_str!("../../../wsl/clipboard.ps1");
const MAX_TEXT: usize = 1024 * 1024;
const MAX_IMAGE: usize = 64 * 1024 * 1024;
const TEXT: u32 = 1;
const PNG: u32 = 2;
const SEQUENCE: u32 = 3;
const READ: u32 = 4;
const TRANSFER_TIMEOUT: Duration = Duration::from_secs(4);
const BUSY: &str = "The Windows clipboard is unavailable. Try copying again.";
const LARGE: &str = "Copy the image file itself for pictures over 24 megapixels.";
const FORMATS: &[&std::ffi::CStr] = &[c"image/png", c"text/plain;charset=utf-8"];

enum Payload {
    Text(String),
    Png(Vec<u8>),
}

impl Payload {
    fn decode(format: u32, bytes: Vec<u8>) -> Result<Option<Self>, &'static str> {
        match format {
            0 => Ok(None),
            1 => String::from_utf8(bytes)
                .map(|text| Some(Self::Text(text)))
                .map_err(|_| "Invalid clipboard text."),

            2 => {

                let decoder = PngDecoder::new(Cursor::new(&bytes)).map_err(|_| "Couldn't read this clipboard image.")?;
                let (width, height) = decoder.dimensions();

                if width > 10000 || height > 5760 || u64::from(width) * u64::from(height) > 24_000_000 {
                    return Err(LARGE);
                }

                Ok(Some(Self::Png(bytes)))

            }

            6 => Err("The Windows clipboard selection is too large. Copy the file itself instead."),
            _ => Err(BUSY),
        }
    }
}

struct Connection {
    socket: UnixStream,
    process: Child,
}

impl Connection {
    fn start() -> io::Result<Self> {
        let (socket, child) = UnixStream::pair()?;

        socket.set_read_timeout(Some(TRANSFER_TIMEOUT))?;
        socket.set_write_timeout(Some(TRANSFER_TIMEOUT))?;

        let script: Vec<u8> = HELPER.encode_utf16().flat_map(u16::to_le_bytes).collect();
        let process = Command::new(POWERSHELL)
            .args(["-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden", "-STA", "-EncodedCommand"])
            .arg(STANDARD.encode(script))
            .stdin(OwnedFd::from(child.try_clone()?))
            .stdout(OwnedFd::from(child))
            .stderr(Stdio::null())
            .spawn()?;

        Ok(Self { socket, process })
    }

    fn exchange(&mut self, operation: u32, sequence: u32, data: &[u8]) -> io::Result<(u32, u32, Vec<u8>)> {
        for word in [operation, sequence, data.len() as u32] {
            self.socket.write_all(&word.to_le_bytes())?;
        }

        self.socket.write_all(data)?;

        let mut word = [0; 4];

        self.socket.read_exact(&mut word)?;

        let format = u32::from_le_bytes(word);

        self.socket.read_exact(&mut word)?;

        let sequence = u32::from_le_bytes(word);

        self.socket.read_exact(&mut word)?;

        let len = u32::from_le_bytes(word) as usize;

        let limit = match format {
            TEXT => MAX_TEXT,
            PNG => MAX_IMAGE,
            _ => 0,
        };

        if len > limit {
            return Err(io::Error::new(io::ErrorKind::InvalidData, "clipboard payload"));
        }

        let mut bytes = vec![0; len];

        self.socket.read_exact(&mut bytes)?;
        Ok((format, sequence, bytes))
    }
}

impl Drop for Connection {
    fn drop(&mut self) {
        let _ = self.socket.shutdown(Shutdown::Both);
        let _ = self.process.kill();
        let _ = self.process.wait();
    }
}

#[derive(Default)]
struct State {
    connection: Option<Connection>,
    app_sequence: u32,
}

impl State {
    fn exchange(&mut self, operation: u32, sequence: u32, data: &[u8]) -> Result<(u32, u32, Vec<u8>), &'static str> {
        if self.connection.is_none() {
            self.connection = Some(Connection::start().map_err(|_| BUSY)?);
        }

        match self.connection.as_mut().unwrap().exchange(operation, sequence, data) {
            Ok(reply) => Ok(reply),

            Err(_) => {

                self.connection = None;
                Err(BUSY)

            }
        }
    }
}

#[derive(Clone, Default)]
pub(crate) struct WindowsClipboard(Arc<Mutex<State>>);

impl WindowsClipboard {
    fn read(&self, prefer_apps: bool) -> Result<Option<Payload>, &'static str> {
        let mut state = self.0.lock().map_err(|_| BUSY)?;
        let skip = if prefer_apps { state.app_sequence } else { 0 };
        let (format, _, bytes) = state.exchange(READ, skip, &[])?;

        Payload::decode(format, bytes)
    }

    fn sequence(&self) -> Result<u32, &'static str> {
        let mut state = self.0.lock().map_err(|_| BUSY)?;
        let (_, sequence, _) = state.exchange(SEQUENCE, 0, &[])?;

        Ok(sequence)
    }

    pub(crate) fn paste(&self, ctx: &Context, root: &Path, preview: bool) -> Result<Value, String> {
        match self.read(false)? {
            Some(Payload::Text(text)) => Ok(json!({"clipboard_text":text})),
            Some(Payload::Png(png)) if preview => Ok(json!({"clipboard_png":STANDARD.encode(png)})),
            Some(Payload::Png(png)) => files::bring(ctx, root, "Clipboard.png", png.as_slice(), png.len() as u64),
            None => Ok(json!({})),
        }
    }
}

struct Copy {
    before: u64,
    sequence: Receiver<Result<u32, &'static str>>,
    started: Instant,
    cancelled: Arc<AtomicBool>,
}

type KeyEvent = (i32, i32, bool, i32, bool);

// Dictation tools see the game as one window, so they cannot choose a
// different shortcut for terminals. Always send Ctrl+V with the returned
// Shift state. Sending Shift+Insert unchanged can request PRIMARY instead.
fn native_paste_shift(key: i32, control: bool, shift: bool, terminal: bool) -> Option<bool> {
    match (key, control, shift) {
        (86, true, _) => Some(terminal || shift),
        (45, false, true) => Some(terminal),
        _ => None,
    }
}

struct Paste {
    slot: i64,
    key: i32,
    control: bool,
    shift: bool,
    keys: Vec<KeyEvent>,
    reply: Receiver<Result<Option<Payload>, &'static str>>,
}

#[derive(Default)]
pub(super) struct AppClipboard {
    pub(super) wayland: Option<super::wayland_clipboard::WaylandClipboard>,
    transient: Option<(i64, Instant)>,
    windows: WindowsClipboard,
    copy: Option<Copy>,
    last_copy: Arc<AtomicBool>,
    paste: Option<Paste>,
}

impl AppClipboard {
    pub(super) fn local_offer(&mut self) {
        self.transient = None;

        if let Some(wayland) = &mut self.wayland {
            wayland.local_offer();
        }
    }

    pub(super) fn blur(&mut self) {
        self.paste = None;
    }

    fn copy(&mut self, clipboard: &Clipboard) {
        self.last_copy.store(true, Ordering::Relaxed);
        self.last_copy = Arc::default();

        let (send, sequence) = mpsc::channel();
        let windows = self.windows.clone();

        thread::spawn(move || {
            let _ = send.send(windows.sequence());
        });

        self.copy = Some(Copy {
            before: clipboard.copied(),
            sequence,
            started: Instant::now(),
            cancelled: self.last_copy.clone(),
        });
    }

    fn export(&mut self, clipboard: &Clipboard) {
        let Some(copy) = self.copy.as_ref() else {
            return;
        };

        let generation = clipboard.copied();

        if copy.started.elapsed() > Duration::from_millis(550) {
            self.copy = None;
        } else if generation > copy.before {

            let copy = self.copy.take().unwrap();
            let transfer = UnixStream::pair()
                .ok()
                .and_then(|(reader, writer)| clipboard.request(FORMATS, writer.as_fd()).map(|format| (reader, format)));
            let windows = self.windows.clone();

            thread::spawn(move || copy.publish(windows, transfer));

        }
    }
}

impl Copy {
    fn publish(self, windows: WindowsClipboard, transfer: Option<(UnixStream, usize)>) {
        let Ok(Ok(sequence)) = self.sequence.recv_timeout(TRANSFER_TIMEOUT) else {
            return;
        };

        if let Ok(mut state) = windows.0.lock()
            && !self.cancelled.load(Ordering::Relaxed)
        {
            state.app_sequence = sequence;
        }

        let Some((reader, format)) = transfer else {
            return;
        };

        let (kind, limit) = if format == 0 { (PNG, MAX_IMAGE) } else { (TEXT, MAX_TEXT) };

        if let Ok(bytes) = read_offer(reader, limit, || self.cancelled.load(Ordering::Relaxed))
            && let Ok(mut state) = windows.0.lock()
            && !self.cancelled.load(Ordering::Relaxed)
            && let Ok((SEQUENCE, sequence, _)) = state.exchange(kind, sequence, &bytes)
        {
            state.app_sequence = sequence;
        }
    }
}

impl Desktop {
    pub(super) fn clear_host_text(&mut self) {
        if let Some((slot, _)) = self.host_clipboard.transient.take()
            && let Some(client) = self.input(slot)
            && let Some(clipboard) = &client.api.clipboard
        {
            // The compositor clears only an external offer on this seat.
            clipboard.offer(client.server, false, &[]);
        }
    }

    pub(crate) fn windows_clipboard(&self) -> Option<WindowsClipboard> {
        self.windows_clipboard_enabled.then(|| self.host_clipboard.windows.clone())
    }

    pub(super) fn defer_key_for_paste(&mut self, slot: i64, event: KeyEvent) -> bool {
        // Ordinary typing after Ctrl+V must reach the app after the paste.
        if self
            .host_clipboard
            .paste
            .as_ref()
            .is_some_and(|paste| paste.slot == slot && paste.keys.len() == 64)
        {

            let paste = self.host_clipboard.paste.take().unwrap();

            self.finish_host_paste(paste, None);

        }

        if let Some(paste) = self.host_clipboard.paste.as_mut().filter(|paste| paste.slot == slot) {

            paste.keys.push(event);
            return true;

        }

        false
    }

    pub(super) fn host_clipboard_key(&mut self, slot: i64, key: i32, mods: i32) -> bool {
        if (!self.windows_clipboard_enabled && self.host_clipboard.wayland.is_none()) || !matches!(key, 45 | 67 | 86 | 88) {
            return false;
        }

        let Some(client) = self.input(slot) else {
            return false;
        };

        let control = client.keys.contains(&29) || mods & 2 != 0;
        let shift = client.keys.contains(&42) || mods & 1 != 0;

        if mods & 12 != 0 || client.keys.contains(&56) {
            return false;
        }

        let terminal = client.launch.uses_terminal();

        let Some(clipboard) = self.api.as_ref().and_then(|api| api.clipboard.as_ref()) else {
            return false;
        };

        if let Some(wayland) = &mut self.host_clipboard.wayland {

            let Some(shift) = native_paste_shift(key, control, shift, terminal) else {
                return false;
            };

            if !clipboard.can_import() {
                return false;
            }

            let Some(reader) = wayland.request(clipboard.generation()) else {
                return false;
            };

            let (send, reply) = mpsc::channel();

            thread::spawn(move || {

                let start = Instant::now();
                let result = read_offer(reader, MAX_TEXT, || start.elapsed() > Duration::from_secs(1))
                    .and_then(|bytes| Payload::decode(TEXT, bytes));
                let _ = send.send(result);

            });

            self.host_clipboard.paste = Some(Paste {
                slot,
                key: 86,
                control: true,
                shift,
                keys: Vec::new(),
                reply,
            });

            return true;

        }

        if control && (key == 45 && !shift || matches!(key, 67 | 88) && (!terminal || shift)) {
            self.host_clipboard.copy(clipboard);
        } else if (key == 86 && control && (!terminal || shift) || key == 45 && shift && !control) && clipboard.can_import() {

            let prefer_apps = clipboard.generation() != 0;
            let windows = self.host_clipboard.windows.clone();
            let (send, reply) = mpsc::channel();

            thread::spawn(move || {
                let _ = send.send(windows.read(prefer_apps));
            });

            self.host_clipboard.paste = Some(Paste {
                slot,
                key,
                control,
                shift,
                keys: Vec::new(),
                reply,
            });

            return true;

        }

        false
    }

    pub(super) fn pump_host_clipboard(&mut self) {
        if self
            .host_clipboard
            .transient
            .is_some_and(|(_, start)| start.elapsed() >= Duration::from_secs(2))
        {
            self.clear_host_text();
        }

        let Some(clipboard) = self.api.as_ref().and_then(|api| api.clipboard.as_ref()) else {
            return;
        };

        if let Some(wayland) = &mut self.host_clipboard.wayland {
            wayland.dispatch(clipboard.generation());
        } else if self.windows_clipboard_enabled {
            self.host_clipboard.export(clipboard);
        }

        let Some(paste) = self.host_clipboard.paste.as_ref() else {
            return;
        };

        let payload = match paste.reply.try_recv() {
            Ok(result) => result.ok().flatten(),
            Err(TryRecvError::Empty) => return,
            Err(TryRecvError::Disconnected) => None,
        };

        let paste = self.host_clipboard.paste.take().unwrap();

        self.finish_host_paste(paste, payload);
    }

    fn finish_host_paste(&mut self, paste: Paste, payload: Option<Payload>) {
        // Never substitute an older private selection for a failed dictation.
        if (payload.is_some() || self.windows_clipboard_enabled)
            && let Some(client) = self.input(paste.slot)
            && let Some(clipboard) = &client.api.clipboard
        {

            let offered = match payload {
                Some(Payload::Png(bytes)) => clipboard.offer(client.server, true, &bytes),
                Some(Payload::Text(text)) => clipboard.offer(client.server, false, text.as_bytes()),
                None => clipboard.offer(client.server, false, &[]),
            };

            if offered {

                client.paste_key(&paste);

                if self.host_clipboard.wayland.is_some() {
                    self.host_clipboard.transient = Some((paste.slot, Instant::now()));
                }

            }

        }

        for (key, unicode, down, mods, echo) in paste.keys {
            self.key(paste.slot, key, unicode, down, mods, echo);
        }
    }
}

impl Client {
    fn paste_key(&self, paste: &Paste) {
        // Some users release the chord before the host request finishes.
        // Temporarily restore its modifiers and leave the real keys alone.
        let modifiers = [(29, paste.control), (42, paste.shift)];
        let key = super::evdev(paste.key).unwrap();

        // SAFETY: input() checked that this view still owns keyboard focus.
        unsafe {

            for (code, down) in modifiers {
                if down != self.keys.contains(&code) {
                    (self.api.key)(self.server, code, i32::from(down));
                }
            }

            (self.api.key)(self.server, key, 1);
            (self.api.key)(self.server, key, 0);

            for (code, down) in modifiers.into_iter().rev() {
                if down != self.keys.contains(&code) {
                    (self.api.key)(self.server, code, i32::from(!down));
                }
            }

        }
    }
}

/// Disposable profiles must only transfer offers between their private clients.
fn qa_profile(present: impl Fn(&str) -> bool) -> bool {
    ["PUFFIN_WORKSPACE_QA", "PUFFIN_WAYLAND_QA", "PUFFIN_QA_PROFILES"]
        .into_iter()
        .any(present)
}

fn windows_session(present: impl Fn(&str) -> bool) -> bool {
    present("WSL_DISTRO_NAME") && !qa_profile(present)
}

pub(super) fn wayland_session(present: impl Fn(&str) -> bool) -> bool {
    // A WAYLAND_SOCKET fd belongs to the engine. Never take it over.
    present("WAYLAND_DISPLAY") && !present("WAYLAND_SOCKET") && !present("WSL_DISTRO_NAME") && !qa_profile(present)
}

/// Allow the Windows helper only in an interactive WSL player.
pub(super) fn enabled() -> bool {
    windows_session(|key| std::env::var_os(key).is_some()) && Path::new(POWERSHELL).is_file()
}

#[cfg(test)]
mod tests {
    use super::{native_paste_shift, wayland_session, windows_session};

    #[test]
    fn only_interactive_sessions_use_their_host_clipboard() {
        assert!(!windows_session(|_| false));
        assert!(windows_session(|key| key == "WSL_DISTRO_NAME"));
        assert!(wayland_session(|key| key == "WAYLAND_DISPLAY"));
        assert!(!wayland_session(|key| matches!(key, "WAYLAND_DISPLAY" | "WSL_DISTRO_NAME")));
        assert!(!wayland_session(|key| matches!(key, "WAYLAND_DISPLAY" | "WAYLAND_SOCKET")));

        for profile in ["PUFFIN_WORKSPACE_QA", "PUFFIN_WAYLAND_QA", "PUFFIN_QA_PROFILES"] {

            assert!(!windows_session(|key| key == "WSL_DISTRO_NAME" || key == profile));
            assert!(!wayland_session(|key| key == "WAYLAND_DISPLAY" || key == profile));

        }
    }

    #[test]
    fn native_paste_uses_the_focused_app_chord() {
        for terminal in [false, true] {

            assert_eq!(native_paste_shift(86, true, false, terminal), Some(terminal));
            assert_eq!(native_paste_shift(45, false, true, terminal), Some(terminal));
            assert_eq!(native_paste_shift(86, true, true, terminal), Some(true));

            for (key, ctrl, shift) in [
                (86, false, false),
                (86, false, true),
                (45, true, false),
                (67, true, false),
                (88, true, false),
            ] {
                assert_eq!(native_paste_shift(key, ctrl, shift, terminal), None);
            }

        }
    }
}
