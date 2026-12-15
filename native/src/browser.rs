//! The only native child surface is the web content. GameOS owns its toolbar.
//! No page has an IPC endpoint, file API, or access to Bevy's world.
use crate::{island::{Island,Mode},vault::data_dir};
use bevy::{prelude::Entity, winit::WINIT_WINDOWS};
use bevy_egui::egui;
use std::{path::PathBuf, sync::mpsc::{self, Receiver, Sender}};
use url::Url;
use webview2_com::{
    AcceleratorKeyPressedEventHandler,
    Microsoft::Web::WebView2::Win32::COREWEBVIEW2_KEY_EVENT_KIND_KEY_DOWN,
};
use windows::Win32::UI::Input::KeyboardAndMouse::{GetKeyState,VK_CONTROL,VK_ESCAPE};
use wry::{
    NewWindowResponse,WebContext,WebView,WebViewBuilder,WebViewExtWindows,
    dpi::{PhysicalPosition,PhysicalSize},
};

pub fn web_url(raw: &str) -> bool {
    Url::parse(raw).is_ok_and(|u| matches!(u.scheme(),"http"|"https") && u.host_str().is_some()
        && u.username().is_empty() && u.password().is_none())
}

pub fn destination(input: &str) -> Result<String,&'static str> {
    let s = input.trim();
    if s.is_empty() { return Err("Enter a website or a search."); }
    let lower = s.to_ascii_lowercase();
    let host = lower.split(['/', '?', '#']).next().unwrap_or("");
    let local = host == "localhost" || host.starts_with("localhost:") || host.starts_with("[::1]");
    let address = if lower.starts_with("http://") || lower.starts_with("https://") {
        s.to_owned()
    } else if local {
        format!("http://{s}")
    } else if s.contains("://") || (host.contains(':') && !host.contains('.')) || s.contains('\\') {
        return Err("Only HTTP and HTTPS websites are supported.");
    } else if host.contains('.') && !host.contains(char::is_whitespace) {
        format!("https://{s}")
    } else {
        let mut url = Url::parse("https://duckduckgo.com/").unwrap();
        url.query_pairs_mut().append_pair("q",s);
        return Ok(url.into());
    };
    if !web_url(&address) {return Err("Invalid website address.");}
    Ok(Url::parse(&address).unwrap().into())
}

enum Event {
    Follow(String),
    Delivered(Option<PathBuf>,bool),
    Close,
    FocusAddress,
    Loading(bool),
}

pub struct Browser {
    view: Option<WebView>,
    profile: Option<WebContext>,
    tx: Sender<Event>,
    rx: Receiver<Event>,
    bounds: Option<[i32;4]>,
    pending: Option<String>,
    pub address: String,
    pub current: String,
    pub edit: bool,
    pub error: Option<String>,
    pub loading: bool,
}

impl Default for Browser {
    fn default() -> Self {
        let (tx,rx) = mpsc::channel();
        Self {view: None,profile: None,tx,rx,bounds:None,pending:None,address:String::new(),
            current:String::new(),edit:false,error:None,loading:false}
    }
}

impl Browser {
    pub fn visit(&mut self, input: &str) {
        match destination(input) {
            Ok(url) => {
                self.address.clone_from(&url);
                self.pending = Some(url);
                self.error = None;
                self.edit = false;
            }
            Err(e) => self.error = Some(e.into()),
        }
    }
    pub fn page(&self) -> Option<&WebView> { self.view.as_ref() }
    pub fn location(&mut self) {
        if let Some(view) = &self.view { let _ = view.focus_parent(); }
        self.edit = true;
    }
    pub fn poll(&mut self, island: &mut Island, editing: bool) {
        while let Ok(event) = self.rx.try_recv() {
            match event {
                Event::Follow(url) if web_url(&url) => self.visit(&url),
                Event::Close if island.mode==Mode::Browser => island.switch(Mode::Plaza),
                Event::FocusAddress if island.mode==Mode::Browser => self.location(),
                Event::Loading(value) => self.loading = value,
                Event::Delivered(path,true) => {
                    if let Some(file)=path {island.import(&file,None);}else{island.tell("Download completed");}
                }
                Event::Delivered(_,false) => island.tell("Download interrupted"),
                _ => (),
            }
        }
        if self.pending.is_none() && island.mode==Mode::Browser
            && let Some(view) = &self.view && let Ok(url) = view.url()
            && web_url(&url) && url != self.current {
                if !editing { self.address.clone_from(&url); }
                self.current = url;
                self.error = None;
        }
    }

