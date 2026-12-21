//! Files launchers and file chooser requests for Puffin Bay and hosted apps.
//! Bounded, nonblocking pipes keep desktop dialogs off the rendering thread.
use super::{Api, Client, Desktop, GONE, Launch, display_environment};
use rustix::fs::{Access, AtFlags, CWD, accessat};
use serde_json::{Value, json};

use std::{
    ffi::{OsStr, OsString},
    io::{self, Read, Write},
    net::Shutdown,
    os::{
        fd::OwnedFd,
        unix::{ffi::OsStrExt, net::UnixStream},
    },
    path::{Path, PathBuf},
    process::{Child, Command, Stdio},
    rc::Rc,
    time::{Duration, Instant},
};

pub(super) const PICKER_SLOT: i64 = -2;
const REQUEST: usize = 64 * 1024;
const RESULT: usize = 1024 * 1024;
const DBUS: &str = "/usr/bin/dbus-run-session";
const DBUS_DAEMON: &str = "/usr/bin/dbus-daemon";
const PYTHON: &str = "/usr/bin/python3";
const HOST_SESSION_CONFIG: &str = "/usr/share/dbus-1/session.conf";
// On a private bus, activating the host Secret Service starts a second
// gnome-keyring-daemon that waits on the first and never claims the name.
// libsecret callers then block for 25 seconds or more. Failing activation at
// once lets apps fall back to their own storage straight away.
const SECRET_SERVICES: [&str; 5] = [
    "org.freedesktop.secrets",
    "org.freedesktop.impl.portal.Secret",
    "org.gnome.keyring",
    "org.gnome.keyring.PrivatePrompter",
    "org.gnome.keyring.SystemPrompter",
];
const NO_FILES: &str = "Install GNOME Files 47 or later to choose files.";
const PIPE_ERROR: &str = "Lost contact with the file chooser.";
const BAD_REQUEST: &str = "Invalid file chooser request.";
const STALE: &str = "The browser no longer needs this selection.";

pub(super) fn runnable(path: &Path) -> bool {
    path.is_file() && accessat(CWD, path, Access::EXEC_OK, AtFlags::EACCESS).is_ok()
}

pub(super) fn executable(home: &Path) -> Option<PathBuf> {
    if std::env::var("PUFFIN_DISABLE_NAUTILUS").as_deref() == Ok("1") {
        return None;
    }

    let managed = home.join(".local/bin/puffin-nautilus");

    if runnable(&managed) {
        // A broken managed install must never use the host bus configuration.
        return managed_config(&managed).is_ok().then_some(managed);
    }

    let system = PathBuf::from("/usr/bin/nautilus");

    runnable(&system).then_some(system)
}

fn managed_config(binary: &Path) -> Result<PathBuf, String> {
    let config = binary.canonicalize().map_err(|_| NO_FILES)?.with_file_name("session.conf");

    if !config.is_file() || accessat(CWD, &config, Access::READ_OK, AtFlags::EACCESS).is_err() {
        return Err("Repair the GNOME Files runtime to restore its private session.".into());
    }

    Ok(config)
}

pub(super) fn available(home: &Path) -> bool {
    executable(home).is_some() && app_portal_available()
}

pub(super) fn app_portal_available() -> bool {
    // Hosted apps use their private bus. Puffin Bay forwards their chooser
    // requests after checking which app owns the active window.
    runnable(Path::new(DBUS_DAEMON)) && runnable(Path::new(PYTHON))
}

fn clear_bus_environment(cmd: &mut Command) {
    for key in [
        "DBUS_SESSION_BUS_ADDRESS",
        "DBUS_STARTER_ADDRESS",
        "DBUS_STARTER_BUS_TYPE",
        "G_DBUS_DEBUG",
    ] {
        cmd.env_remove(key);
    }
}

fn bus_config(binary: &Path) -> Result<Option<OsString>, String> {
    if binary.file_name().is_some_and(|name| name == "puffin-nautilus") {

        // The versioned runtime intentionally excludes host D-Bus activation.
        // Never silently fall back to the system configuration for this build.
        let mut opt = OsString::from("--config-file=");

        opt.push(managed_config(binary)?);
        return Ok(Some(opt));

    }

    Ok(None)
}

/// The `--config-file=` option for an app's private session bus: the host's
/// session configuration with the Secret Service names made to fail at once.
/// Returns `None` (plain `--session`) when the runtime directory or the host
/// configuration is unavailable.
pub(super) fn session_config() -> Option<OsString> {
    let runtime = std::env::var_os("XDG_RUNTIME_DIR")
        .map(PathBuf::from)
        .filter(|dir| dir.is_absolute() && dir.is_dir())?;
    let host = Path::new(HOST_SESSION_CONFIG);

    if !host.is_file() {
        return None;
    }

    write_session_config(&runtime.join("puffin-bay-bus"), host).ok()
}

