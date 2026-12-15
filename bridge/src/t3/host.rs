//! Windows owns the app as a real child of a borderless Puffin Bay viewport.
//! The viewport lives in a tiny companion with its own message pump. If
//! Godot disappears, the command pipe closes and the companion still has
//! time to return the original HWND, frame and desktop placement.
use super::*;
use std::{
    io::{self, BufRead, Read, Write},
    os::windows::process::CommandExt,
    process::Child,
    sync::mpsc,
    thread,
};
use windows::{
    Win32::{
        Foundation::{HMODULE, LRESULT, WPARAM},
        System::{
            LibraryLoader::{
                GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS,
                GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, GetModuleFileNameW,
                GetModuleHandleExW,
            },
            Threading::CREATE_NO_WINDOW,
        },
        UI::{
            HiDpi::{DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2, SetProcessDpiAwarenessContext},
            Input::KeyboardAndMouse::{GetFocus, SetFocus},
            Shell::{DefSubclassProc, SetWindowSubclass},
        },
    },
    core::PCWSTR,
};

const LOST: &str = "The Windows app host did not respond. The app is returning to the desktop.";
const UNAVAILABLE: &str =
    "The Windows app host is missing. Run Setup to install the complete build.";
const SWITCH: &str = "--puffin-desk-stdio";

fn peer_binary() -> Result<PathBuf, String> {
    let mut module = HMODULE::default();
    let mut file = [0u16; 32768];
    // SAFETY: identify our own module by the address of this function,
    // never via PATH, a save or the user's working directory.
    unsafe {
        GetModuleHandleExW(
            GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
            PCWSTR(peer_binary as *const () as *const u16),
            &mut module,
        )
        .map_err(|_| UNAVAILABLE)?;
        let n = GetModuleFileNameW(Some(module), &mut file) as usize;
        if n == 0 || n >= file.len() {
            return Err(UNAVAILABLE.into());
        }
        let path = PathBuf::from(OsString::from_wide(&file[..n]));
        let base = path.parent().ok_or(UNAVAILABLE)?;
        #[cfg(test)]
        let base = if base.file_name().is_some_and(|d| d == "deps") {
            base.parent().ok_or(UNAVAILABLE)?
        } else {
            base
        };
        let binary = base.join("puffin_desk.exe");
        if !binary.is_file() {
            return Err(UNAVAILABLE.into());
        }
        Ok(binary)
    }
}

#[derive(serde::Serialize, serde::Deserialize)]
struct Start {
    parent: u32,
    game: isize,
    target: isize,
    pid: u32,
    thread: u32,
    kind: String,
    area: [i32; 4],
}

pub(super) struct Peer {
    child: Child,
    ready: mpsc::Receiver<Result<isize, String>>,
    pub(super) window: Option<HWND>,
    started: Instant,
    stopped: bool,
}

impl Peer {
    pub(super) fn launch(game: HWND, app: &Candidate, area: [i32; 4]) -> Result<Self, String> {
        let start = Start {
            parent: std::process::id(),
            game: game.0 as isize,
            target: app.hwnd.0 as isize,
            pid: app.pid,
            thread: app.thread,
            kind: app.kind.key().into(),
            area,
        };
        let mut child = Command::new(peer_binary()?)
            .arg(SWITCH)
            .creation_flags(CREATE_NO_WINDOW.0)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .map_err(|_| UNAVAILABLE)?;
        let stdout = child.stdout.take().ok_or(LOST)?;
        writeln!(
            child.stdin.as_mut().ok_or(LOST)?,
            "{}",
            serde_json::to_string(&start).map_err(|_| LOST)?
        )
        .map_err(|_| LOST)?;
        let (tx, rx) = mpsc::sync_channel(1);
        thread::Builder::new()
            .name("Puffin viewport".into())
            .spawn(move || {
                let mut line = String::new();
                let _ = io::BufReader::new(stdout.take(1024)).read_line(&mut line);
                let reply = serde_json::from_str::<Result<isize, String>>(&line)
                    .unwrap_or_else(|_| Err(LOST.into()));
                let _ = tx.send(reply);
            })
            .map_err(|_| LOST)?;
        Ok(Self {
            child,
            ready: rx,
            window: None,
            started: Instant::now(),
            stopped: false,
        })
    }

