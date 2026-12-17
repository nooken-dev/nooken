//! Windows counterpart of the island's app library. The Start Menu index is
//! built in a worker apartment. Only local program IDs can cross the bridge.
//! Launch never accepts shell commands, file names, URLs or arguments from UI.
use super::*;
use base64::{Engine, engine::general_purpose::STANDARD};
use std::{
    collections::BTreeMap,
    fs,
    os::windows::fs::MetadataExt,
    path::{Component, Path, Prefix},
    process::Child,
    sync::mpsc::{Receiver, TryRecvError, channel},
    thread,
};
use windows::{
    Win32::{
        Graphics::Gdi::*,
        System::Com::{
            CLSCTX_INPROC_SERVER, COINIT_APARTMENTTHREADED, CoCreateInstance, CoInitializeEx,
            CoUninitialize, IPersistFile, STGM_READ,
        },
        UI::Shell::{
            FOLDERID_CommonPrograms, FOLDERID_Programs, IShellLinkW, SHDefExtractIconW,
            SLGP_RAWPATH, ShellLink,
        },
    },
    core::{HSTRING, Interface},
};

type Reply = Result<Value, String>;
type Index = BTreeMap<String, Program>;
const FIXED: &[(&str, &str, &str)] = &[
    ("t3", "T3 Code", "t3"),
    ("chrome", "Google Chrome", "desktop_browser"),
    ("edge", "Microsoft Edge", "desktop_browser"),
    ("wechat", "WeChat", "wechat"),
    ("code", "Visual Studio Code", "editor"),
    ("explorer", "File Explorer", "work"),
    ("notepad", "Notepad", "mousepad"),
    ("calculator", "Calculator", "calculator"),
];
const CHOOSE: &str = "Choose a window from the list to connect it.";

#[derive(Default)]
pub(in crate::desktop) struct Library {
    apps: Index,
    scan: Option<Receiver<Update>>,
    opening: Option<Opening>,
}

struct Program {
    name: String,
    path: PathBuf,
    badge: &'static str,
    icon: Option<String>,
}

enum Update {
    Index(Index),
    Icon(String, String),
}

impl Program {
    fn describe(&self, key: &str) -> Value {
        json!({"id":key,"name":self.name,"badge":self.badge,
            "exe":self.path.file_name().and_then(|s|s.to_str()).unwrap_or("")})
    }
}

fn known() -> Index {
    FIXED
        .iter()
        .filter_map(|&(key, name, badge)| {
            let path = installed(key).filter(|path| path.is_file())?;
            Some((
                key.into(),
                Program {
                    name: name.into(),
                    path,
                    badge,
                    icon: None,
                },
            ))
        })
        .collect()
}

fn safe_program(path: &Path) -> bool {
    if !matches!(path.components().next(),Some(Component::Prefix(p)) if matches!(p.kind(),Prefix::Disk(_)))
        || !path.is_absolute()
        || path.components().any(|c| c == Component::ParentDir)
        || !path
            .extension()
            .is_some_and(|s| s.eq_ignore_ascii_case(std::ffi::OsStr::new("exe")))
    {
        return false;
    }
    let Some(name) = path.file_name().and_then(|s| s.to_str()) else {
        return false;
    };
    let exe = name.to_ascii_lowercase();
    !blocked_executable(name)
        && !exe.starts_with("unins")
        && !exe.contains("setup")
        && !matches!(
            exe.as_str(),
            "cmd.exe"
                | "powershell.exe"
                | "pwsh.exe"
                | "wscript.exe"
                | "cscript.exe"
                | "mshta.exe"
                | "rundll32.exe"
                | "regsvr32.exe"
                | "msiexec.exe"
                | "update.exe"
                | "updater.exe"
                | "uninstall.exe"
                | "install.exe"
        )
}

fn shortcut(path: &Path) -> Option<PathBuf> {
    // SAFETY: instantiated and released on the scan worker. Never call
    // Resolve or ShellExecute on the shortcut, including broken links.
    unsafe {
        let link: IShellLinkW = CoCreateInstance(&ShellLink, None, CLSCTX_INPROC_SERVER).ok()?;
        let file: IPersistFile = link.cast().ok()?;
        file.Load(&HSTRING::from(path.as_os_str()), STGM_READ)
            .ok()?;
        let mut args = [0u16; 1024];
        link.GetArguments(&mut args).ok()?;
        if args[0] != 0 {
            return None;
        }
        let mut target = [0_u16; 4096];
        link.GetPath(&mut target, std::ptr::null_mut(), SLGP_RAWPATH.0 as u32)
            .ok()?;
        let n = target.iter().position(|c| *c == 0)?;
        let dest = PathBuf::from(OsString::from_wide(&target[..n]));
        (safe_program(&dest) && dest.is_file()).then_some(dest)
    }
}

