//! A game-composited view of one explicitly chosen Windows client. The source
//! is a child of an independently recoverable, borderless Puffin viewport.
//! Frame transfers stay in memory and end with the desk session.
mod apps;
mod child;
mod host;
pub(crate) fn run_host() -> Result<(), String> {
    host::main()
}
pub(crate) mod frame;
mod pointer;
#[cfg(all(test, debug_assertions))]
mod presentation_test;
use crate::window_capture as surface;
mod viewport;
use apps::App;
use std::process::{Command, Stdio};
use surface::Surface;

pub(crate) fn installed(key: &str) -> Option<PathBuf> {
    App::parse(key).ok()?.installed()
}
use crate::codex;
use serde_json::{Value, json};
use std::{
    ffi::OsString,
    os::windows::ffi::OsStringExt,
    path::{Path, PathBuf},
    rc::Rc,
    time::{Duration, Instant},
};
use windows::{
    Win32::{
        Foundation::{CloseHandle, HANDLE, HWND, LPARAM, POINT, RECT, WAIT_TIMEOUT},
        Graphics::{
            Dwm::{DWMWA_CLOAKED, DwmGetWindowAttribute},
            Gdi::{ClientToScreen, HMONITOR, MONITOR_DEFAULTTONULL, MonitorFromRect},
        },
        System::Threading::{
            GetCurrentProcessId, OpenProcess, PROCESS_NAME_WIN32,
            PROCESS_QUERY_LIMITED_INFORMATION, PROCESS_SYNCHRONIZE, QueryFullProcessImageNameW,
            WaitForSingleObject,
        },
        UI::{Input::KeyboardAndMouse::IsWindowEnabled, WindowsAndMessaging::*},
    },
    core::{BOOL, PWSTR},
};

const GONE: &str = "That window has closed. Choose another window.";
const BUSY: &str = "Finish the dialog in the app, then try again.";
const ACCESS: &str = "Windows couldn’t fit this app. Run both apps with the same permissions.";
const SMALL: &str = "Make the game window larger or hide the island view to fit the app.";
const ASYNC: SET_WINDOW_POS_FLAGS =
    SET_WINDOW_POS_FLAGS(SWP_ASYNCWINDOWPOS.0 | SWP_NOACTIVATE.0 | SWP_NOOWNERZORDER.0);

#[derive(Default)]
pub(crate) struct Dock {
    choices: Vec<Rc<Candidate>>,
    session: Option<Session>,
}

// Keeping an open process handle lets us reject stale window selections
// even if Windows has since recycled the numeric PID or HWND.
struct Process(HANDLE);
impl Process {
    fn open(pid: u32) -> Option<Self> {
        // SAFETY: query/synchronize only, non-inheritable. Drop owns the handle.
        unsafe {
            OpenProcess(
                PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_SYNCHRONIZE,
                false,
                pid,
            )
            .ok()
            .map(Self)
        }
    }
    fn path(&self) -> Option<PathBuf> {
        let mut buf = vec![0u16; 32768];
        let mut size = buf.len() as u32;
        // SAFETY: size is the allocated UTF-16 capacity, updated on success.
        unsafe {
            QueryFullProcessImageNameW(
                self.0,
                PROCESS_NAME_WIN32,
                PWSTR(buf.as_mut_ptr()),
                &mut size,
            )
            .ok()?;
        }
        Some(PathBuf::from(OsString::from_wide(&buf[..size as usize])))
    }
    fn running(&self) -> bool {
        // SAFETY: querying a process this object holds, never blocking.
        unsafe { WaitForSingleObject(self.0, 0) == WAIT_TIMEOUT }
    }
}
impl Drop for Process {
    fn drop(&mut self) {
        // SAFETY: the only owner of the process handle.
        unsafe {
            let _ = CloseHandle(self.0);
        }
    }
}

struct Candidate {
    token: String,
    hwnd: HWND,
    pid: u32,
    thread: u32,
    process: Process,
    label: String,
    kind: App,
}

fn owner(hwnd: HWND) -> (u32, u32) {
    let mut pid = 0;
    // SAFETY: valid writable output, an invalid handle returns zero.
    let thread = unsafe { GetWindowThreadProcessId(hwnd, Some(&mut pid)) };
    (pid, thread)
}

