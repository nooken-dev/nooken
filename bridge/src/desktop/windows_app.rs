//! The chooser is the only entry point for native window identities. Keep
//! process handles local and exchange short-lived opaque tokens with Godot.
use serde_json::{Value, json};
use std::{
    collections::HashSet,
    ffi::OsString,
    os::windows::ffi::OsStringExt,
    path::PathBuf,
    process::{Command, Stdio},
    rc::Rc,
    time::{Duration, Instant},
};
use windows::{
    Win32::{
        Foundation::{HANDLE, HWND, LPARAM, RECT, WAIT_TIMEOUT},
        Graphics::Dwm::{DWMWA_CLOAKED, DwmGetWindowAttribute},
        System::{
            Com::CoTaskMemFree,
            Threading::{
                GetCurrentProcessId, OpenProcess, PROCESS_NAME_WIN32,
                PROCESS_QUERY_LIMITED_INFORMATION, PROCESS_SYNCHRONIZE, QueryFullProcessImageNameW,
                WaitForSingleObject,
            },
        },
        UI::{
            HiDpi::GetDpiForWindow,
            Input::KeyboardAndMouse::IsWindowEnabled,
            Shell::{
                FOLDERID_LocalAppData, FOLDERID_ProgramFiles, FOLDERID_ProgramFilesX86,
                FOLDERID_System, FOLDERID_Windows, KF_FLAG_DEFAULT, SHGetKnownFolderPath,
            },
            WindowsAndMessaging::*,
        },
    },
    core::{BOOL, GUID, Owned, PWSTR},
};

const GONE: &str = "That window is no longer available. Choose another window.";

#[cfg(not(feature = "godot"))]
#[path = "library.rs"]
mod library;
#[cfg(not(feature = "godot"))]
pub(super) use library::Library;

// Keep the package check local to this Windows module. The bridge does not
// otherwise depend on the Appx deployment APIs.
#[link(name = "kernel32")]
unsafe extern "system" {
    fn GetPackageFamilyName(process: HANDLE, capacity: *mut u32, name: *mut u16) -> i32;
}

#[derive(Default)]
pub(crate) struct Catalog {
    choices: Vec<Rc<Window>>,
}

pub(crate) struct Window {
    pub(crate) hwnd: HWND,
    pub(crate) pid: u32,
    pub(crate) thread: u32,
    process: Owned<HANDLE>,
    class_atom: u32,
    token: String,
    pub(super) exe: String,
    pub(super) fixture: bool,
}

pub(super) fn owner(hwnd: HWND) -> (u32, u32) {
    let mut pid = 0;
    // SAFETY: writes a single process id, returns zero for a stale HWND.
    let thread = unsafe { GetWindowThreadProcessId(hwnd, Some(&mut pid)) };
    (pid, thread)
}

pub(super) fn class_name(hwnd: HWND) -> String {
    let mut class = [0u16; 256];
    // SAFETY: windows-rs passes the capacity of the writable buffer.
    let len = unsafe { GetClassNameW(hwnd, &mut class) };
    String::from_utf16_lossy(&class[..len.max(0) as usize])
}

fn process_path(process: HANDLE) -> Option<PathBuf> {
    let mut name = vec![0u16; 32768];
    let mut len = name.len() as u32;
    // SAFETY: the handle is open for query, and len counts UTF-16 elements.
    unsafe {
        QueryFullProcessImageNameW(
            process,
            PROCESS_NAME_WIN32,
            PWSTR(name.as_mut_ptr()),
            &mut len,
        )
        .ok()?;
    }
    Some(PathBuf::from(OsString::from_wide(&name[..len as usize])))
}

fn process_name(process: HANDLE) -> Option<String> {
    let path = process_path(process)?;
    Some(path.file_name()?.to_string_lossy().into_owned())
}