fn index_apps() -> Index {
    let mut apps = known();
    let mut seen: HashSet<_> = apps
        .values()
        .map(|p| p.path.to_string_lossy().to_lowercase())
        .collect();
    let mut dirs: Vec<_> = [FOLDERID_CommonPrograms, FOLDERID_Programs]
        .into_iter()
        .filter_map(known_folder)
        .collect();
    let mut remaining = 4000;
    while let Some(dir) = dirs.pop() {
        let Ok(entries) = fs::read_dir(dir) else {
            continue;
        };
        for file in entries.flatten() {
            if remaining == 0 || apps.len() >= 512 {
                return apps;
            }
            remaining -= 1;
            let Ok(meta) = fs::symlink_metadata(file.path()) else {
                continue;
            };
            if meta.file_attributes() & 0x400 != 0 {
                continue;
            } // Junction or symlink.
            let path = file.path();
            if meta.is_dir() {
                dirs.push(path);
                continue;
            }
            if !path
                .extension()
                .is_some_and(|s| s.eq_ignore_ascii_case(std::ffi::OsStr::new("lnk")))
            {
                continue;
            }
            let Some(label) = path.file_stem().and_then(|s| s.to_str()) else {
                continue;
            };
            if label.is_empty()
                || label.to_lowercase().contains("uninstall")
                || label.chars().any(char::is_control)
            {
                continue;
            }
            let Some(exe) = shortcut(&path) else {
                continue;
            };
            let normalized = exe.to_string_lossy().to_lowercase();
            if !seen.insert(normalized.clone()) {
                continue;
            }
            let key = format!(
                "app_{}",
                &blake3::hash(normalized.as_bytes()).to_hex()[..24]
            );
            apps.insert(
                key,
                Program {
                    name: label.chars().take(90).collect(),
                    path: exe,
                    badge: "devices",
                    icon: None,
                },
            );
        }
    }
    apps
}

const SIDE: i32 = 48;
fn bitmap(path: &Path) -> Option<String> {
    // SAFETY: the worker owns this icon, compatible DC and top-down BGRA
    // bitmap. The pixels are copied before releasing the selected bitmap.
    unsafe {
        let mut icon = HICON::default();
        SHDefExtractIconW(
            &HSTRING::from(path.as_os_str()),
            0,
            0,
            Some(&mut icon),
            None,
            SIDE as u32,
        )
        .ok()
        .ok()?;
        if icon.is_invalid() {
            return None;
        }
        let dc = CreateCompatibleDC(None);
        if dc.is_invalid() {
            let _ = DestroyIcon(icon);
            return None;
        }
        let mut info = BITMAPINFO::default();
        info.bmiHeader.biSize = size_of::<BITMAPINFOHEADER>() as u32;
        info.bmiHeader.biWidth = SIDE;
        info.bmiHeader.biHeight = -SIDE;
        info.bmiHeader.biPlanes = 1;
        info.bmiHeader.biBitCount = 32;
        let mut bits = std::ptr::null_mut();
        let pixels = if let Ok(surface) =
            CreateDIBSection(Some(dc), &info, DIB_RGB_COLORS, &mut bits, None, 0)
        {
            let old = SelectObject(dc, surface.into());
            let mut result = None;
            if !bits.is_null() && !old.is_invalid() {
                let bytes = (SIDE * SIDE * 4) as usize;
                bits.write_bytes(0, bytes);
                if DrawIconEx(dc, 0, 0, icon, SIDE, SIDE, 0, None, DI_NORMAL).is_ok() {
                    let _ = GdiFlush();
                    let data = std::slice::from_raw_parts(bits.cast::<u8>(), bytes);
                    if data.as_chunks::<4>().0.iter().any(|px| px[3] != 0) {
                        result = Some(STANDARD.encode(data));
                    }
                }
            }
            if !old.is_invalid() {
                SelectObject(dc, old);
            }
            let _ = DeleteObject(surface.into());
            result
        } else {
            None
        };
        let _ = DeleteDC(dc);
        let _ = DestroyIcon(icon);
        pixels
    }
}