fn rect(hwnd: HWND) -> Option<RECT> {
    let mut r = RECT::default();
    // SAFETY: r is writable for the duration of the call.
    unsafe { GetWindowRect(hwnd, &mut r) }.ok()?;
    Some(r)
}

fn placement(hwnd: HWND) -> Option<WINDOWPLACEMENT> {
    let mut saved = WINDOWPLACEMENT {
        length: size_of::<WINDOWPLACEMENT>() as u32,
        ..Default::default()
    };
    // SAFETY: the structure is initialized to the version requested by Windows.
    unsafe { GetWindowPlacement(hwnd, &mut saved) }.ok()?;
    Some(saved)
}

fn cloaked(hwnd: HWND) -> bool {
    let mut value = 0_u32;
    // SAFETY: DWMWA_CLOAKED returns a DWORD. A window on another virtual
    // desktop is not a candidate for docking on the current desktop.
    unsafe {
        DwmGetWindowAttribute(
            hwnd,
            DWMWA_CLOAKED,
            (&mut value as *mut u32).cast(),
            size_of::<u32>() as u32,
        )
        .is_ok()
            && value != 0
    }
}

fn class_name(hwnd: HWND) -> String {
    let mut buf = [0u16; 128];
    // SAFETY: windows-rs passes the correct length.
    let count = unsafe { GetClassNameW(hwnd, &mut buf) };
    String::from_utf16_lossy(&buf[..count.max(0) as usize])
}

fn suitable(hwnd: HWND, kind: App) -> bool {
    // SAFETY: read-only queries on top-level handles obtained from EnumWindows.
    unsafe {
        let style = GetWindowLongW(hwnd, GWL_STYLE) as u32;
        let extra = GetWindowLongW(hwnd, GWL_EXSTYLE) as u32;
        style & WS_CHILD.0 == 0
            && style & WS_THICKFRAME.0 != 0
            && extra & (WS_EX_TOOLWINDOW | WS_EX_TOPMOST | WS_EX_NOACTIVATE).0 == 0
            && IsWindowVisible(hwnd).as_bool()
            && GetWindow(hwnd, GW_OWNER).is_err()
            && kind.matches_class(&class_name(hwnd))
            && !cloaked(hwnd)
    }
}

// The test driver targets one disposable Electron process with a fresh
// profile. No test override, arbitrary executable or input path in releases.
#[cfg(debug_assertions)]
fn fixture_label(hwnd: HWND, path: &Path, pid: u32, kind: App) -> Option<String> {
    let token = std::env::var("PUFFIN_QA_T3_TOKEN").ok()?;
    let exe = PathBuf::from(std::env::var_os("PUFFIN_QA_T3_EXE")?);
    if token.len() < 16
        || Some(pid) != std::env::var("PUFFIN_QA_T3_PID").ok()?.parse().ok()
        || std::env::var("PUFFIN_QA_APP").unwrap_or_else(|_| "t3".into()) != kind.key()
        || match kind {
            App::T3 => path.file_name()?.to_str()? != "electron.exe",
            App::Chrome | App::Edge => kind.identify(path).is_none(),
            App::WeChat => {
                let dir = PathBuf::from(std::env::var_os("PUFFIN_QA_T3_DIR")?);
                let root = dir.parent()?;
                if root.parent()?.file_name()? != "qt-fixture" {
                    return None;
                }
                root.join("runtime/pythonw.exe").canonicalize().ok()? != exe.canonicalize().ok()?
            }
        }
        || !exe.is_absolute()
        || exe.canonicalize().ok()? != path.canonicalize().ok()?
    {
        return None;
    }
    let mut buf = [0u16; 200];
    // SAFETY: read the agreed fixture title only after checking its PID and path.
    let n = unsafe { GetWindowTextW(hwnd, &mut buf) };
    let title = String::from_utf16_lossy(&buf[..n.max(0) as usize]);
    if matches!(kind, App::Chrome | App::Edge) {
        return title
            .starts_with(&format!("Puffin QA {token} - "))
            .then(|| kind.identify(path))
            .flatten();
    }
    if title == format!("Puffin QA {token}") {
        Some(
            if kind == App::WeChat {
                "Qt desk"
            } else {
                "Test desk"
            }
            .into(),
        )
    } else if title == format!("Puffin QA {token} Two") {
        Some("Second test desk".into())
    } else {
        None
    }
}

