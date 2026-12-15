//! Trusted, bundled editor surface. Never add IPC to an ordinary browser tab.
//! UI objects stay on the window thread. Each retained corner owns its buffers,
//! outstanding file jobs and (only when requested) a local terminal.
#[path = "workbench/changes.rs"]
mod changes;
#[path = "workbench/drafts.rs"]
mod drafts;
#[path = "workbench/search.rs"]
mod search;

use crate::{
    files, jobs,
    terminal::{Event, Terminal},
};
use include_dir::{Dir, include_dir};
use raw_window_handle::{
    HandleError, HasWindowHandle, RawWindowHandle, Win32WindowHandle, WindowHandle,
};
use serde_json::{Value, json};
use std::{
    borrow::Cow,
    cell::Cell,
    collections::{HashSet, VecDeque},
    num::NonZeroIsize,
    path::{Component, Path, PathBuf},
    rc::Rc,
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering},
        mpsc::{self, Receiver},
    },
    thread::{self, JoinHandle},
};
use webview2_com::{
    Microsoft::Web::WebView2::Win32::{
        COREWEBVIEW2_WEB_RESOURCE_CONTEXT_ALL, COREWEBVIEW2_WEB_RESOURCE_REQUEST_SOURCE_KINDS_ALL,
        ICoreWebView2_22,
    },
    WebResourceRequestedEventHandler, take_pwstr,
};
use windows::{
    Win32::{
        Foundation::HWND, System::Threading::GetCurrentThreadId,
        UI::WindowsAndMessaging::GetWindowThreadProcessId,
    },
    core::{HSTRING, Interface, PWSTR},
};
use wry::{
    NewWindowResponse, PermissionResponse, WebContext, WebView, WebViewBuilder,
    WebViewBuilderExtWindows, WebViewExtWindows,
    dpi::{PhysicalPosition, PhysicalSize},
    http::{Request, Response},
};

const PAGE: &str = "http://workbench.localhost/";
const POLICY: &str = concat!(
    "default-src 'none'; script-src 'self'; worker-src 'self'; style-src 'self' 'unsafe-inline'; ",
    "img-src 'self' data:; font-src 'self' data:; frame-src 'none'; object-src 'none'; ",
    "connect-src 'none'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
);
static BUNDLE: Dir<'_> = include_dir!("$CARGO_MANIFEST_DIR/../workbench/dist");

fn error(e: impl std::fmt::Display) -> String {
    e.to_string()
}

// Wry maps the HTTP origin on Windows back to workbench://localhost here.
// This is a closed list of embedded bytes, never a filesystem path.
fn resource(request: &Request<Vec<u8>>) -> Response<Cow<'static, [u8]>> {
    let uri = request.uri();
    let name = match uri.path() {
        "/" => "index.html",
        path => path.strip_prefix('/').unwrap_or(""),
    };
    let mime = match name {
        "index.html" => Some("text/html; charset=utf-8"),
        "app.css" => Some("text/css; charset=utf-8"),
        "app.js" | "editor.worker.js" | "ts.worker.js" | "html.worker.js" | "css.worker.js"
        | "json.worker.js" | "markdown.worker.js" => Some("text/javascript; charset=utf-8"),
        "codicon.ttf" => Some("font/ttf"),
        "THIRD_PARTY.txt"
        | "app.js.LEGAL.txt"
        | "app.css.LEGAL.txt"
        | "ts.worker.js.LEGAL.txt"
        | "markdown.worker.js.LEGAL.txt" => Some("text/plain; charset=utf-8"),
        _ => None,
    };
    let valid = request.method() == "GET"
        && uri.scheme_str() == Some("workbench")
        && uri.authority().is_some_and(|a| a.as_str() == "localhost")
        && uri.query().is_none();
    let (status, mime, contents) = match (valid, mime, BUNDLE.get_file(name)) {
        (true, Some(mime), Some(file)) => (200, mime, file.contents()),
        _ => (404, "text/plain; charset=utf-8", b"Not found".as_slice()),
    };
    Response::builder()
        .status(status)
        .header("Content-Type", mime)
        .header("Content-Security-Policy", POLICY)
        .header("X-Content-Type-Options", "nosniff")
        .header("Cache-Control", "no-store")
        .header("Referrer-Policy", "no-referrer")
        .body(Cow::Borrowed(contents))
        .expect("constant resource headers")
}

fn restrict_requests(view: &WebView) -> windows::core::Result<()> {
    let web = view.webview();
    let env = view.environment();
    // SAFETY: WebView2 and its callbacks are used only on the owning UI thread.
    // Install before navigating, including for worker requests on recent runtimes.
    unsafe {
        let all = HSTRING::from("*");
        if let Ok(new) = web.cast::<ICoreWebView2_22>() {
            new.AddWebResourceRequestedFilterWithRequestSourceKinds(
                &all,
                COREWEBVIEW2_WEB_RESOURCE_CONTEXT_ALL,
                COREWEBVIEW2_WEB_RESOURCE_REQUEST_SOURCE_KINDS_ALL,
            )?;
        } else {
            web.AddWebResourceRequestedFilter(&all, COREWEBVIEW2_WEB_RESOURCE_CONTEXT_ALL)?;
        }
        web.add_WebResourceRequested(
            &WebResourceRequestedEventHandler::create(Box::new(move |_, args| {
                if let Some(args) = args {
                    let mut p = PWSTR::null();
                    args.Request()?.Uri(&mut p)?;
                    if !take_pwstr(p).starts_with(PAGE) {
                        let blocked = env.CreateWebResourceResponse(
                            None,
                            403,
                            &HSTRING::from("Forbidden"),
                            &HSTRING::from("Content-Type: text/plain"),
                        )?;
                        args.SetResponse(&blocked)?;
                    }
                }
                Ok(())
            })),
            &mut 0,
        )?;
    }
    Ok(())
}

struct Parent(NonZeroIsize);
impl HasWindowHandle for Parent {
    fn window_handle(&self) -> Result<WindowHandle<'_>, HandleError> {
        // SAFETY: the game owns the HWND on this thread for the view's lifetime.
        unsafe {
            Ok(WindowHandle::borrow_raw(RawWindowHandle::Win32(
                Win32WindowHandle::new(self.0),
            )))
        }
    }
}
fn rect(a: [i32; 4]) -> wry::Rect {
    wry::Rect {
        position: PhysicalPosition::new(a[0], a[1]).into(),
        size: PhysicalSize::new(a[2].max(1) as u32, a[3].max(1) as u32).into(),
    }
}

// UI-thread only. The callback and its own surface share a single bit of
// pending sound, separate from the command queue, session and draft state.
#[derive(Default)]
struct TypingPulse {
    enabled: Cell<bool>,
    pending: Cell<bool>,
}

impl TypingPulse {
    fn set(&self, enabled: bool) -> bool {
        self.pending.set(false);
        self.enabled.replace(enabled) != enabled
    }

    fn intercept(&self, message: &str) -> bool {
        if message != "typing-pulse" {
            return false;
        }
        self.pending.set(self.enabled.get());
        true
    }
}

struct Surface {
    view: WebView,
    inbox: Receiver<String>,
    session: Session,
    typing: Rc<TypingPulse>,
}