fn blocked_executable(name: &str) -> bool {
    matches!(
        name.to_ascii_lowercase().as_str(),
        "gameos.exe"
            | "puffinbay.exe"
            | "puffinbay-win64-shipping.exe"
            | "puffin_desk.exe"
            | "puffinbaybackup.exe"
            | "shellexperiencehost.exe"
            | "shellhost.exe"
            | "startmenuexperiencehost.exe"
            | "searchhost.exe"
            | "searchapp.exe"
            | "textinputhost.exe"
            | "lockapp.exe"
            | "logonui.exe"
            | "dwm.exe"
            | "systemsettingsbroker.exe"
    )
}

pub(super) fn cloaked(hwnd: HWND) -> bool {
    let mut value = 0_u32;
    // SAFETY: DWMWA_CLOAKED is a DWORD. Skip windows on other virtual desktops.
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

pub(super) fn eligible(hwnd: HWND) -> bool {
    // SAFETY: read-only queries on a top-level HWND. Explorer's file windows
    // share the taskbar's process, so filter shell surfaces by window class.
    unsafe {
        let extra = GetWindowLongW(hwnd, GWL_EXSTYLE) as u32;
        IsWindowVisible(hwnd).as_bool()
            && GetWindowLongW(hwnd, GWL_STYLE) as u32 & WS_CHILD.0 == 0
            && extra & (WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE).0 == 0
            && (GetWindow(hwnd, GW_OWNER).is_err() || extra & WS_EX_APPWINDOW.0 != 0)
            && hwnd != GetShellWindow()
            && !matches!(
                class_name(hwnd).as_str(),
                "" | "Progman"
                    | "WorkerW"
                    | "Shell_TrayWnd"
                    | "Shell_SecondaryTrayWnd"
                    | "MultitaskingViewFrame"
                    | "NotifyIconOverflowWindow"
                    | "DV2ControlHost"
                    | "tooltips_class32"
                    | "#32768"
                    | "SysShadow"
            )
            && !cloaked(hwnd)
    }
}

impl Window {
    pub(super) fn discover(hwnd: HWND, pid: u32, thread: u32, fixture: bool) -> Option<Self> {
        if pid == 0 || thread == 0 || owner(hwnd) != (pid, thread) {
            return None;
        }
        // SAFETY: request only read/query and process lifetime checks. The
        // returned handle has one owner, which closes it on every exit path.
        let process = unsafe {
            Owned::new(
                OpenProcess(
                    PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_SYNCHRONIZE,
                    false,
                    pid,
                )
                .ok()?,
            )
        };
        let exe = process_name(*process)?;
        if blocked_executable(&exe) {
            return None;
        }
        // SAFETY: the class atom is immutable for the life of this window.
        let class_atom = unsafe { GetClassLongW(hwnd, GCW_ATOM) };
        let window = Self {
            hwnd,
            pid,
            thread,
            process,
            exe,
            fixture,
            class_atom,
            token: uuid::Uuid::new_v4().simple().to_string(),
        };
        (class_atom != 0 && window.live()).then_some(window)
    }

    pub(crate) fn live(&self) -> bool {
        // SAFETY: zero timeout, no process execution rights. Reject stale
        // tokens if the process exited or the handle changed owners/classes.
        unsafe {
            WaitForSingleObject(*self.process, 0) == WAIT_TIMEOUT
                && owner(self.hwnd) == (self.pid, self.thread)
                && GetClassLongW(self.hwnd, GCW_ATOM) == self.class_atom
        }
    }

    pub(crate) fn client_size(&self) -> (i32, i32) {
        let mut bounds = RECT::default();
        // SAFETY: bounds is valid for the call. Closing a window can race it.
        if self.live() && unsafe { GetClientRect(self.hwnd, &mut bounds) }.is_ok() {
            (bounds.right, bounds.bottom)
        } else {
            (0, 0)
        }
    }

    pub(super) fn calculator_package(&self) -> bool {
        if !(self.exe.eq_ignore_ascii_case("CalculatorApp.exe")
            || self.exe.eq_ignore_ascii_case("Calculator.exe"))
        {
            return false;
        }
        let mut family = [0u16; 128];
        let mut count = family.len() as u32;
        // SAFETY: the process is open for limited queries, count includes the NUL.
        (unsafe { GetPackageFamilyName(*self.process, &mut count, family.as_mut_ptr()) == 0 })
            && (1..=family.len() as u32).contains(&count)
            && String::from_utf16_lossy(&family[..count as usize - 1])
                .eq_ignore_ascii_case("Microsoft.WindowsCalculator_8wekyb3d8bbwe")
    }

    pub(crate) fn info(self: &Rc<Self>) -> Value {
        if !self.live() {
            return Value::Null;
        }
        // Captions are queried for the chooser and already bound monitors,
        // never while enumerating unrelated controls or routing input.
        let mut caption = [0u16; 512];
        // SAFETY: bounded buffer. GetWindowTextW only reads the caption of a
        // foreign top-level window. No child text or process path is returned.
        let (len, minimized, enabled) = unsafe {
            (
                GetWindowTextW(self.hwnd, &mut caption),
                IsIconic(self.hwnd).as_bool(),
                IsWindowEnabled(self.hwnd).as_bool(),
            )
        };
        if !self.live() {
            return Value::Null;
        }
        let title = String::from_utf16_lossy(&caption[..len.max(0) as usize]);
        let (width, height) = self.client_size();
        // SAFETY: query the selected top-level window at its current monitor's DPI.
        let dpi = unsafe { GetDpiForWindow(self.hwnd) };
        json!({
            "token": self.token, "pid": self.pid, "exe": self.exe,
            "title": if title.trim().is_empty() { &self.exe } else { title.trim() },
            "width": width, "height": height, "minimized": minimized, "enabled": enabled,
            "calculator": super::input::calculator_client(self).is_some(),
            "resizable": super::placement::resizable(self),
            "dpi": if dpi == 0 { 96 } else { dpi },
        })
    }

    pub(crate) fn show_on_desktop(&self, game: HWND) -> Result<(), String> {
        // SAFETY: only an explicit hand-off from our own active game to the
        // selected top-level window. Never take focus back from a third app.
        unsafe {
            if owner(game).0 != GetCurrentProcessId() || GetForegroundWindow() != game {
                return Err("Return to the game first.".into());
            }
            if !self.live() || !eligible(self.hwnd) {
                return Err(GONE.into());
            }
            if IsIconic(self.hwnd).as_bool() {
                let _ = ShowWindowAsync(self.hwnd, SW_RESTORE);
            }
            if !self.live() || !SetForegroundWindow(self.hwnd).as_bool() {
                return Err("Use Alt+Tab to switch to this window.".into());
            }
        }
        Ok(())
    }
}

fn test_session() -> bool {
    [
        "PUFFIN_DESKTOP_QA",
        "PUFFIN_QA_PROFILES",
        "PUFFIN_QA_T3_PID",
    ]
    .iter()
    .any(|name| std::env::var_os(name).is_some())
        || std::env::args_os().any(|s| {
            s == "--verify-island"
                || s.eq_ignore_ascii_case("-BayVerify")
                || s.eq_ignore_ascii_case("-BayMeasure")
        })
}

// A test run never enumerates the desktop. A missing, malformed or stale
// fixture list cannot fall back to inspecting real apps. Release builds
// contain no route from the environment to a native handle.
fn candidates(fixture: bool) -> Result<Vec<(HWND, Option<u32>)>, String> {
    if fixture {
        #[cfg(debug_assertions)]
        if let Some(path) = std::env::var_os("PUFFIN_DESKTOP_QA") {
            #[derive(serde::Deserialize)]
            struct Entry {
                pid: u32,
                hwnd: usize,
            }
            let data = std::fs::read_to_string(path).map_err(|_| "Missing test window list.")?;
            let records: Vec<Entry> = serde_json::from_str(data.trim_start_matches('\u{feff}'))
                .map_err(|_| "Invalid test window list.")?;
            return Ok(records
                .into_iter()
                .map(|entry| (HWND(entry.hwnd as *mut _), Some(entry.pid)))
                .collect());
        }
        return Ok(Vec::new());
    }
    unsafe extern "system" fn append(hwnd: HWND, data: LPARAM) -> BOOL {
        // SAFETY: EnumWindows invokes this callback synchronously.
        unsafe { (&mut *(data.0 as *mut Vec<HWND>)).push(hwnd) };
        BOOL(1)
    }
    let mut handles = Vec::new();
    // SAFETY: the vector stays alive and exclusively borrowed until return.
    unsafe {
        EnumWindows(
            Some(append),
            LPARAM((&mut handles as *mut Vec<HWND>) as isize),
        )
    }
    .map_err(|_| "Windows could not list applications.")?;
    Ok(handles.into_iter().map(|hwnd| (hwnd, None)).collect())
}

impl Catalog {
    pub(crate) fn list(&mut self) -> Result<Vec<Value>, String> {
        let fixture = test_session();
        // Discard old selections on an unreadable QA list. A hidden or
        // temporarily cloaked window keeps its token but cannot be selected.
        let previous = std::mem::take(&mut self.choices);
        let mut descriptions = Vec::new();
        for (hwnd, expected_pid) in candidates(fixture)? {
            let (pid, thread) = owner(hwnd);
            // SAFETY: querying this process's own ID.
            if thread == 0
                || expected_pid.is_some_and(|id| id != pid)
                || pid == unsafe { GetCurrentProcessId() }
                || self.choices.iter().any(|w| w.hwnd == hwnd)
            {
                continue;
            }
            let prior = previous
                .iter()
                .find(|w| w.hwnd == hwnd && w.fixture == fixture && w.live());
            if !eligible(hwnd) {
                if let Some(existing) = prior {
                    self.choices.push(Rc::clone(existing));
                }
                continue;
            }
            let Some(window) = prior
                .cloned()
                .or_else(|| Window::discover(hwnd, pid, thread, fixture).map(Rc::new))
            else {
                continue;
            };
            let info = window.info();
            if !info.is_null() && window.live() {
                descriptions.push(info);
                self.choices.push(window);
            }
        }
        Ok(descriptions)
    }

    pub(crate) fn select(&self, token: &str) -> Result<Rc<Window>, String> {
        self.choices
            .iter()
            .find(|w| w.token == token && w.live() && eligible(w.hwnd))
            .cloned()
            .ok_or_else(|| GONE.to_owned())
    }
}

fn known_folder(folder: GUID) -> Option<PathBuf> {
    // SAFETY: SHGetKnownFolderPath returns a NUL-terminated COM allocation.
    unsafe {
        let path = SHGetKnownFolderPath(&folder, KF_FLAG_DEFAULT, None).ok()?;
        let result = PathBuf::from(OsString::from_wide(path.as_wide()));
        CoTaskMemFree(Some(path.0.cast()));
        result.is_absolute().then_some(result)
    }
}

fn installed(kind: &str) -> Option<PathBuf> {
    match kind {
        "notepad" => Some(known_folder(FOLDERID_System)?.join("notepad.exe")),
        "calculator" => Some(known_folder(FOLDERID_System)?.join("calc.exe")),
        "explorer" => Some(known_folder(FOLDERID_Windows)?.join("explorer.exe")),
        "chrome" | "edge" | "t3" | "wechat" => crate::t3::installed(kind),
        "code" => [
            (FOLDERID_LocalAppData, "Programs/Microsoft VS Code/Code.exe"),
            (FOLDERID_ProgramFiles, "Microsoft VS Code/Code.exe"),
            (FOLDERID_ProgramFilesX86, "Microsoft VS Code/Code.exe"),
            (FOLDERID_LocalAppData, "GameOSTools/VSCode/Code.exe"),
        ]
        .into_iter()
        .filter_map(|(folder, path)| Some(known_folder(folder)?.join(path)))
        .find(|path| path.is_file()),
        _ => None,
    }
}

pub(crate) fn launch(kind: &str) -> Result<Value, String> {
    if test_session() {
        return Err("Opening applications is disabled during verification.".into());
    }
    let path = installed(kind)
        .filter(|path| path.is_absolute() && path.is_file())
        .ok_or("This app is not installed in a supported location.")?;
    let mut command = Command::new(path);
    // A game started from an Electron tool can inherit this variable, which
    // would start Code and T3 as command-line Node runtimes.
    command.env_remove("ELECTRON_RUN_AS_NODE");
    if matches!(kind, "chrome" | "edge" | "code") {
        command.arg("--new-window");
    }
    command
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|_| "Windows could not open this app.")?;
    // Store apps can hand off to an unrelated PID. Never treat the launcher
    // process as authorization to bind a window.
    Ok(json!({"started": true}))
}

