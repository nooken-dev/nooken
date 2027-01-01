//! Linux applications connect to a compositor owned by this game, never to
//! the desktop’s display. Each app has one display and a scene per window.
//! Legacy X11 clients can use a private Xwayland on that same display.
#[path = "desktop/agent.rs"]
mod agent;
#[cfg(feature = "godot")]
#[path = "desktop/audio.rs"]
mod audio;
#[path = "desktop/browser_site.rs"]
mod browser_site;
#[path = "desktop/catalog.rs"]
mod catalog;
#[path = "desktop/clipboard.rs"]
mod clipboard;
#[path = "desktop/codex_events.rs"]
mod codex_events;
#[path = "desktop/command.rs"]
mod command;
#[cfg(feature = "godot")]
#[path = "desktop/cursor.rs"]
mod cursor;
#[cfg(any(feature = "opencode-qa", feature = "typing-qa"))]
#[path = "desktop/draft_probe.rs"]
mod draft_probe;
#[cfg(feature = "godot")]
#[path = "desktop/file_drop.rs"]
pub(crate) mod file_drop;
#[path = "desktop/files.rs"]
mod files;
#[cfg(feature = "godot")]
#[path = "desktop/host_clipboard.rs"]
pub(crate) mod host_clipboard;
#[cfg(feature = "godot")]
#[path = "desktop/links.rs"]
mod links;
#[cfg(feature = "godot")]
#[path = "desktop/paste.rs"]
pub(crate) mod paste;
#[path = "desktop/pixels.rs"]
mod pixels;
#[path = "desktop/profiles.rs"]
mod profiles;
#[path = "desktop/registry.rs"]
mod registry;
#[path = "desktop/sandbox_browser.rs"]
mod sandbox_browser;
#[path = "session.rs"]
mod session;
#[path = "desktop/share.rs"]
mod share;
#[path = "desktop/t3_events.rs"]
mod t3_events;
#[cfg(feature = "godot")]
#[path = "desktop/t3_preview.rs"]
mod t3_preview;
#[path = "telemetry.rs"]
mod telemetry;
#[path = "desktop/terminal.rs"]
mod terminal;
#[path = "desktop/theme.rs"]
mod theme;
#[cfg(feature = "godot")]
#[path = "desktop/wayland_clipboard.rs"]
mod wayland_clipboard;
#[path = "desktop/windows.rs"]
mod windows;
#[cfg(feature = "godot")]
pub(crate) use catalog::file_uses_chrome;
#[cfg(feature = "godot")]
use godot::prelude::*;
use libloading::Library;
use serde_json::{Value, json};
use session::Launch;

use std::{
    cell::RefCell,
    collections::{BTreeMap, BTreeSet},
    ffi::{CStr, OsStr, c_char, c_void},
    os::unix::ffi::OsStrExt,
    path::{Path, PathBuf},
    process::{Command, Stdio},
    rc::Rc,
    time::{Duration, Instant},
};

type Server = *mut c_void;
type Create = unsafe extern "C" fn(i32, i32) -> Server;
type Action = unsafe extern "C" fn(Server);
#[cfg(feature = "godot")]
type Present = unsafe extern "C" fn(Server, *mut c_void, *mut c_void, i32, i32) -> i32;
type Flag = unsafe extern "C" fn(Server, i32);
type Pair = unsafe extern "C" fn(Server, i32, i32);
type Motion = unsafe extern "C" fn(Server, f64, f64);
type ScrollFrom = unsafe extern "C" fn(Server, f64, f64, i32);
type Bounds = unsafe extern "C" fn(Server, u64, *mut i32) -> i32;
type Poll = unsafe extern "C" fn(Server) -> i32;
type Label = unsafe extern "C" fn(Server) -> *const c_char;
type FrameParts = unsafe extern "C" fn(Server, *mut i32, *mut i32, *mut u64, *mut FrameRegion) -> *const u8;

#[derive(Default)]
#[repr(C)]
struct FrameRegion {
    pixels: *const u8,
    bounds: [i32; 4],
}

struct Api {
    create: Create,
    bgra: bool,
    #[cfg(feature = "godot")]
    present: Option<Present>,
    bounds: Option<Bounds>,
    generation: Option<unsafe extern "C" fn(Server) -> u64>,
    gpu: Option<Poll>,
    #[cfg(feature = "godot")]
    cursor: Option<cursor::Api>,
    clipboard: Option<clipboard::Clipboard>,
    windows: Option<windows::Api>,
    terminal_grid: Option<Action>,
    socket: Label,
    x11: Option<(Label, Label)>,
    x11_ignore_max_size: Option<Action>,
    title: Label,
    app_id: Option<Label>,
    poll: Poll,
    poll_covered: Poll,
    take_minimize: unsafe extern "C" fn(Server) -> i32,
    take_move: Option<Poll>,
    frame: unsafe extern "C" fn(Server, *mut i32, *mut i32, *mut u64) -> *const u8,
    frame_parts: Option<FrameParts>,
    resize: Pair,
    focus: Flag,
    set_num_lock: Option<Flag>,
    motion: Motion,
    button: Pair,
    scroll: Motion,
    // Touchpad travel and lift-off. Older compositor builds only take wheels.
    scroll_from: Option<ScrollFrom>,
    key: Pair,
    close: Action,
    destroy: Action,
    _library: Library,
}

impl Api {
    fn load() -> Result<Self, String> {
        let path = std::env::var_os("NOOKEN_COMPOSITOR_LIBRARY")
            .map(PathBuf::from)
            .filter(|p| p.is_absolute())
            .ok_or("Use the Nooken Linux launcher to enable Wayland apps.")?;

        // SAFETY: local library built with this application. Symbols match
        // platform/linux/compositor. The library outlives all displays via Rc<Api>.
        unsafe {

            let lib = Library::new(path).map_err(|e| format!("Wayland library unavailable: {e}"))?;

            macro_rules! sym {
                ($name:literal) => {
                    *lib.get(concat!("pb_", $name, "\0").as_bytes())
                        .map_err(|e| e.to_string())?
                };
            }

            let poll: Poll = sym!("poll");

            // Keep the standard ABI for old compositors, the optional Windows
            // presenter, and diagnostics that explicitly force RGBA.
            let native = lib.get::<Create>(b"pb_create_bgra\0").ok().filter(|_| {
                cfg!(target_endian = "little")
                    && std::env::var("NOOKEN_SERVE").as_deref() != Ok("1")
                    && std::env::var("NOOKEN_NATIVE_PIXELS").as_deref() != Ok("0")
            });

            Ok(Self {
                bgra: native.is_some(),
                generation: lib.get(b"pb_window_generation\0").ok().map(|s| *s),
                // Older compositors offer shared memory only.
                gpu: lib.get::<Poll>(b"pb_gpu\0").ok().map(|s| *s),
                #[cfg(feature = "godot")]
                cursor: cursor::Api::load(&lib),
                clipboard: clipboard::Clipboard::load(&lib)?,
                windows: windows::Api::load(&lib),
                terminal_grid: lib.get::<Action>(b"pb_terminal_grid\0").ok().map(|s| *s),
                #[cfg(feature = "godot")]
                present: lib.get::<Present>(b"pb_present\0").ok().map(|s| *s),
                create: native.as_deref().copied().unwrap_or(sym!("create")),
                socket: sym!("socket"),
                // Older compositor builds and Wayland-only systems remain usable.
                x11: lib
                    .get::<Label>(b"pb_xdisplay\0")
                    .ok()
                    .zip(lib.get::<Label>(b"pb_xauthority\0").ok())
                    .map(|(display, authority)| (*display, *authority)),
                x11_ignore_max_size: lib.get(b"pb_x11_ignore_max_size\0").ok().map(|s| *s),
                title: sym!("title"),
                app_id: lib.get::<Label>(b"pb_app_id\0").ok().map(|s| *s),
                poll,
                // Legacy builds still dispatch every event without a pixel read.
                poll_covered: lib.get::<Poll>(b"pb_poll_covered\0").map_or(poll, |f| *f),
                take_minimize: sym!("take_minimize"),
                take_move: lib.get::<Poll>(b"pb_take_move\0").ok().map(|s| *s),
                frame: sym!("frame"),
                frame_parts: native
                    .as_ref()
                    .and_then(|_| lib.get::<FrameParts>(b"pb_frame_parts\0").ok().map(|s| *s)),
                bounds: lib.get::<Bounds>(b"pb_damage\0").ok().map(|s| *s),
                resize: sym!("resize"),
                focus: sym!("focus"),
                set_num_lock: lib.get::<Flag>(b"pb_set_num_lock\0").ok().map(|s| *s),
                motion: sym!("motion"),
                button: sym!("button"),
                scroll: sym!("scroll"),
                scroll_from: lib.get::<ScrollFrom>(b"pb_scroll_from\0").ok().map(|s| *s),
                key: sym!("key"),
                close: sym!("close"),
                destroy: sym!("destroy"),
                _library: lib,
            })

        }
    }
}