impl Surface {
    fn new(
        context: &mut WebContext,
        hwnd: i64,
        bounds: [i32; 4],
        session: Session,
    ) -> Result<Self, String> {
        let parent = Parent(NonZeroIsize::new(hwnd as isize).ok_or("The game window is missing.")?);
        // SAFETY: check the owning thread before constructing a child.
        if unsafe {
            GetWindowThreadProcessId(HWND(parent.0.get() as *mut _), None) != GetCurrentThreadId()
        } {
            return Err("Open the work corner on the game window's thread.".into());
        }
        let (send, inbox) = mpsc::channel();
        let typing = Rc::new(TypingPulse::default());
        let pulse = typing.clone();
        let loaded = Cell::new(false);
        let builder = WebViewBuilder::new_with_web_context(context);
        #[cfg(debug_assertions)]
        let builder=builder.with_initialization_script(
            "if (location.href === 'http://workbench.localhost/') window.MonacoEnvironment = {globalAPI: true};"
        );
        let view = builder
            .with_bounds(rect(bounds))
            .with_focused(false)
            .with_visible(false)
            .with_incognito(true)
            .with_devtools(false)
            .with_hotkeys_zoom(false)
            .with_browser_accelerator_keys(false)
            .with_default_context_menus(false)
            .with_browser_extensions_enabled(false)
            .with_custom_protocol("workbench".into(), |_, r| resource(&r))
            .with_navigation_handler(move |uri| uri == PAGE && !loaded.replace(true))
            .with_permission_handler(|_| PermissionResponse::Deny)
            .with_new_window_req_handler(|_, _| NewWindowResponse::Deny)
            .with_download_started_handler(|_, _| false)
            .with_drag_drop_handler(|_| true)
            .with_ipc_handler(move |request| {
                if request.uri() == PAGE && !pulse.intercept(request.body()) {
                    let _ = send.send(request.into_body());
                }
            })
            .build_as_child(&parent)
            .map_err(error)?;
        restrict_requests(&view).map_err(error)?;
        view.load_url(PAGE).map_err(error)?;
        Ok(Self {
            view,
            inbox,
            session,
            typing,
        })
    }

    fn set_typing(&mut self, enabled: bool) {
        if self.typing.set(enabled) && self.session.ready {
            self.session
                .outbox
                .push_back(json!({"cmd":"typing","enabled":enabled}));
        }
    }

    fn poll(&mut self, active: bool, events: &mut Vec<Value>) {
        let ready = self.session.ready;
        for raw in self.inbox.try_iter() {
            match serde_json::from_str::<Value>(&raw) {
                Ok(request) => self.session.receive(request, active, events),
                Err(_) => {
                    events.push(json!({"cmd":"error","error":"Invalid work corner message."}))
                }
            }
        }
        if !ready && self.session.ready && self.typing.enabled.get() {
            self.session
                .outbox
                .push_back(json!({"cmd":"typing","enabled":true}));
        }
        self.session.poll(events);
        // Structured messages keep file contents and console output out of scripts.
        while let Some(message) = self.session.outbox.pop_front() {
            let json = HSTRING::from(message.to_string());
            // SAFETY: the webview lives on this thread and copies the JSON string.
            if let Err(err) = unsafe { self.view.webview().PostWebMessageAsJson(&json) } {
                events.push(json!({"cmd":"error","error":error(err)}));
                break;
            }
        }
    }
}

struct Job {
    id: u64,
    stop_search: Option<Arc<AtomicBool>>,
    task: JoinHandle<Result<Value, String>>,
}

struct Session {
    root: PathBuf,
    project: PathBuf,
    key: Value,
    assets: HashSet<String>,
    initial: Value,
    ready: bool,
    dirty: bool,
    awaiting_session: bool,
    drafts: drafts::Drafts,
    pending_pin: Option<(String, u64)>,
    query: u32,
    opens: Vec<Value>,
    outbox: VecDeque<Value>,
    jobs: Vec<Job>,
    terminal: Terminal,
    starting: Option<u64>,
    stopping: Option<u64>,
}

pub(crate) fn relative_path(path: &str) -> bool {
    if path.is_empty()
        || path.len() > 4096
        || path.contains([':', '<', '>', '"', '|', '?', '*'])
        || path.chars().any(char::is_control)
        || !Path::new(path)
            .components()
            .all(|p| matches!(p, Component::Normal(_)))
    {
        return false;
    }
    path.split(['\\', '/']).all(|part| {
        let name = part.split('.').next().unwrap_or("").to_uppercase();
        !part.is_empty()
            && part.len() <= 236
            && !part.ends_with(['.', ' '])
            && !part.eq_ignore_ascii_case(".git")
            && !matches!(
                name.as_str(),
                "AUX" | "CON" | "PRN" | "NUL" | "CONIN$" | "CONOUT$" | "CLOCK$"
            )
            && !(name.chars().count() == 4
                && (name.starts_with("COM") || name.starts_with("LPT"))
                && name.ends_with(|c: char| c.is_numeric()))
    })
}

fn integer(n: &Value, default: usize) -> usize {
    n.as_f64().map_or(default, |x| x.round() as usize)
}

/// Pane positions are indices into the already authorized manifest. Discard
/// the layout if a removed tab would shift one of those indices.
fn pane_layout(data: &Value, count: usize) -> Option<Value> {
    let mode = data["mode"].as_str()?;
    if !matches!(mode, "split" | "markdown") {
        return None;
    }
    let index = |key: &str| -> Option<usize> {
        let number = data[key].as_f64()?;
        (number >= 0. && number.fract() == 0. && number < count as f64).then_some(number as usize)
    };
    let left = index("left")?;
    let right = index("right")?;
    let mut pane = json!({
        "mode": mode,
        "left": left,
        "right": right,
        "focus": integer(&data["focus"],0).min(1),
        "ratio": integer(&data["ratio"],50).clamp(20,80),
        "follow": data["follow"].as_bool().unwrap_or(true),
    });
    for key in ["aLine", "aColumn", "bLine", "bColumn"] {
        pane[key] = json!(integer(&data[key], 1).clamp(1, 8_388_609));
    }
    for key in ["aTop", "bTop"] {
        pane[key] = json!(integer(&data[key], 0).min(1_000_000_000));
    }
    Some(pane)
}

fn tabs(data: &Value, files: Vec<Value>) -> Value {
    let current = integer(&data["current"], 0).min(files.len().saturating_sub(1));
    let mut session = json!({
        "files":files,
        "current":current,
        "theme":if data["theme"]=="dark"{"dark"}else{"light"},
        "fontSize":integer(&data["fontSize"],14).clamp(10,28),
    });
    if let Some(wrap) = data["wrap"].as_bool() {
        session["wrap"] = json!(wrap);
    }
    if data["files"]
        .as_array()
        .is_some_and(|input| input.len() == files.len())
        && let Some(layout) = pane_layout(&data["layout"], files.len())
    {
        session["layout"] = layout;
    }
    session
}

impl Session {
    fn new(root: &Path, project: PathBuf, scene: &Value) -> Self {
        let mut s = Self {
            root: root.into(),
            project,
            key: scene["key"].clone(),
            assets: HashSet::new(),
            initial: Value::Null,
            ready: false,
            dirty: false,
            awaiting_session: false,
            drafts: Default::default(),
            pending_pin: None,
            query: 0,
            opens: vec![],
            outbox: VecDeque::new(),
            jobs: vec![],
            terminal: Terminal::default(),
            starting: None,
            stopping: None,
        };
        let mut files = vec![];
        if let Some(input) = scene["files"].as_array() {
            for file in input {
                if let Ok(file) = s.authorize(file) {
                    files.push(file);
                }
            }
        }
        s.initial = tabs(scene, files);
        s.initial["project"] = json!(s.project);
        s.initial["name"] = json!(scene["name"].as_str().unwrap_or("Work corner"));
        s
    }