// The shell may activate Calculator before its CoreWindow exists. Cover the
// game area during this brief transition, even in windowed mode. The guard
// only changes our own window and unwinds on success, cancel, timeout or error.
struct Cover(HWND);

impl Cover {
    fn start(game: HWND) -> Option<Self> {
        if super::placement::topmost(game) {
            return None;
        }
        // SAFETY: the caller checked ownership and foreground immediately before launch.
        unsafe {
            SetWindowPos(
                game,
                Some(HWND_TOPMOST),
                0,
                0,
                0,
                0,
                SWP_NOACTIVATE | SWP_NOMOVE | SWP_NOSIZE | SWP_NOOWNERZORDER,
            )
        }
        .ok()?;
        Some(Self(game))
    }
}

impl Drop for Cover {
    fn drop(&mut self) {
        if owner(self.0).0 == std::process::id() {
            // SAFETY: restore only the host we raised, without activating it.
            unsafe {
                let _ = SetWindowPos(
                    self.0,
                    Some(HWND_NOTOPMOST),
                    0,
                    0,
                    0,
                    0,
                    SWP_NOACTIVATE | SWP_NOMOVE | SWP_NOSIZE | SWP_NOOWNERZORDER,
                );
            }
        }
    }
}

pub(super) struct CalculatorLaunch {
    game: HWND,
    before: HashSet<usize>,
    start: Instant,
    cover: Option<Cover>,
    handoff: Option<super::foreground::Handoff>,
    switched: Option<Instant>,
    ready: Option<(HWND, Instant)>,
}