const GONE: &str = "Choose a live Wayland app first.";
const LEGACY_COVERAGE_BITS: usize = 10;
/// Long enough to sign in on a web page and return to the app that opened it.
#[cfg(feature = "godot")]
const WEB_VISIT: Duration = Duration::from_secs(15 * 60);

/// The base and optional replacement rows are borrowed together. Finish
/// copying before another frame request, direct presentation or dispatch.
pub(crate) struct Commit<'a> {
    pub width: i32,
    pub height: i32,
    pub sequence: u64,
    pixels: &'a [u8],
    readback: Option<pixels::Readback<'a>>,
    damage: Option<pixels::Damage>,
    bgra: bool,
}

#[cfg(any(feature = "godot", test))]
impl Commit<'_> {
    fn copy_rgba(&self, out: &mut [u8]) {
        if let Some(readback) = self.readback {
            return readback.copy_rgba(self.pixels, self.width, out);
        }

        if !self.bgra {

            out.copy_from_slice(self.pixels);
            return;

        }

        pixels::swizzle(self.pixels, out);
    }

    pub(crate) fn rgba_vec(&self) -> Vec<u8> {
        if !self.bgra {
            return self.pixels.to_vec();
        }

        let mut out = vec![0; self.pixels.len()];

        self.copy_rgba(&mut out);
        out
    }
}

struct Client {
    api: Rc<Api>,
    server: Server,
    exe: String,
    launch: Launch,
    observer: Option<agent::Activity>,
    claude: Option<crate::claude::Observer>,
    codex: Option<codex_events::Events>,
    t3: Option<t3_events::Events>,
    #[cfg(feature = "godot")]
    preview: Option<t3_preview::Preview>,
    minimized: bool,
    suspended: bool,
    covered: bool,
    application: Option<Rc<windows::Application>>,
    browser_site: RefCell<browser_site::Probe>,
    window_id: u64,
    float_on_launch: bool,
    opener: Option<String>,
    parent: Option<String>,
    created: Instant,
    #[cfg(feature = "godot")]
    focused: Option<Instant>,
    unmapped_at: Option<Instant>,
    mapped: bool,
    close_when_mapped: bool,
    closed: bool,
    report_close: bool,
    error: Option<String>,
    size: (i32, i32),
    serial: u64,
    frames: u64,
    dropped: u64,
    was_hidden: bool,
    keys: BTreeSet<i32>,
    buttons: BTreeSet<i32>,
}