fn test_session() -> bool {
    std::env::var_os("PUFFIN_QA_PROFILES").is_some()
        || std::env::var_os("PUFFIN_QA_T3_PID").is_some()
        || std::env::args_os().any(|s| s == "--verify-island")
}

impl Candidate {
    fn discover(hwnd: HWND, test: bool, kind: App) -> Option<Self> {
        let (pid, thread) = owner(hwnd);
        // SAFETY: reading the ID of this process.
        if thread == 0 || pid == unsafe { GetCurrentProcessId() } || !suitable(hwnd, kind) {
            return None;
        }
        #[cfg(debug_assertions)]
        if test && Some(pid) != std::env::var("PUFFIN_QA_T3_PID").ok()?.parse().ok() {
            return None;
        }
        let process = Process::open(pid)?;
        let path = process.path()?;
        let label = if test {
            #[cfg(debug_assertions)]
            {
                fixture_label(hwnd, &path, pid, kind)?
            }
            #[cfg(not(debug_assertions))]
            {
                return None;
            }
        } else {
            kind.identify(&path)?
        };
        Some(Self {
            token: uuid::Uuid::new_v4().simple().to_string(),
            hwnd,
            pid,
            thread,
            process,
            kind,
            label,
        })
    }
    fn live(&self) -> bool {
        self.process.running() && owner(self.hwnd) == (self.pid, self.thread)
    }
    fn describe(&self) -> Value {
        let r = placement(self.hwnd).unwrap_or_default().rcNormalPosition;
        // No native titles, project paths, messages or native handles cross the
        // boundary. Position and size distinguish otherwise identical windows.
        // SAFETY: read-only queries, the target can disappear at any time.
        let (minimized, maximized, enabled) = unsafe {
            (
                IsIconic(self.hwnd).as_bool(),
                IsZoomed(self.hwnd).as_bool(),
                IsWindowEnabled(self.hwnd).as_bool(),
            )
        };
        let (x, y) = pointer::title_area(self.hwnd, (r.right - r.left).max(800), self.kind);
        json!({"title_area":[x,y],"token":self.token,"label":self.label,"app":self.kind.key(),"width":r.right-r.left,"height":r.bottom-r.top,
               "x":r.left,"y":r.top,"minimized":minimized,"maximized":maximized,"enabled":enabled})
    }
}

fn enumerate(kind: App) -> Result<Vec<Candidate>, String> {
    unsafe extern "system" fn append_window(hwnd: HWND, p: LPARAM) -> BOOL {
        // SAFETY: EnumWindows is synchronous. The local vector lives through
        // the call, and no pointer to it leaves this function.
        unsafe { (&mut *(p.0 as *mut Vec<HWND>)).push(hwnd) };
        BOOL(1)
    }
    let mut list = Vec::<HWND>::new();
    let test = test_session();
    // SAFETY: passes an exclusive pointer valid until enumeration returns.
    unsafe {
        EnumWindows(
            Some(append_window),
            LPARAM((&mut list as *mut Vec<HWND>) as isize),
        )
    }
    .map_err(|_| "Unable to look for windows.")?;
    Ok(list
        .into_iter()
        .filter_map(|window| Candidate::discover(window, test, kind))
        .take(32)
        .collect())
}

// Convert the Godot pixel slot to screen pixels, independently of the
// workspace coordinates used by GetWindowPlacement/SetWindowPlacement.
fn fit_area(origin: POINT, client: RECT, area: [i32; 4]) -> Result<RECT, String> {
    let [x, y, width, height] = area;
    if x < 0
        || y < 0
        || width < 700
        || height < 400
        || x.saturating_add(width) > client.right.saturating_add(1)
        || y.saturating_add(height) > client.bottom.saturating_add(1)
    {
        return Err(SMALL.to_owned());
    }
    Ok(RECT {
        left: origin.x + x,
        top: origin.y + y,
        right: origin.x + (x + width).min(client.right),
        bottom: origin.y + (y + height).min(client.bottom),
    })
}

fn slot(host: HWND, area: [i32; 4]) -> Result<RECT, String> {
    let mut origin = POINT::default();
    let mut client = RECT::default();
    // SAFETY: the HWND belongs to this process, and both outputs are writable.
    unsafe {
        GetClientRect(host, &mut client).map_err(|_| SMALL)?;
        if !ClientToScreen(host, &mut origin).as_bool() {
            return Err(SMALL.into());
        }
    }
    fit_area(origin, client, area)
}