    fn open(&mut self, window: Entity, bounds: wry::Rect, url: &str) -> Result<(),String> {
        let mut profile = WebContext::new(Some(data_dir().join("WebView2")));
        let popup = self.tx.clone();
        let download = self.tx.clone();
        let status = self.tx.clone();
        let view = WINIT_WINDOWS.with(|windows| {
            let windows = windows.borrow();
            let window = windows.get_window(window).ok_or("Window is unavailable")?;
            WebViewBuilder::new_with_web_context(&mut profile)
                .with_bounds(bounds)
                .with_visible(false)
                .with_focused(false)
                .with_hotkeys_zoom(true)
                .with_url(url)
                .with_navigation_handler(|url| web_url(&url))
                .with_new_window_req_handler(move |url,_| {
                    let _ = popup.send(Event::Follow(url));
                    NewWindowResponse::Deny
                })
                .with_on_page_load_handler(move |phase, _| {
                    let _ = status.send(Event::Loading(matches!(phase,wry::PageLoadEvent::Started)));
                })
                .with_download_completed_handler(move |_,path,ok| {
                    let _ = download.send(Event::Delivered(path,ok));
                })
                .build_as_child(&**window).map_err(|e| e.to_string())
        })?;
        let tx = self.tx.clone();
        // WebView2 receives keyboard events directly while its child HWND has focus.
        // Only enqueue events here. Never re-enter the browser from this COM callback.
        let handler = AcceleratorKeyPressedEventHandler::create(Box::new(move |_, args| {
            if let Some(args) = args {
                let mut key = 0;
                let mut kind = Default::default();
                // SAFETY: WebView2 supplies live event args on this window's UI thread.
                unsafe {
                    args.KeyEventKind(&mut kind)?;
                    args.VirtualKey(&mut key)?;
                    if kind == COREWEBVIEW2_KEY_EVENT_KIND_KEY_DOWN {
                        let event = if key == VK_ESCAPE.0 as u32 { Some(Event::Close) }
                            else if key == b'L' as u32 && GetKeyState(VK_CONTROL.0 as i32)<0 {Some(Event::FocusAddress)}
                            else {None};
                        if let Some(event) = event {
                            args.SetHandled(true)?;
                            let _ = tx.send(event);
                        }
                    }
                }
            }
            Ok(())
        }));
        // SAFETY: The controller owns the registered callback until the view is dropped.
        unsafe { view.controller().add_AcceleratorKeyPressed(&handler,&mut 0) }
            .map_err(|e|e.to_string())?;
        self.view = Some(view);
        self.profile = Some(profile);
        Ok(())
    }

    pub fn hide(&mut self) {
        if self.bounds.take().is_some() && let Some(view) = &self.view {
            let _ = view.set_visible(false);
            let _ = view.focus_parent();
        }
    }

    pub fn show(&mut self, window: Entity, rect: egui::Rect, pixels: f32) {
        if !rect.is_positive() {return;}
        let [x,y,w,h] = [rect.left(),rect.top(),rect.width(),rect.height()].map(|f| (f*pixels).round() as i32);
        let bounds = || wry::Rect {
            position: PhysicalPosition::new(x,y).into(),
            size: PhysicalSize::new(w as u32,h as u32).into()
        };
        if let Some(url) = self.pending.take() {
            let result = match &self.view {
                Some(view) => view.load_url(&url).map_err(|e|e.to_string()),
                None => self.open(window,bounds(),&url),
            };
            if let Err(e) = result { self.error = Some(format!("Could not open WebView2. {e}")); }
        }
        if let Some(view) = &self.view && self.bounds != Some([x,y,w,h]) {
            let result = view.set_bounds(bounds()).and_then(|_|view.set_visible(true));
            match result {
                Ok(()) => self.bounds = Some([x,y,w,h]),
                Err(e) => self.error = Some(e.to_string()),
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn parses_web_addresses_and_searches() {
        assert_eq!(destination(" bevy.org/learn ").unwrap(),"https://bevy.org/learn");
        assert_eq!(destination("localhost:8000").unwrap(),"http://localhost:8000/");
        let result = Url::parse(&destination("C++ & Rust").unwrap()).unwrap();
        assert_eq!(result.query_pairs().next().unwrap().1,"C++ & Rust");
    }
    #[test]
    fn only_web_destinations() {
        for s in ["file:///D:/", "javascript:alert(1)", "data:text/html,test", "https://a:b@example.org", "D:\\Code", ""] {
            assert!(destination(s).is_err(),"{s}");
            assert!(!web_url(s));
        }
    }
}