fn application(kind: &str) -> Result<(&'static str, &'static [&'static str], i32, i32), String> {
    // Separate processes are essential. A single-instance app could otherwise
    // ask an unrelated desktop session to open a new window over the island.
    Ok(match kind {
        "nautilus" => ("Files", &["--new-window"], 1060, 710),
        "default_app" => ("Default app", &["-I", "-B", "-c", catalog::SCRIPT], 960, 660),
        // Electron picks no keyring for an unknown desktop such as Nooken.
        // T3 saves its sign-in only in the system keyring.
        "t3" => ("nooken-t3", &["--password-store=gnome-libsecret"], 1240, 810),
        "firefox" => ("nooken-firefox", &[], 1220, 790),
        "chrome" => (
            "google-chrome-stable",
            &["--ozone-platform=wayland", "--no-first-run", "--no-default-browser-check"],
            1220,
            790,
        ),
        "claude" => ("Claude Code", &[], 1020, 680),
        "codex" => ("Codex CLI", &[], 960, 660),
        "opencode" => ("OpenCode", &[], 1040, 680),
        "calculator" => ("galculator", &[], 400, 520),
        "editor" => ("mousepad", &["--disable-server"], 840, 560),
        "terminal" => ("Terminal", &[], 820, 520),
        "demo" => ("gtk3-demo", &[], 860, 600),
        "animation" => ("gtk3-demo", &["--run=fishbowl"], 640, 480),
        _ => return Err("Unknown Linux app.".into()),
    })
}

fn native_binary(kind: &str, home: &Path) -> Option<PathBuf> {
    if kind == "firefox" && std::env::var_os("NOOKEN_PORTABLE_FIREFOX_MISSING").as_deref() == Some(OsStr::new("1")) {
        return None;
    }

    if kind == "nautilus" {
        return files::executable(home);
    }

    if kind == "default_app" {
        return Some(PathBuf::from("/usr/bin/python3"));
    }

    let (exe, ..) = application(kind).ok()?;

    let bin = if matches!(kind, "firefox" | "t3") {
        home.join(".local/bin")
    } else {
        PathBuf::from("/usr/bin")
    };

    Some(bin.join(exe))
}

fn terminal_program_available(kind: &str, home: &Path) -> bool {
    let search = std::env::var_os("PATH").unwrap_or_default();

    match kind {
        "terminal" => true,
        "claude" => crate::claude::binary(home, &search).is_some(),
        _ => std::env::split_paths(&search).any(|dir| dir.is_absolute() && files::runnable(&dir.join(kind))),
    }
}

fn display_environment(command: &mut Command, socket: &[u8], x11: Option<(&[u8], &[u8])>, prefer_x11: bool) -> bool {
    command
        .env("WAYLAND_DISPLAY", OsStr::from_bytes(socket))
        .env_remove("WAYLAND_SOCKET")
        .env_remove("DISPLAY")
        .env_remove("XAUTHORITY")
        .env_remove("AT_SPI_BUS_ADDRESS")
        .env_remove("NOOKEN_BROWSER_SITE")
        .env_remove("SESSION_MANAGER")
        .env_remove("DESKTOP_STARTUP_ID")
        .env_remove("XDG_ACTIVATION_TOKEN")
        .env("GDK_BACKEND", "wayland")
        .env("QT_QPA_PLATFORM", "wayland")
        .env("XDG_SESSION_TYPE", "wayland");

    if let Some((display, authority)) = x11
        && !display.is_empty()
        && !authority.is_empty()
    {

        command
            .env("DISPLAY", OsStr::from_bytes(display))
            .env("XAUTHORITY", OsStr::from_bytes(authority));

        if prefer_x11 {
            command
                .env("GDK_BACKEND", "x11")
                .env("QT_QPA_PLATFORM", "xcb")
                .env("XDG_SESSION_TYPE", "x11");
        } else {
            command.env("GDK_BACKEND", "wayland,x11").env("QT_QPA_PLATFORM", "wayland;xcb");
        }

        return true;

    }

    false
}

fn chrome_environment(command: &mut Command, native_gpu: bool, dxg: bool, present: impl Fn(&str) -> bool) {
    // Ozone alone does not enable Chrome's PipeWire source picker.
    command.env("XDG_SESSION_TYPE", "wayland");
    command.env_remove("LIBGL_ALWAYS_SOFTWARE");

    if dxg {
        // WSL exposes the Windows adapter to Mesa through D3D12.
        command.env("GALLIUM_DRIVER", "d3d12");
    }

    // Leave Chrome's own GPU checks intact. Other displays still use shared
    // memory for the window while allowing hardware WebGL.
    if !native_gpu
        || dxg
        || ["NOOKEN_WSLG", "WSL_DISTRO_NAME", "WSL_INTEROP", "LIBGL_ALWAYS_SOFTWARE"]
            .into_iter()
            .any(present)
    {
        command.arg("--disable-gpu-compositing");
    }
}

impl Client {
    // One private compositor for either a regular app or a modal request.
    fn display(api: Rc<Api>, launch: Launch, exe: &str, w: i32, h: i32) -> Result<Self, String> {
        // SAFETY: arguments are fixed, and this object exclusively owns the
        // returned server until Drop. All calls stay on Godot's main thread.
        let server = unsafe { (api.create)(w, h) };

        if server.is_null() {
            return Err("Unable to start the private Wayland display. Check XDG_RUNTIME_DIR.".into());
        }

        if api.clipboard.as_ref().is_some_and(|c| !c.attach(server)) {

            // SAFETY: display was just created above and has no client yet.
            unsafe { (api.destroy)(server) };
            return Err("Couldn’t connect the app to the in-game clipboard.".into());

        }

        if launch.uses_terminal()
            && let Some(grid) = api.terminal_grid
        {
            // SAFETY: non-null private compositor, before the first map.
            unsafe { grid(server) };
        }

        let app = windows::Application::new(api, server, launch.kind == "nautilus");

        Ok(Self::window(app, server, launch, exe.to_owned(), 1))
    }

    fn app(&self) -> &Rc<windows::Application> {
        self.application.as_ref().expect("connected window")
    }

    fn window(app: Rc<windows::Application>, server: Server, launch: Launch, exe: String, window_id: u64) -> Self {
        Client {
            api: app.api.clone(),
            server,
            exe,
            launch,
            observer: None,
            claude: None,
            codex: None,
            t3: None,
            #[cfg(feature = "godot")]
            preview: None,
            minimized: false,
            suspended: false,
            covered: false,
            application: Some(app),
            browser_site: RefCell::default(),
            window_id,
            float_on_launch: false,
            opener: None,
            parent: None,
            created: Instant::now(),
            #[cfg(feature = "godot")]
            focused: None,
            unmapped_at: None,
            mapped: false,
            close_when_mapped: false,
            closed: false,
            report_close: false,
            error: None,
            size: (0, 0),
            serial: 0,
            frames: 0,
            dropped: 0,
            was_hidden: false,
            keys: BTreeSet::new(),
            buttons: BTreeSet::new(),
        }
    }

    fn launch(
        api: Rc<Api>,
        launch: Launch,
        entry: Option<&catalog::Entry>,
        chosen_terminal: Option<terminal::Terminal>,
        root: &Path,
        token: &str,
        theme: theme::Theme,
    ) -> Result<Self, String> {
        let home = dirs::home_dir().ok_or("No Linux home directory available.")?;
        // The Windows presenter owns its own dialog handling and cannot
        // display the Linux-only picker.
        let private_browser = launch.browser() && std::env::var("NOOKEN_SERVE").as_deref() != Ok("1");
        let run_terminal_command = launch.terminal_command();
        let portal = theme::use_portal();
        let sandbox_browser = launch.persistent_sandbox_browser();
        let supervise_browser = (cfg!(feature = "godot") || sandbox_browser) && launch.browser() && files::app_portal_available();

        if sandbox_browser && !supervise_browser {
            return Err("The Firefox session supervisor is unavailable.".into());
        }

        if launch.uses_terminal() && (!terminal_program_available(&launch.kind, &home) || chosen_terminal.is_none()) {
            return Err("No installed app can run this terminal command.".into());
        }

        #[cfg(feature = "godot")]
        let mut preview = None;

        let (exe, args, w, h, mut command) = match (entry, chosen_terminal.as_ref()) {
            (Some(app), _) => (
                app.name.as_str(),
                &[][..],
                960,
                660,
                registry::command(app, portal, launch.link.as_deref())?,
            ),

            (None, Some(terminal)) => {

                let (_, _, w, h) = application(&launch.kind)?;

                let command = if portal {
                    files::app_command(&terminal.binary)?
                } else {
                    files::private_bus(&terminal.binary)?
                };

                (
                    terminal.binary.file_name().and_then(OsStr::to_str).unwrap_or("Terminal"),
                    &[][..],
                    w,
                    h,
                    command,
                )

            }

            (None, None) => {

                let (exe, args, w, h) = application(&launch.kind)?;

                let binary = native_binary(&launch.kind, &home).ok_or("Unknown Linux app.")?;

                if !files::runnable(&binary) {
                    return Err("This app is unavailable. Refresh All apps to see what is installed.".into());
                }

                let command = if portal || supervise_browser {

                    #[cfg(feature = "godot")]
                    if launch.kind == "t3" {

                        let stream_previews = std::env::var_os("NOOKEN_T3_EVENTS").is_none_or(|s| s != "0")
                            && std::env::var_os("NOOKEN_T3_PREVIEW").is_none_or(|s| s != "0");

                        preview = t3_preview::Preview::prepare(&home, stream_previews).ok();

                    }

                    #[cfg(feature = "godot")]
                    if let Some(adapter) = &preview {
                        adapter.command(&binary)?
                    } else {
                        files::app_command(&binary)?
                    }

                    #[cfg(not(feature = "godot"))]
                    files::app_command(&binary)?

                } else {
                    files::private_bus(&binary)?
                };

                (exe, args, w, h, command)

            }
        };

        let mut client = Self::display(api, launch, exe, w, h)?;

        if client.launch.scoped() && !sandbox_browser {

            let data = profiles::data_home(profiles::qa_folder().as_deref()).map_err(|_| "Couldn’t find the app profile folder.")?;
            let lock = profiles::hold(&data, &client.launch.computer)
                .map_err(|_| "This computer’s profile is being copied. Try again shortly.")?;

            *client.app().profile_lock.borrow_mut() = Some(lock);

        }

        if let Some(windows) = &client.api.windows {
            // SAFETY: this is a fresh display. The dedicated picker does not
            // opt in and therefore remains a single modal surface.
            unsafe { (windows.enable)(client.server) };
        }

        let socket = Self::label(&client.server, client.api.socket);

        if socket.is_empty() {
            return Err("The Wayland display has no socket.".into());
        }

        #[cfg(feature = "godot")]
        let authorization = client.launch.authorization.take();
        let kind = client.launch.kind.as_str();
        // Any app can spawn an X11 child, even when its own window uses Wayland.
        // Xwayland starts lazily when the first X11 client connects.
        let x11 = client
            .api
            .x11
            .map(|(display, authority)| (Self::label(&client.server, display), Self::label(&client.server, authority)));
        // WeChat's Qt window and Chromium helper need the private X11
        // display when the nested Wayland renderer cannot supply DRM buffers.
        let prefer_x11 = entry.is_some_and(|app| app.binary.file_name() == Some(OsStr::new("wechat")));
        let has_x11 = display_environment(&mut command, socket, x11, prefer_x11);

        // SAFETY: the display is live and owned by this client.
        let gpu = client.api.gpu.is_some_and(|gpu| unsafe { gpu(client.server) } == 1);

        command.env("NOOKEN_APP_GPU", if gpu { "1" } else { "0" });

        command.env("NOOKEN_APP_XWAYLAND", if has_x11 { "1" } else { "0" });
        command.env("NOOKEN_APP_TERMINAL", if client.launch.uses_terminal() { "1" } else { "0" });
        command.env("NOOKEN_APP_DOCUMENT", if kind == "default_app" { "1" } else { "0" });

        if kind != "firefox" {
            command.env("MOZ_NO_REMOTE", "1");
        }

        if prefer_x11
            && has_x11
            && let Some(ignore_max_size) = client.api.x11_ignore_max_size
        {

            // WeChat lowers its maximum to the last configured size.
            // Let users enlarge it again and give it a draggable frame.
            // SAFETY: this display is private, and no client has started yet.
            unsafe { ignore_max_size(client.server) };
            client.float_on_launch = true;

        }

        command
            .env_remove("GDK_DEBUG")
            .env_remove("GALLIUM_DRIVER")
            .env_remove("MESA_LOADER_DRIVER_OVERRIDE")
            .env_remove("VK_DRIVER_FILES")
            .env_remove("NOOKEN_DOZEN")
            .env_remove("NOOKEN_DIRECT_WAYLAND")
            .env_remove("NOOKEN_DZN_FAST_PRESENT")
            .env_remove("NOOKEN_PACING_FEEDBACK")
            .env_remove("NOOKEN_PACING_SAMPLE")
            .env_remove("NOOKEN_COMPOSITOR_LIBRARY")
            .env_remove("NOOKEN_SHARE_HELPER")
            .env_remove("NOOKEN_SERVE")
            .env_remove("NOOKEN_RENDER_NODE")
            .env_remove("NOOKEN_SANDBOX_FIREFOX")
            .env("GSK_RENDERER", "cairo")
            .env("GTK_CSD", "0")
            .env("NO_AT_BRIDGE", "1")
            .stdin(Stdio::null())
            .stdout(Stdio::null());

        if portal
            && private_browser
            && client.api.generation.is_some()
            && let Some(helper) = std::env::var_os("NOOKEN_COMPOSITOR_LIBRARY")
                .map(PathBuf::from)
                .filter(|p| p.is_absolute())
                .map(|p| p.with_file_name("nooken-share"))
                .filter(|p| p.is_file())
        {
            command.env("NOOKEN_SHARE_HELPER", helper);
        }

        if kind == "chrome" {
            chrome_environment(&mut command, gpu && client.api.bgra, Path::new("/dev/dxg").exists(), |key| {
                std::env::var_os(key).is_some()
            });
        } else if gpu {
            // The display accepts DMA-BUFs from the render node it composites on.
            command.env_remove("LIBGL_ALWAYS_SOFTWARE");
        } else {
            command.env("LIBGL_ALWAYS_SOFTWARE", "1");
        }

        if kind == "nautilus" {
            files::environment(&mut command);
        }

        let project = std::env::var_os("NOOKEN_PROJECT").map(PathBuf::from);

        client
            .launch
            .configure(&mut command, args, &home, project.as_deref(), root)
            .map_err(|e| format!("Cannot prepare {exe}: {e}"))?;

        if let Some(terminal) = &chosen_terminal {

            let mut args = terminal.prepare(&mut command, kind, run_terminal_command);

            client.codex = codex_events::configure(kind, &home, &mut args);
            command.args(args.iter());

        }

        #[cfg(feature = "godot")]
        {
            let inbox = links::Inbox::install(&mut command, Path::new(OsStr::from_bytes(socket)))
                .map_err(|e| format!("Cannot set up managed app launching: {e}"))?;
            let _ = client.app().links.set(inbox);
        }

        if client.launch.desktop_browser {
            command.env_remove("CHROME_USER_DATA_DIR");
        }

        #[cfg(feature = "godot")]
        if let Some(request) = authorization {

            let parameters = crate::system::authorize(&request)?;

            command.args(parameters);

        }

        #[cfg(feature = "godot")]
        if let Some([action, provider]) = &client.launch.agent_lesson {

            let script = std::env::var_os("NOOKEN_AGENT_TUTORIAL")
                .map(PathBuf::from)
                .filter(|p| p.is_absolute() && p.is_file())
                .ok_or("The agent tutorial launcher is unavailable.")?;

            command.args(["/usr/bin/python3", "-I", "-B"]).arg(script).args([action, provider]);

        }

        if let Some(cwd) = entry.and_then(|app| app.cwd.as_ref()) {
            command.current_dir(cwd).env("PWD", cwd);
        }

        client.observer = agent::configure(&mut command, kind, &home, token);

        if kind == "claude" {

            let path = std::env::var_os("PATH").unwrap_or_default();
            let binary = crate::claude::binary(&home, &path).ok_or("Install Claude Code for this Linux user, then launch it again.")?;

            command.arg(binary);
            // Add activity hooks to this invocation's own config sources.
            client.claude = crate::claude::Observer::start();

            if let Some(observer) = &client.claude {
                command.arg("--settings").arg(observer.settings());
            }

            if client.launch.resume {
                command.arg("--resume");
            }

        }

        #[cfg(feature = "godot")]
        client.app().audio.configure(&mut command);
        theme.configure(&mut command, portal);

        if supervise_browser {
            command
                .env("NOOKEN_BROWSER_CONTROL", kind)
                .env("NOOKEN_BROWSER_SITE", if client.launch.probes_browser_site() { "1" } else { "0" })
                .env("NOOKEN_APP_PORTAL", if portal { "1" } else { "0" });
        }

        if portal || supervise_browser {
            *client.app().portal.borrow_mut() = Some(files::Pipe::attach(&mut command)?);
        } else {
            command
                .env("NO_CHROME_XDG_PORTAL_FILE_DIALOG", "1")
                .env("GTK_USE_PORTAL", "0")
                .env("GIO_USE_PORTALS", "0");
        }

        let child = command.spawn().map_err(|e| format!("Cannot start {exe}: {e}"))?;

        if let (Some(events), Some(terminal)) = (client.codex.as_mut(), chosen_terminal.as_ref()) {
            events.started(child.id(), &command, &terminal.binary);
        }

        *client.app().child.borrow_mut() = Some(child);

        if kind == "t3" {

            client.t3 = t3_events::Events::start(&command, &home);

            #[cfg(feature = "godot")]
            {
                client.preview = preview;
            }

        }

        Ok(client)
    }

    fn label(server: &Server, get: Label) -> &[u8] {
        if server.is_null() {
            return &[];
        }

        // SAFETY: all label getters lend strings valid until the next poll.
        unsafe {

            let ptr = get(*server);

            if ptr.is_null() { &[] } else { CStr::from_ptr(ptr).to_bytes() }

        }
    }

    fn window_flags(&self) -> i32 {
        if self.server.is_null() {
            return 0;
        }

        // SAFETY: only borrow the current view and its size constraints.
        self.api.windows.as_ref().map_or(0, |a| unsafe { (a.flags)(self.server) })
    }

    fn poll(&mut self) {
        if self.closed {
            return;
        }

        if let Some(observer) = self.observer.as_mut() {
            observer.poll();
        }

        if let Some(claude) = &mut self.claude {
            claude.poll();
        }

        // SAFETY: only this thread owns and dispatches the live display.
        let poll = if self.suspended || self.covered {

            self.was_hidden = true;
            self.api.poll_covered

        } else {
            self.api.poll
        };

        let state = unsafe { poll(self.server) };

        if let Some(events) = &mut self.codex {
            events.observe(Self::label(&self.server, self.api.title));
        }

        // SAFETY: same live display. Preserve a one-shot request until Godot
        // sees it in a snapshot and later explicitly restores the window.
        self.minimized |= unsafe { (self.api.take_minimize)(self.server) != 0 };

        let exited = self.app().exited(self.launch.installed(), !self.mapped && state == 0);

        // Allow a client to replace its last window or finish flushing a
        // profile. Older compositors can report a hidden toplevel as starting.
        // A destroyed sibling leaves its app and portal alive. When the last
        // requested client has disconnected, only its supervisor may remain.
        // Mere unmaps, live tray apps and unsolicited handoffs still need time.
        let gone = if state <= 0 && (self.mapped || self.window_id > 1) {

            let flags = self.window_flags();

            flags & windows::GONE != 0 && (Rc::strong_count(self.app()) > 1 || flags & windows::CLOSE_CONFIRMED != 0)

        } else {
            false
        };

        if state <= 0 && !exited && !gone {
            if self.mapped {

                let last = self.unmapped_at.get_or_insert_with(Instant::now);

                if last.elapsed() < Duration::from_secs(2) {
                    return;
                }

            } else if state == 0 && self.created.elapsed() <= Duration::from_secs(20) {
                return;
            }
        }

        if state <= 0 || exited {

            // Bound records keep their final status until the slot is reused.
            // Disconnect now, even if a tray process is still waiting for events.
            self.closed = true;
            self.report_close = true;
            self.disconnect();

            if !self.mapped && !gone {
                self.error = Some(if self.launch.kind == "default_app" {
                    "Couldn’t open this item. Choose a Linux default app that can run inside Nooken.".into()
                } else {
                    format!("{} did not open a managed window.", self.exe)
                });
            }

        } else {

            self.unmapped_at = None;
            self.mapped = true;

            if let Some(channel) = &mut *self.app().portal.borrow_mut()
                && channel.ready_to_send()
                && let Some(request) = self.app().requests.borrow_mut().pop_front()
            {
                let _ = channel.queue(&request);
            }

            if self.close_when_mapped {
                self.request_close();
            }

        }
    }

    fn has_window(&self) -> bool {
        self.mapped && self.unmapped_at.is_none() && !self.closed
    }

    fn request_close(&mut self) {
        // Startup and brief gaps between windows have no recipient. Send
        // one pending close on map, never repeatedly against a save dialog.
        self.close_when_mapped = !self.has_window();

        if !self.close_when_mapped {
            // SAFETY: this client owns the mapped server and only this thread
            // dispatches its events. The app can decline the normal request.
            unsafe { (self.api.close)(self.server) };
        }
    }

    fn resume(&mut self) {
        self.minimized = false;
        self.suspended = false;
        self.covered = false;
        // A static client may never commit another frame after restoration.
        self.serial = 0;
    }

    fn info(&self, token: &str) -> Value {
        let name = if self.launch.kind == "claude" {
            std::borrow::Cow::Borrowed("Claude Code")
        } else if self.codex.is_some() {
            // Even an unexpected terminal title stays out of snapshots.
            std::borrow::Cow::Borrowed("Codex")
        } else {
            String::from_utf8_lossy(Self::label(&self.server, self.api.title))
        };

        let name = if name.contains(token) { &self.exe } else { name.as_ref() };

        let state = if self.error.is_some() {
            "error"
        } else if self.closed {
            "closed"
        } else if self.frames > 0 {
            "live"
        } else {
            "starting"
        };

        let flags = self.window_flags();

        let protocol = if flags & windows::XWAYLAND != 0 {
            "xwayland"
        } else if flags & windows::XDG_TOPLEVEL != 0 {
            "wayland"
        } else {
            "unknown"
        };

        let mut info = json!({"token":token, "exe":self.exe, "kind":self.launch.kind,
            "computer":self.launch.computer, "instance":self.launch.instance, "pid":self.application.as_ref().and_then(|a|a.pid()),
            "title":self.launch.title(name,&self.exe), "state":state,
            "path":"Wayland SHM", "width":self.size.0,"height":self.size.1,
            "mapped":self.has_window(), "protocol":protocol,
            "resizable":flags & windows::FIXED == 0, "minimized":self.minimized, "suspended":self.suspended, "frames":self.frames,
            "received":self.frames + self.dropped, "dropped":self.dropped});

        if self.launch.kind == "default_app"
            && let Some(label) = self.api.app_id
        {

            let app_id = String::from_utf8_lossy(Self::label(&self.server, label));

            if app_id.eq_ignore_ascii_case("org.xfce.mousepad") || app_id.eq_ignore_ascii_case("mousepad") {
                info["app_kind"] = json!("editor");
            }

        }

        if self.float_on_launch {
            info["float_on_launch"] = json!(true);
        }

        if let Some(opener) = self.opener.as_ref() {

            info["opener"] = json!(opener);

            if let Some(parent) = self.parent.as_ref() {

                info["parent"] = json!(parent);
                info["modal"] = json!(flags & windows::MODAL != 0);

            } else if windows::is_picture(&self.launch.kind, name, flags) {
                info["picture"] = json!(true);
            }

        }

        if !self.closed
            && let Some(summary) = self
                .observer
                .as_ref()
                .and_then(agent::Activity::summary)
                .or_else(|| self.claude.as_ref().and_then(crate::claude::Observer::summary))
                .or_else(|| self.codex.as_ref().and_then(codex_events::Events::summary))
                .or_else(|| self.t3.as_ref().and_then(t3_events::Events::summary))
        {

            info["agent_activity"] = summary;

            #[cfg(feature = "godot")]
            if let (Some(events), Some(preview)) = (&self.t3, &self.preview)
                && let Some(thread) = preview.selected()
                && let Some(id) = events.worker_for_thread(&thread)
                && let Some(workers) = info["agent_activity"]["workers"].as_array_mut()
            {
                for worker in workers {
                    worker["selected"] = json!(worker["id"] == id);
                }
            }

        }

        if let Some(reason) = &self.error {
            info["error"] = json!(reason);
        }

        info
    }

    fn update(&mut self) -> Option<Commit<'_>> {
        if self.suspended || self.covered {
            return None;
        }

        self.poll();

        if !self.has_window() {
            return None;
        }

        let (mut w, mut h, mut serial) = (0, 0, 0);

        // SAFETY: the compositor lends a packed base and optionally a packed
        // BGRA rectangle until the next poll, packed read or presentation.
        // Only the read-only damage query follows while borrowing the client.
        unsafe {

            let mut region = FrameRegion::default();

            let pixels = match self.api.frame_parts {
                Some(parts) => parts(self.server, &mut w, &mut h, &mut serial, &mut region),
                None => (self.api.frame)(self.server, &mut w, &mut h, &mut serial),
            };

            if pixels.is_null() || !(1..=8192).contains(&w) || !(1..=8192).contains(&h) || w * h > 8192 * 4320 {
                return None;
            }

            // Hidden commits were deliberately never requested by the host.
            // Rebaseline even on a static cached frame so F9 only reports
            // gaps between consecutive visible samples as dropped frames.
            let restored = std::mem::take(&mut self.was_hidden);

            if self.serial == serial {
                return None;
            }

            let replacement = if region.pixels.is_null() {
                None
            } else {
                Some(pixels::Damage::from_bounds((w, h), region.bounds)?)
            };

            if self.serial != 0 && !restored {
                self.dropped += serial.saturating_sub(self.serial).saturating_sub(1);
            }

            let damage = self.api.bounds.filter(|_| !restored && self.size == (w, h)).and_then(|bounds| {

                let mut rect = [0; 4];

                // The same client still holds this frame. The optional ABI
                // writes exactly four bounds for the current output serial.
                if bounds(self.server, serial, rect.as_mut_ptr()) == 0 {
                    return None;
                }

                pixels::Damage::checked((w, h), rect, self.serial, serial)
                    .filter(|area| replacement.is_none_or(|source| source.contains(*area)))

            });

            self.size = (w, h);
            self.serial = serial;
            self.frames += 1;

            Some(Commit {
                width: w,
                height: h,
                sequence: self.frames,
                damage,
                readback: replacement.map(|area| pixels::Readback {
                    area,
                    bytes: std::slice::from_raw_parts(region.pixels, area.len()),
                }),
                bgra: self.api.bgra,
                pixels: std::slice::from_raw_parts(pixels, (w * h * 4) as usize),
            })

        }
    }

    fn resize(&mut self, argument: &str) -> Result<Value, String> {
        let (w, h) = argument
            .split_once('x')
            .and_then(|(w, h)| Some((w.parse::<i32>().ok()?, h.parse::<i32>().ok()?)))
            .ok_or("Invalid dimensions.")?;

        if !(64..=8192).contains(&w) || !(64..=8192).contains(&h) || w * h > 8192 * 4320 {
            return Err("Size out of range.".into());
        }

        if self.closed {
            return Err(GONE.into());
        }

        // SAFETY: validated dimensions and an owned, live xdg surface.
        unsafe {
            (self.api.resize)(self.server, w, h);
        }

        Ok(json!({"requested":true,"width":w,"height":h}))
    }

    fn focus(&mut self, active: bool) {
        if self.closed {
            return;
        }

        #[cfg(feature = "godot")]
        if active {
            self.focused = Some(Instant::now());
        }

        // SAFETY: these events are local to the owned display seat.
        unsafe {

            if !active {

                for k in std::mem::take(&mut self.keys) {
                    (self.api.key)(self.server, k, 0);
                }

                for b in std::mem::take(&mut self.buttons) {
                    (self.api.button)(self.server, b, 0);
                }

            }

            (self.api.focus)(self.server, i32::from(active));

        }
    }

    fn disconnect(&mut self) {
        self.observer = None;
        self.claude = None;
        self.codex = None;
        self.t3 = None;

        #[cfg(feature = "godot")]
        {
            self.preview = None;
        }

        let server = std::mem::replace(&mut self.server, std::ptr::null_mut());

        if !server.is_null()
            && let Some(windows) = &self.api.windows
        {
            // SAFETY: relinquish this view exactly once while the application
            // is still alive. Siblings keep the display and process connected.
            unsafe { (windows.release)(server) };
        }

        self.application = None;
    }
}