fn write_session_config(dir: &Path, host: &Path) -> io::Result<OsString> {
    use std::os::unix::fs::DirBuilderExt;

    let services = dir.join("services");

    std::fs::DirBuilder::new().recursive(true).mode(0o700).create(&services)?;

    for name in SECRET_SERVICES {
        replace_file(
            &services.join(format!("{name}.service")),
            &format!("[D-BUS Service]\nName={name}\nExec=/usr/bin/false\n"),
        )?;
    }

    // dbus-daemon prefers the first directory that defines a name, so these
    // stubs override the host's activation files for the same names.
    let config = dir.join("session.conf");
    let xml = format!(
        concat!(
            "<!DOCTYPE busconfig PUBLIC \"-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN\"\n",
            " \"http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd\">\n",
            "<busconfig>\n",
            "  <servicedir>{}</servicedir>\n",
            "  <include>{}</include>\n",
            "</busconfig>\n"
        ),
        xml_text(&services),
        xml_text(host)
    );

    replace_file(&config, &xml)?;

    let mut option = OsString::from("--config-file=");

    option.push(&config);
    Ok(option)
}

fn xml_text(path: &Path) -> String {
    path.to_string_lossy()
        .replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
}

fn replace_file(path: &Path, contents: &str) -> io::Result<()> {
    if std::fs::read(path).is_ok_and(|old| old == contents.as_bytes()) {
        return Ok(());
    }

    // Another launch may read the file while this one writes it.
    let partial = path.with_extension(format!("partial-{}", std::process::id()));

    std::fs::write(&partial, contents)?;
    std::fs::rename(&partial, path)
}

pub(super) fn private_bus(binary: &Path) -> Result<Command, String> {
    if !runnable(Path::new(DBUS)) {
        return Err("Install dbus-run-session to open Linux apps.".into());
    }

    let mut cmd = Command::new(DBUS);

    clear_bus_environment(&mut cmd);

    if let Some(config) = bus_config(binary)?.or_else(session_config) {
        cmd.arg(config);
    }

    cmd.stderr(Stdio::null()).arg("--").arg(binary);
    Ok(cmd)
}

pub(super) fn app_command(binary: &Path) -> Result<Command, String> {
    let config = bus_config(binary)?
        .or_else(session_config)
        .unwrap_or_else(|| OsString::from("--session"));
    let mut cmd = Command::new(PYTHON);

    clear_bus_environment(&mut cmd);
    cmd.env_remove("PUFFIN_APP_INSTALLED").stderr(Stdio::null());
    cmd.args([
        "-I",
        "-B",
        "-c",
        concat!(
            include_str!("../../scripts/desktop/portal/appearance.py"),
            "\n",
            include_str!("../../scripts/desktop/portal/screencast.py"),
            "\n",
            include_str!("../../scripts/desktop/portal/chrome_tabs.py"),
            "\n",
            include_str!("../../scripts/desktop/portal/app_portal.py")
        ),
        "--private-bus",
    ])
    .arg(config)
    .arg(binary);
    Ok(cmd)
}

pub(super) fn environment(command: &mut Command) {
    command
        .env("GTK_USE_PORTAL", "0")
        .env("GDK_BACKEND", "wayland")
        .env("GSK_RENDERER", "cairo")
        .env("NO_AT_BRIDGE", "1")
        .env("GTK_A11Y", "none")
        .env("GSETTINGS_BACKEND", "keyfile")
        .env_remove("NAUTILUS_PERSIST")
        .env_remove("GDK_DEBUG")
        .env_remove("PUFFIN_COMPOSITOR_LIBRARY")
        .env_remove("PUFFIN_SERVE");
}

pub(super) struct Pipe {
    input: Option<UnixStream>,
    output: UnixStream,
    pending: Vec<u8>,
    sent: usize,
    received: Vec<u8>,
}

impl Pipe {
    // Keep stdin EOF independent of stdout. Unlike a ChildStdin pipe, Rust's
    // UnixStream uses MSG_NOSIGNAL if a helper dies during a write. Godot
    // owns the process signal handlers, so we cannot assume SIGPIPE is ignored.
    fn channel() -> io::Result<(Self, UnixStream, UnixStream)> {
        let (input, child_in) = UnixStream::pair()?;
        let (output, child_out) = UnixStream::pair()?;

        input.set_nonblocking(true)?;
        output.set_nonblocking(true)?;

        Ok((
            Self {
                input: Some(input),
                output,
                pending: vec![],
                sent: 0,
                received: vec![],
            },
            child_in,
            child_out,
        ))
    }