fn near(a: RECT, b: RECT) -> bool {
    a.left.abs_diff(b.left) <= 2
        && a.top.abs_diff(b.top) <= 2
        && a.right.abs_diff(b.right) <= 2
        && a.bottom.abs_diff(b.bottom) <= 2
}

fn place(hwnd: HWND, target: RECT) -> Result<(), String> {
    // SAFETY: a validated, independent app. Post to its UI thread rather
    // than blocking rendering on an Electron resize. Never set TOPMOST.
    unsafe {
        SetWindowPos(
            hwnd,
            None,
            target.left,
            target.top,
            target.right - target.left,
            target.bottom - target.top,
            ASYNC | SWP_NOZORDER,
        )
    }
    .map_err(|_| ACCESS.to_string())
}

fn layer(hwnd: HWND, after: HWND) {
    // SAFETY: change only the relative order, with no keyboard focus change.
    unsafe {
        let _ = SetWindowPos(
            hwnd,
            Some(after),
            0,
            0,
            0,
            0,
            ASYNC | SWP_NOSIZE | SWP_NOMOVE,
        );
    }
}

fn moving(thread: u32) -> bool {
    let mut info = GUITHREADINFO {
        cbSize: size_of::<GUITHREADINFO>() as u32,
        ..Default::default()
    };
    // SAFETY: query the window's owning UI thread, only inspect its move/resize flag.
    unsafe { GetGUIThreadInfo(thread, &mut info).is_ok() && info.flags.contains(GUI_INMOVESIZE) }
}

struct Session {
    host: HWND,
    app: Rc<Candidate>,
    peer: host::Peer,
    title_area: (i32, i32),
    target: Option<RECT>,
    fitted: bool,
    last_fit_request: Option<Instant>,
    keyboard: bool,
    last_foreground: HWND,
    live_view: Option<Surface>,
    last_frame: (i32, i32),
    first_frame: Option<Instant>,
    refit: Option<Instant>,
    display_error: Option<String>,
    corners: frame::Corners,
    pointer: pointer::Pointer,
    parked: bool,
}

impl Session {
    fn begin(host: HWND, app: Rc<Candidate>, area: [i32; 4]) -> Result<Self, String> {
        slot(host, area)?;
        if !app.live() || !suitable(app.hwnd, app.kind) {
            return Err(GONE.into());
        }
        let title_area = pointer::title_area(app.hwnd, area[2], app.kind);
        let mut corners = frame::Corners::new(host, app.kind != App::WeChat);
        corners.fit();
        let peer = host::Peer::launch(host, &app, area)?;
        Ok(Self {
            host,
            app,
            peer,
            title_area,
            target: None,
            fitted: false,
            last_fit_request: None,
            keyboard: false,
            last_foreground: HWND::default(),
            live_view: None,
            last_frame: (0, 0),
            first_frame: None,
            refit: None,
            display_error: None,
            corners,
            pointer: Default::default(),
            parked: false,
        })
    }