impl Drop for Client {
    fn drop(&mut self) {
        self.disconnect();
    }
}

#[derive(Default)]
pub(crate) struct Desktop {
    root: PathBuf,
    #[cfg(feature = "godot")]
    host_clipboard: host_clipboard::AppClipboard,
    #[cfg(feature = "godot")]
    windows_clipboard_enabled: bool,
    #[cfg(feature = "godot")]
    incoming_drop: Option<std::rc::Weak<windows::Application>>,
    #[cfg(feature = "godot")]
    uploads: pixels::Staging<PackedByteArray>,
    telemetry: Option<telemetry::Counters>,
    api: Option<Rc<Api>>,
    registry: registry::Registry,
    app_theme: theme::Theme,
    picker: Option<files::Picker>,
    prompt: Option<files::Prompt>,
    share: Option<share::Share>,
    handoff: Option<share::Handoff>,
    clients: BTreeMap<String, Client>,
    sandbox_browser_open: Option<PathBuf>,
    profile_copy: Option<profiles::CopyJob>,
    #[cfg(feature = "godot")]
    audio: audio::Monitor,
    slots: BTreeMap<i64, String>,
    active: Option<i64>,
}

impl Desktop {
    pub(crate) fn set_root(&mut self, root: &Path) {
        self.root = root.to_owned();

        #[cfg(feature = "godot")]
        {
            self.windows_clipboard_enabled = host_clipboard::enabled();
            self.host_clipboard.wayland = wayland_clipboard::WaylandClipboard::connect();
        }
    }

