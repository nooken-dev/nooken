//! Chromium surfaces are child windows. No webpage receives a native IPC handle.
use raw_window_handle::{HandleError, HasWindowHandle, RawWindowHandle, Win32WindowHandle, WindowHandle};
use serde_json::{Value, json};

use std::{
    num::NonZeroIsize,
    path::{Path, PathBuf},
    sync::mpsc::{self, Receiver, Sender},
};

use webview2_com::{AcceleratorKeyPressedEventHandler, Microsoft::Web::WebView2::Win32::COREWEBVIEW2_KEY_EVENT_KIND_KEY_DOWN};

use windows::Win32::{
    Foundation::HWND,
    System::Threading::GetCurrentThreadId,
    UI::{
        Input::KeyboardAndMouse::{GetKeyState, VK_CONTROL, VK_ESCAPE, VK_MENU, VK_SHIFT},
        WindowsAndMessaging::GetWindowThreadProcessId,
    },
};

use wry::{
    WebContext, WebView, WebViewBuilder, WebViewBuilderExtWindows, WebViewExtWindows,
    dpi::{PhysicalPosition, PhysicalSize},
};

mod address;
mod command;
mod page;
mod presentation;

use crate::web_native as native;
pub use address::is_http;
use address::{SearchProvider, destination, origin};
use page::ClippingDestination;
use webview2_com::Microsoft::Web::WebView2::Win32::ICoreWebView2Environment;
pub(crate) struct Parent(NonZeroIsize);

impl HasWindowHandle for Parent {
    fn window_handle(&self) -> Result<WindowHandle<'_>, HandleError> {
        // SAFETY: verified to belong to the calling thread; Godot owns the HWND
        // until the scene has closed its tabs. Wry uses it to create a child.
        unsafe { Ok(WindowHandle::borrow_raw(RawWindowHandle::Win32(Win32WindowHandle::new(self.0)))) }
    }
}

pub(crate) fn rect(a: [i32; 4]) -> wry::Rect {
    wry::Rect {
        position: PhysicalPosition::new(a[0], a[1]).into(),
        size: PhysicalSize::new(a[2].max(1) as u32, a[3].max(1) as u32).into(),
    }
}

fn errmsg<E: std::fmt::Display>(e: E) -> String {
    e.to_string()
}

pub(crate) fn game_window(parent: i64) -> Result<Parent, String> {
    let parent = Parent(NonZeroIsize::new(parent as isize).ok_or("The game window is missing.")?);

    // SAFETY: only compare the thread ID. Don't pass arbitrary windows to Wry.
    if unsafe { GetWindowThreadProcessId(HWND(parent.0.get() as *mut _), None) != GetCurrentThreadId() } {
        return Err("The browser must be created on the game window's thread.".into());
    }

    Ok(parent)
}

#[derive(Default)]
struct Deck {
    tabs: Vec<Tab>,
    current: usize,
}

struct Popout {
    tab: Tab,
    origin: String,
    index: usize,
}

struct Tab {
    id: u32,
    profile: String,
    view: Option<WebView>,
    title: String,
    url: String,
    zoom: f64,
    site: String,
    loading: bool,
    search: native::Search,
    opener: Option<u32>,
    pinned: bool,
    muted: bool,
    audible: bool,
    has_page: bool,
}

type SiteZoom = std::collections::BTreeMap<String, f64>;

// Empty is the original shared island profile. User-provided names, folder
// paths and raw project ids are never used as profile path components.
fn profile_path(root: &Path, key: &str) -> PathBuf {
    let base = root.join("Browser");

    if key.is_empty() {
        base
    } else {
        root.join("WebCorners").join(blake3::hash(key.as_bytes()).to_hex().as_str())
    }
}

#[derive(Default)]
struct WebProfile {
    context: Option<WebContext>,
    zooms: SiteZoom,
}

impl WebProfile {
    fn context(&mut self, root: &Path, key: &str) -> &mut WebContext {
        self.context.get_or_insert_with(|| WebContext::new(Some(profile_path(root, key))))
    }
}

impl Tab {
    fn summary(&self) -> Value {
        json!({
            "title":self.title,"id":self.id,"url":self.url,"zoom":self.zoom,"loading":self.loading,
            "pinned":self.pinned,"audible":self.audible,"muted":self.muted,"pending":self.view.is_none()
        })
    }

    fn live(&self) -> Result<&WebView, String> {
        self.view.as_ref().ok_or_else(|| "Select this tab to load it.".to_string())
    }

    fn refresh(&mut self, settings: &SiteZoom) {
        let Some(view) = self.view.as_ref() else {
            return;
        };

        if self.loading {
            return;
        }

        if let Ok(url) = view.url()
            && url != self.url
            && is_http(&url)
        {

            self.url = url;
            self.site.clear();

        }

        if self.site.is_empty() {
            self.site = origin(&self.url);
        }

        let expected = settings.get(&self.site).copied().unwrap_or(1.);

        if (expected - self.zoom).abs() > 0.001 && view.zoom(expected).is_ok() {
            self.zoom = expected
        }
    }
}