    // Only the game can grant an island object to this work corner.
    fn authorize(&mut self, file: &Value) -> Result<Value, String> {
        if file.get("relative").is_none()
            && let Some(id) = file["asset"].as_str().filter(|s| !s.is_empty())
        {
            self.assets.insert(id.to_owned());
        }
        self.file_ref(file)
    }

    fn bound_to(&self, root: &Path, scene: &Value) -> bool {
        if self.root != root || self.key != scene["key"] {
            return false;
        }
        match scene["project"].as_str().filter(|path| !path.is_empty()) {
            Some(path) => self.project == Path::new(path),
            None => self.project == root.join("Studio"),
        }
    }

    fn locator(&self, v: &Value) -> Result<Value, String> {
        if v.get("relative").is_some() && v.get("asset").is_some() {
            return Err("Choose one file from this work corner.".into());
        }
        match (v["relative"].as_str(), v["asset"].as_str()) {
            (Some(path), None) if relative_path(path) => Ok(json!({"relative":path})),
            (None, Some(id)) if self.assets.contains(id) => Ok(json!({"asset":id})),
            _ => Err("Choose a file from this work corner.".into()),
        }
    }

    fn file_ref(&self, v: &Value) -> Result<Value, String> {
        let mut file = self.locator(v)?;
        if file["asset"].is_string() {
            file["name"] = json!(v["name"].as_str().unwrap_or("Document"));
        }
        if let Some(cursor) = v.get("cursor").filter(|c| c.is_object()) {
            file["cursor"] = json!({
                "line":integer(&cursor["line"],1).clamp(1,8_388_609),
                "column":integer(&cursor["column"],1).clamp(1,8_388_609)
            });
        }
        Ok(file)
    }

    fn open(&mut self, file: &Value) -> Result<(), String> {
        let file = self.authorize(file)?;
        if self.ready {
            self.outbox.push_back(json!({"cmd":"open","file":file}));
        } else {
            self.opens.push(file);
        }
        Ok(())
    }

    fn reply(&mut self, id: u64, result: Result<Value, String>) {
        self.outbox.push_back(match result {
            Ok(data) => json!({"id":id,"ok":true,"data":data}),
            Err(message) => json!({"id":id,"ok":false,"error":message}),
        });
    }

    // Resolve the page request only after the island transaction returns.
    // A delayed response must never satisfy a different corner or later pin.
    fn pin_result(&mut self, ticket: &str, problem: &str) -> bool {
        let Some((pending, id)) = self.pending_pin.as_ref() else {
            return false;
        };
        if pending != ticket {
            return false;
        }
        self.reply(
            *id,
            if problem.is_empty() {
                Ok(json!({}))
            } else {
                Err(problem.to_string())
            },
        );
        self.pending_pin = None;
        true
    }

    fn cancel_search(&self) {
        for job in &self.jobs {
            if let Some(signal) = &job.stop_search {
                signal.store(true, Ordering::Relaxed)
            }
        }
    }
    fn submit(&mut self, id: u64, cmd: &str, request: &mut Value) -> Result<(), String> {
        if self.jobs.len() >= 24 {
            return Err("Wait for the current files to finish loading.".into());
        }
        let mut args = match cmd {
            "index" | "git-status" => json!({}),
            "git-diff" => {
                let mut info = self.locator(request)?;
                if !info["relative"].is_string() {
                    return Err("Choose a Git change in this project.".into());
                }
                info["group"] = request["group"].take();
                info
            }
            "search" => {
                self.cancel_search();
                request.take()
            }
            _ => self.locator(request)?,
        };
        args["project"] = json!(self.project);
        if cmd == "write" {
            if !request["text"].is_string() || !request["hash"].is_string() {
                return Err("Missing editor text or revision hash.".into());
            }
            if request["create"] == true {
                if args["asset"].is_string() || request["hash"] != "" {
                    return Err("Use a new project path.".into());
                }
                args["create"] = json!(true);
            }
            args["hash"] = request["hash"].take();
            args["text"] = request["text"].take();
        }
        let root = self.root.clone();
        let cmd = cmd.to_owned();
        let project = self.project.clone();
        let stop_search = (cmd == "search").then(|| Arc::new(AtomicBool::new(false)));
        let cancel = stop_search.clone();
        let task = thread::Builder::new()
            .name(format!("Work corner {cmd}"))
            .spawn(move || match cmd.as_str() {
                "search" => search::run(
                    &project,
                    &args,
                    cancel.as_ref().expect("search cancellation"),
                ),
                "git-status" => changes::run(&project, None),
                "git-diff" => changes::run(
                    &project,
                    Some((
                        args["relative"].as_str().ok_or("Missing project file.")?,
                        args["group"].as_str().ok_or("Missing Git change type.")?,
                    )),
                ),
                _ => files::execute(&jobs::Context::standalone(), &root, &cmd, &args),
            })
            .map_err(error)?;
        self.jobs.push(Job {
            id,
            task,
            stop_search,
        });
        Ok(())
    }