    fn client(&mut self, id: i64) -> Option<&mut Client> {
        if id == files::PICKER_SLOT {
            return self.picker.as_mut().map(|picker| &mut picker.client);
        }

        self.clients.get_mut(self.slots.get(&id)?)
    }

    fn input(&mut self, id: i64) -> Option<&mut Client> {
        if self.picker.is_some() {

            let picker = self.picker.as_mut()?;

            return (id == files::PICKER_SLOT && picker.focused && picker.client.has_window()).then_some(&mut picker.client);

        }

        if self.active != Some(id) {
            return None;
        }

        // Keep the seat's key and button state current across a brief remap.
        self.client(id).filter(|c| !c.closed && c.mapped && !c.suspended)
    }

    fn blur(&mut self) {
        #[cfg(feature = "godot")]
        {
            self.clear_host_text();
            self.host_clipboard.blur();
        }

        if let Some(id) = self.active.take()
            && let Some(c) = self.client(id)
        {
            c.focus(false);
        }
    }

    // The caller retains each covered texture. Keep the last delivered
    // serial so a static window can reappear without any redundant upload.
    // Only the per-frame pump changes coverage, never an incidental list().
    fn pump_hidden(&mut self, hidden: Option<&BTreeSet<i64>>) -> Vec<i64> {
        let slots: BTreeMap<_, _> = self.slots.iter().map(|(&id, token)| (token.as_str(), id)).collect();
        let mut covered = Vec::new();

        self.clients.retain(|k, c| {

            let slot = slots.get(k.as_str()).copied();

            if let Some(id) = slot {

                if let Some(hidden) = hidden {
                    c.covered = c.serial != 0
                        && !c.closed
                        && !c.suspended
                        && hidden.contains(&id)
                        && self.share.as_ref().is_none_or(|s| s.source != *k);
                }

                if c.covered {
                    covered.push(id);
                }

            } else {
                c.covered = true;
            }

            if c.suspended || c.covered {
                // Continue processing input, lifecycle and agent events,
                // but do not call pb_frame or allocate a Godot array.
                c.poll();
            }

            slot.is_some() || !c.closed

        });

        #[cfg(feature = "godot")]
        {
            // Closed clients can stay bound. A new binding resets the serial
            // until it has a frame of its own, even for an already mapped app.
            let mut uploads = std::mem::take(&mut self.uploads);

            uploads.retain(|slot| {
                self.client(slot)
                    .is_some_and(|client| client.serial != 0 && client.has_window() && !client.suspended && !client.covered)
            });

            self.uploads = uploads;
        }

        covered
    }

