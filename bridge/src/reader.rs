//! A dedicated PDF-only view. No web IPC, project access or browser profile
//! is shared with a document. Navigation is locked to one validated asset.
use crate::{files, web};
use serde_json::{Value, json};
use std::{
    fs::File,
    io::Read,
    path::{Path, PathBuf},
    sync::mpsc::{self, Receiver},
};
use url::Url;
use webview2_com::{
    AcceleratorKeyPressedEventHandler,
    Microsoft::Web::WebView2::Win32::COREWEBVIEW2_KEY_EVENT_KIND_KEY_DOWN,
};
use windows::Win32::UI::Input::KeyboardAndMouse::{GetKeyState, VK_CONTROL, VK_SHIFT};
use wry::{NewWindowResponse, WebContext, WebView, WebViewBuilder, WebViewExtWindows};

fn msg(e: impl std::fmt::Display) -> String {
    e.to_string()
}

fn validate(path: PathBuf) -> Result<Url, String> {
    if path
        .extension()
        .is_none_or(|e| !e.eq_ignore_ascii_case("pdf"))
    {
        return Err("Choose a PDF document.".into());
    }
    let mut head = [0u8; 5];
    let mut file = File::open(&path).map_err(msg)?;
    if file.read_exact(&mut head).is_err() || &head != b"%PDF-" {
        return Err("This file does not have a PDF header.".into());
    }
    Url::from_file_path(path).map_err(|_| "Invalid document address.".to_owned())
}

enum Event {
    Back,
    Link(String),
    Ready,
}
struct Page {
    id: String,
    view: WebView,
    incoming: Receiver<Event>,
    ready: bool,
}
#[derive(Default)]
pub struct Reader {
    page: Option<Page>,
    context: Option<WebContext>,
    bounds: [i32; 4],
    visible: bool,
}

impl Reader {
    fn create(&mut self, root: &Path, handle: i64, id: &str) -> Result<(), String> {
        let uri = validate(files::file_path(root, id)?)?;
        let host = web::game_window(handle)?;
        let profile = self
            .context
            .get_or_insert_with(|| WebContext::new(Some(root.join("Reading"))));
        let (tx, incoming) = mpsc::channel();
        let (navigate, link, ready) = (tx.clone(), tx.clone(), tx.clone());
        let lock = uri.clone();
        let view = WebViewBuilder::new_with_web_context(profile)
            .with_visible(false)
            .with_focused(false)
            .with_bounds(web::rect(self.bounds))
            .with_devtools(false)
            .with_navigation_handler(move |address| {
                let Ok(mut url) = Url::parse(&address) else {
                    return false;
                };
                url.set_fragment(None);
                if url == lock {
                    return true;
                }
                if web::is_http(&address) {
                    let _ = navigate.send(Event::Link(address));
                }
                false
            })
            .with_new_window_req_handler(move |address, _| {
                if web::is_http(&address) {
                    let _ = link.send(Event::Link(address));
                }
                NewWindowResponse::Deny
            })
            .with_download_started_handler(|_, _| false)
            .with_on_page_load_handler(move |phase, _| {
                if matches!(phase, wry::PageLoadEvent::Finished) {
                    let _ = ready.send(Event::Ready);
                }
            })
            .build_as_child(&host)
            .map_err(msg)?;
        let handler = AcceleratorKeyPressedEventHandler::create(Box::new(move |_, arg| {
            let Some(arg) = arg else { return Ok(()) };
            let (mut key, mut kind) = (0, Default::default());
            // SAFETY: Key state and controller are on the calling thread.
            unsafe {
                arg.KeyEventKind(&mut kind)?;
                arg.VirtualKey(&mut key)?;
                let ctrl = GetKeyState(VK_CONTROL.0 as i32) < 0;
                if kind == COREWEBVIEW2_KEY_EVENT_KIND_KEY_DOWN
                    && (ctrl && (key == 87 || key == 81 && GetKeyState(VK_SHIFT.0 as i32) < 0))
                {
                    arg.SetHandled(true)?;
                    let _ = tx.send(Event::Back);
                }
            }
            Ok(())
        }));
        // SAFETY: No untrusted user code or WebView IPC is exposed. The child
        // window is created on and released by Godot's main thread.
        unsafe {
            let cfg = view.webview().Settings().map_err(msg)?;
            cfg.SetIsWebMessageEnabled(false).map_err(msg)?;
            cfg.SetAreHostObjectsAllowed(false).map_err(msg)?;
            view.controller()
                .add_AcceleratorKeyPressed(&handler, &mut 0)
                .map_err(msg)?;
        }
        view.load_url(uri.as_str()).map_err(msg)?;
        self.page = Some(Page {
            id: id.to_string(),
            view,
            incoming,
            ready: false,
        });
        Ok(())
    }

    pub fn command(
        &mut self,
        root: &Path,
        handle: i64,
        cmd: &str,
        value: &str,
        bounds: [i32; 4],
    ) -> Result<Value, String> {
        if cmd == "shutdown" {
            *self = Self::default();
            return Ok(json!({"visible":false}));
        }
        let resized = bounds != self.bounds && bounds[2] > 0 && bounds[3] > 0;
        if resized {
            self.bounds = bounds;
        }
        if cmd == "open" && self.page.as_ref().is_none_or(|p| p.id != value) {
            self.create(root, handle, value)?;
        }
        let Some(page) = self.page.as_mut() else {
            return Ok(json!({"visible":false}));
        };
        if resized || cmd == "open" {
            page.view.set_bounds(web::rect(self.bounds)).map_err(msg)?;
        }
        match cmd {
            "open" => {
                page.view.set_visible(true).map_err(msg)?;
                self.visible = true;
                let _ = page.view.focus();
            }
            "hide" => {
                page.view.set_visible(false).map_err(msg)?;
                self.visible = false;
                let _ = page.view.focus_parent();
            }
            "status" | "resize" => {}
            #[cfg(debug_assertions)]
            "capture" => crate::capture::take(&page.view, &root.join("library.png"))?,
            _ => return Err("Invalid reader request.".into()),
        }
        let mut events = vec![];
        while let Ok(event) = page.incoming.try_recv() {
            match event {
                Event::Back if self.visible => events.push(json!({"cmd":"back"})),
                Event::Link(url) if self.visible => events.push(json!({"cmd":"link","url":url})),
                Event::Ready => page.ready = true,
                _ => {}
            }
        }
        Ok(json!({"visible":self.visible,"events":events,"ready":page.ready,"id":page.id}))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn validate_pdf_files_only() {
        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("An essay #5.PDF");
        std::fs::write(&file, "<html>Hello</html>").unwrap();
        assert!(validate(file.clone()).is_err());
        std::fs::write(&file, "%PDF-1.7\n").unwrap();
        assert!(
            validate(file)
                .unwrap()
                .as_str()
                .ends_with("An%20essay%20%235.PDF")
        );
        let other = dir.path().join("other.html");
        std::fs::write(&other, "%PDF-1.7\n").unwrap();
        assert!(validate(other).is_err());
    }
}