    pub(super) fn attach(command: &mut Command) -> Result<Self, String> {
        let (pipe, child_in, child_out) = Self::channel().map_err(|_| PIPE_ERROR)?;

        command
            .stdin(Stdio::from(OwnedFd::from(child_in)))
            .stdout(Stdio::from(OwnedFd::from(child_out)));
        Ok(pipe)
    }

    pub(super) fn ready_to_send(&self) -> bool {
        self.input.is_some() && self.pending.is_empty()
    }

    pub(super) fn queue(&mut self, value: &Value) -> Result<(), String> {
        let line = serde_json::to_vec(value).map_err(|_| PIPE_ERROR)?;

        if line.len() >= RESULT || self.pending.len() + line.len() >= 2 * RESULT || self.input.is_none() {
            return Err(PIPE_ERROR.into());
        }

        self.pending.extend(line);
        self.pending.push(b'\n');
        self.flush()
    }

    fn flush(&mut self) -> Result<(), String> {
        if self.pending.is_empty() {
            return Ok(());
        }

        match self.input.as_mut().ok_or(PIPE_ERROR)?.write(&self.pending[self.sent..]) {
            Ok(0) => return Err(PIPE_ERROR.into()),
            Ok(n) => self.sent += n,

            Err(e) if matches!(e.kind(), io::ErrorKind::Interrupted | io::ErrorKind::WouldBlock) => {
                return Ok(());
            }

            Err(_) => return Err(PIPE_ERROR.into()),
        }

        if self.sent == self.pending.len() {

            self.pending.clear();
            self.sent = 0;

        }

        Ok(())
    }

    fn read(&mut self, once: bool) -> Result<Option<Value>, String> {
        self.flush()?;

        if once && self.pending.is_empty() {
            self.input.take(); // EOF completes the one-shot helper's JSON request.
        }

        let limit = if once { RESULT } else { REQUEST };

        // One read per tick. Preserve partial UTF-8 and coalesced JSON lines.
        if !self.received.contains(&b'\n') {

            let mut chunk = [0u8; 16384];

            match self.output.read(&mut chunk) {
                Ok(0) => return Err(PIPE_ERROR.into()),
                Ok(n) => self.received.extend_from_slice(&chunk[..n]),

                Err(e) if matches!(e.kind(), io::ErrorKind::Interrupted | io::ErrorKind::WouldBlock) => {
                    return Ok(None);
                }

                Err(_) => return Err(PIPE_ERROR.into()),
            }

        }

        let Some(end) = self.received.iter().position(|b| *b == b'\n') else {
            return if self.received.len() >= limit {
                Err(PIPE_ERROR.into())
            } else {
                Ok(None)
            };
        };

        if end >= limit {
            return Err(PIPE_ERROR.into());
        }

        let event = serde_json::from_slice(&self.received[..end]).map_err(|_| PIPE_ERROR)?;

        self.received.drain(..=end);
        Ok(Some(event))
    }
}

fn local(path: &str) -> bool {
    Path::new(path).is_absolute() && !path.contains('\0')
}

fn valid(request: &Value) -> bool {
    matches!(request["mode"].as_str(), Some("open" | "multiple" | "folder" | "save"))
        && request["title"].as_str().is_some_and(|s| !s.contains('\0'))
        && request["folder"].as_str().is_some_and(local)
        && request["name"]
            .as_str()
            .is_some_and(|s| !s.contains(['/', '\0']) && !matches!(s, "." | ".."))
        && request["filters"].as_array().is_some_and(|v| v.iter().all(Value::is_string))
}

fn selection(reply: &Value, multiple: bool) -> Result<Value, String> {
    match reply["status"].as_str() {
        Some("ok")
            if reply["paths"].as_array().is_some_and(|paths| {
                !paths.is_empty() && (multiple || paths.len() == 1) && paths.iter().all(|p| p.as_str().is_some_and(local))
            }) =>
        {

            let mut result = json!({"status":"ok","paths":reply["paths"]});

            if let Some(index) = reply["current_filter"].as_u64() {
                result["current_filter"] = json!(index);
            }

            Ok(result)

        }

        Some("cancelled") => Ok(json!({"status":"cancelled"})),
        Some("error") => Ok(json!({"status":"error","error":"The system file picker couldn’t complete this request."})),
        _ => Err("Choose a local file or folder.".into()),
    }
}

pub(super) struct Picker {
    pipe: Pipe,
    pub(super) client: Client,
    pub(super) focused: bool,
    child: Option<Child>,
    runtime: Option<tempfile::TempDir>,
    dismiss_until: Option<Instant>,
    multiple: bool,
}