pub(crate) enum Notice {
    Scale(String, String, f64),
    Sound(u32, bool),
    Title(u32, String),
    Icon(u32, Vec<u8>),
    Load(u32, bool),
    Popup(native::Popup),
    Closed(u32),
    Shortcut(u32, &'static str),
    Document(u32),
    Started(crate::downloads::Delivery),
    DownloadError(String),
    Printed(PathBuf, bool, String),
    Cleared(bool),
    Site(Value),
}

struct Clipping {
    source: u32,
    workspace: String,
    url: String,
    title: String,
    receiver: ClippingDestination,
    text: String,
}

pub struct Browser {
    host: i64,
    root: PathBuf,
    #[cfg(debug_assertions)]
    probe: (Sender<Value>, Receiver<Value>),
    clips: (Sender<Clipping>, Receiver<Clipping>),
    tabs: Vec<Tab>,
    workspace: String,
    provider: SearchProvider,
    scope: String,
    dormant: std::collections::HashMap<String, Deck>,
    floating: Option<Popout>,
    reference: Option<u32>,
    cleaner: Option<WebView>,
    profiles: std::collections::HashMap<String, WebProfile>,
    current: usize,
    visible: bool,
    clearing: Option<String>,
    printing: usize,
    downloads: crate::downloads::Transfers,
    next: u32,
    tx: Sender<Notice>,
    rx: Receiver<Notice>,
    bounds: [i32; 4],
}

impl Default for Browser {
    fn default() -> Self {
        let (tx, rx) = mpsc::channel();

        Self {
            host: 0,
            root: PathBuf::new(),
            #[cfg(debug_assertions)]
            probe: mpsc::channel(),
            clips: mpsc::channel(),
            tabs: vec![],
            workspace: String::new(),
            provider: SearchProvider::default(),
            scope: String::new(),
            dormant: Default::default(),
            floating: None,
            reference: None,
            cleaner: None,
            profiles: Default::default(),
            current: 0,
            visible: false,
            clearing: None,
            printing: 0,
            downloads: Default::default(),
            next: 1,
            tx,
            rx,
            bounds: [0, 0, 100, 100],
        }
    }
}

impl Browser {
    fn create(&mut self, parent: i64, root: &Path, input: &str) -> Result<(), String> {
        self.create_view(parent, root, destination(input, self.provider)?, None)
    }

    fn create_view(
        &mut self,
        parent: i64,
        root: &Path,
        url: String,
        opener: Option<(u32, ICoreWebView2Environment)>,
    ) -> Result<(), String> {
        if self.tabs.len() >= 512 {
            return Err("Close a tab before opening another.".into());
        }

        if opener.is_some() && self.tabs.iter().filter(|t| t.opener.is_some()).count() >= 12 {
            return Err("Close a popup before opening another.".into());
        }

        let id = self.next;

        self.next += 1;

        let opener_id = opener.as_ref().map(|v| v.0);
        let view = self.build_view(parent, root, &url, id, opener.map(|v| v.1))?;

        self.tabs.push(Tab {
            id,
            profile: self.scope.clone(),
            view: Some(view),
            url,
            title: "Opening…".into(),
            loading: true,
            zoom: 1.,
            site: String::new(),
            search: Default::default(),
            opener: opener_id,
            pinned: false,
            muted: false,
            audible: false,
            has_page: false,
        });

        self.select(self.tabs.len() - 1)
    }

    // Restore titles, pins and order without contacting every previously open
    // site. Only selecting a tab or comparing it creates a WebView2 controller.
    fn restore(&mut self, session: &str) -> Result<(), String> {
        if !self.tabs.is_empty() {
            return Err("This workspace already has tabs.".into());
        }

        let old: Value = serde_json::from_str(session).map_err(errmsg)?;
        let urls = old["urls"].as_array().ok_or("No saved URLs in this corner.")?;
        let titles = old["titles"].as_array();
        let pins = old["pins"].as_f64().unwrap_or_default() as usize;
        let selected = old["current"].as_f64().unwrap_or_default() as usize;

        for (index, url) in urls.iter().enumerate() {

            let Some(url) = url.as_str().filter(|s| is_http(s)) else {
                continue;
            };

            let label = titles
                .and_then(|names| names.get(index))
                .and_then(Value::as_str)
                .filter(|s| !s.trim().is_empty() && *s != "Opening…")
                .unwrap_or(url);
            let id = self.next;

            self.next += 1;

            self.tabs.push(Tab {
                id,
                profile: self.scope.clone(),
                view: None,
                url: url.to_owned(),
                title: label.chars().take(512).collect(),
                loading: false,
                zoom: 1.,
                site: String::new(),
                search: Default::default(),
                opener: None,
                pinned: index < pins,
                muted: old["muted"][index].as_bool().unwrap_or(false),
                audible: false,
                has_page: false,
            });

            if index <= selected {
                self.current = self.tabs.len() - 1;
            }

        }

        Ok(())
    }