    #[cfg(feature = "godot")]
    fn app_open_event(&self) -> Option<Value> {
        let focused = self.active.and_then(|slot| self.slots.get(&slot));
        let mut read = BTreeSet::new();
        let foreground = focused.and_then(|token| self.clients.get_key_value(token));

        for (token, client) in foreground.into_iter().chain(&self.clients) {

            let Some(app) = &client.application else {
                continue;
            };

            if read.insert(Rc::as_ptr(app))
                && let Some(request) = app.links.get().and_then(links::Inbox::next)
            {

                let mut event = match request {
                    links::Request::Item(event) => event,
                    links::Request::App(link) => self.route_link(client, link),
                };

                if event.get("url").is_some() {
                    app.browsed.set(Some(Instant::now()));
                }

                event["computer"] = json!(client.launch.computer);
                event["background"] = json!(Some(token) != focused);

                if event.get("chrome_file").is_some() && client.launch.kind == "chrome" {
                    event["chrome_instance"] = json!(client.launch.instance);
                }

                return Some(event);

            }

        }

        None
    }

    /// Give an app's own link to its open copy, or ask the game to start one.
    /// Either way the game never picks a command and no other session sees it.
    #[cfg(feature = "godot")]
    fn route_link(&self, from: &Client, request: links::AppLink) -> Value {
        let kinds = self.registry.handlers(&request.id, &request.runs);

        if let Some((token, copy)) = kinds.iter().find_map(|kinds| self.open_copy(kinds, from)) {

            copy.app().requests.borrow_mut().push_back(json!({"app_link":request.link}));
            return json!({"token":token});

        }

        let home = dirs::home_dir().unwrap_or_default();

        let kind = kinds
            .iter()
            .flatten()
            .find(|kind| {
                if registry::installed_id(kind) {
                    self.registry.lookup(kind).is_ok()
                } else {
                    native_binary(kind, &home).is_some_and(|binary| binary.is_file())
                }
            })
            .map_or("default_app", String::as_str);

        json!({"kind":kind, "link":request.link})
    }

    /// The copy that last sent the user to a web page gets the link, since a
    /// sign-in only works where it began. Otherwise prefer the computer the
    /// link came from, then the window used last.
    #[cfg(feature = "godot")]
    fn open_copy(&self, kinds: &[String], from: &Client) -> Option<(&String, &Client)> {
        self.clients
            .iter()
            .filter(|(_, client)| !client.closed && kinds.contains(&client.launch.kind) && client.app().portal.borrow().is_some())
            .max_by_key(|(_, client)| {

                let browsed = client.app().browsed.get().filter(|at| at.elapsed() < WEB_VISIT);

                (
                    browsed,
                    client.launch.computer == from.launch.computer,
                    client.focused,
                    client.created,
                )

            })
    }

    // This is a local GDExtension method, deliberately not a desktop command.
    // Resolve both handles here. Neither scripts nor IPC ever supply a pointer.
    #[cfg(feature = "godot")]
    pub(crate) fn present(&mut self, slot: i64, size: Vector2i) -> i64 {
        let stop = size == Vector2i::ZERO;

        if !stop && (self.picker.is_some() || self.active != Some(slot)) {
            return -1;
        }

        let Some(c) = self.client(slot) else {
            return -1;
        };

        let Some(present) = c.api.present else {
            return -1;
        };

        if stop {

            // SAFETY: NULL handles only release this client's private buffer pool.
            unsafe {
                present(c.server, std::ptr::null_mut(), std::ptr::null_mut(), 0, 0);
            }

            return 0;

        }

        if !c.api.bgra || c.covered || c.suspended || c.minimized || !c.has_window() || c.size != (size.x, size.y) {
            return -1;
        }

        c.poll();

        if !c.has_window() || c.minimized || c.suspended {
            return -1;
        }

        let Some(mut ds) = godot::classes::Engine::singleton().get_singleton("DisplayServer") else {
            return -1;
        };

        if !ds.call("get_name", &[]).try_to::<GString>().is_ok_and(|name| name == "Wayland") {
            return -1;
        }

        // DisplayServer.HandleType.DISPLAY_HANDLE and WINDOW_HANDLE.
        let mut handle = |kind: i32| {
            ds.call("window_get_native_handle", &[kind.to_variant()])
                .try_to::<i64>()
                .unwrap_or_default() as *mut c_void
        };

        let display = handle(0);
        let surface = handle(1);

        if display.is_null() || surface.is_null() {
            return -1;
        }

        // SAFETY: all calls are on the main thread. The current main window
        // outlives the commit. The output stores no input, state or callback
        // on either borrowed object and dispatches only its private queue.
        let result = unsafe { present(c.server, display, surface, size.x, size.y) };

        if result > 0 {

            // Force a fresh texture after returning to normal rendering.
            c.was_hidden = true;
            c.frames += 1;
            c.frames as i64

        } else {
            i64::from(result)
        }
    }

    pub(crate) fn changed(&mut self, slot: i64) -> Option<Commit<'_>> {
        self.client(slot)?.update()
    }

    #[cfg(feature = "godot")]
    pub(crate) fn frame(&mut self, slot: i64) -> VarArray {
        self.packet(slot, None)
    }

    #[cfg(feature = "godot")]
    pub(crate) fn texture_frame(&mut self, slot: i64, previous: i64) -> VarArray {
        if previous == 0
            && let Some(client) = self.client(slot)
        {
            // Missing texture or failed GPU copy. Replay even a static buffer.
            client.serial = 0;
        }

        self.packet(slot, Some(previous))
    }

    #[cfg(feature = "godot")]
    fn packet(&mut self, slot: i64, sequence: Option<i64>) -> VarArray {
        let start = Instant::now();
        // The commit borrows the desktop until its pixels have been copied.
        let mut uploads = std::mem::take(&mut self.uploads);

        let Some(commit) = self.changed(slot) else {

            self.uploads = uploads;
            return VarArray::default();

        };

        // Check both counters. Private Wayland output serials can skip
        // independently of texture frames consumed by the game.
        let damage = commit
            .damage
            .filter(|_| sequence.is_some_and(|n| n > 0 && n as u64 + 1 == commit.sequence));
        let (payload, len) = uploads.buffer(slot, commit.pixels.len(), damage);

        if payload.len() != len {
            payload.resize(len);
        }

        if let Some(area) = damage {

            let (area, source, stride) = match commit.readback {
                Some(readback) => readback.patch(area),
                None => (area, commit.pixels, commit.width),
            };

            area.copy(source, stride, payload.as_mut_slice(), commit.bgra);

        } else {
            commit.copy_rgba(payload.as_mut_slice());
        }

        // No presentation clock from the client. The overlay skips this sentinel.
        let mut packet = varray![
            Vector2i::new(commit.width, commit.height),
            &*payload,
            commit.sequence as i64,
            -2_000_000i64,
            start.elapsed().as_micros() as i64
        ];

        if let Some(area) = damage {
            packet.push(&Rect2i::from_components(area.x, area.y, area.width, area.height).to_variant());
        }

        self.uploads = uploads;
        packet
    }

    pub(crate) fn pointer(&mut self, slot: i64, code: i32, x: i32, y: i32, _buttons: i32) -> bool {
        let Some(c) = self.input(slot) else {
            return false;
        };

        // SAFETY: the compositor confines these events to its one mapped client.
        unsafe {

            (c.api.motion)(c.server, x as f64 + 0.5, y as f64 + 0.5);

            match code {
                0 => {}

                4..=7 => {

                    // One wheel notch: 15 units, as libinput reports it.
                    let (dx, dy) = [(0., -15.), (0., 15.), (-15., 0.), (15., 0.)][(code - 4) as usize];

                    (c.api.scroll)(c.server, dx, dy);

                }

                _ => {

                    let down = code > 0;

                    let button = match code.unsigned_abs() {
                        1 | 11 => 0x110,
                        2 | 12 => 0x111,
                        3 | 13 => 0x112,
                        8 => 0x113,
                        9 => 0x114,
                        _ => return false,
                    };

                    if down {
                        c.buttons.insert(button);
                    } else {
                        c.buttons.remove(&button);
                    }

                    (c.api.button)(c.server, button, i32::from(down));

                }
            }

        }

        true
    }

    /// Pixels, positive down and right. Wheels send 15 per notch. A finger
    /// scroll with no travel tells the app the fingers lifted, so it can glide.
    pub(crate) fn scroll(&mut self, slot: i64, x: i32, y: i32, dx: f64, dy: f64, finger: bool) -> bool {
        if !dx.is_finite() || !dy.is_finite() {
            return false;
        }

        let Some(c) = self.input(slot) else {
            return false;
        };

        // SAFETY: the compositor confines these events to its one mapped client.
        unsafe {

            (c.api.motion)(c.server, x as f64 + 0.5, y as f64 + 0.5);

            match c.api.scroll_from {
                Some(scroll_from) => scroll_from(c.server, dx, dy, i32::from(finger)),
                None if dx != 0. || dy != 0. => (c.api.scroll)(c.server, dx, dy),
                None => {}
            }

        }

        true
    }

    pub(crate) fn key(&mut self, slot: i64, key: i32, _unicode: i32, down: bool, mods: i32, echo: bool) -> bool {
        #[cfg(feature = "godot")]
        if self.defer_key_for_paste(slot, (key, _unicode, down, mods, echo)) || down && !echo && self.host_clipboard_key(slot, key, mods) {
            return true;
        }

        let Some(c) = self.input(slot) else {
            return false;
        };

        let Some(k) = evdev(key) else { return false };

        if echo {
            return true;
        } // Wayland clients own keyboard repeat.

        if down {
            c.keys.insert(k);
        } else {
            c.keys.remove(&k);
        }

        // SAFETY: a supported evdev key is sent to the active local seat.
        unsafe {

            // New seats start unlocked and can miss toggles while unfocused.
            // Shift temporarily selects navigation on a PC keypad regardless
            // of Num Lock, so that event alone cannot tell us its lock state.
            if down
                && matches!(key, 96..=105 | 110)
                && mods & MOD_SHIFT == 0
                && let Some(set_num_lock) = c.api.set_num_lock
            {
                set_num_lock(c.server, i32::from(mods & MOD_KP_NAV == 0));
            }

            (c.api.key)(c.server, k, i32::from(down));

        }

        true
    }

    pub(crate) fn text(&mut self, _slot: i64, _text: &str) -> bool {
        false
    }
}