    pub(super) fn stage(&mut self, app: &Candidate) -> Result<Option<HWND>, String> {
        let hwnd = if let Some(hwnd) = self.window {
            hwnd
        } else {
            match self.ready.try_recv() {
                Ok(reply) => HWND(reply? as *mut _),
                Err(mpsc::TryRecvError::Empty)
                    if self.started.elapsed() < Duration::from_secs(12) =>
                {
                    return Ok(None);
                }
                Err(_) => return Err(LOST.into()),
            }
        };
        // SAFETY: never capture a window unless it belongs to our own child
        // process and the exact selected app is inside it.
        if self.child.try_wait().map_err(|_| LOST)?.is_some()
            || !app.live()
            || owner(hwnd).0 != self.child.id()
            || unsafe { GetAncestor(app.hwnd, GA_PARENT) } != hwnd
        {
            return Err(LOST.into());
        }
        self.window = Some(hwnd);
        Ok(Some(hwnd))
    }
    pub(super) fn stop(&mut self, desktop: bool) -> Result<(), String> {
        if self.stopped {
            return Ok(());
        }
        self.stopped = true;
        if let Some(mut stream) = self.child.stdin.take() {
            let _ = stream.write_all(if desktop { b"D" } else { b"I" });
        }
        // The helper must finish restoration before the picker lists
        // windows again. Never terminate a host holding another program.
        let start = Instant::now();
        while start.elapsed() < Duration::from_millis(1600) {
            if let Some(status) = self.child.try_wait().map_err(|_| LOST)? {
                return if status.success() {
                    Ok(())
                } else {
                    Err(LOST.into())
                };
            }
            thread::sleep(Duration::from_millis(8));
        }
        Err(
            "Windows is still restoring the app. Finish any open dialog before reopening it."
                .into(),
        )
    }
}
impl Drop for Peer {
    fn drop(&mut self) {
        let _ = self.stop(false);
    }
}

unsafe extern "system" fn frame_proc(
    h: HWND,
    msg: u32,
    w: WPARAM,
    l: LPARAM,
    _id: usize,
    _data: usize,
) -> LRESULT {
    // Only subclass the helper's own private STATIC. In particular an
    // Alt+F4 for the staging window must release, never destroy, its child.
    if msg == WM_CLOSE {
        // SAFETY: post to this thread, which handles restoration first.
        unsafe { PostQuitMessage(0) }
        return LRESULT(0);
    }
    if msg == WM_SYSCOMMAND
        && matches!(
            (w.0 & 0xfff0) as u32,
            SC_SIZE | SC_MOVE | SC_MAXIMIZE | SC_MINIMIZE
        )
    {
        return LRESULT(0);
    }
    // SAFETY: the original message and callback parameters are unchanged.
    unsafe { DefSubclassProc(h, msg, w, l) }
}