impl Library {
    pub(in crate::desktop) fn catalog(&mut self, refresh: bool) -> Reply {
        if test_session() {
            return Ok(json!({"apps":[],"pending":false}));
        }
        if refresh && self.scan.is_none() {
            let (tx, rx) = channel();
            thread::Builder::new()
                .name("Puffin Start Menu".into())
                .spawn(move || {
                    // SAFETY: a dedicated worker balances successful COM setup
                    // after all shortcut interfaces have left scope.
                    let com = unsafe { CoInitializeEx(None, COINIT_APARTMENTTHREADED) }.is_ok();
                    let entries = if com { index_apps() } else { known() };
                    let icons: Vec<_> = entries
                        .iter()
                        .map(|(key, app)| (key.clone(), app.path.clone()))
                        .collect();
                    if tx.send(Update::Index(entries)).is_ok() {
                        for (id, path) in icons {
                            let image = bitmap(&path).unwrap_or_default();
                            if tx.send(Update::Icon(id, image)).is_err() {
                                break;
                            }
                        }
                    }
                    if com {
                        unsafe { CoUninitialize() };
                    }
                })
                .map_err(|_| "Could not start the application index.")?;
            self.scan = Some(rx);
        }
        let mut changed = refresh;
        if let Some(scan) = &self.scan {
            loop {
                match scan.try_recv() {
                    Ok(Update::Index(next)) => {
                        self.apps = next;
                        changed = true;
                    }
                    Ok(Update::Icon(key, icon)) => {
                        if let Some(app) = self.apps.get_mut(&key) {
                            app.icon = Some(icon);
                        }
                    }
                    Err(TryRecvError::Empty) => break,
                    Err(TryRecvError::Disconnected) => {
                        self.scan = None;
                        break;
                    }
                }
            }
        }
        let mut result = json!({"pending":self.scan.is_some()});
        if changed {
            let mut list = self
                .apps
                .iter()
                .map(|(key, app)| app.describe(key))
                .collect::<Vec<_>>();
            list.sort_by_cached_key(|row| {
                let rank = FIXED
                    .iter()
                    .position(|(id, _, _)| row["id"] == *id)
                    .unwrap_or(FIXED.len());
                (
                    rank,
                    row["name"].as_str().unwrap_or_default().to_lowercase(),
                )
            });
            result["apps"] = Value::Array(list);
        }
        Ok(result)
    }

    pub(in crate::desktop) fn icon(&self, key: &str) -> Reply {
        let app = self.apps.get(key);
        let icon = app.and_then(|item| item.icon.as_deref());
        Ok(json!({"pending":icon.is_none() && self.scan.is_some(),"pixels":icon.unwrap_or("")}))
    }

    pub(in crate::desktop) fn cancel(&mut self) {
        self.opening = None;
    }
    pub(in crate::desktop) fn launch(&mut self, game: HWND, key: &str) -> Reply {
        if test_session() {
            return Err("Opening applications is disabled during verification.".into());
        }
        let path = self
            .apps
            .get(key)
            .map(|app| app.path.clone())
            .or_else(|| installed(key))
            .filter(|p| p.is_file())
            .ok_or("That program is unavailable. Refresh All apps.")?;
        self.opening = Some(Opening::start(game, key, &path)?);
        Ok(json!({"pending":true,"started":true}))
    }
    pub(in crate::desktop) fn poll(&mut self, game: HWND, catalog: &mut Catalog) -> Reply {
        let Some(mut opening) = self.opening.take() else {
            return Ok(json!({"pending":false}));
        };
        match opening.poll(game, catalog) {
            Ok(Some(window)) => Ok(json!({"pending":false,"token":window.token})),
            Ok(None) => {
                self.opening = Some(opening);
                Ok(json!({"pending":true}))
            }
            Err(reason) => Ok(json!({"pending":false,"error":reason})),
        }
    }
}

struct Opening {
    game: HWND,
    child: Child,
    kind: String,
    path: PathBuf,
    before: HashSet<usize>,
    start: Instant,
    candidate: Option<(Rc<Window>, Instant)>,
    handoff: Option<super::super::foreground::Handoff>,
    cover: Option<Cover>,
}

fn authorized(
    direct: bool,
    same_image: bool,
    handoff: bool,
    foreground: bool,
    known: bool,
) -> bool {
    // A launcher can exit immediately and ask its running instance for a new
    // window. Accept that handoff only for known apps with a matching image,
    // a newly created HWND and actual foreground ownership. Never use titles.
    same_image && (direct || handoff && (foreground || known))
}

impl Opening {
    fn start(game: HWND, key: &str, path: &Path) -> Result<Self, String> {
        // SAFETY: only start an explicit user action from our foreground HWND.
        if owner(game).0 != std::process::id() || unsafe { GetForegroundWindow() } != game {
            return Err("Return to Puffin Bay first.".into());
        }
        let before = candidates(false)?
            .into_iter()
            .map(|(h, _)| h.0 as usize)
            .collect();
        let mut command = Command::new(path);
        if matches!(key, "chrome" | "edge" | "code") {
            command.arg("--new-window");
        }
        if let Some(parent) = path.parent() {
            command.current_dir(parent);
        }
        Self::spawn(game, key, path, command, before, Cover::start(game))
    }