impl CalculatorLaunch {
    pub(super) fn start(game: HWND) -> Result<Self, String> {
        if test_session() {
            return Err("Opening applications is disabled during verification.".into());
        }
        // Include hidden and cloaked HWNDs. A previously open Calculator is
        // never an automatic destination, even if its title or visibility changes.
        let before = candidates(false)?
            .into_iter()
            .map(|(hwnd, _)| hwnd.0 as usize)
            .collect();
        // SAFETY: never start a focus transaction on behalf of a background app.
        if owner(game).0 != std::process::id() || unsafe { GetForegroundWindow() } != game {
            return Err("Return to the game first.".into());
        }
        let pending = Self {
            game,
            before,
            start: Instant::now(),
            cover: Cover::start(game),
            handoff: None,
            switched: None,
            ready: None,
        };
        launch("calculator")?;
        Ok(pending)
    }

    pub(super) fn poll(
        &mut self,
        game: HWND,
        catalog: &mut Catalog,
    ) -> Result<Option<(String, super::placement::Placement)>, String> {
        let elapsed = self.start.elapsed();
        if game != self.game || owner(game).0 != std::process::id() || test_session() {
            return Err("The game window changed during launch.".into());
        }
        if elapsed > Duration::from_secs(8) {
            return Err(
                "No new verified Calculator window appeared in time. Choose one from the list."
                    .into(),
            );
        }
        if elapsed > Duration::from_millis(1500) {
            self.cover = None;
        }
        // The shell can briefly activate an existing frame during the UWP
        // handoff. Do not touch that frame, or abort on a single transition.
        // SAFETY: read-only query. A sustained third-party focus change wins.
        let foreground = unsafe { GetForegroundWindow() };
        if foreground == game {
            self.switched = None;
        } else {
            self.ready = None;
        }
        if foreground != game && self.before.contains(&(foreground.0 as usize)) {
            return self.wait_for_switch("An existing app took focus during launch.");
        }
        let mut matched = None;
        for (hwnd, _) in candidates(false)? {
            if self.before.contains(&(hwnd.0 as usize)) || !eligible(hwnd) {
                continue;
            }
            let (pid, thread) = owner(hwnd);
            if pid == std::process::id() {
                continue;
            }
            let Some(window) = catalog
                .choices
                .iter()
                .find(|w| w.hwnd == hwnd && w.live())
                .cloned()
                .or_else(|| Window::discover(hwnd, pid, thread, false).map(Rc::new))
            else {
                continue;
            };
            if super::input::calculator_client(&window).is_some()
                && matched.replace(window).is_some()
            {
                return Err(
                    "Multiple new Calculator windows appeared. Choose one from the list.".into(),
                );
            }
        }
        let Some(window) = matched else {
            if !foreground.is_invalid()
                && foreground != game
                && class_name(foreground) != "ApplicationFrameWindow"
            {
                return self
                    .wait_for_switch("A different app took focus before Calculator was ready.");
            }
            return Ok(None);
        };
        // One handoff for this launch. Never keep trying to activate the game
        // if Windows declines or the user switches to a third-party app.
        if foreground == window.hwnd && self.handoff.is_none() {
            self.handoff = Some(super::foreground::Handoff::start(game, &window, None));
        }
        // SAFETY: read-only query after the asynchronous handoff.
        let current = unsafe { GetForegroundWindow() };
        if current != game {
            if current == window.hwnd || current.is_invalid() {
                self.switched = None;
                if self
                    .handoff
                    .as_ref()
                    .is_none_or(|h| h.started.elapsed() < Duration::from_millis(1100))
                {
                    return Ok(None);
                }
                return Err(
                    "Windows kept Calculator in front. Return to Puffin Bay and select Calculator."
                        .into(),
                );
            }
            return self.wait_for_switch("A different app took focus after Calculator opened.");
        }
        // ApplicationFrameHost can show the real client before its delayed
        // activation. Keep the cover until our own foreground is stable.
        if self.ready.is_none_or(|(hwnd, _)| hwnd != window.hwnd) {
            self.ready = Some((window.hwnd, Instant::now()));
        }
        if self
            .ready
            .is_some_and(|(_, since)| since.elapsed() < Duration::from_millis(200))
            || self.handoff.as_ref().is_some_and(|h| !h.finished())
        {
            return Ok(None);
        }
        let mut placement = super::placement::Placement::new(game, window.clone());
        placement.attach();
        if !catalog.choices.iter().any(|w| Rc::ptr_eq(w, &window)) {
            catalog.choices.push(window.clone());
        }
        Ok(Some((window.token.clone(), placement)))
    }

    fn wait_for_switch(
        &mut self,
        reason: &str,
    ) -> Result<Option<(String, super::placement::Placement)>, String> {
        if self.switched.get_or_insert_with(Instant::now).elapsed() < Duration::from_millis(300) {
            return Ok(None);
        }
        Err(format!("{reason} Choose Calculator from the list."))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn launchers_do_not_accept_paths_or_arguments() {
        for text in [
            "",
            "cmd.exe",
            "code .",
            "notepad /p",
            "C:/Windows/notepad.exe",
            "t3 ",
        ] {
            assert!(installed(text).is_none());
        }
    }

    #[test]
    fn helper_binaries_are_not_choices() {
        assert!(blocked_executable("GameOS.exe"));
        assert!(blocked_executable("PUFFIN_DESK.exe"));
        assert!(blocked_executable("ShellExperienceHost.exe"));
        assert!(!blocked_executable("explorer.exe"));
        assert!(!blocked_executable("CalculatorApp.exe"));
        assert!(Catalog::default().select("12345").is_err());
    }
}