impl Picker {
    fn start(api: Rc<Api>, request: &Value) -> Result<Self, String> {
        if !valid(request) {
            return Err(BAD_REQUEST.into());
        }

        let dimension = |key: &str| {
            request[key]
                .as_i64()
                .filter(|n| (64..=4096).contains(n))
                .map(|n| n as i32)
                .ok_or(BAD_REQUEST)
        };

        let (w, h) = (dimension("width")?, dimension("height")?);
        let client = Client::display(api, Launch::with_kind("file-picker"), "File picker", w, h)?;
        let socket = Client::label(&client.server, client.api.socket);
        let parent = Path::new(OsStr::from_bytes(socket))
            .parent()
            .filter(|path| path.is_absolute())
            .and_then(Path::parent)
            .ok_or(PIPE_ERROR)?;
        // Desktop services on this bus can create their usual runtime
        // sockets and mounts without colliding with the host session.
        let bus = session_config().unwrap_or_else(|| OsString::from("--session"));
        let runtime = tempfile::Builder::new()
            .prefix("puffin-picker-")
            .tempdir_in(parent)
            .map_err(|_| PIPE_ERROR)?;
        let mut cmd = Command::new(PYTHON);

        cmd.args(["-I", "-B", "-c", include_str!("../../scripts/desktop/portal/system_picker.py")])
            .env("XDG_RUNTIME_DIR", runtime.path())
            .env("PUFFIN_BUS_CONFIG", bus)
            .env("GTK_CSD", "0")
            .env("GSK_RENDERER", "cairo")
            .env("DBUS_SESSION_BUS_ADDRESS", "disabled:")
            .env_remove("DBUS_STARTER_ADDRESS")
            .env_remove("DBUS_STARTER_BUS_TYPE")
            .env_remove("G_DBUS_DEBUG")
            .stderr(Stdio::null());
        display_environment(&mut cmd, socket, None, false);

        let pipe = Pipe::attach(&mut cmd)?;
        let child = cmd.spawn().map_err(|_| PIPE_ERROR)?;

        let mut dialog = Self {
            pipe,
            client,
            focused: false,
            child: Some(child),
            runtime: Some(runtime),
            dismiss_until: None,
            multiple: request["mode"] == "multiple",
        };

        dialog.pipe.queue(request)?;
        Ok(dialog)
    }

    fn dismiss(&mut self) {
        if self.dismiss_until.is_some() {
            return;
        }

        self.focused = false;
        self.client.focus(false);
        // The helper observes the closed result pipe and closes its portal
        // request while the private Wayland connection is still alive.
        self.pipe.input.take();

        let _ = self.pipe.output.shutdown(Shutdown::Both);

        self.dismiss_until = Some(Instant::now() + Duration::from_secs(2));
    }
}

impl Drop for Picker {
    fn drop(&mut self) {
        if let Some(mut child) = self.child.take()
            && child.try_wait().ok().flatten().is_none()
        {

            // Closing the pipe tells the helper to dismiss the dialog. Reap
            // it off the game thread before removing its runtime directory.
            let runtime = self.runtime.take();

            let _ = std::thread::Builder::new().name("File picker exit".into()).spawn(move || {

                let _ = child.wait();

                drop(runtime);

            });

        }
    }
}

pub(super) struct Prompt {
    application: std::rc::Weak<super::windows::Application>,
    token: String,
    slot: i64,
    id: u64,
    multiple: bool,
    cast_types: u64,
    mappings: super::share::Mappings,
    started: Instant,
    revoked: bool,
}

impl Prompt {
    fn cancelled(&self) -> Value {
        let mut event = json!({"slot":self.slot,"token":self.token,"id":self.id,"cancelled":true});

        if self.cast_types != 0 {
            event["mode"] = json!("screencast");
        }

        event
    }
}