    fn ensure(&mut self, index: usize) -> Result<(), String> {
        let tab = self.tabs.get(index).ok_or("That tab has closed.")?;

        if tab.view.is_some() {
            return Ok(());
        }

        let (url, id) = (tab.url.clone(), tab.id);
        let root = self.root.clone();
        let view = self.build_view(self.host, &root, &url, id, None)?;

        if self.tabs[index].muted {
            native::set_muted(&view, true).map_err(errmsg)?;
        }

        self.tabs[index].view = Some(view);
        self.tabs[index].loading = true;
        Ok(())
    }

    fn build_view(
        &mut self,
        parent: i64,
        root: &Path,
        url: &str,
        id: u32,
        environment: Option<ICoreWebView2Environment>,
    ) -> Result<WebView, String> {
        let parent = game_window(parent)?;
        let hwnd = parent.0.get() as i64;
        let origin = self.workspace.clone();
        let (title, load) = (self.tx.clone(), self.tx.clone());
        let context = self.profiles.entry(self.scope.clone()).or_default().context(root, &self.scope);
        let builder = WebViewBuilder::new_with_web_context(context);
        let child = environment.is_some();

        let builder = if let Some(env) = environment {
            builder.with_environment(env)
        } else {
            builder.with_url(url)
        };

        let view = builder
            .with_bounds(rect(self.bounds))
            .with_visible(false)
            .with_focused(false)
            .with_hotkeys_zoom(false)
            .with_navigation_handler(move |u| is_http(&u) || (child && u == "about:blank"))
            .with_on_page_load_handler(move |phase, _| {
                let _ = load.send(Notice::Load(id, matches!(phase, wry::PageLoadEvent::Started)));
            })
            .with_document_title_changed_handler(move |s| {
                let _ = title.send(Notice::Title(id, s));
            })
            .build_as_child(&parent)
            .map_err(errmsg)?;

        native::attach(&view, id, hwnd, root.to_owned(), self.tx.clone()).map_err(errmsg)?;
        native::monitor_sound(&view, id, self.tx.clone()).map_err(errmsg)?;
        crate::downloads::attach(&view, root, origin, id, self.tx.clone()).map_err(errmsg)?;

        let tx = self.tx.clone();

        let handler = AcceleratorKeyPressedEventHandler::create(Box::new(move |_, args| {

            if let Some(args) = args {

                let (mut key, mut kind) = (0, Default::default());

                // SAFETY: these event args are live on the controller's UI thread.
                unsafe {

                    args.KeyEventKind(&mut kind)?;
                    args.VirtualKey(&mut key)?;

                    if kind == COREWEBVIEW2_KEY_EVENT_KIND_KEY_DOWN {

                        let action = if key == VK_ESCAPE.0 as u32 {
                            Some("escape")
                        } else if key == 122 {
                            Some("theater")
                        } else if key == 123 {
                            Some("devtools")
                        } else if key == 114 {
                            Some(if GetKeyState(VK_SHIFT.0 as i32) < 0 {
                                "find_prev"
                            } else {
                                "find_next"
                            })
                        } else if GetKeyState(VK_CONTROL.0 as i32) < 0 && GetKeyState(VK_MENU.0 as i32) < 0 {
                            // Windows also sends Ctrl+Alt while typing with AltGr.
                            (key == 75 && GetKeyState(VK_SHIFT.0 as i32) >= 0).then_some("quick_find")
                        } else if GetKeyState(VK_CONTROL.0 as i32) < 0 {
                            match key {
                                73 if GetKeyState(VK_SHIFT.0 as i32) < 0 => Some("devtools"),
                                65 if GetKeyState(VK_SHIFT.0 as i32) < 0 => Some("tabs"),
                                70 => Some("find"),
                                77 => Some("mute"),
                                #[cfg(not(feature = "godot"))]
                                75 if GetKeyState(VK_SHIFT.0 as i32) < 0 => Some("editor"),
                                74 if GetKeyState(VK_SHIFT.0 as i32) < 0 => Some("codex"),
                                83 if GetKeyState(VK_SHIFT.0 as i32) < 0 => Some("compare"),
                                88 if GetKeyState(VK_SHIFT.0 as i32) < 0 => Some("photograph"),
                                85 if GetKeyState(VK_SHIFT.0 as i32) < 0 => Some("tray"),
                                81 if GetKeyState(VK_SHIFT.0 as i32) < 0 => Some("island"),
                                76 => Some("address"),
                                84 if GetKeyState(VK_SHIFT.0 as i32) < 0 => Some("reopen"),
                                84 => Some("new"),
                                87 => Some("close"),
                                72 => Some("history"),
                                74 => Some("downloads"),
                                66 if GetKeyState(VK_SHIFT.0 as i32) < 0 => Some("favorites_bar"),
                                79 if GetKeyState(VK_SHIFT.0 as i32) < 0 => Some("favorites"),
                                80 if GetKeyState(VK_SHIFT.0 as i32) < 0 => Some("pip"),

                                49..=54 if GetKeyState(VK_SHIFT.0 as i32) < 0 => {
                                    Some(["corner1", "corner2", "corner3", "corner4", "corner5", "corner6"][(key - 49) as usize])
                                }

                                49..=57 => Some(["1", "2", "3", "4", "5", "6", "7", "8", "9"][(key - 49) as usize]),
                                9 if GetKeyState(VK_SHIFT.0 as i32) < 0 => Some("previous"),
                                9 => Some("next"),
                                187 | 107 => Some("larger"),
                                189 | 109 => Some("smaller"),
                                48 => Some("normal"),
                                68 => Some("pin"),
                                _ => None,
                            }
                        } else {
                            None
                        };

                        if let Some(cmd) = action {

                            // Esc also belongs to sites. It dismisses their dialogs,
                            // chat suggestions and page-level fullscreen.
                            if cmd != "escape" {
                                args.SetHandled(true)?;
                            }

                            let _ = tx.send(Notice::Shortcut(id, cmd));

                        }

                    }

                }

            }

            Ok(())

        }));

        // SAFETY: WebView2 holds the callback until this controller is released.
        unsafe { view.controller().add_AcceleratorKeyPressed(&handler, &mut 0) }.map_err(errmsg)?;
        Ok(view)
    }