// See game/desktop/feeds.gd. The extended Return code preserves keypad Enter.
const VK_KP_ENTER: i32 = 0x10d;
const MOD_SHIFT: i32 = 1;
const MOD_KP_NAV: i32 = 1 << 4;

// The game already normalizes physical key events to these numeric codes on
// all platforms. Translate once at the protocol boundary, including modifiers.
fn evdev(key: i32) -> Option<i32> {
    Some(match key {
        65..=90 => [
            30, 48, 46, 32, 18, 33, 34, 35, 23, 36, 37, 38, 50, 49, 24, 25, 16, 19, 31, 20, 22, 47, 17, 45, 21, 44,
        ][(key - 65) as usize],
        48 => 11,
        49..=57 => key - 47,
        96..=105 => [82, 79, 80, 81, 75, 76, 77, 71, 72, 73][(key - 96) as usize],
        112..=121 => key - 53,
        122 => 87,
        123 => 88,
        8 => 14,
        9 => 15,
        13 => 28,
        VK_KP_ENTER => 96,
        16 => 42,
        17 => 29,
        18 => 56,
        20 => 58,
        27 => 1,
        32 => 57,
        33 => 104,
        34 => 109,
        35 => 107,
        36 => 102,
        37 => 105,
        38 => 103,
        39 => 106,
        40 => 108,
        45 => 110,
        46 => 111,
        93 => 127,
        106 => 55,
        107 => 78,
        109 => 74,
        110 => 83,
        111 => 98,
        144 => 69,
        186 => 39,
        187 => 13,
        188 => 51,
        189 => 12,
        190 => 52,
        191 => 53,
        192 => 41,
        219 => 26,
        220 => 43,
        221 => 27,
        222 => 40,
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keyboard_codes() {
        for (key, value) in [
            (65, 30),
            (90, 44),
            (16, 42),
            (17, 29),
            (37, 105),
            (13, 28),
            (187, 13),
            (VK_KP_ENTER, 96),
            (106, 55),
            (107, 78),
            (109, 74),
            (110, 83),
            (111, 98),
            (144, 69),
        ] {
            assert_eq!(evdev(key), Some(value));
        }

        for (digit, code) in [82, 79, 80, 81, 75, 76, 77, 71, 72, 73].into_iter().enumerate() {
            assert_eq!(evdev(96 + digit as i32), Some(code));
        }

        assert_eq!(evdev(0), None);
    }

    fn gtk_client(mode: &str, test_name: &str) -> Option<Client> {
        if std::env::var_os("NOOKEN_GTK_LOOPBACK").is_none() {

            let root = tempfile::tempdir().unwrap();
            let status = Command::new(std::env::current_exe().unwrap())
                .args(["--exact", test_name, "--ignored"])
                .env("NOOKEN_GTK_LOOPBACK", "1")
                .env("NOOKEN_WORKSPACE_QA", root.path())
                .env("HOME", root.path())
                .env("XDG_RUNTIME_DIR", root.path())
                .env("XDG_CONFIG_HOME", root.path().join("config"))
                .env("XDG_CACHE_HOME", root.path().join("cache"))
                .env("XDG_DATA_HOME", root.path().join("data"))
                .env("XKB_DEFAULT_LAYOUT", "us")
                .status()
                .unwrap();

            assert!(status.success());

            return None;

        }

        let script = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../tests/linux/compositor/test_wayland.py");

        let entry = catalog::Entry {
            name: "Tray".into(),
            kind: "xdg-0123456789abcdef0123456789abcdef".into(),
            source: script.clone(),
            source_stamp: None,
            binary: "/usr/bin/python3".into(),
            args: vec!["-I".into(), "-B".into(), script.to_str().unwrap().into(), mode.into()],
            cwd: None,
            runs: Vec::new(),
            icon: String::new(),
            terms: String::new(),
            window_ids: Vec::new(),
            file_manager: false,
            browser: false,
            electron: false,
        };

        Some(
            Client::launch(
                Rc::new(Api::load().unwrap()),
                Launch::parse(&entry.kind).unwrap(),
                Some(&entry),
                None,
                &dirs::home_dir().unwrap(),
                "tray-test",
                theme::Theme::default(),
            )
            .unwrap(),
        )
    }

    /// Once a requested viewer disconnects, its private bus can outlive it.
    #[test]
    #[ignore = "Requires NOOKEN_COMPOSITOR_LIBRARY, GTK 3 and dbus-run-session"]
    fn release_exited_catalog_client_without_tray_delay() {
        let Some(mut client) = gtk_client("--client", "desktop::tests::release_exited_catalog_client_without_tray_delay") else {
            return;
        };

        let started = Instant::now();

        while client.frames == 0 {

            client.update();

            assert!(started.elapsed() < Duration::from_secs(5) && !client.closed);

            std::thread::sleep(Duration::from_millis(4));

        }

        assert!(client.app().pid().is_some());

        client.request_close();

        let requested = Instant::now();

        while !client.closed {

            client.update();

            assert!(
                requested.elapsed() < Duration::from_millis(1800),
                "Closing a disconnected viewer waited for tray recovery"
            );

            std::thread::sleep(Duration::from_millis(4));

        }

        assert!(client.application.is_none());
    }

    #[test]
    #[ignore = "Requires NOOKEN_COMPOSITOR_LIBRARY, GTK 3 and dbus-run-session"]
    fn keypad_follows_host_on_independent_seats() {
        const TEST: &str = "desktop::tests::keypad_follows_host_on_independent_seats";

        let Some(first) = gtk_client("--client", TEST) else {
            return;
        };

        let mut desk = Desktop::default();

        let wait = |desk: &mut Desktop, slot, expected: &str| {

            let start = Instant::now();
            let client = desk.client(slot).unwrap();

            loop {

                client.update();

                if client.frames > 0 && Client::label(&client.server, client.api.title) == expected.as_bytes() {
                    return;
                }

                assert!(
                    !client.closed && start.elapsed() < Duration::from_secs(4),
                    "expected {expected}, got {:?}",
                    client.info("keypad")
                );

                std::thread::sleep(Duration::from_millis(4));

            }

        };

        let tap = |desk: &mut Desktop, slot, key, mods| {

            assert!(desk.key(slot, key, 0, true, mods, false));
            assert!(desk.key(slot, key, 0, true, mods, true));
            assert!(desk.key(slot, key, 0, false, mods, false));

        };

        for (slot, client) in [(0, first), (1, gtk_client("--client", TEST).unwrap())] {

            let token = format!("keypad-{slot}");

            desk.clients.insert(token.clone(), client);
            desk.command(0, "bind", slot, &token).unwrap();
            wait(&mut desk, slot, "Ready");
            desk.command(0, "focus", slot, "").unwrap();

            for button in [1, -1] {
                assert!(desk.pointer(slot, button, 160, 45, 0));
            }

            wait(&mut desk, slot, "Clicked");

            for key in (96..=105).chain([110, 107, 109, 106, 111]) {
                tap(&mut desk, slot, key, 0);
            }

            wait(&mut desk, slot, "Text:0123456789.+-*/");

        }

        // Host lock changed while seat 0 wasn't focused. KP4 now moves
        // left, KP decimal deletes and a numeric KP7 inserts a digit again.
        desk.command(0, "focus", 0, "").unwrap();
        tap(&mut desk, 0, 100, MOD_KP_NAV);
        tap(&mut desk, 0, 110, MOD_KP_NAV);
        tap(&mut desk, 0, 103, 0);
        wait(&mut desk, 0, "Text:0123456789.+-*7");

        // Changing the lock with Ctrl held must preserve the modifier and
        // its subsequent release. Ctrl+Home and Ctrl+A select all for KP2.
        assert!(desk.key(0, 17, 0, true, 0, false));

        tap(&mut desk, 0, 103, MOD_KP_NAV | 2);
        tap(&mut desk, 0, 65, 2);

        assert!(desk.key(0, 17, 0, false, 0, false));

        tap(&mut desk, 0, 98, 0);
        wait(&mut desk, 0, "Text:2");
        wait(&mut desk, 1, "Text:0123456789.+-*/");

        assert!(desk.clients.values().all(|client| client.keys.is_empty()));
    }

    #[test]
    #[ignore = "Requires NOOKEN_COMPOSITOR_LIBRARY, GTK 3 and dbus-run-session"]
    fn covered_client_keeps_events_without_pixel_transfers() {
        let Some(client) = gtk_client("--client", "desktop::tests::covered_client_keeps_events_without_pixel_transfers") else {
            return;
        };

        let mut desk = Desktop::default();

        desk.set_root(&dirs::home_dir().unwrap());
        desk.clients.insert("fixture".into(), client);

        const SLOT: i64 = 9;
        const MASK: i64 = 1 << SLOT;

        desk.command(0, "bind", SLOT, "fixture").unwrap();

        // Even a covered slot needs its initial texture before it can be skipped.
        assert_eq!(desk.command(0, "pump", MASK, "").unwrap()["covered"], 0);

        let until = |desk: &mut Desktop, ready: fn(&mut Desktop) -> bool| {

            let start = Instant::now();

            while !ready(desk) {

                assert!(start.elapsed() < Duration::from_secs(5), "{:?}", desk.command(0, "info", -1, ""));

                std::thread::sleep(Duration::from_millis(4));

            }

        };

        until(&mut desk, |d| {

            let native = d.clients["fixture"].api.bgra;

            let Some(frame) = d.changed(SLOT) else {
                return false;
            };

            assert_eq!(frame.sequence, 1);
            assert_eq!(frame.pixels.len(), (frame.width * frame.height * 4) as usize);

            assert!(frame.damage.is_none());

            assert_eq!(frame.bgra, native);

            true

        });

        let first = desk.clients["fixture"].frames;
        let dropped = desk.clients["fixture"].dropped;

        desk.command(0, "focus", SLOT, "").unwrap();

        let reply = desk.command(0, "pump", MASK | 1, "").unwrap();

        assert_eq!(reply, json!({"covered":MASK, "count":1}));

        // Check both channels. Input already in flight must still arrive,
        // window events must reach the HUD, and no new pixels may escape.
        for button in [1, -1] {
            assert!(desk.pointer(SLOT, button, 160, 45, 0));
        }

        until(&mut desk, |d| {

            d.command(0, "pump", MASK, "").unwrap();

            assert!(d.changed(SLOT).is_none());

            d.command(0, "info", -1, "").unwrap()["monitors"][0]["title"] == "Clicked"

        });

        desk.command(0, "resize", SLOT, "518x350").unwrap();

        // Only the key pair should reach the entry, never a second copy via host text.
        assert!(!desk.text(SLOT, "a"));

        for down in [true, false] {
            assert!(desk.key(SLOT, 65, 0, down, 0, false));
        }

        until(&mut desk, |d| {

            d.command(0, "pump", MASK, "").unwrap();

            let info = d.command(0, "list", -1, "").unwrap();

            assert!(d.changed(SLOT).is_none());

            info["windows"][0]["title"] == "Text:a"

        });

        assert_eq!(desk.clients["fixture"].frames, first);
        assert_eq!(desk.active, Some(SLOT));

        for fallback in [-1, -2, 1 << LEGACY_COVERAGE_BITS, i64::MAX, 0] {

            desk.command(0, "pump", MASK, "").unwrap();

            assert_eq!(desk.command(0, "pump", fallback, "").unwrap()["covered"], 0);

            assert!(!desk.clients["fixture"].covered);

        }

        until(&mut desk, |d| d.changed(SLOT).is_some_and(|f| (f.width, f.height) == (518, 350)));

        assert_eq!(desk.clients["fixture"].dropped, dropped);

        // Minimize, resume, detach and rebind each have their own lifecycle.
        desk.command(0, "pump", MASK, "").unwrap();
        desk.command(0, "suspend", SLOT, "").unwrap();

        assert_eq!(desk.command(0, "pump", MASK, "").unwrap()["covered"], 0);

        assert!(desk.active.is_none() && desk.changed(SLOT).is_none());

        desk.command(0, "resume", SLOT, "").unwrap();

        assert_eq!(desk.command(0, "pump", MASK, "").unwrap()["covered"], 0);

        assert!(desk.changed(SLOT).is_some());

        desk.command(0, "release", SLOT, "").unwrap();

        assert_eq!(desk.command(0, "pump", MASK, "").unwrap()["count"], 1);

        // Rebind the same process above the range of either coverage mask.
        desk.command(0, "bind", 73, "fixture").unwrap();

        assert_eq!(desk.command(0, "pump", 0, "[73]").unwrap()["covered"], json!([]));

        assert!(desk.changed(73).is_some());

        assert_eq!(desk.command(0, "pump", 0, "[73]").unwrap()["covered"], json!([73]));

        assert!(desk.changed(73).is_none());

        assert_eq!(desk.command(0, "pump", 0, "[]").unwrap()["covered"], json!([]));

        // A stale slot must not forward a wheel event to a newly bound client.
        desk.command(0, "focus", 73, "").unwrap();

        assert!(!desk.scroll(SLOT, 160, 45, 0., 15., false));
        assert!(!desk.scroll(73, 160, 45, 0., f64::NAN, true));
        assert!(desk.scroll(73, 160, 45, 0., 15., false));

        until(&mut desk, |d| {

            // The rebound window is visible. Frame dispatch polls its Wayland connection.
            let _ = d.changed(73);
            let info = d.command(0, "list", -1, "").unwrap();

            info["windows"][0]["title"] == "Scrolled" && info["windows"][0]["minimized"] == true

        });

        desk.command(0, "close", 73, "").unwrap();
        until(&mut desk, |d| d.command(0, "pump", 0, "[73]").unwrap()["count"] == 0);

        assert_eq!(desk.command(0, "info", -1, "").unwrap()["monitors"][0]["state"], "closed");
    }

    #[test]
    #[ignore = "Requires NOOKEN_COMPOSITOR_LIBRARY, GTK 3 and dbus-run-session"]
    fn close_during_remap_and_expire_hidden_window() {
        let Some(mut client) = gtk_client("--tray-client", "desktop::tests::close_during_remap_and_expire_hidden_window") else {
            return;
        };

        let wait = |client: &mut Client, condition: fn(&Client) -> bool| {

            let start = Instant::now();

            loop {

                client.update();

                assert!(start.elapsed() < Duration::from_secs(4), "{:?}", client.info("tray-test"));

                if condition(client) {
                    break;
                }

                assert!(!client.closed, "{:?}", client.info("tray-test"));

                std::thread::sleep(Duration::from_millis(4));

            }

        };

        wait(&mut client, |c| c.frames > 0);

        let socket = PathBuf::from(OsStr::from_bytes(Client::label(&client.server, client.api.socket)));

        assert!(socket.exists());

        let mut desktop = Desktop::default();

        desktop.clients.insert("tray-test".into(), client);
        desktop.command(0, "bind", 0, "tray-test").unwrap();
        desktop.command(0, "focus", 0, "").unwrap();

        assert!(desktop.key(0, 16, 0, true, 0, false));

        desktop.command(0, "close", 0, "").unwrap();
        wait(desktop.client(0).unwrap(), |c| c.unmapped_at.is_some());

        // Releasing Shift during the gap must not leave a stuck modifier.
        assert!(desktop.key(0, 16, 0, false, 0, false));

        // The close during the gap must reach the next mapped window once.
        desktop.command(0, "close", 0, "").unwrap();

        let client = desktop.client(0).unwrap();

        wait(client, |c| {
            Client::label(&c.server, c.api.title) == b"Remapped" && c.unmapped_at.is_none()
        });

        wait(client, |c| c.unmapped_at.is_some());

        assert!(client.app().child.borrow_mut().as_mut().unwrap().try_wait().unwrap().is_none());

        wait(client, |c| c.closed);

        assert_eq!(client.info("tray-test")["state"], "closed");

        // The UI can keep a closed status until rebind, but not an idle display.
        assert!(!socket.exists());
    }

    #[test]
    fn launch_allowlist() {
        assert_eq!(application("calculator").unwrap().0, "galculator");
        assert_eq!(application("t3").unwrap().0, "nooken-t3");
        // T3 keeps its sign-in only when Electron uses the system keyring.
        assert_eq!(application("t3").unwrap().1, ["--password-store=gnome-libsecret"]);
        assert_eq!(application("firefox").unwrap().0, "nooken-firefox");

        assert!(Launch::parse("terminal").unwrap().uses_terminal());
        assert!(Launch::parse("opencode").unwrap().terminal_command());

        assert!(application("codex --help").is_err());
        assert!(application("/bin/sh").is_err());
    }
}

#[cfg(test)]
#[path = "desktop/launch_tests.rs"]
mod launch_tests;
#[cfg(all(test, feature = "godot"))]
#[path = "desktop/link_tests.rs"]
mod link_tests;