/// A command scoped to the standalone file picker.
#[derive(Clone, Copy)]
pub(super) enum PickerCommand<'argument> {
    /// Opens a new dialog using the serialized picker request.
    Start(&'argument str),
    /// Resizes the dialog hosted on the reserved picker slot.
    Resize(&'argument str),
    /// Releases the current picker immediately.
    Cancel,
    /// Requests a normal close and waits for the helper to exit.
    Dismiss,
    /// Reads the current selection or reports that the dialog is pending.
    PollResult,
    /// Sets whether the dialog receives input.
    SetFocus(bool),
}

impl Desktop {
    /// Opens a dialog after confirming there is no existing picker and validating its request.
    ///
    /// # Errors
    ///
    /// An existing picker must finish first. The request or the compositor and picker helper may be unavailable.
    fn start_file_picker(&mut self, argument: &str) -> Result<Value, String> {
        if self.picker.is_some() {
            return Err("Finish choosing a file first.".into());
        }

        if argument.len() > REQUEST + 1024 {
            return Err(BAD_REQUEST.into());
        }

        let request = serde_json::from_str(argument).map_err(|_| BAD_REQUEST)?;
        let dialog = Picker::start(Api::load_shared(&mut self.api)?, &request)?;

        self.blur();
        self.picker = Some(dialog);
        Ok(json!({"status":"pending","slot":PICKER_SLOT}))
    }

    /// Dispatches a picker operation and returns the status expected by the frontend.
    ///
    /// # Errors
    ///
    /// The dialog can fail to open or resize, or a completed dialog can report an invalid or unavailable selection.
    pub(super) fn file_picker(&mut self, command: PickerCommand<'_>) -> Result<Value, String> {
        match command {
            PickerCommand::Start(argument) => return self.start_file_picker(argument),
            PickerCommand::Resize(argument) => return self.client(PICKER_SLOT).ok_or(GONE)?.resize(argument),

            PickerCommand::Cancel => {

                self.picker = None;
                return Ok(json!({"status":"cancelled"}));

            }

            PickerCommand::Dismiss | PickerCommand::PollResult | PickerCommand::SetFocus(_) => {}
        }

        let Some(dialog) = self.picker.as_mut() else {
            return Ok(json!({"status":"cancelled"}));
        };

        if matches!(command, PickerCommand::Dismiss) {
            dialog.dismiss();
        }

        if let Some(until) = dialog.dismiss_until {

            let running = dialog.child.as_mut().is_some_and(|child| matches!(child.try_wait(), Ok(None)));

            if running && Instant::now() < until {
                return Ok(json!({"status":"dismissing"}));
            }

            self.picker = None;
            return Ok(json!({"status":"cancelled"}));

        }

        if let PickerCommand::SetFocus(focused) = command {

            dialog.focused = focused && dialog.client.has_window();
            dialog.client.focus(dialog.focused);
            return Ok(json!({"focused":dialog.focused}));

        }

        let result = dialog.pipe.read(true);

        if matches!(result, Ok(None)) && !dialog.client.closed && !dialog.client.minimized {
            return Ok(json!({"status":"pending","resizable":
                dialog.client.window_flags() & super::windows::FIXED == 0}));
        }

        let response = result.and_then(|reply| {

            let Some(reply) = reply else {
                return Ok(json!({"status":"cancelled"}));
            };

            if reply["status"] == "error"
                && let Some(error) = reply["error"].as_str()
            {
                return Err(error.into());
            }

            selection(&reply, dialog.multiple)

        });

        self.picker = None;
        response
    }

    fn prompt_valid(&self, prompt: &Prompt) -> bool {
        !prompt.revoked
            && self.slots.get(&prompt.slot) == Some(&prompt.token)
            && self.active.is_none_or(|slot| slot == prompt.slot)
            && self
                .clients
                .get(&prompt.token)
                .is_some_and(|c| c.has_window() && c.app().portal.borrow().is_some() && !c.suspended && !c.covered && !c.minimized)
            && prompt.started.elapsed() < Duration::from_secs(1800)
    }

    pub(super) fn revoke_portal(&mut self, slot: i64) {
        // A release and rebind can happen in a single frame. A matching slot
        // number after that transition is not consent to a previous dialog.
        if let Some(prompt) = &mut self.prompt
            && prompt.slot == slot
        {
            prompt.revoked = true;
        }
    }

    pub(super) fn portal_reply(&mut self, slot: i64, argument: &str) -> Result<Value, String> {
        if argument.len() > RESULT {
            return Err(BAD_REQUEST.into());
        }

        let value: Value = serde_json::from_str(argument).map_err(|_| BAD_REQUEST)?;
        let prompt = self.prompt.as_ref().ok_or(STALE)?;

        if prompt.slot != slot
            || value["token"] != prompt.token
            || value["id"].as_f64() != Some(prompt.id as f64)
            || !self.prompt_valid(prompt)
        {
            return Err(STALE.into());
        }

        let mut share = None;

        let mut response = if prompt.cast_types == 0 {
            selection(&value, prompt.multiple)?
        } else if value["status"] == "cancelled" {
            json!({"status":"cancelled"})
        } else {

            let (capture, message) = self.start_share(slot, &prompt.token, prompt.id, prompt.cast_types, &value, &prompt.mappings)?;

            share = Some(capture);
            message

        };

        response["id"] = json!(prompt.id);
        self.clients
            .get_mut(&prompt.token)
            .unwrap()
            .app()
            .portal
            .borrow_mut()
            .as_mut()
            .unwrap()
            .queue(&response)?;

        if share.is_some() {

            self.handoff = None;
            self.share = share;

        }

        self.prompt = None;
        Ok(json!({"sent":true}))
    }

    pub(super) fn portal_event(&mut self) -> Option<Value> {
        if self.handoff.as_ref().is_some_and(|h| Instant::now() >= h.expires) {
            self.handoff = None;
        }

        let mut event = None;
        // One settings/file pipe per application. Resolve it to the active
        // sibling only, even if the original top-level was closed.
        let focused = self.active.and_then(|s| self.slots.get(&s));
        let preferred = self.prompt.as_ref().map(|p| &p.token).or(focused);
        let mut seen = std::collections::BTreeSet::new();
        let foreground = preferred.and_then(|token| self.clients.get_key_value(token));

        for (token, client) in foreground.into_iter().chain(&self.clients) {

            let Some(app) = &client.application else {
                continue;
            };

            if !seen.insert(Rc::as_ptr(app)) {
                continue;
            }

            let mut pipe = app.portal.borrow_mut();

            let Some(channel) = &mut *pipe else {
                continue;
            };

            let value = match channel.read(false) {
                Ok(None) => continue,

                Err(_) => {

                    *pipe = None;
                    #[cfg(feature = "godot")]
                    app.audio.update(&Value::Null);
                    continue;

                }

                Ok(Some(v)) => v,
            };

            #[cfg(feature = "godot")]
            if let Some(player) = value.get("player") {

                app.audio.update(player);
                continue;

            }

            #[cfg(feature = "godot")]
            if let Some(address) = value["tray_bus"].as_str() {

                crate::system::status_tray::app_bus(token, address);
                continue;

            }

            let Some(id) = value["id"].as_u64() else {
                continue;
            };

            if value["cancelled"] == true {

                if self
                    .share
                    .as_ref()
                    .is_some_and(|s| s.id == id && s.application.ptr_eq(&Rc::downgrade(app)))
                {

                    let share = self.share.take().unwrap();

                    self.handoff = (value["handoff"] == true).then(|| share.handoff());
                    return Some(share.cancelled());

                }

                if self.prompt.as_ref().is_some_and(|p| p.token == *token && p.id == id) {

                    let p = self.prompt.take().unwrap();

                    return Some(p.cancelled());

                }

                continue;

            }

            let origin = self.active.filter(|s| self.slots.get(s) == Some(token));

            let cast_types = if value["mode"] == "screencast" {
                value["types"].as_u64().filter(|n| (1..=3).contains(n)).unwrap_or(0)
            } else {
                0
            };

            if let Some(previous) = value["restore_id"].as_u64() {

                if self.prompt.is_none()
                    && self.picker.is_none()
                    && let Some(grant) = self.handoff.take()
                    && grant.id == previous
                    && grant.token == *token
                    && grant.application.ptr_eq(&Rc::downgrade(app))
                    && self.slots.get(&grant.slot) == Some(token)
                    && client.has_window()
                    && !client.suspended
                    && let Ok((share, mut message)) = self.start_share(grant.slot, token, id, cast_types, &grant.selection, &grant.mappings)
                {

                    message["id"] = json!(id);

                    if channel.queue(&message).is_ok() {

                        self.share = Some(share);

                        let mut update = grant.selection;

                        update["mode"] = json!("screencast");
                        update["restored"] = json!(true);
                        update["token"] = json!(token);
                        update["slot"] = json!(grant.slot);
                        update["id"] = json!(id);
                        return Some(update);

                    }

                }

                let _ = channel.queue(&json!({"id":id,"status":"cancelled"}));

                continue;

            }

            if let Some(slot) = origin
                && self.prompt.is_none()
                && self.picker.is_none()
                && !client.closed
                && !client.suspended
                && !client.minimized
                && !client.covered
                && client.mapped
                && client.unmapped_at.is_none()
                && (valid(&value) || (cast_types != 0 && self.share.is_none()))
            {

                self.prompt = Some(Prompt {
                    application: Rc::downgrade(app),
                    slot,
                    token: token.clone(),
                    id,
                    multiple: value["mode"] == "multiple",
                    cast_types,
                    mappings: if cast_types == 0 {
                        Default::default()
                    } else {
                        self.share_mappings()
                    },
                    started: Instant::now(),
                    revoked: false,
                });

                let mut request = value;

                if cast_types != 0 {
                    request = json!({"id":id,"mode":"screencast","types":cast_types});
                }

                request["slot"] = json!(slot);
                request["token"] = json!(token);
                event = Some(request);
                break;

            } else {

                let _ = channel.queue(&json!({"id":id,"status":"cancelled"}));

            }

        }

        if self.prompt.as_ref().is_some_and(|p| !self.prompt_valid(p)) {

            let p = self.prompt.take().unwrap();

            // Its requesting window may already be gone while another
            // top-level keeps the same private portal alive.
            if let Some(app) = p.application.upgrade()
                && let Some(pipe) = &mut *app.portal.borrow_mut()
            {

                let _ = pipe.queue(&json!({"id":p.id,"status":"cancelled"}));

            }

            return Some(p.cancelled());

        }

        event.or_else(|| self.tick_share())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{fs, os::unix::fs::symlink};

    fn pair() -> (Pipe, UnixStream, UnixStream) {
        let (pipe, rx, tx) = Pipe::channel().unwrap();

        rx.set_read_timeout(Some(Duration::from_secs(1))).unwrap();
        (pipe, tx, rx)
    }

    #[test]
    fn disconnected_helper_returns_an_error() {
        let (mut pipe, tx, rx) = pair();

        drop(rx);

        assert!(pipe.queue(&json!({"mode":"save"})).is_err());

        drop(tx);

        assert!(pipe.read(false).is_err());
    }

    #[test]
    fn large_reply_resumes_after_backpressure() {
        let (mut pipe, _tx, mut rx) = pair();
        let value = json!("x".repeat(900_000));

        pipe.queue(&value).unwrap();

        let mut bytes = Vec::new();
        let mut chunk = [0; 16384];

        for _ in 0..128 {

            let n = rx.read(&mut chunk).unwrap();

            bytes.extend_from_slice(&chunk[..n]);

            if bytes.last() == Some(&b'\n') {
                break;
            }

            pipe.flush().unwrap();

        }

        assert!(pipe.pending.is_empty());

        assert_eq!(serde_json::from_slice::<Value>(&bytes).unwrap(), value);
    }

    #[test]
    fn managed_runtime_requires_its_own_bus_config() {
        let tmp = tempfile::tempdir().unwrap();
        let release = tmp.path().join("Files version");

        fs::create_dir(&release).unwrap();
        fs::write(release.join("nautilus"), "").unwrap();

        let bin = tmp.path().join("puffin-nautilus");

        symlink(release.join("nautilus"), &bin).unwrap();

        assert!(private_bus(&bin).is_err());

        let config = release.join("session.conf");

        fs::write(&config, "").unwrap();

        let cmd = private_bus(&bin).unwrap();
        let option = format!("--config-file={}", config.display());

        assert_eq!(
            cmd.get_args().collect::<Vec<_>>(),
            [OsStr::new(&option), OsStr::new("--"), bin.as_os_str()]
        );

        let cmd = private_bus(Path::new("/usr/bin/nautilus")).unwrap();
        let args = cmd.get_args().collect::<Vec<_>>();

        // The host binary gets the shared private-bus config when available.
        assert_eq!(args[args.len() - 2..], ["--", "/usr/bin/nautilus"]);
        assert!(args.len() == 2 || args[0].to_string_lossy().starts_with("--config-file=/"));
    }

    #[test]
    fn session_config_stubs_secret_services_before_host_config() {
        let tmp = tempfile::tempdir().unwrap();
        let host = tmp.path().join("host & <session>.conf");
        let dir = tmp.path().join("bus");

        fs::write(&host, "").unwrap();

        let option = write_session_config(&dir, &host).unwrap();
        let config = dir.join("session.conf");

        assert_eq!(option, OsString::from(format!("--config-file={}", config.display())));

        let xml = fs::read_to_string(&config).unwrap();
        let services = xml.find("<servicedir>").unwrap();
        let include = xml.find("<include>").unwrap();

        assert!(services < include, "stubs must take precedence over host services");
        assert!(xml.contains("host &amp; &lt;session&gt;.conf"));

        for name in SECRET_SERVICES {
            let stub = fs::read_to_string(dir.join(format!("services/{name}.service"))).unwrap();

            assert_eq!(stub, format!("[D-BUS Service]\nName={name}\nExec=/usr/bin/false\n"));
        }

        // Rewriting is idempotent and leaves no partial files behind.
        assert_eq!(write_session_config(&dir, &host).unwrap(), option);
        assert_eq!(fs::read_dir(dir.join("services")).unwrap().count(), SECRET_SERVICES.len());
    }

    #[test]
    #[ignore = "Requires dbus-run-session, gdbus and the host /usr/share/dbus-1/session.conf"]
    fn secret_service_fails_fast_on_private_bus() {
        let tmp = tempfile::tempdir().unwrap();
        let option = write_session_config(tmp.path(), Path::new(HOST_SESSION_CONFIG)).unwrap();

        for name in SECRET_SERVICES {
            let start = Instant::now();
            let output = Command::new(DBUS)
                .arg(&option)
                .args(["--", "gdbus", "call", "--session", "--timeout", "30", "--dest", name])
                .args(["--object-path", "/", "--method", "org.freedesktop.DBus.Peer.Ping"])
                .stderr(Stdio::piped())
                .output()
                .unwrap();
            let elapsed = start.elapsed();

            assert!(!output.status.success(), "{name} unexpectedly answered");
            assert!(elapsed < Duration::from_secs(1), "{name} took {elapsed:?}");
        }
    }

    #[test]
    fn split_lines_limits_and_one_shot_eof() {
        let (mut pipe, mut tx, mut rx) = pair();

        assert_eq!(pipe.read(false).unwrap(), None);

        tx.write_all(b"{\"id\":").unwrap();

        assert_eq!(pipe.read(false).unwrap(), None);

        tx.write_all(b"1}\n{\"id\":2}\n").unwrap();

        assert_eq!(pipe.read(false).unwrap(), Some(json!({"id":1})));
        assert_eq!(pipe.read(false).unwrap(), Some(json!({"id":2})));

        assert!(pipe.queue(&json!("a".repeat(RESULT))).is_err());

        pipe.queue(&json!({"mode":"save"})).unwrap();

        assert_eq!(pipe.read(true).unwrap(), None);

        let mut line = String::new();

        rx.read_to_string(&mut line).unwrap();

        assert_eq!(line, "{\"mode\":\"save\"}\n");

        pipe.received.resize(REQUEST - 1, b'a');
        tx.write_all(b"s").unwrap();

        assert!(pipe.read(false).is_err());
    }

    #[test]
    fn accept_local_paths_only_and_hide_helper_diagnostics() {
        let mut request = json!({"title":"Pick","mode":"save","folder":"/tmp/a","name":"雪.zip","filters":["*.zip ; ZIP"]});

        assert!(valid(&request));

        request["name"] = json!("../other");

        assert!(!valid(&request));

        let one = json!({"status":"ok","paths":["/tmp/Blue #1 雪"]});

        assert_eq!(selection(&one, false).unwrap(), one);

        for paths in [
            json!([]),
            json!(["file:///tmp/other"]),
            json!(["/a", "relative"]),
            json!(["/a\u{0}b"]),
            json!([1]),
        ] {
            assert!(selection(&json!({"status":"ok","paths":paths}), true).is_err());
        }

        let two = json!({"status":"ok","paths":["/a","/b"]});

        assert!(selection(&two, false).is_err());

        assert_eq!(selection(&two, true).unwrap(), two);

        assert!(
            !selection(&json!({"status":"error","error":"private"}), false)
                .unwrap()
                .to_string()
                .contains("private")
        );
    }

    #[test]
    #[ignore = "Requires PUFFIN_COMPOSITOR_LIBRARY and XDG_RUNTIME_DIR. No GUI clients launched."]
    fn browser_prompt_requires_foreground_and_original_binding() {
        let (channel, mut tx, mut rx) = pair();
        let api = Rc::new(Api::load().unwrap());
        let mut client = Client::display(api, Launch::parse("chrome").unwrap(), "Browser", 640, 480).unwrap();

        client.mapped = true;
        *client.app().portal.borrow_mut() = Some(channel);

        let mut desktop = Desktop::default();

        desktop.clients.insert("browser".into(), client);
        desktop.slots.insert(3, "browser".into());

        let mut send = |id| {
            writeln!(
                tx,
                "{}",
                json!({"id":id,"mode":"open","folder":"/tmp","name":"","title":"File","filters":[]})
            )
            .unwrap()
        };

        let mut read = || {

            let mut bytes = [0; 512];
            let n = rx.read(&mut bytes).unwrap();

            serde_json::from_slice::<Value>(&bytes[..n]).unwrap()

        };

        send(1);

        assert!(desktop.portal_event().is_none());

        assert_eq!(read(), json!({"id":1,"status":"cancelled"}));

        desktop.active = Some(3);
        send(2);

        assert!(desktop.command(0, "pump", -1, "").unwrap().get("portal").is_none());

        let event = desktop.command(0, "pump", 0, "").unwrap();

        assert_eq!(event["portal"]["token"], "browser");
        assert_eq!(event["portal"]["slot"], 3);

        assert!(desktop.portal_event().is_none());

        desktop.blur();

        let mut response = json!({"id":2.0,"token":"old","status":"ok","paths":["/tmp/Chosen"]});

        assert!(desktop.portal_reply(3, &response.to_string()).is_err());

        response["token"] = json!("browser");

        assert!(desktop.portal_reply(3, &response.to_string()).is_ok());

        assert_eq!(read(), json!({"id":2,"status":"ok","paths":["/tmp/Chosen"]}));

        assert!(desktop.portal_reply(3, &response.to_string()).is_err());

        desktop.active = Some(3);
        send(3);

        assert_eq!(desktop.portal_event().unwrap()["id"], 3);

        desktop.command(0, "suspend", 3, "").unwrap();

        assert_eq!(desktop.portal_event().unwrap()["cancelled"], true);
        assert_eq!(read(), json!({"id":3,"status":"cancelled"}));
    }
}