    fn spawn(
        game: HWND,
        key: &str,
        path: &Path,
        mut command: Command,
        before: HashSet<usize>,
        cover: Option<Cover>,
    ) -> Result<Self, String> {
        let child = command
            .env_remove("ELECTRON_RUN_AS_NODE")
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .map_err(|_| "Windows could not start this app.")?;
        Ok(Self {
            game,
            kind: key.into(),
            path: path.to_owned(),
            child,
            before,
            start: Instant::now(),
            candidate: None,
            handoff: None,
            cover,
        })
    }
    fn matches(&self, window: &Window, front: HWND) -> bool {
        let expected = self
            .path
            .file_name()
            .is_some_and(|s| s.eq_ignore_ascii_case(std::ffi::OsStr::new(&window.exe)));
        if !expected {
            return false;
        }
        let mut same = process_path(*window.process)
            .is_some_and(|path| path.as_os_str().eq_ignore_ascii_case(self.path.as_os_str()));
        if self.kind == "notepad" && !same {
            // Windows 11 redirects System32\Notepad.exe to the signed inbox package.
            let mut family = [0u16; 128];
            let mut count = family.len() as u32;
            // SAFETY: bounded UTF-16 destination, live process handle.
            same =
                unsafe { GetPackageFamilyName(*window.process, &mut count, family.as_mut_ptr()) }
                    == 0
                    && (1..=family.len() as u32).contains(&count)
                    && String::from_utf16_lossy(&family[..count as usize - 1])
                        .eq_ignore_ascii_case("Microsoft.WindowsNotepad_8wekyb3d8bbwe");
        }
        let handoff = matches!(
            self.kind.as_str(),
            "t3" | "chrome" | "edge" | "wechat" | "code" | "notepad" | "explorer"
        );
        if self.kind == "explorer" && class_name(window.hwnd) != "CabinetWClass" {
            return false;
        }
        let known = self
            .candidate
            .as_ref()
            .is_some_and(|(prev, _)| prev.hwnd == window.hwnd && prev.live());
        authorized(
            window.pid == self.child.id(),
            same,
            handoff,
            front == window.hwnd,
            known,
        )
    }

    fn poll(&mut self, game: HWND, catalog: &mut Catalog) -> Result<Option<Rc<Window>>, String> {
        let elapsed = self.start.elapsed();
        if self.game != game || owner(game).0 != std::process::id() || test_session() {
            return Err("The game window changed. Launch cancelled.".into());
        }
        if elapsed > Duration::from_secs(10) {
            return Err(format!("No new matching window. {CHOOSE}"));
        }
        if elapsed > Duration::from_millis(1400) {
            self.cover = None;
        }
        // SAFETY: read-only query. Never reclaim focus from a third app.
        let foreground = unsafe { GetForegroundWindow() };
        self.select_window(game, catalog, foreground, candidates(false)?)
    }

