//! A Wayland connection, child process and portal belong to the application.
//! Godot binds individual top-levels by opaque token, never by PID or address.
use super::{Action, Client, Desktop, Server, files};
use libloading::Library;
use serde_json::Value;

use std::{
    cell::RefCell,
    process::Child,
    rc::Rc,
    time::{Duration, Instant},
};

#[derive(Default)]
#[repr(C)]
struct Info {
    id: u64,
    parent: u64,
    width: i32,
    height: i32,
}

pub(super) const GONE: i32 = 1;
pub(super) const FIXED: i32 = 2;
pub(super) const MODAL: i32 = 4;
const BOUNDED: i32 = 8;
pub(super) const XDG_TOPLEVEL: i32 = 16;
pub(super) const XWAYLAND: i32 = 32;
/// The toplevel and the Wayland connection asked to close are both gone.
pub(super) const CLOSE_CONFIRMED: i32 = 64;

pub(super) fn is_picture(kind: &str, title: &str, flags: i32) -> bool {
    // Chromium sets both size bounds on its video and document PiP windows.
    // Their titles can be localized or vary with the source page. Ordinary
    // browser windows do not advertise an upper size limit.
    match kind {
        "chrome" => flags & BOUNDED != 0 || title.eq_ignore_ascii_case("Picture in picture"),
        "firefox" => title.eq_ignore_ascii_case("Picture-in-Picture"),
        _ => false,
    }
}

pub(super) struct Api {
    pub(super) flags: super::Poll,
    pub(super) enable: Action,
    pub(super) release: Action,
    take: unsafe extern "C" fn(Server, *mut Info) -> Server,
}

impl Api {
    pub(super) fn load(lib: &Library) -> Option<Self> {
        // The older Windows front end expects one view per application.
        if std::env::var("NOOKEN_SERVE").as_deref() == Ok("1") {
            return None;
        }

        // SAFETY: loaded together from puffin_wayland.h. All are optional
        // as a group. super::Api keeps the library alive.
        unsafe {
            Some(Self {
                flags: *lib.get(b"pb_window_flags\0").ok()?,
                enable: *lib.get(b"pb_windows_enable\0").ok()?,
                release: *lib.get(b"pb_window_release\0").ok()?,
                take: *lib.get(b"pb_window_take\0").ok()?,
            })
        }
    }
}

pub(super) struct Application {
    pub(super) api: Rc<super::Api>,
    pub(super) display: Server,
    nautilus: bool,
    pub(super) child: RefCell<Option<Child>>,
    pub(super) profile_lock: RefCell<Option<std::fs::File>>,
    pub(super) portal: RefCell<Option<files::Pipe>>,
    pub(super) requests: RefCell<std::collections::VecDeque<Value>>,
    /// When this copy last sent the user to a web page, perhaps to sign in.
    #[cfg(feature = "godot")]
    pub(super) browsed: std::cell::Cell<Option<Instant>>,
    #[cfg(feature = "godot")]
    pub(super) links: std::cell::OnceCell<super::links::Inbox>,
    #[cfg(feature = "godot")]
    pub(super) audio: super::audio::Playback,
}

impl Application {
    pub(super) fn new(api: Rc<super::Api>, display: Server, nautilus: bool) -> Rc<Self> {
        Rc::new(Self {
            api,
            display,
            nautilus,
            child: RefCell::default(),
            profile_lock: RefCell::default(),
            portal: RefCell::default(),
            requests: RefCell::default(),
            #[cfg(feature = "godot")]
            browsed: std::cell::Cell::default(),
            #[cfg(feature = "godot")]
            links: std::cell::OnceCell::new(),
            #[cfg(feature = "godot")]
            audio: super::audio::Playback::default(),
        })
    }

    pub(super) fn pid(&self) -> Option<u32> {
        self.child.borrow().as_ref().map(Child::id)
    }

    pub(super) fn exited(&self, installed: bool, starting: bool) -> bool {
        // An installed shortcut may hand off to a separate GUI process.
        let mut child = self.child.borrow_mut();

        if let Some(process) = child.as_mut()
            && let Ok(Some(status)) = process.try_wait()
        {

            *child = None;
            return !installed || (!status.success() && starting);

        }

        false
    }
}

impl Drop for Application {
    fn drop(&mut self) {
        #[cfg(feature = "godot")]
        self.links.take();

        let private = self.portal.get_mut().take().is_some() || self.nautilus;

        // SAFETY: the last live view has released its handle. Only this
        // owner destroys the display, even if window 1 closed long ago.
        unsafe { (self.api.destroy)(self.display) };

        if let Some(mut child) = self.child.get_mut().take()
            && !matches!(child.try_wait(), Ok(Some(_)))
        {

            let profile_lock = self.profile_lock.get_mut().take();

            let _ = std::thread::Builder::new().name("Wayland client exit".into()).spawn(move || {

                let _profile_lock = profile_lock;

                if private {

                    let start = Instant::now();

                    while start.elapsed() < Duration::from_secs(4) {

                        if matches!(child.try_wait(), Ok(Some(_))) {
                            return;
                        }

                        std::thread::sleep(Duration::from_millis(40));

                    }

                    // Only our own unreaped supervisor, never the app by PID.
                    let _ = child.kill();

                }

                let _ = child.wait();

            });

        }
    }
}

impl Desktop {
    pub(super) fn take_windows(&mut self) -> Vec<Value> {
        let mut opened = Vec::new();

        let Some(api) = self.api.as_ref().and_then(|api| api.windows.as_ref()) else {
            return opened;
        };

        let focused = self.active.and_then(|slot| self.slots.get(&slot));
        // Prefer the current top-level as the launch position for Ctrl+N or
        // a torn-off tab. A declared transient parent always takes priority.
        let mut pending = Vec::new();

        for (token, client) in &self.clients {

            if client.closed {
                continue;
            }

            let mut info = Info::default();

            loop {

                // SAFETY: on the same thread as poll. No pixel slice is live.
                let server = unsafe { (api.take)(client.server, &mut info) };

                if server.is_null() {
                    break;
                }

                pending.push((token.clone(), server, info));
                info = Info::default();

            }

        }

        for (source, server, info) in pending {

            let owner = &self.clients[&source];
            let app = owner.app().clone();
            let related = |other: &Client| other.application.as_ref().is_some_and(|a| Rc::ptr_eq(a, &app));
            let parent = self
                .clients
                .iter()
                .find(|(_, c)| c.window_id == info.parent && related(c))
                .map(|(token, _)| token.clone());
            let mut view = Client::window(app.clone(), server, owner.launch.clone(), owner.exe.clone(), info.id);

            view.float_on_launch = owner.float_on_launch;
            view.size = (info.width, info.height);
            view.opener = parent
                .clone()
                .or_else(|| focused.filter(|k| self.clients.get(*k).is_some_and(related)).cloned())
                .or(Some(source));
            view.parent = parent;

            let token = uuid::Uuid::new_v4().simple().to_string();

            opened.push(view.info(&token));
            self.clients.insert(token, view);

        }

        opened
    }
}