    fn receive(&mut self, mut request: Value, active: bool, events: &mut Vec<Value>) {
        let Some(id) = request["id"].as_u64() else {
            return;
        };
        let cmd = request["cmd"].take();
        let cmd = cmd.as_str().unwrap_or("");
        if cmd == "ready" {
            self.ready = true;
            let mut workspace = self.initial.clone();
            self.ready_drafts(&mut workspace, events);
            self.reply(id, Ok(workspace));
            for file in self.opens.drain(..) {
                self.outbox.push_back(json!({"cmd":"open","file":file}));
            }
            return;
        }
        let result = (|| {
            if !self.ready {
                return Err("Wait for the work corner to load.".into());
            }
            if !active
                && matches!(
                    cmd,
                    "terminal"
                        | "protection"
                        | "codex"
                        | "chat_dock"
                        | "quick_find"
                        | "collect"
                        | "source_pin"
                        | "browser"
                        | "web_link"
                        | "go_corner"
                        | "exit"
                        | "search"
                        | "git-status"
                        | "git-diff"
                )
            {
                return Err("Return to this work corner first.".into());
            }
            let cols = request["cols"].as_u64().unwrap_or(0);
            let rows = request["rows"].as_u64().unwrap_or(0);
            match cmd {
                "search-cancel" => self.cancel_search(),
                "index" | "read" | "write" | "search" | "git-status" | "git-diff" => {
                    self.submit(id, cmd, &mut request)?;
                    return Ok(false);
                }
                "drafts" => self.receive_drafts(&request)?,
                "protection" => {
                    let enabled = request["enabled"]
                        .as_bool()
                        .ok_or("Choose whether to keep draft recovery copies.")?;
                    self.set_recovery(enabled, events)?;
                }
                "checkpoint" => {
                    self.checkpoint(id, &request)?;
                    return Ok(false);
                }
                "session" => {
                    let files = request["files"]
                        .as_array()
                        .ok_or("Invalid tab list.")?
                        .iter()
                        .map(|f| self.file_ref(f))
                        .collect::<Result<Vec<_>, _>>()?;
                    let mut session = tabs(&request, files);
                    self.dirty = request["dirty"].as_bool().ok_or("Missing edit state.")?;
                    self.drafts_changed(events);
                    if request["query"] == self.query {
                        self.awaiting_session = false;
                    }
                    session["cmd"] = json!("session");
                    session["key"] = self.key.clone();
                    session["dirty"] = json!(self.dirty);
                    events.push(session);
                }
                "codex" => {
                    let mut event =
                        if request.get("asset").is_some() || request.get("relative").is_some() {
                            self.locator(&request)?
                        } else {
                            json!({})
                        };
                    event["cmd"] = json!("codex");
                    event["key"] = self.key.clone();
                    event["selection"] = json!(request["selection"].as_str().unwrap_or(""));
                    events.push(event);
                }
                "source_pin" => {
                    if self.pending_pin.is_some() {
                        return Err("The last pin is still being made.".into());
                    }
                    let file = self.locator(&request)?;
                    let relative = file["relative"].as_str().ok_or("Choose a project file.")?;
                    let pos = &request["cursor"];
                    let cursor = json!({"line":pos["line"],"column":pos["column"]});
                    if cursor["line"]
                        .as_u64()
                        .is_none_or(|n| !(1..=8_388_609).contains(&n))
                        || cursor["column"]
                            .as_u64()
                            .is_none_or(|n| !(1..=8_388_609).contains(&n))
                    {
                        return Err("Choose a position in the project file.".into());
                    }
                    let ticket = uuid::Uuid::new_v4().simple().to_string();
                    events.push(json!({"cmd":"source_pin","ticket":ticket,"key":self.key,"relative":relative,"cursor":cursor}));
                    self.pending_pin = Some((ticket, id));
                    return Ok(false);
                }
                "collect" => {
                    let file = self.locator(&request)?;
                    let relative = file["relative"]
                        .as_str()
                        .ok_or("Choose a saved project file.")?;
                    events.push(json!({"cmd":"collect","key":self.key,"relative":relative}));
                }
                "browser" | "chat_dock" | "quick_find" => {
                    events.push(json!({"cmd":cmd,"key":self.key}))
                }
                "web_link" => {
                    // Only canonical links that have been shown to the user.
                    // Never forward a search, client-supplied project or native path.
                    let link = request["url"]
                        .as_str()
                        .filter(|s| {
                            s.len() <= 4096
                                && !s.contains(['\\', ' '])
                                && !s.chars().any(char::is_control)
                                && crate::web::is_http(s)
                                && url::Url::parse(s).is_ok_and(|url| url.as_str() == *s)
                        })
                        .ok_or("Choose a valid HTTP or HTTPS link without credentials.")?;
                    let paired = request["paired"]
                        .as_bool()
                        .ok_or("Choose where to open this link.")?;
                    events
                        .push(json!({"cmd":"web_link","key":self.key,"url":link,"paired":paired}));
                }
                "go_corner" => {
                    let index = request["index"]
                        .as_u64()
                        .filter(|i| *i < 6)
                        .ok_or("Choose a work corner from 1 to 6.")?;
                    events.push(json!({"cmd":"go_corner","key":self.key,"index":index}));
                }
                "exit" => events.push(json!({"cmd":"exit"})),
                "terminal" => {
                    self.terminal.start(&self.project, cols, rows)?;
                    self.starting = Some(id);
                    return Ok(false);
                }
                "resize" => self.terminal.resize(cols, rows)?,
                "input" => self.terminal.input(
                    request["text"]
                        .as_str()
                        .ok_or("Missing shell input.")?
                        .to_owned(),
                )?,
                "terminate" if self.terminal.running() => {
                    if self.stopping.is_some() {
                        return Err("The shell is closing.".into());
                    }
                    self.terminal.terminate();
                    self.stopping = Some(id);
                    return Ok(false);
                }
                "terminate" => {}
                _ => return Err("Unknown work corner action.".into()),
            }
            Ok(true)
        })();
        match result {
            Ok(false) => {} // A pending file job or terminal startup owns this reply.
            Ok(true) => self.reply(id, Ok(json!({}))),
            Err(e) => self.reply(id, Err(e)),
        }
    }

    fn poll(&mut self, events: &mut Vec<Value>) {
        self.finish_checkpoint(false, events);
        for i in (0..self.jobs.len()).rev() {
            if self.jobs[i].task.is_finished() {
                let job = self.jobs.swap_remove(i);
                let result = job
                    .task
                    .join()
                    .unwrap_or_else(|_| Err("The file worker stopped.".into()));
                self.reply(job.id, result);
            }
        }
        for event in self.terminal.poll() {
            match event {
                Event::Started => {
                    if let Some(id) = self.starting.take() {
                        self.reply(id, Ok(json!({})));
                    }
                }
                Event::Output(text) => self.outbox.push_back(json!({"cmd":"output","text":text})),
                Event::Failed(e) => {
                    if let Some(id) = self.starting.take() {
                        self.reply(id, Err(e));
                    } else {
                        events.push(json!({"cmd":"error","error":e}));
                    }
                }
                Event::Ended => {
                    if let Some(id) = self.starting.take() {
                        self.reply(id, Err("The shell closed during launch.".into()));
                    }
                    if let Some(id) = self.stopping.take() {
                        self.reply(id, Ok(json!({})));
                    }
                    self.outbox.push_back(json!({"cmd":"ended"}));
                }
            }
        }
    }
}

impl Drop for Session {
    fn drop(&mut self) {
        self.finish_checkpoint(true, &mut vec![]);
        self.cancel_search();
        self.terminal.shutdown();
        for job in self.jobs.drain(..) {
            let _ = job.task.join();
        }
    }
}

/// Retain the editor and its in-memory undo history when the player leaves.
#[derive(Default)]
pub struct Workbench {
    surfaces: Vec<Surface>,
    active: Option<usize>,
    visible: bool,
    events: Vec<Value>,
    profile: Option<WebContext>,
    #[cfg(debug_assertions)]
    qa: VecDeque<Receiver<String>>,
}

impl Workbench {
    pub(crate) fn presented_view(&self) -> Option<&wry::WebView> {
        self.active
            .filter(|_| self.visible)
            .and_then(|i| self.surfaces.get(i))
            .map(|surface| &surface.view)
    }

    fn hide(&mut self) -> Result<(), String> {
        if self.visible
            && let Some(i) = self.active
        {
            self.surfaces[i].session.cancel_search();
            self.surfaces[i].set_typing(false);
            let view = &self.surfaces[i].view;
            view.set_visible(false).map_err(error)?;
            let _ = view.focus_parent();
        }
        self.visible = false;
        Ok(())
    }

    fn focus(&mut self) -> Result<(), String> {
        if self.visible
            && let Some(i) = self.active
        {
            let surface = &mut self.surfaces[i];
            surface.view.focus().map_err(error)?;
            if surface.session.ready {
                surface.session.outbox.push_back(json!({"cmd":"focus"}));
            }
        }
        Ok(())
    }

    fn show(
        &mut self,
        root: &Path,
        hwnd: i64,
        param: &str,
        bounds: [i32; 4],
    ) -> Result<(), String> {
        let scene: Value = serde_json::from_str(param).map_err(error)?;
        let key = &scene["key"];
        if !key.is_string() && !key.is_number() {
            return Err("Choose a work corner.".into());
        }
        // A removable project drive may have gone away. Keep the player's
        // unsaved buffers accessible. New views and file jobs still validate
        // the project directory before doing any work.
        let existing = self
            .surfaces
            .iter()
            .position(|s| s.session.bound_to(root, &scene));
        let i = if let Some(i) = existing {
            i
        } else {
            let session = Session::new(root, jobs::folder(root, &scene)?, &scene);
            let profile = self
                .profile
                .get_or_insert_with(|| WebContext::new(Some(root.join("Workbench"))));
            let surface = Surface::new(profile, hwnd, bounds, session)?;
            self.surfaces.push(surface);
            self.surfaces.len() - 1
        };
        if scene["open"].as_object().is_some_and(|v| !v.is_empty()) {
            self.surfaces[i].session.open(&scene["open"])?;
        }
        if self.active != Some(i) {
            self.hide()?;
        }
        let target = &self.surfaces[i].view;
        target.set_bounds(rect(bounds)).map_err(error)?;
        target.set_visible(true).map_err(error)?;
        self.active = Some(i);
        self.visible = true;
        self.surfaces[i].set_typing(scene["typing"] == true);
        self.focus()
    }