    /// A page photo belongs to a visible web controller at the time of
    /// the gesture. Never resolve a moved or closed tab by its old index.
    pub(crate) fn photo_view(&self, workspace: &str, id: i64, url: &str) -> Option<&WebView> {
        let id = u32::try_from(id).ok()?;

        if !self.visible || self.workspace != workspace || !is_http(url) {
            return None;
        }

        let tab = if self.reference == Some(id) {
            self.tabs.iter().find(|t| t.id == id)?
        } else {
            self.tabs.get(self.current)?
        };

        if tab.id != id || tab.loading || tab.url != url {
            return None;
        }

        tab.view.as_ref()
    }

    pub(crate) fn presented_view(&self) -> Option<&WebView> {
        self.tabs.get(self.current).filter(|_| self.visible).and_then(|t| t.view.as_ref())
    }

    /// Move an existing controller between projects without navigating or
    /// detaching it from the browser profile. Called only while switching
    /// corners, after parking the old deck and before showing the new one.
    fn receive_tab(&mut self, param: &str) -> Result<(), String> {
        let request: Value = serde_json::from_str(param).map_err(errmsg)?;
        let source = request["from"].as_str().ok_or("Choose the previous corner.")?;
        let id = request["id"]
            .as_u64()
            .and_then(|n| u32::try_from(n).ok())
            .ok_or("Choose a tab to move.")?;

        if source.is_empty() || source == self.workspace || self.visible {
            return Err("Switch to the other corner before moving the tab.".into());
        }

        if self.tabs.len() >= 512 {
            return Err("That corner already has 512 tabs.".into());
        }

        let deck = self.dormant.get_mut(source).ok_or("That corner is no longer open.")?;
        let index = deck
            .tabs
            .iter()
            .position(|tab| tab.id == id)
            .ok_or("That tab has closed or moved.")?;

        if deck.tabs[index].profile != self.scope {
            return Err("These corners have separate website sign-ins. Open the address in a new tab instead.".into());
        }

        if !is_http(&deck.tabs[index].url) {
            return Err("Open a webpage before moving this tab.".into());
        }

        let mut tab = deck.tabs.remove(index);

        deck.current = (deck.current - usize::from(index < deck.current)).min(deck.tabs.len().saturating_sub(1));
        tab.search.end();

        self.current = if tab.pinned {
            self.tabs.iter().take_while(|tab| tab.pinned).count()
        } else {
            self.tabs.len()
        };

        self.tabs.insert(self.current, tab);
        Ok(())
    }

    // Materialize state for the tab chooser and for durable session saves
    // only. The frequent browser status poll does not traverse other decks.
    fn sleeping_decks(&self) -> Value {
        let mut snapshots = json!({});

        for (key, deck) in &self.dormant {

            let tabs: Vec<_> = deck.tabs.iter().map(Tab::summary).collect();

            snapshots[key] = json!({"tabs":tabs,"current":deck.current});

        }

        snapshots
    }