    fn sync(&mut self, area: [i32; 4]) -> Result<&'static str, String> {
        if !self.app.live() {
            return Ok("closed");
        }
        if let Some(error) = self.display_error.take() {
            return Err(error);
        }
        let Some(viewport) = self.peer.stage(&self.app)? else {
            return Ok("fitting");
        };
        let hwnd = self.app.hwnd;
        // SAFETY: peer.stage rechecks both owners and the actual parent
        // relation. Changes here apply to Puffin's own viewport, never to
        // desktop windows of an unrelated app.
        unsafe {
            if !IsWindowEnabled(hwnd).as_bool() {
                return Ok("dialog");
            }
            if IsIconic(self.host).as_bool() || !IsWindowVisible(self.host).as_bool() {
                if !self.parked {
                    self.live_view = None;
                    self.first_frame = None;
                    self.refit = None;
                    self.parked = true;
                    self.fitted = false;
                    let _ = ShowWindowAsync(viewport, SW_HIDE);
                }
                return Ok("parked");
            }
            if self.parked {
                self.parked = false;
                self.target = None;
                let _ = ShowWindowAsync(viewport, SW_SHOWNOACTIVATE);
                self.cover();
                return Ok("fitting");
            }
            if !IsWindowVisible(viewport).as_bool() {
                return Ok("fitting");
            }
            if cloaked(self.host) || cloaked(viewport) {
                return Ok("away");
            }
            if IsIconic(hwnd).as_bool() {
                self.first_frame = None;
                self.live_view = None;
                self.fitted = false;
                return Ok("minimized");
            }
            if !IsWindowVisible(hwnd).as_bool() {
                return Ok("closed");
            }
            let now = GetForegroundWindow();
            self.keyboard = now == viewport;
            if now != self.last_foreground {
                if now == viewport || now == self.host {
                    self.cover()
                }
                self.last_foreground = now;
            }
        }
        if self
            .first_frame
            .is_some_and(|at| at.elapsed() > Duration::from_secs(6))
        {
            return Err("Windows didn’t supply a live picture. Check whether the selected app permits capture.".into());
        }
        self.corners.fit();
        let target = slot(self.host, area)?;
        let actual = rect(viewport).ok_or(GONE)?;
        // A native move or resize changes neither membership nor game layout.
        // Restore the host in place and keep drawing the previous frame.
        if !near(target, actual) {
            if self.target != Some(target)
                || self.fitted
                || self
                    .last_fit_request
                    .is_none_or(|at| at.elapsed() > Duration::from_millis(160))
            {
                self.target = Some(target);
                self.last_fit_request = Some(Instant::now());
                place(viewport, target)?;
                self.cover();
            }
            self.fitted = false;
            return Ok("fitting");
        }
        if !self.fitted || self.target != Some(target) {
            self.cover();
            self.target = Some(target);
            if self.live_view.is_none() {
                self.live_view = Some(Surface::new(viewport)?);
                self.first_frame = Some(Instant::now());
            } else if self.last_frame != (area[2], area[3]) {
                self.refit = Some(Instant::now())
            }
            self.fitted = true;
        }
        Ok("docked")
    }

    fn cover(&self) {
        if let Some(window) = self.peer.window {
            layer(window, self.host);
        }
    }

    fn focus(&mut self) -> Result<(), String> {
        if !self.app.live() {
            return Err(GONE.into());
        }
        let Some(viewport) = self.peer.stage(&self.app)? else {
            return Ok(());
        };
        // SAFETY: only following a click inside the chosen app. Windows
        // provides real keyboard, clipboard and IME to the focused control.
        unsafe {
            if !IsWindowEnabled(self.app.hwnd).as_bool() {
                return Ok(());
            }
            if IsIconic(self.app.hwnd).as_bool() {
                let _ = ShowWindowAsync(self.app.hwnd, SW_RESTORE);
                self.fitted = false;
                return Ok(());
            }
            if !self.fitted || self.last_frame == (0, 0) {
                return Ok(());
            }
            let active = GetForegroundWindow();
            #[cfg(debug_assertions)]
            if std::env::var_os("PUFFIN_QA_T3_PID").is_some() {
                println!(
                    "Surface focus request game={} stage={} other_child={}",
                    active == self.host,
                    active == viewport,
                    active == self.app.hwnd
                );
            }
            if active != self.host && active != viewport {
                return Ok(());
            }
            if active == self.host {
                let accepted = SetForegroundWindow(viewport).as_bool();
                #[cfg(debug_assertions)]
                if std::env::var_os("PUFFIN_QA_T3_PID").is_some() {
                    println!(
                        "Surface activated={} immediately active={} game={}",
                        accepted,
                        GetForegroundWindow() == viewport,
                        GetForegroundWindow() == self.host
                    );
                }
                if !accepted {
                    return Ok(());
                }
            }
            self.keyboard = true;
            self.cover();
        }
        Ok(())
    }

    fn frame(&mut self) -> Option<surface::Frame> {
        if !self.app.live() || !self.fitted || self.parked {
            return None;
        }
        let source = self.live_view.as_mut()?;
        if self
            .refit
            .is_some_and(|at| at.elapsed() > Duration::from_millis(210))
        {
            // A compositor may skip all intermediate frames during resizing.
            // Re-arm only if the client still doesn't match after it settles.
            self.refit = None;
            if let Err(error) = source.refresh() {
                self.display_error = Some(error);
                return None;
            }
            self.first_frame = Some(Instant::now());
        }
        match source.poll() {
            Ok(Some(frame)) => {
                let mut dimensions = RECT::default();
                // SAFETY: only compare this frame with its originating client.
                if unsafe { GetClientRect(self.peer.window?, &mut dimensions) }.is_err()
                    || (dimensions.right, dimensions.bottom) != (frame.width, frame.height)
                {
                    return None;
                }
                self.first_frame = None;
                self.refit = None;
                self.last_frame = (frame.width, frame.height);
                Some(frame)
            }
            Ok(None) => None,
            Err(error) => {
                self.display_error = Some(error);
                None
            }
        }
    }

    fn restore(&mut self, to_desktop: bool) -> Result<(), String> {
        self.live_view = None;
        let was_foreground = unsafe {
            let current = GetForegroundWindow();
            current == self.host || Some(current) == self.peer.window
        };
        let result = self.peer.stop(to_desktop);
        if was_foreground && result.is_ok() {
            // SAFETY: return focus only to the associated game or restored app.
            unsafe {
                let now = GetForegroundWindow();
                if now == self.host || now == self.app.hwnd || now.is_invalid() {
                    if to_desktop && self.app.live() {
                        let _ = SetForegroundWindow(self.app.hwnd);
                    } else if !to_desktop {
                        let _ = SetForegroundWindow(self.host);
                    }
                }
            }
        }
        result
    }
}
impl Drop for Session {
    fn drop(&mut self) {
        let _ = self.restore(false);
    }
}