    fn select_window(
        &mut self,
        game: HWND,
        catalog: &mut Catalog,
        foreground: HWND,
        windows: Vec<(HWND, Option<u32>)>,
    ) -> Result<Option<Rc<Window>>, String> {
        let elapsed = self.start.elapsed();
        let mut choice = None;
        for (hwnd, expected_pid) in windows {
            if self.before.contains(&(hwnd.0 as usize)) || !eligible(hwnd) {
                continue;
            }
            let (pid, thread) = owner(hwnd);
            if pid == std::process::id() || expected_pid.is_some_and(|expected| expected != pid) {
                continue;
            }
            let selected = catalog
                .choices
                .iter()
                .find(|w| w.hwnd == hwnd && w.live())
                .cloned()
                .or_else(|| {
                    self.candidate
                        .as_ref()
                        .filter(|(w, _)| w.hwnd == hwnd && w.live())
                        .map(|(w, _)| Rc::clone(w))
                })
                .or_else(|| {
                    Window::discover(hwnd, pid, thread, expected_pid.is_some()).map(Rc::new)
                });
            let Some(window) = selected else {
                continue;
            };
            if !self.matches(&window, foreground) {
                continue;
            }
            // Ignore splash screens and disabled owner windows.
            let (width, height) = window.client_size();
            if width < 120
                || height < 80
                || unsafe { IsIconic(hwnd).as_bool() || !IsWindowEnabled(hwnd).as_bool() }
            {
                continue;
            }
            if choice.replace(window).is_some() {
                return Err(format!("Several new windows opened. {CHOOSE}"));
            }
        }
        let Some(window) = choice else {
            self.candidate = None;
            if !foreground.is_invalid()
                && foreground != game
                && self.before.contains(&(foreground.0 as usize))
                && elapsed > Duration::from_millis(900)
            {
                return Err(format!("An existing window came forward. {CHOOSE}"));
            }
            return Ok(None);
        };
        if foreground != game && foreground != window.hwnd && !foreground.is_invalid() {
            if elapsed < Duration::from_millis(850) {
                return Ok(None);
            }
            return Err(format!("A different app is active. {CHOOSE}"));
        }
        if self
            .candidate
            .as_ref()
            .is_none_or(|(prior, _)| prior.hwnd != window.hwnd || !prior.live())
        {
            self.candidate = Some((Rc::clone(&window), Instant::now()));
        }
        if foreground == window.hwnd && self.handoff.is_none() {
            self.handoff = Some(super::super::foreground::Handoff::start(
                game, &window, None,
            ));
        }
        if foreground != game {
            if self
                .handoff
                .as_ref()
                .is_some_and(|h| h.started.elapsed() > Duration::from_millis(1000))
            {
                return Err(format!("Return to Puffin Bay. {CHOOSE}"));
            }
            return Ok(None);
        }
        if self
            .candidate
            .as_ref()
            .is_none_or(|(_, since)| since.elapsed() < Duration::from_millis(360))
            || self.handoff.as_ref().is_some_and(|h| !h.finished())
        {
            return Ok(None);
        }
        if !catalog
            .choices
            .iter()
            .any(|w| w.hwnd == window.hwnd && w.live())
        {
            catalog.choices.push(Rc::clone(&window));
        }
        Ok(Some(window))
    }
}

#[cfg(test)]
#[path = "launcher_test.rs"]
mod live;

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn shortcut_reader_accepts_plain_links_and_ignores_launch_arguments() {
        let temp = tempfile::tempdir().unwrap();
        let exe = std::env::current_exe().unwrap();
        let plain = temp.path().join("Plain.lnk");
        let parameterized = temp.path().join("With arguments.lnk");
        // SAFETY: this test creates two private shortcuts to its own binary.
        // No shortcut is executed or added to the user's Start Menu.
        unsafe {
            CoInitializeEx(None, COINIT_APARTMENTTHREADED).ok().unwrap();
            {
                let link: IShellLinkW =
                    CoCreateInstance(&ShellLink, None, CLSCTX_INPROC_SERVER).unwrap();
                link.SetPath(&HSTRING::from(exe.as_os_str())).unwrap();
                let file: IPersistFile = link.cast().unwrap();
                file.Save(&HSTRING::from(plain.as_os_str()), true).unwrap();
                link.SetArguments(&HSTRING::from("--ignored")).unwrap();
                file.Save(&HSTRING::from(parameterized.as_os_str()), true)
                    .unwrap();
            }
            let accepted = shortcut(&plain);
            let rejected = shortcut(&parameterized);
            CoUninitialize();
            assert!(accepted.is_some_and(|path| path == exe));
            assert!(rejected.is_none());
        }
    }

    #[test]
    fn shortcuts_only_resolve_to_local_programs() {
        for bad in [
            r"\\host\apps\item.exe",
            r"C:\Tools\program.lnk",
            r"cmd.exe",
            r"C:\Bin\..\Other\tool.exe",
            r"C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe",
            r"C:\App\unins001.exe",
            r"C:\Program Files\App.exe /silent",
        ] {
            assert!(!safe_program(Path::new(bad)), "{bad}");
        }
        assert!(safe_program(Path::new(
            r"C:\Program Files\Studio\Desktop.exe"
        )));
    }
    #[test]
    fn opening_needs_matching_image_and_process_or_verified_handoff() {
        assert!(authorized(true, true, false, false, false));
        assert!(authorized(false, true, true, true, false));
        assert!(authorized(false, true, true, false, true));
        assert!(!authorized(false, true, false, true, true));
        assert!(!authorized(false, true, true, false, false));
        assert!(!authorized(true, false, true, true, true));
    }
    #[test]
    fn opaque_catalog_never_leaks_program_paths() {
        let item = Program {
            name: "Studio".into(),
            path: PathBuf::from(r"C:\User data\App\studio.exe"),
            badge: "devices",
            icon: None,
        };
        let record = item.describe("key");
        assert_eq!(record["exe"], "studio.exe");
        assert!(!record.to_string().contains("User data"));
        assert!(Library::default().icon("unknown").unwrap()["pixels"] == "");
    }
}