    fn move_tab(&mut self, from: usize, requested: Option<usize>) -> Result<(), String> {
        if from >= self.tabs.len() {
            return Err("Choose an open tab.".into());
        }

        let current = self.tabs[self.current].id;
        let mut t = self.tabs.remove(from);
        let pins = self.tabs.iter().take_while(|t| t.pinned).count();

        let index = if let Some(to) = requested {
            if t.pinned { to.min(pins) } else { to.clamp(pins, self.tabs.len()) }
        } else {

            t.pinned = !t.pinned;
            pins

        };

        self.tabs.insert(index, t);
        self.current = self.tabs.iter().position(|t| t.id == current).unwrap_or_default();
        Ok(())
    }

    fn select(&mut self, index: usize) -> Result<(), String> {
        self.ensure(index)?;

        let view = self.tabs[index].live()?;

        view.set_bounds(rect(self.bounds)).map_err(errmsg)?;
        view.set_visible(true).map_err(errmsg)?;

        if self.current != index
            && let Some(old) = self.tabs.get(self.current).and_then(|t| t.view.as_ref())
        {
            let _ = old.set_visible(false);
        }

        self.current = index;
        self.visible = true;

        if self.reference == Some(self.tabs[index].id) {
            self.reference = None;
        }

        Ok(())
    }

    fn hide(&mut self) {
        if let Some(view) = self.tabs.get(self.current).and_then(|tab| tab.view.as_ref()) {

            let _ = view.set_visible(false);
            let _ = view.focus_parent();

        }

        self.visible = false;
    }

    fn detach_reference(&mut self) {
        if let Some(id) = self.reference.take()
            && let Some(view) = self.tabs.iter().find(|t| t.id == id).and_then(|t| t.view.as_ref())
        {
            let _ = view.set_visible(false);
        }
    }

    fn set_reference(&mut self, param: &str, bounds: [i32; 4]) -> Result<(), String> {
        if param.is_empty() {

            self.detach_reference();
            return Ok(());

        }

        let id: u32 = param.parse().map_err(errmsg)?;

        if self.tabs.get(self.current).is_some_and(|t| t.id == id) {
            return Err("Choose a different tab for comparison.".into());
        }

        let index = self.tabs.iter().position(|t| t.id == id).ok_or("The other tab closed.")?;

        self.ensure(index)?;

        if self.reference != Some(id) {
            self.detach_reference();
        }

        let view = self.tabs[index].live()?;

        view.set_bounds(rect(bounds)).map_err(errmsg)?;
        view.set_visible(true).map_err(errmsg)?;
        self.reference = Some(id);
        Ok(())
    }

    fn closed_by_webpage(&mut self, id: u32, events: &mut Vec<Value>) {
        if self.reference == Some(id) {
            self.reference = None;
        }

        if let Some(i) = self.tabs.iter().position(|t| t.id == id) {

            let prior = self.tabs.remove(i);

            self.downloads.retire(id, prior.view);

            if self.tabs.is_empty() {

                self.current = 0;
                self.visible = false;

            } else if self.current == i {

                let n = self
                    .tabs
                    .iter()
                    .position(|t| Some(t.id) == prior.opener)
                    .unwrap_or(i.min(self.tabs.len() - 1));

                self.current = n;

                if self.visible
                    && self.select(n).is_ok()
                    && let Some(view) = &self.tabs[n].view
                {
                    let _ = view.focus();
                }

            } else if self.current > i {
                self.current -= 1;
            }

            events.push(json!({"cmd":"closed"}));

        } else if self.floating.as_ref().is_some_and(|p| p.tab.id == id) {

            self.floating = None;
            events.push(json!({"cmd":"pip_closed"}));

        } else {
            for deck in self.dormant.values_mut() {
                if let Some(i) = deck.tabs.iter().position(|t| t.id == id) {

                    let closed = deck.tabs.remove(i);

                    self.downloads.retire(id, closed.view);
                    deck.current = (deck.current - usize::from(deck.current > i)).min(deck.tabs.len().saturating_sub(1));
                    break;

                }
            }
        }
    }

    fn toggle_mute(&mut self, id: u32) -> Result<(), String> {
        let tab = self.by_id(id).ok_or("This tab is no longer open.")?;
        let changed = !tab.muted;

        if let Some(view) = &tab.view {
            native::set_muted(view, changed).map_err(errmsg)?;
        }

        tab.muted = changed;
        Ok(())
    }

    fn by_id(&mut self, id: u32) -> Option<&mut Tab> {
        self.tabs
            .iter_mut()
            .chain(self.dormant.values_mut().flat_map(|deck| deck.tabs.iter_mut()))
            .chain(self.floating.iter_mut().map(|f| &mut f.tab))
            .find(|i| i.id == id)
    }