impl Dock {
    pub(crate) fn command(
        &mut self,
        host: i64,
        cmd: &str,
        token: &str,
        area: [i32; 4],
    ) -> Result<Value, String> {
        if matches!(cmd, "leave" | "desktop" | "shutdown") {
            if cmd == "shutdown" {
                self.choices.clear();
            }
            if let Some(mut session) = self.session.take() {
                session.restore(cmd == "desktop")?;
            }
            return Ok(json!({"state":"idle"}));
        }
        let host = HWND(host as *mut _);
        // SAFETY: ensure the supplied parent is a window of our own process.
        if host.0.is_null() || owner(host).0 != unsafe { GetCurrentProcessId() } {
            return Err("No game window is available.".into());
        }
        if self.session.as_ref().is_some_and(|s| s.host != host) {
            return Err("Return to the active desk first.".into());
        }
        match cmd {
            "list" if self.session.is_none() => {
                // A corner may re-select the exact same window later in this
                // session, never a replacement app which reused its handle.
                let kind = App::parse(token)?;
                let mut others = self
                    .choices
                    .iter()
                    .filter(|old| old.kind != kind && old.live())
                    .cloned()
                    .collect::<Vec<_>>();
                self.choices = enumerate(kind)?
                    .into_iter()
                    .map(|next| {
                        self.choices
                            .iter()
                            .find(|old| old.hwnd == next.hwnd && old.live())
                            .cloned()
                            .unwrap_or_else(|| Rc::new(next))
                    })
                    .collect();
                let result = json!({"state":"choose","windows":self.choices.iter().map(|c| c.describe()).collect::<Vec<_>>()});
                self.choices.append(&mut others);
                return Ok(result);
            }
            "start" if self.session.is_none() && !test_session() => {
                let kind = App::parse(token)?;
                if enumerate(kind)?.is_empty() {
                    let exe = kind
                        .installed()
                        .ok_or("This desktop app isn’t installed.")?;
                    let mut command = Command::new(exe);
                    command.env_remove("ELECTRON_RUN_AS_NODE");
                    if matches!(kind, App::Chrome | App::Edge) {
                        command.arg("--new-window");
                    }
                    command
                        .stdin(Stdio::null())
                        .stdout(Stdio::null())
                        .stderr(Stdio::null())
                        .spawn()
                        .map_err(|_| "Windows couldn’t open this app.")?;
                }
                return Ok(json!({"state":"starting"}));
            }
            "join" if self.session.is_none() => {
                let Some(app) = self.choices.iter().find(|c| c.token == token).cloned() else {
                    return Err(GONE.into());
                };
                self.session = Some(Session::begin(host, app, area)?);
            }
            "focus" => self.session.as_mut().ok_or(GONE)?.focus()?,
            "sync" => {}
            _ => return Err("This desk action isn’t available.".into()),
        }
        let result = self.session.as_mut().ok_or(GONE)?.sync(area);
        if !matches!(
            result,
            Ok("fitting" | "docked" | "parked" | "dialog" | "minimized" | "away" | "moving")
        ) {
            self.session = None;
        }
        let mut value = json!({"state":result?});
        if let Some(s) = self.session.as_ref() {
            value["keyboard"] = json!(s.keyboard);
            value["title_area"] = json!(s.title_area);
            #[cfg(debug_assertions)]
            if std::env::var_os("PUFFIN_QA_T3_PID").is_some()
                && let Some(view) = s.peer.window
            {
                // SAFETY: disclose only boolean checks on fixture identities.
                unsafe {
                    value["paired"] = json!(GetWindow(view, GW_HWNDPREV).ok() == Some(s.host));
                    value["key_target"] = json!(GetForegroundWindow() == view);
                    value["game_active"] = json!(GetForegroundWindow() == s.host);
                    let mut gui = GUITHREADINFO {
                        cbSize: size_of::<GUITHREADINFO>() as u32,
                        ..Default::default()
                    };
                    if GetGUIThreadInfo(0, &mut gui).is_ok() {
                        value["input"] = json!(
                            gui.hwndFocus == s.app.hwnd
                                || IsChild(s.app.hwnd, gui.hwndFocus).as_bool()
                        );
                    }
                    value["attached"] = json!(
                        GetAncestor(s.app.hwnd, GA_PARENT) == view
                            && (GetWindowLongW(s.app.hwnd, GWL_STYLE) as u32 & WS_CHILD.0) != 0
                    );
                    let mut c = RECT::default();
                    let mut p = POINT::default();
                    if GetClientRect(s.app.hwnd, &mut c).is_ok()
                        && ClientToScreen(s.app.hwnd, &mut p).as_bool()
                    {
                        value["client"] = json!([p.x, p.y, c.right, c.bottom]);
                    }
                }
            }
        }
        Ok(value)
    }
    pub(crate) fn frame(&mut self) -> Option<(i32, i32, Vec<u8>)> {
        self.session
            .as_mut()?
            .frame()
            .map(|f| (f.width, f.height, f.bgra))
    }
    pub(crate) fn pointer(&mut self, event: i32, x: i32, y: i32, keys: i32) -> bool {
        self.session
            .as_mut()
            .is_some_and(|s| s.on_pointer(event, x, y, keys))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fits_client_on_a_left_monitor() {
        let client = RECT {
            right: 1512,
            bottom: 984,
            ..Default::default()
        };
        let origin = POINT { x: -1680, y: 80 };
        assert_eq!(
            fit_area(origin, client, [300, 62, 1212, 922]).unwrap(),
            RECT {
                left: -1380,
                top: 142,
                right: -168,
                bottom: 1064
            }
        );
        assert!(fit_area(origin, client, [0, 62, 1510, 922]).is_ok());
        assert!(fit_area(origin, client, [-1, 62, 1512, 922]).is_err());
        assert!(fit_area(origin, client, [0, 62, 1510, 953]).is_err());
        assert!(fit_area(origin, client, [0, 62, 400, 800]).is_err());
        assert!(fit_area(origin, client, [i32::MAX, 62, 1500, 800]).is_err());
    }

    #[test]
    fn named_like_t3_is_not_t3() {
        assert!(
            App::T3
                .identify(Path::new("D:/Downloads/T3 Code (Nightly).exe"))
                .is_none()
        );
        let app = dirs::data_local_dir()
            .unwrap()
            .join("Programs/t3code/T3 Code (Nightly).exe");
        assert!(App::T3.identify(&app).is_some());
        assert!(App::T3.identify(&app.with_extension("exe.old")).is_none());
    }

    #[test]
    #[ignore = "read-only check on a Windows PC with T3 already running"]
    fn discover_desktop() {
        let live = enumerate(App::T3).unwrap();
        println!("Eligible T3 Code windows: {}", live.len());
        assert!(!live.is_empty());
        assert!(
            live.iter()
                .all(|c| c.live() && c.label.starts_with("T3 Code"))
        );
    }

    #[test]
    fn caller_cant_attach_an_arbitrary_window() {
        let mut dock = Dock::default();
        assert!(dock.command(0, "join", "12345", [0; 4]).is_err());
        assert!(dock.session.is_none());
        assert!(dock.command(0, "leave", "", [0; 4]).is_ok());
    }
}