fn pump() -> bool {
    let mut msg = MSG::default();
    // SAFETY: process only messages on this companion's own GUI thread.
    unsafe {
        for _ in 0..200 {
            if !PeekMessageW(&mut msg, None, 0, 0, PM_REMOVE).as_bool() {
                break;
            }
            if msg.message == WM_QUIT {
                return false;
            }
            let _ = TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }
    true
}

struct Home {
    app: Candidate,
    game: HWND,
    original: WINDOWPLACEMENT,
    normal: Option<(RECT, HMONITOR)>,
    desktop: bool,
}
impl Home {
    fn save(app: Candidate, game: HWND) -> Result<Self, String> {
        let original = placement(app.hwnd).ok_or(GONE)?;
        let normal = if original.showCmd == SW_SHOWNORMAL.0 as u32 {
            let frame = rect(app.hwnd).ok_or(GONE)?;
            // SAFETY: query only, used to avoid a stale monitor on restore.
            Some((frame, unsafe {
                MonitorFromRect(&frame, MONITOR_DEFAULTTONULL)
            }))
        } else {
            None
        };
        Ok(Self {
            app,
            game,
            original,
            normal,
            desktop: false,
        })
    }
    fn normalize(&self) -> Result<(), String> {
        let hwnd = self.app.hwnd;
        if !self.app.live() {
            return Err(GONE.into());
        }
        // SAFETY: ordinary, explicitly chosen, non-hung top-level window.
        unsafe {
            if !IsWindowEnabled(hwnd).as_bool() || IsHungAppWindow(hwnd).as_bool() {
                return Err(BUSY.into());
            }
            if IsIconic(hwnd).as_bool() || IsZoomed(hwnd).as_bool() {
                let mut saved = self.original;
                saved.showCmd = SW_SHOWNOACTIVATE.0 as u32;
                saved.flags = WINDOWPLACEMENT_FLAGS(0);
                SetWindowPlacement(hwnd, &saved).map_err(|_| ACCESS)?;
                let began = Instant::now();
                while IsIconic(hwnd).as_bool() || IsZoomed(hwnd).as_bool() {
                    if began.elapsed() > Duration::from_secs(2) || !pump() {
                        return Err(ACCESS.into());
                    }
                    thread::sleep(Duration::from_millis(8));
                }
            }
        }
        Ok(())
    }
}
impl Drop for Home {
    fn drop(&mut self) {
        if !self.app.live() {
            return;
        }
        let hwnd = self.app.hwnd;
        let mut saved = self.original;
        // SAFETY: the clip has already released the original app. Restrict
        // changes to the very same window, never touch a replacement.
        unsafe {
            if GetWindowLongW(hwnd, GWL_STYLE) as u32 & WS_CHILD.0 != 0 {
                return;
            }
            let foreground = GetForegroundWindow();
            if let Some((r, monitor)) = self.normal
                && MonitorFromRect(&r, MONITOR_DEFAULTTONULL) == monitor
            {
                let _ = SetWindowPos(
                    hwnd,
                    None,
                    r.left,
                    r.top,
                    r.right - r.left,
                    r.bottom - r.top,
                    SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER,
                );
            } else {
                if saved.showCmd == SW_SHOWNORMAL.0 as u32 {
                    saved.showCmd = SW_SHOWNOACTIVATE.0 as u32
                } else if saved.showCmd == SW_SHOWMINIMIZED.0 as u32 {
                    saved.showCmd = if self.desktop {
                        SW_SHOWNOACTIVATE.0
                    } else {
                        SW_SHOWMINNOACTIVE.0
                    } as u32;
                }
                let _ = SetWindowPlacement(hwnd, &saved);
            }
            if IsWindow(Some(self.game)).as_bool() && IsWindowEnabled(hwnd).as_bool() {
                if self.desktop {
                    if foreground == self.game || foreground == hwnd {
                        layer(hwnd, HWND_TOP);
                        let _ = SetForegroundWindow(hwnd);
                    }
                } else {
                    layer(hwnd, self.game);
                    if GetForegroundWindow() == hwnd {
                        let _ = SetForegroundWindow(self.game);
                    }
                }
            }
        }
    }
}

// Called from the viewport's own thread while it has activation. SetParent
// links the two UI queues, so Windows can focus the real app control. Don't
// disturb a sub-control that already owns the user's caret or an IME.
pub(super) fn focus_control(target: HWND) {
    // SAFETY: the caller verified the selected process and parent.
    unsafe {
        let focus = GetFocus();
        if focus != target && !IsChild(target, focus).as_bool() {
            let _ = SetFocus(Some(target));
        }
    }
}

fn run(start: Start) -> Result<(), String> {
    let game = HWND(start.game as *mut _);
    let target = HWND(start.target as *mut _);
    let parent = Process::open(start.parent).ok_or(LOST)?;
    if !parent.running() || owner(game).0 != start.parent || start.parent == start.pid {
        return Err(LOST.into());
    }
    let area = slot(game, start.area)?;
    let kind = App::parse(&start.kind)?;
    let app = Candidate::discover(target, test_session(), kind).ok_or(GONE)?;
    if (app.pid, app.thread) != (start.pid, start.thread) {
        return Err(GONE.into());
    }
    let mut home = Home::save(app, game)?;
    home.normalize()?;
    let mut viewport = super::viewport::Viewport::new(game, target, kind, area)?;
    let window = viewport.window;
    // SAFETY: only the private clip shell created on our own thread.
    if !unsafe { SetWindowSubclass(window, Some(frame_proc), 1, 0) }.as_bool() {
        return Err(ACCESS.into());
    }
    let (tx, rx) = mpsc::channel();
    thread::Builder::new()
        .name("Desk lifetime".into())
        .spawn(move || {
            let mut instruction = [0u8; 1];
            let _ = io::stdin().read_exact(&mut instruction);
            let _ = tx.send(instruction[0]);
        })
        .map_err(|_| LOST)?;
    let reply: Result<isize, String> = Ok(window.0 as isize);
    writeln!(
        io::stdout(),
        "{}",
        serde_json::to_string(&reply).map_err(|_| LOST)?
    )
    .map_err(|_| LOST)?;
    let mut active = false;
    let mut outcome = Ok(());
    while pump() && parent.running() && owner(game).0 == start.parent && home.app.live() {
        match rx.try_recv() {
            Ok(code) => {
                home.desktop = code == b'D';
                break;
            }
            Err(mpsc::TryRecvError::Disconnected) => break,
            Err(mpsc::TryRecvError::Empty) => {}
        }
        // SAFETY: activation follows a player click. Native IME, shortcuts
        // and keyboard delivery are left to the real focused child control.
        unsafe {
            let foreground = GetForegroundWindow();
            let now = foreground == window;
            if now && IsWindowEnabled(target).as_bool() {
                focus_control(target);
            }
            if now && !active {
                layer(window, game)
            }
            active = now;
            if !IsIconic(window).as_bool()
                && !IsIconic(target).as_bool()
                && !moving(home.app.thread)
                && let Some(area) = rect(window)
            {
                if let Err(reason) = viewport.fit(area) {
                    outcome = Err(reason);
                    break;
                }
            }
        }
        thread::sleep(Duration::from_millis(12));
    }
    // If a modal briefly delays restoration, keep its viewport alive.
    while viewport.release().is_err()
        && home.app.live()
        && unsafe { IsChild(window, target).as_bool() }
    {
        pump();
        thread::sleep(Duration::from_millis(100));
    }
    drop(viewport);
    drop(home);
    outcome
}

pub(super) fn main() -> Result<(), String> {
    if std::env::args().nth(1).as_deref() != Some(SWITCH) {
        return Err(UNAVAILABLE.into());
    }
    // SAFETY: set per-monitor DPI before creating any native windows.
    unsafe {
        let _ = SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    }
    let mut line = String::new();
    io::stdin()
        .lock()
        .take(2048)
        .read_line(&mut line)
        .map_err(|_| LOST)?;
    let start = serde_json::from_str(&line).map_err(|_| LOST)?;
    let outcome = run(start);
    if let Err(reason) = &outcome {
        let reply: Result<isize, &str> = Err(reason);
        let _ = writeln!(
            io::stdout(),
            "{}",
            serde_json::to_string(&reply).unwrap_or_default()
        );
    }
    outcome
}