    /// Controllers remain alive when a corner is put away. Include their
    /// sound in the island mix without bringing any page to the foreground.
    fn audible(&self) -> bool {
        self.tabs
            .iter()
            .chain(self.dormant.values().flat_map(|deck| deck.tabs.iter()))
            .chain(self.floating.iter().map(|f| &f.tab))
            .any(|tab| tab.audible && !tab.muted)
    }

    pub fn poll(&mut self) -> Value {
        let mut events = vec![];

        #[cfg(debug_assertions)]
        while let Ok(metrics) = self.probe.1.try_recv() {
            events.push(json!({"cmd":"probe","metrics":metrics}));
        }

        while let Ok(Clipping {
            source,
            workspace,
            url,
            title,
            receiver,
            text,
        }) = self.clips.1.try_recv()
        {
            if self.workspace == workspace && self.tabs.get(self.current).is_some_and(|t| t.id == source && t.url == url) {
                events.push(
                    json!({"cmd":"clip","source":source,"workspace":workspace,"url":url,"title":title,"receiver":receiver,"text":text}),
                )
            }
        }

        while let Ok(n) = self.rx.try_recv() {
            match n {
                Notice::Scale(profile, site, value) => {

                    let zooms = &mut self.profiles.entry(profile.clone()).or_default().zooms;

                    if (value - 1.).abs() < 0.001 {
                        zooms.remove(&site);
                    } else {
                        zooms.insert(site.clone(), value);
                    }

                    events.push(json!({"cmd":"zoom_saved","site":site,"value":value,"profile":profile}));

                }

                Notice::Icon(id, bytes) => {

                    use base64::Engine;

                    if self.by_id(id).is_some() {
                        events.push(json!({"cmd":"icon","id":id,"png":base64::engine::general_purpose::STANDARD.encode(bytes)}));
                    }

                }

                Notice::Sound(id, audio) => {
                    if let Some(tab) = self.by_id(id) {
                        tab.audible = audio;
                    }
                }

                Notice::Title(id, t) => {
                    if let Some(tab) = self.by_id(id) {
                        tab.title = t;
                    }
                }

                Notice::Load(id, l) => {
                    if let Some(tab) = self.by_id(id) {

                        tab.loading = l;

                        if !l {

                            if let Some(view) = &tab.view
                                && let Ok(url) = view.url()
                                && is_http(&url)
                            {
                                tab.url = url;
                            }

                            tab.site.clear();

                        }

                    }
                }

                Notice::Shortcut(id, cmd) => {
                    if self.floating.as_ref().is_some_and(|f| f.tab.id == id) {
                        if matches!(cmd, "escape" | "close" | "pip") {
                            events.push(json!({"cmd":"pip_back"}))
                        } else if cmd == "mute" {
                            let _ = self.toggle_mute(id);
                        }
                    } else if self.reference == Some(id) {
                        events.push(json!({"cmd":cmd,"source":id,"workspace":self.workspace,"reference":true}))
                    } else if self.visible && self.tabs.get(self.current).is_some_and(|t| t.id == id) {
                        events.push(json!({"cmd":cmd, "source":id, "workspace":self.workspace}))
                    }
                }

                Notice::Popup(p) => {

                    let Some(current) = self.tabs.iter().find(|t| t.id == p.id) else {
                        continue;
                    };

                    if self.reference != Some(p.id) && (!self.visible || self.tabs[self.current].id != p.id) {
                        continue;
                    }

                    let Some(env) = current.view.as_ref().map(|v| v.environment()) else {
                        continue;
                    };

                    let result = self.create_view(p.parent, &p.root, p.uri.clone(), Some((p.id, env)));

                    if let Err(problem) = result {

                        events.push(json!({"cmd":"error","error":problem}));
                        continue;

                    }

                    let Some(child) = self.tabs[self.current].view.as_ref() else {
                        continue;
                    };

                    if p.connect(child).is_err() {
                        let _ = child.load_url(&p.uri);
                    }

                    let _ = child.focus();

                    events.push(json!({"cmd":"opened"}))

                }

                Notice::Closed(id) => self.closed_by_webpage(id, &mut events),
                Notice::Site(payload) => events.push(payload),

                Notice::Cleared(ok) => {

                    let Some(profile) = self.clearing.take() else {
                        continue;
                    };

                    self.cleaner = None;

                    if ok && let Some(p) = self.profiles.get_mut(&profile) {
                        p.zooms.clear();
                    }

                    events.push(json!({"cmd":"cleared","ok":ok,"profile":profile}))

                }

                Notice::Printed(path, ok, origin) => {

                    self.printing = self.printing.saturating_sub(1);
                    events.push(json!({"cmd":"download","print":true,"ok":ok,"path":path,"workspace":origin}))

                }

                Notice::Document(id) => {
                    if let Some(tab) = self.by_id(id) {
                        tab.has_page = true;
                    }
                }

                Notice::Started(mut item) => {

                    let id = item.tab;

                    // A live controller can change corners after creation.
                    // Only future deliveries follow it. Existing jobs retain
                    // their original project and sorter.
                    if self.tabs.iter().any(|t| t.id == id) {
                        item.from.clone_from(&self.workspace);
                    } else if let Some(pop) = self.floating.as_ref().filter(|f| f.tab.id == id) {
                        item.from.clone_from(&pop.origin);
                    } else if let Some((key, _)) = self.dormant.iter().find(|(_, d)| d.tabs.iter().any(|t| t.id == id)) {
                        item.from.clone_from(key);
                    }

                    self.downloads.start(item);

                    // A direct attachment has no document to display or restore.
                    // Retain a real originating page, even if it is still loading.
                    if self.by_id(id).is_some_and(|tab| !tab.has_page) {
                        self.closed_by_webpage(id, &mut events);
                    }

                }

                Notice::DownloadError(error) => events.push(json!({"cmd":"error","error":error})),
            }
        }

        let downloads = self.downloads.poll(&mut events);
        let mut back = false;
        let mut forward = false;
        let backup = SiteZoom::new();
        let zooms = self.profiles.get(&self.scope).map_or(&backup, |profile| &profile.zooms);
        let mut search = [0, 0];
        let mut full = false;

        if let Some(tab) = self.tabs.get_mut(self.current) {

            tab.refresh(zooms);
            search = tab.search.status();

            if let Some(view) = &tab.view {

                full = native::full(view);
                back = view.can_go_back().unwrap_or(false);
                forward = view.can_go_forward().unwrap_or(false);

            }

        }

        let reference = self.tabs.iter_mut().find(|tab| Some(tab.id) == self.reference).and_then(|tab| {

            tab.refresh(zooms);

            let view = tab.view.as_ref()?;

            Some(json!({"id":tab.id,"back":view.can_go_back().unwrap_or(false),
                "forward":view.can_go_forward().unwrap_or(false),"full":native::full(view)}))

        });

        if let Some(pip) = &mut self.floating {

            let settings = self.profiles.get(&pip.tab.profile).map_or(&backup, |profile| &profile.zooms);

            pip.tab.refresh(settings);

        }

        let tabs: Vec<_> = self.tabs.iter().map(Tab::summary).collect();
        let pip=self.floating.as_ref().map(|f|json!({"workspace":f.origin,"title":f.tab.title,"url":f.tab.url,"id":f.tab.id,"index":f.index,"pinned":f.tab.pinned,"muted":f.tab.muted,"audible":f.tab.audible}));

        json!({"audible":self.audible(),"downloads":downloads,"reference":reference,"profile":self.scope,"clearing":self.clearing.is_some(),"printing":self.printing,"find":search,"full":full,"workspace":self.workspace,"pip":pip,"tabs":tabs,"current":self.current,"events":events,"visible":self.visible,"back":back,"forward":forward})
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn audible_pages_include_other_corners_and_pip_but_ignore_mute() {
        let mut browser = Browser::default();

        browser.command(Path::new("."), 0, "workspace", "studio", [0; 4]).unwrap();
        browser
            .command(Path::new("."), 0, "restore", r#"{"urls":["https://example.org/"]}"#, [0; 4])
            .unwrap();

        assert!(!browser.audible());

        browser.tx.send(Notice::Sound(1, true)).unwrap();

        assert_eq!(browser.poll()["audible"], true);

        browser.command(Path::new("."), 0, "workspace", "quiet", [0; 4]).unwrap();

        assert_eq!(browser.poll()["audible"], true);

        browser.by_id(1).unwrap().muted = true;

        assert!(!browser.audible());

        let mut tab = browser.dormant.get_mut("studio").unwrap().tabs.pop().unwrap();

        tab.muted = false;

        browser.floating = Some(Popout {
            tab,
            origin: "studio".into(),
            index: 0,
        });

        assert!(browser.audible());

        browser.tx.send(Notice::Sound(1, false)).unwrap();

        assert_eq!(browser.poll()["audible"], false);
    }

    #[test]
    fn individual_sign_ins_bind_sleeping_tabs_and_follow_their_own_zoom() {
        let mut b = Browser::default();
        let root = Path::new("sample");

        assert_eq!(profile_path(root, ""), root.join("Browser"));

        let folder = profile_path(root, "..\\..\\not a path");

        assert_eq!(folder.parent(), Some(root.join("WebCorners").as_path()));

        assert_ne!(folder, profile_path(root, "other"));

        assert!(b.command(root, 0, "workspace_local", "", [0; 4]).is_err());

        let session = r#"{"urls":["https://example.com/"]}"#;

        b.command(root, 0, "workspace", "studio", [0; 4]).unwrap();
        b.command(root, 0, "restore", session, [0; 4]).unwrap();
        b.command(root, 0, "zooms", r#"{"https://example.com":1.4}"#, [0; 4]).unwrap();

        let status = b.command(root, 0, "workspace_local", "paper", [0; 4]).unwrap();

        assert_eq!(status["profile"], "paper");

        assert!(b.receive_tab(r#"{"id":1,"from":"studio"}"#).is_err());

        b.command(root, 0, "restore", session, [0; 4]).unwrap();
        b.command(root, 0, "zooms", r#"{"https://example.com":0.8}"#, [0; 4]).unwrap();

        assert_eq!(b.profiles[""].zooms["https://example.com"], 1.4);
        assert_eq!(b.profiles["paper"].zooms["https://example.com"], 0.8);

        assert!(b.command(root, 0, "workspace", "paper", [0; 4]).is_err());

        assert_eq!(b.tabs[0].profile, "paper");

        assert!(b.command(root, 0, "workspace_local", "studio", [0; 4]).is_err());

        b.clearing = Some("paper".into());
        b.command(root, 0, "workspace", "studio", [0; 4]).unwrap();

        assert!(b.receive_tab(r#"{"id":2,"from":"paper"}"#).is_err());

        b.tx.send(Notice::Cleared(true)).unwrap();

        assert_eq!(b.poll()["events"][0]["profile"], "paper");

        assert!(b.profiles["paper"].zooms.is_empty());
        assert!(!b.profiles[""].zooms.is_empty());

        assert_eq!(b.tabs[0].id, 1);
        assert_eq!(b.dormant["paper"].tabs[0].id, 2);
    }

    #[test]
    fn send_parked_tabs_keeps_ids_selection_and_pinned_boundary() {
        let mut browser = Browser::default();
        let mut call = |cmd: &str, value: &str| browser.command(Path::new("."), 0, cmd, value, [0; 4]);

        call("workspace", "desk").unwrap();

        let old = call(
            "restore",
            r#"{"urls":["https://example.com/1","https://example.com/2","https://example.com/3"],"muted":[true],"current":1,"pins":1}"#,
        )
        .unwrap();

        assert_eq!(old["tabs"][0]["id"], 1);

        call("workspace", "home").unwrap();
        call(
            "restore",
            r#"{"urls":["https://example.com/4","https://example.com/5"],"current":1,"pins":1}"#,
        )
        .unwrap();

        for bad in [
            r#"{"from":"desk","id":4}"#,
            r#"{"from":"home","id":5}"#,
            r#"{"from":"other","id":1}"#,
        ] {
            assert!(call("receive_tab", bad).is_err());
        }

        let current = call("receive_tab", r#"{"from":"desk","id":1}"#).unwrap();

        assert_eq!(current["current"], 1);
        assert_eq!(current["tabs"][1], old["tabs"][0]);
        assert_eq!(current["others"]["desk"]["current"], 0);
        assert_eq!(current["others"]["desk"]["tabs"][0], old["tabs"][1]);

        let moved = call("receive_tab", r#"{"from":"desk","id":2}"#).unwrap();

        assert_eq!(moved["tabs"][3], old["tabs"][1]);
        assert_eq!(moved["others"]["desk"]["current"], 0);

        assert!(call("receive_tab", r#"{"from":"desk","id":2}"#).is_err());

        let last = call("receive_tab", r#"{"from":"desk","id":3}"#).unwrap();

        assert_eq!(last["others"]["desk"]["tabs"], json!([]));
        assert_eq!(last["current"], 4);

        assert!(last["tabs"].as_array().unwrap().iter().all(|t| t["pending"] == true));
    }

    #[test]
    fn destinations() {
        assert_eq!(
            destination("puffin bay", SearchProvider::Google).unwrap(),
            "https://www.google.com/search?q=puffin+bay"
        );

        let destination = |input: &str| destination(input, SearchProvider::default());

        assert_eq!(destination("example.org").unwrap(), "https://example.org/");
        assert_eq!(destination("localhost:4173").unwrap(), "http://localhost:4173/");
        assert_eq!(destination("homeassistant:8123").unwrap(), "http://homeassistant:8123/");
        assert_eq!(
            destination("site:docs.rs aes").unwrap(),
            "https://duckduckgo.com/?q=site%3Adocs.rs+aes"
        );
        assert_eq!(origin("https://LOCALHOST:8001/studio"), "https://localhost:8001");
        assert_eq!(origin("file:///C:/"), "");
        assert_eq!(destination("local tides").unwrap(), "https://duckduckgo.com/?q=local+tides");

        for raw in [
            "javascript:alert(1)",
            "file:///D:/",
            "data:text/html,test",
            "http://name:secret@example.com",
            "",
        ] {
            assert!(destination(raw).is_err(), "{raw}");
        }
    }
}