    fn poll(&mut self) {
        #[cfg(debug_assertions)]
        while let Some(next) = self.qa.front() {
            match next.try_recv() {
                Ok(result) => self.events.push(json!({"cmd":"qa","result":result})),
                Err(mpsc::TryRecvError::Disconnected) => self
                    .events
                    .push(json!({"cmd":"error","error":"Workbench QA callback closed."})),
                Err(mpsc::TryRecvError::Empty) => break,
            }
            self.qa.pop_front();
        }
        for (i, surface) in self.surfaces.iter_mut().enumerate() {
            surface.poll(self.visible && self.active == Some(i), &mut self.events);
        }
    }

    pub fn command(
        &mut self,
        root: &Path,
        hwnd: i64,
        cmd: &str,
        param: &str,
        bounds: [i32; 4],
    ) -> Result<Value, String> {
        self.poll();
        match cmd {
            "show" => self.show(root, hwnd, param, bounds)?,
            "hide" => self.hide()?,
            "focus" => self.focus()?,
            "typing" => {
                if let Some(i) = self.active.filter(|_| self.visible) {
                    self.surfaces[i].set_typing(param == "on");
                }
            }
            "address" | "select_for_chat" => {
                let i = self
                    .active
                    .filter(|_| self.visible)
                    .ok_or("Open a work corner first.")?;
                let target = &mut self.surfaces[i];
                if cmd == "address" {
                    target.view.focus_parent().map_err(error)?;
                } else if target.session.ready {
                    target
                        .session
                        .outbox
                        .push_back(json!({"cmd":"select_for_chat"}));
                } else {
                    return Err("Wait for Workbench to finish loading.".into());
                }
            }
            "resize" => {
                if let Some(i) = self.active {
                    self.surfaces[i]
                        .view
                        .set_bounds(rect(bounds))
                        .map_err(error)?;
                }
            }
            "status" => {}
            #[cfg(debug_assertions)]
            "qa-key" => {
                use webview2_com::CallDevToolsProtocolMethodCompletedHandler;
                let view = self.presented_view().ok_or("Open the QA editor first.")?;
                if view.url().map_err(error)? != PAGE {
                    return Err("Requires the local Workbench fixture.".into());
                }
                for kind in ["keyDown", "keyUp"] {
                    let params = json!({
                        "type":kind, "windowsVirtualKeyCode":88, "key":"x", "code":"KeyX",
                        "text":if kind == "keyDown" { "x" } else { "" }
                    });
                    // SAFETY: Fixed QA input sent only to the active, isolated Workbench
                    // renderer on its owning UI thread. No OS-wide input injection.
                    unsafe {
                        view.webview().CallDevToolsProtocolMethod(
                            &HSTRING::from("Input.dispatchKeyEvent"),
                            &HSTRING::from(params.to_string()),
                            &CallDevToolsProtocolMethodCompletedHandler::create(Box::new(
                                |_, _| Ok(()),
                            )),
                        )
                    }
                    .map_err(error)?;
                }
            }
            #[cfg(debug_assertions)]
            "qa" => {
                let i = self.active.ok_or("Open a work corner before running QA.")?;
                let (send, receive) = mpsc::channel();
                self.surfaces[i]
                    .view
                    .evaluate_script_with_callback(param, move |result| {
                        let _ = send.send(result);
                    })
                    .map_err(error)?;
                self.qa.push_back(receive);
            }
            #[cfg(debug_assertions)]
            "capture" => {
                let i = self.active.ok_or("Open a work corner first.")?;
                crate::capture::take(&self.surfaces[i].view, &root.join("workbench.png"))?;
            }
            "pin-result" => {
                let reply: Value = serde_json::from_str(param).map_err(error)?;
                let ticket = reply["ticket"].as_str().ok_or("Missing pin request.")?;
                let problem = reply["error"].as_str().ok_or("Missing pin outcome.")?;
                if !self
                    .surfaces
                    .iter_mut()
                    .any(|s| s.session.pin_result(ticket, problem))
                {
                    return Err("No matching request to make a pin.".into());
                }
            }
            "available-drafts" => return drafts::available(root, param),
            "keep-drafts" => {
                for surface in &mut self.surfaces {
                    surface.session.begin_drafts();
                }
            }
            "cancel-keep" => {
                for surface in &mut self.surfaces {
                    surface.session.drafts.pending = None;
                }
            }
            "discard-drafts" => {
                for surface in &mut self.surfaces {
                    surface.session.discard_drafts()?;
                }
            }
            "saved-query" => {
                for surface in &mut self.surfaces {
                    let s = &mut surface.session;
                    if s.ready {
                        s.awaiting_session = true;
                        s.query = s.query.wrapping_add(1);
                        s.outbox
                            .push_back(json!({"cmd":"saved-query","query":s.query}));
                    }
                }
            }
            "shutdown" => {
                let _ = self.hide();
                self.active = None;
                self.surfaces.clear();
                self.profile = None;
                #[cfg(debug_assertions)]
                self.qa.clear();
            }
            _ => return Err("Unknown work corner command.".into()),
        }
        if matches!(
            cmd,
            "show" | "focus" | "typing" | "saved-query" | "keep-drafts"
        ) {
            self.poll();
        }
        let mut status = json!({
            "events":std::mem::take(&mut self.events),
            "visible":self.visible,
            "dirty":self.surfaces.iter().any(|s|s.session.dirty),
            "terminal":self.active.is_some_and(|i|self.surfaces[i].session.terminal.running()),
            "any_terminal":self.surfaces.iter().any(|s|s.session.terminal.running()),
            "pending":self.surfaces.iter().any(|s|s.session.awaiting_session),
            "keeping":self.surfaces.iter().any(|s|s.session.drafts.pending.is_some()),
            "kept":self.surfaces.iter().map(|s|s.session.drafts.count).sum::<usize>(),
            "keep_error":self.surfaces.iter().find_map(|s|s.session.drafts.problem.as_deref()).unwrap_or(""),
        });
        // Consume at most one pulse on the existing visible-editor tick.
        if cmd == "status"
            && self.visible
            && let Some(i) = self.active
            && self.surfaces[i].typing.pending.take()
        {
            status["typingPulse"] = json!(true);
        }
        Ok(status)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{
        fs,
        time::{Duration, Instant},
    };
    use tempfile::TempDir;

    #[test]
    fn typing_is_a_transient_opt_in_per_surface() {
        let studio = TypingPulse::default();
        let paper = TypingPulse::default();
        assert!(studio.intercept("typing-pulse"));
        assert!(!studio.pending.take());
        assert!(studio.set(true));
        assert!(!studio.intercept(r#"{"cmd":"typing-pulse","id":1}"#));
        assert!(!studio.intercept("typing-pulse "));
        assert!(!studio.pending.take());
        for _ in 0..64 {
            assert!(studio.intercept("typing-pulse"));
        }
        assert!(studio.pending.take());
        assert!(!studio.pending.take());
        assert!(!paper.pending.take());
        studio.intercept("typing-pulse");
        studio.set(false);
        assert!(!studio.pending.take());
        studio.intercept("typing-pulse");
        studio.set(true);
        assert!(!studio.pending.take());
    }

    fn send(s: &mut Session, request: Value) -> Value {
        let id = request["id"].clone();
        let mut events = vec![];
        s.receive(request, true, &mut events);
        let deadline = Instant::now() + Duration::from_secs(8);
        while s.outbox.is_empty() {
            assert!(Instant::now() < deadline, "a file request never finished");
            thread::yield_now();
            s.poll(&mut events);
        }
        let reply = s.outbox.pop_front().unwrap();
        assert_eq!(reply["id"], id);
        assert!(events.is_empty(), "{events:?}");
        reply
    }

    fn corner() -> (TempDir, Session) {
        let d = tempfile::tempdir().unwrap();
        let project = d.path().join("project");
        fs::create_dir(&project).unwrap();
        let mut s = Session::new(d.path(), project, &json!({"key":"desk","name":"Harbor"}));
        assert_eq!(send(&mut s, json!({"id":1,"cmd":"ready"}))["ok"], true);
        (d, s)
    }

    #[test]
    fn bundle_has_all_workers_and_a_closed_policy() {
        for name in [
            "",
            "app.js",
            "app.css",
            "codicon.ttf",
            "editor.worker.js",
            "html.worker.js",
            "css.worker.js",
            "json.worker.js",
            "markdown.worker.js",
            "ts.worker.js",
        ] {
            let req = Request::builder()
                .uri(format!("workbench://localhost/{name}"))
                .body(vec![])
                .unwrap();
            let file = resource(&req);
            assert_eq!(file.status(), 200, "{name}");
            assert!(!file.body().is_empty());
            assert_eq!(file.headers()["Content-Security-Policy"], POLICY);
            assert_eq!(file.headers()["X-Content-Type-Options"], "nosniff");
            if name.ends_with(".js") {
                assert_eq!(
                    file.headers()["Content-Type"],
                    "text/javascript; charset=utf-8"
                );
            }
        }
        assert!(POLICY.contains("connect-src 'none'"));
        assert!(POLICY.contains("frame-src 'none'"));
        assert!(!POLICY.contains("unsafe-eval"));
    }

    #[test]
    fn arbitrary_origins_and_paths_never_resolve() {
        for url in [
            "workbench://localhost.invalid/app.js",
            "workbench://localhost:80/app.js",
            "workbench://other/app.js",
            "workbench://localhost/../app.js",
            "workbench://localhost/%2e%2e%2fapp.js",
            "workbench://localhost/app.js?x=y",
            "workbench://localhost/node_modules/index.js",
            "file://localhost/c:/app.js",
            "https://workbench.localhost/app.js",
            "http://example.invalid/",
        ] {
            let req = Request::builder().uri(url).body(vec![]).unwrap();
            assert_eq!(resource(&req).status(), 404, "{url}");
        }
        let write = Request::builder()
            .method("POST")
            .uri("workbench://localhost/app.js")
            .body(vec![])
            .unwrap();
        assert_eq!(resource(&write).status(), 404);
    }

    #[test]
    fn idle_host_needs_no_webview_process_or_directory() {
        let mut host = Workbench::default();
        let root = Path::new("no-project");
        for command in [
            "status",
            "focus",
            "resize",
            "hide",
            "saved-query",
            "keep-drafts",
            "cancel-keep",
            "discard-drafts",
            "shutdown",
        ] {
            let result = host.command(root, 0, command, "", [0; 4]).unwrap();
            assert_eq!(
                result,
                json!({"events":[],"visible":false,"dirty":false,"terminal":false,"any_terminal":false,"pending":false,"keeping":false,"kept":0,"keep_error":""})
            );
            assert!(host.profile.is_none());
        }
        assert!(host.command(root, 0, "import", "{}", [0; 4]).is_err());
    }

    #[test]
    fn restores_then_opens_assets_without_accepting_new_grants_from_javascript() {
        let d = tempfile::tempdir().unwrap();
        let mut s = Session::new(
            d.path(),
            d.path().into(),
            &json!({
                "key":7,"name":"Workshop","theme":"dark","files":[{"relative":"src/main.rs"},{"asset":"A","name":"a.md"}],"current":1.0,"fontSize":17.0
            }),
        );
        s.open(&json!({"asset":"B","name":"b.md"})).unwrap();
        assert!(s.outbox.is_empty());
        let ready = send(&mut s, json!({"id":1,"cmd":"ready","project":"C:/"}));
        assert_eq!(ready["data"]["project"], json!(d.path()));
        assert_eq!(ready["data"]["current"], 1);
        assert_eq!(ready["data"]["theme"], "dark");
        assert_eq!(ready["data"]["fontSize"], 17);
        assert_eq!(
            s.outbox.pop_front().unwrap(),
            json!({"cmd":"open","file":{"asset":"B","name":"b.md"}})
        );
        assert!(s.locator(&json!({"asset":"A"})).is_ok());
        assert!(s.locator(&json!({"asset":"B"})).is_ok());
        assert_eq!(
            send(&mut s, json!({"id":2,"cmd":"read","asset":"C"}))["ok"],
            false
        );
        assert_eq!(
            send(
                &mut s,
                json!({"id":3,"cmd":"session","files":[{"asset":"C"}],"dirty":false})
            )["ok"],
            false
        );
        assert_eq!(
            send(
                &mut s,
                json!({"id":4,"cmd":"write","asset":"B","hash":"","text":"x","create":true})
            )["ok"],
            false
        );
    }

    #[test]
    fn events_use_the_bound_key_and_only_requested_information() {
        let (_d, mut s) = corner();
        let mut events = vec![];
        s.awaiting_session = true;
        s.query = 3;
        let mut state = json!({"id":2,"cmd":"session","key":"fake","project":"outside","files":[{"relative":"a.md","text":"secret"}],"dirty":true,"theme":"dark","fontSize":16,"query":2});
        s.receive(state.clone(), false, &mut events);
        assert!(s.dirty && s.awaiting_session);
        assert_eq!(
            events.pop().unwrap(),
            json!({"cmd":"session","key":"desk","files":[{"relative":"a.md"}],"current":0,"dirty":true,"theme":"dark","fontSize":16})
        );
        state["query"] = json!(3);
        state["dirty"] = json!(false);
        s.receive(state, false, &mut events);
        assert!(!s.dirty && !s.awaiting_session);
        s.receive(json!({"id":4,"cmd":"codex","key":6,"relative":"a.md","description":"secret","selection":"hello"}),true,&mut events);
        assert_eq!(
            events.pop().unwrap(),
            json!({"cmd":"codex","key":"desk","relative":"a.md","selection":"hello"})
        );
        s.receive(json!({"id":5,"cmd":"exit"}), true, &mut events);
        assert_eq!(events.pop().unwrap(), json!({"cmd":"exit"}));
    }

    #[test]
    fn a_source_pin_keeps_only_its_bound_reference_and_waits_for_the_island() {
        let (_d, mut s) = corner();
        let mut events = Vec::new();
        let ask = json!({"cmd":"source_pin","id":42,"relative":"lib/main.ts","cursor":{"line":8,"column":9},
            "key":"wrong","path":"C:/","text":"never copy a buffer"});
        s.receive(ask.clone(), true, &mut events);
        let event = events.pop().unwrap();
        let ticket = event["ticket"].as_str().unwrap();
        assert_eq!(
            event,
            json!({"cmd":"source_pin","ticket":ticket,"key":"desk","relative":"lib/main.ts","cursor":{"line":8,"column":9}})
        );
        assert!(!s.pin_result("unrelated", ""));
        assert!(s.outbox.is_empty());
        assert!(s.pin_result(ticket, "Drive is full."));
        assert_eq!(
            s.outbox.pop_front().unwrap(),
            json!({"id":42,"ok":false,"error":"Drive is full."})
        );
        s.receive(ask, true, &mut events);
        assert!(!s.pin_result(ticket, ""));
        assert!(s.pin_result(events.pop().unwrap()["ticket"].as_str().unwrap(), ""));
        assert!(s.outbox.pop_front().unwrap()["ok"] == true);
        for bad in [
            json!({"asset":"A"}),
            json!({"relative":"../home.md"}),
            json!({"relative":"note.txt","cursor":{"line":0,"column":1}}),
        ] {
            let mut req = json!({"id":4,"cmd":"source_pin","cursor":{"line":1,"column":1}});
            req.as_object_mut()
                .unwrap()
                .extend(bad.as_object().unwrap().clone());
            s.receive(req, true, &mut events);
            assert!(events.is_empty());
            assert!(s.outbox.pop_front().unwrap()["ok"] == false);
        }
    }

    #[test]
    fn denies_hidden_launches_arbitrary_operations_and_bad_locators() {
        let (_d, mut s) = corner();
        for cmd in [
            "terminal",
            "codex",
            "chat_dock",
            "quick_find",
            "collect",
            "source_pin",
            "browser",
            "web_link",
            "go_corner",
            "exit",
            "search",
            "git-status",
            "git-diff",
        ] {
            let mut events = vec![];
            // Deliberately invalid dimensions also protect against launching
            // any real process if an active-view check regresses.
            s.receive(
                json!({"id":2,"cmd":cmd,"rows":0,"cols":0}),
                false,
                &mut events,
            );
            assert!(events.is_empty());
            let result = s.outbox.pop_front().unwrap();
            assert_eq!(result["error"], "Return to this work corner first.");
        }
        for cmd in [
            "import", "recover", "unpack", "export", "info", "open", "script", "input", "terminal",
        ] {
            assert_eq!(
                send(&mut s, json!({"id":3,"cmd":cmd,"text":"ignored"}))["ok"],
                false,
                "{cmd}"
            );
        }
        for rel in [
            "",
            r"..\other.txt",
            "../other.txt",
            "/outside.md",
            r"C:\readme.md",
            r"\\host\share\a.txt",
            "name:stream.txt",
            "foo/.GIT/data.txt",
            "foo./note.txt",
            "data\0.md",
        ] {
            assert!(s.locator(&json!({"relative":rel})).is_err());
        }
        assert!(
            s.locator(&json!({"relative":"a.md","asset":"extra"}))
                .is_err()
        );
        assert!(!s.terminal.running());
        assert!(s.jobs.is_empty());
    }

    #[test]
    fn confined_file_jobs_preserve_text_and_defend_against_lost_updates() {
        let (d, mut s) = corner();
        let text = "海の風 🌊\r\n</script>\n";
        let write = json!({"id":7,"cmd":"write","relative":"tide.md","project":d.path(),"create":true,"hash":"","text":text});
        let created = send(&mut s, write.clone());
        assert_eq!(created["ok"], true, "{created}");
        assert_eq!(created["data"]["bytes"], text.len());
        assert_eq!(send(&mut s, write)["ok"], false);
        assert!(!d.path().join("tide.md").exists());
        fs::write(d.path().join("outside.md"), "private").unwrap();
        let index = send(&mut s, json!({"id":8,"cmd":"index","project":d.path()}));
        assert_eq!(index["data"]["names"], json!(["tide.md"]));
        let read = send(&mut s, json!({"id":9,"cmd":"read","relative":"tide.md"}));
        assert_eq!(read["data"]["text"], text);
        let save = json!({"id":10,"cmd":"write","relative":"tide.md","text":"saved","hash":read["data"]["hash"]});
        assert_eq!(send(&mut s, save.clone())["ok"], true);
        let file = s.project.join("tide.md");
        fs::write(&file, "changed elsewhere").unwrap();
        assert_eq!(send(&mut s, save)["ok"], false);
        assert_eq!(fs::read_to_string(file).unwrap(), "changed elsewhere");
    }

    #[test]
    fn numbered_corners_are_scoped_to_active_view_and_six_slots() {
        let (_d, mut s) = corner();
        let mut events = vec![];
        for index in 0..6 {
            s.receive(
                json!({"id":8,"cmd":"go_corner","index":index,"key":"wrong"}),
                true,
                &mut events,
            );
            assert_eq!(
                events.pop(),
                Some(json!({"cmd":"go_corner","key":"desk","index":index}))
            );
            assert_eq!(s.outbox.pop_front().unwrap()["ok"], true);
        }
        for bad in [json!(-1), json!(6), json!("2"), json!(2.5), Value::Null] {
            s.receive(
                json!({"id":9,"cmd":"go_corner","index":bad}),
                true,
                &mut events,
            );
            assert!(events.is_empty());
            assert_eq!(s.outbox.pop_front().unwrap()["ok"], false);
        }
    }

    #[test]
    fn reviewed_link_uses_editor_context_and_an_explicit_target() {
        let (_d, mut s) = corner();
        let mut events = vec![];
        for (url, split) in [
            ("http://localhost:5173/preview?a=b#top", true),
            ("https://example.org/reference%20sheet", false),
        ] {
            s.receive(
                json!({"id":78,"cmd":"web_link","url":url,"paired":split,
                "key":"other","file":"do-not-forward"}),
                true,
                &mut events,
            );
            assert_eq!(
                events.pop(),
                Some(json!({"cmd":"web_link","url":url,"key":"desk","paired":split}))
            );
            assert_eq!(s.outbox.pop_front().unwrap()["ok"], true);
        }
        for url in [
            "",
            "   ",
            "/tmp/example",
            "file:///C:/file",
            "data:,test",
            "about:blank",
            "https://a:b@test.invalid/",
            "https:bad",
            "http://localhost:8888/a b",
            "http://localhost:8888/a\nb",
            "https://site.invalid\\escape",
            &format!("https://site.invalid/{}", "a".repeat(4096)),
        ] {
            s.receive(
                json!({"id":79,"cmd":"web_link","url":url,"paired":true}),
                true,
                &mut events,
            );
            assert!(events.is_empty());
            assert_eq!(s.outbox.pop_front().unwrap()["ok"], false);
        }
        for paired in [Value::Null, json!("true"), json!(0)] {
            assert_eq!(
                send(
                    &mut s,
                    json!({"id":80,"cmd":"web_link","url":"https://example.org/","paired":paired})
                )["ok"],
                false
            );
        }
    }

    #[test]
    fn pocket_and_browser_events_are_scoped_to_the_host_corner() {
        let (_d, mut s) = corner();
        let mut events = vec![];
        s.receive(
            json!({"id":7,"cmd":"browser","key":"other","url":"https://example.invalid"}),
            true,
            &mut events,
        );
        s.receive(json!({"id":8,"cmd":"collect","key":"other","relative":"src/sea.ts","project":"C:/","text":"ignored"}),true,&mut events);
        assert_eq!(
            events,
            vec![
                json!({"cmd":"browser","key":"desk"}),
                json!({"cmd":"collect","key":"desk","relative":"src/sea.ts"})
            ]
        );
        assert!(s.outbox.drain(..).all(|r| r["ok"] == true));
        s.authorize(&json!({"asset":"A","name":"a.md"})).unwrap();
        for request in [
            json!({"id":9,"cmd":"collect","asset":"A"}),
            json!({"id":10,"cmd":"collect","relative":"../outside.md"}),
            json!({"id":11,"cmd":"collect"}),
        ] {
            assert_eq!(send(&mut s, request)["ok"], false);
        }
    }

    #[test]
    fn island_document_writes_never_modify_the_source() {
        let (d, mut s) = corner();
        let source = d.path().join("source.md");
        fs::write(&source, "Original").unwrap();
        let item = files::execute(
            &jobs::Context::standalone(),
            d.path(),
            "import",
            &json!({"path":source}),
        )
        .unwrap();
        let asset = &item["asset"];
        let read = json!({"cmd":"read","asset":asset,"id":2});
        assert_eq!(send(&mut s, read.clone())["ok"], false);
        s.authorize(&item).unwrap();
        let initial = send(&mut s, read.clone());
        assert_eq!(initial["data"]["text"], "Original");
        let write = json!({"cmd":"write","asset":asset,"text":"Island copy","hash":initial["data"]["hash"],"id":3});
        assert_eq!(send(&mut s, write)["ok"], true);
        assert_eq!(send(&mut s, read)["data"]["text"], "Island copy");
        assert_eq!(fs::read_to_string(source).unwrap(), "Original");
    }

    #[test]
    fn nested_draft_creates_only_the_requested_project_directories() {
        let (d, mut s) = corner();
        let request = json!({"id":3,"cmd":"write","relative":"notes/day/🌊.md","project":d.path(),"hash":"","text":"wave","create":true});
        let saved = send(&mut s, request);
        assert_eq!(saved["ok"], true, "{saved}");
        assert_eq!(
            fs::read_to_string(s.project.join("notes/day/🌊.md")).unwrap(),
            "wave"
        );
        assert!(!d.path().join("notes").exists());
    }

    #[test]
    fn project_search_and_git_inspection_stay_bound_to_the_host() {
        let (d, mut s) = corner();
        let outside = d.path().join("outside");
        fs::create_dir(&outside).unwrap();
        fs::write(outside.join("elsewhere.md"), "Harbour").unwrap();
        fs::write(s.project.join("notes.md"), "☼ Harbour").unwrap();
        let found = send(
            &mut s,
            json!({"id":3,"cmd":"search","project":outside,"query":"harbour"}),
        );
        assert_eq!(found["data"]["matches"].as_array().unwrap().len(), 1);
        assert_eq!(found["data"]["matches"][0]["relative"], "notes.md");
        let _repo = git2::Repository::init(&s.project).unwrap();
        let status = send(&mut s, json!({"id":4,"cmd":"git-status","project":outside}));
        assert_eq!(status["data"]["entries"][0]["relative"], "notes.md");
        let preview = send(
            &mut s,
            json!({"id":5,"cmd":"git-diff","project":outside,"relative":"notes.md","group":"untracked"}),
        );
        assert_eq!(preview["data"]["modified"], "☼ Harbour");
        for file in [
            "../outside/elsewhere.md",
            ".git/index",
            "c:/there.md",
            "NUL.md",
            "src//file.txt",
            "a/./b.rs",
        ] {
            assert_eq!(
                send(
                    &mut s,
                    json!({"id":6,"cmd":"git-diff","relative":file,"group":"untracked"})
                )["ok"],
                false
            );
        }
        assert_eq!(
            send(&mut s, json!({"id":7,"cmd":"search-cancel"}))["ok"],
            true
        );
    }

    #[test]
    fn pane_state_roundtrips_only_positions_in_saved_tabs() {
        let (_d, mut s) = corner();
        let mut events = Vec::new();
        let mut scene = json!({"id":9,"cmd":"session","dirty":false,"files":[{"relative":"a.md"},{"relative":"b.rs"}],
            "layout":{"mode":"split","left":0.0,"right":1.0,"focus":1,"ratio":69,"aTop":200,
                "aColumn":589.0,"aLine":56,"bLine":-17,"bTop":2e10,"bColumn":128,"follow":false,
                "unknown":"should not persist","content":"never present"}});
        s.receive(scene.clone(), true, &mut events);
        let state = events.remove(0);
        assert_eq!(
            state["layout"],
            json!({"mode":"split","left":0,"right":1,"focus":1,"ratio":69,"follow":false,
            "aTop":200,"aColumn":589,"aLine":56,"bLine":1,"bTop":1_000_000_000,"bColumn":128})
        );
        assert_eq!(
            Session::new(&s.root, s.project.clone(), &state).initial["layout"],
            state["layout"]
        );
        scene["layout"] = json!({"mode":"markdown","left":1,"right":1,"ratio":94});
        assert_eq!(pane_layout(&scene["layout"], 2).unwrap()["ratio"], 80);
        assert!(pane_layout(&scene["layout"], 1).is_none());
        for invalid in [json!(-1), json!(0.5), json!("0"), json!(null)] {
            scene["layout"]["left"] = invalid;
            assert!(pane_layout(&scene["layout"], 2).is_none());
        }
        scene["layout"] = json!({"mode":"split","left":0,"right":0});
        assert!(
            tabs(&scene, vec![json!({"relative":"a.md"})])
                .get("layout")
                .is_none()
        );
    }

    #[test]
    fn only_numeric_cursor_position_and_wrap_enter_session_data() {
        let (_, mut s) = corner();
        let mut events = vec![];
        s.receive(json!({"id":8,"cmd":"session","files":[{"relative":"a.md","cursor":{"line":-9,"column":200.0,"text":"no"}}],"dirty":true,"wrap":true}),true,&mut events);
        assert_eq!(
            events[0]["files"][0],
            json!({"relative":"a.md","cursor":{"line":1,"column":200}})
        );
        assert_eq!(events[0]["wrap"], true);
    }

    #[test]
    fn offline_directories_still_identify_their_own_retained_editor() {
        let d = tempfile::tempdir().unwrap();
        let project = d.path().join("disconnected");
        let scene = json!({"key":"desk","project":project});
        let session = Session::new(d.path(), project.clone(), &scene);
        assert!(jobs::folder(d.path(), &scene).is_err());
        assert!(session.bound_to(d.path(), &scene));
        assert!(!session.bound_to(d.path(), &json!({"key":"other","project":project})));
        assert!(!session.bound_to(d.path(), &json!({"key":"desk","project":d.path()})));
        assert!(!session.bound_to(&project, &scene));
        let default = Session::new(d.path(), d.path().join("Studio"), &json!({"key":8}));
        assert!(default.bound_to(d.path(), &json!({"key":8,"project":""})));
    }

    #[test]
    fn dropping_an_editor_joins_accepted_writes() {
        let (_d, mut s) = corner();
        let file = s.project.join("final.txt");
        s.receive(json!({"id":2,"cmd":"write","relative":"final.txt","hash":"","create":true,"text":"saved"}),true,&mut vec![]);
        assert_eq!(s.jobs.len(), 1);
        drop(s);
        assert_eq!(fs::read_to_string(file).unwrap(), "saved");
    }
}
