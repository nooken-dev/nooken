//! Window-local input for a selected desktop surface.
//! The game keeps the foreground. Only the chosen application and validated
//! descendants receive client messages. Never move the desktop pointer.
use super::windows_app::{Window, class_name, cloaked, owner};
use std::rc::Rc;
use windows::{
    Win32::{
        Foundation::{HWND, LPARAM, WPARAM},
        System::Threading::GetCurrentProcessId,
        UI::{Input::KeyboardAndMouse::IsWindowEnabled, WindowsAndMessaging::*},
    },
    core::BOOL,
};

#[path = "input_keyboard.rs"]
mod keyboard;
#[path = "input_keypad.rs"]
mod keypad;
#[path = "input_pointer.rs"]
mod pointer;

#[derive(Default)]
pub(crate) struct Router {
    current: Option<Session>,
}

struct Session {
    game: HWND,
    window: Rc<Window>,
    // Older Store apps put their real client in a different process inside
    // ApplicationFrameHost. Pin the verified Calculator child independently.
    client: Rc<Window>,
    chrome: bool,
    calculator: bool,
    keypad: Option<keypad::Keypad>,
    keyboard: Option<Control>,
    pointer: pointer::Pointer,
    keys: keyboard::Keys,
}

#[derive(Clone, Copy, PartialEq, Eq)]
struct Control {
    hwnd: HWND,
    thread: u32,
}

fn children(parent: HWND) -> Vec<HWND> {
    unsafe extern "system" fn collect(hwnd: HWND, data: LPARAM) -> BOOL {
        // SAFETY: the caller holds the vector exclusively for this callback.
        unsafe { (&mut *(data.0 as *mut Vec<HWND>)).push(hwnd) };
        BOOL(1)
    }
    let mut result = Vec::new();
    // SAFETY: EnumChildWindows finishes before result is returned.
    unsafe {
        let _ = EnumChildWindows(
            Some(parent),
            Some(collect),
            LPARAM((&mut result as *mut Vec<HWND>) as isize),
        );
    }
    result
}

pub(super) fn calculator_client(window: &Rc<Window>) -> Option<Rc<Window>> {
    if window.exe.eq_ignore_ascii_case("ApplicationFrameHost.exe")
        && class_name(window.hwnd) == "ApplicationFrameWindow"
    {
        for hwnd in children(window.hwnd) {
            if class_name(hwnd) == "Windows.UI.Core.CoreWindow" {
                let (pid, thread) = owner(hwnd);
                if let Some(app) = Window::discover(hwnd, pid, thread, window.fixture)
                    && app.calculator_package()
                    // SAFETY: pin the original child relationship after opening the process.
                    && unsafe { IsChild(window.hwnd, hwnd).as_bool() }
                {
                    return Some(Rc::new(app));
                }
            }
        }
    }
    window.calculator_package().then(|| Rc::clone(window))
}

impl Session {
    fn ready(&self) -> bool {
        // SAFETY: read-only queries. A debug allowlisted fixture can be
        // exercised offscreen without stealing the user's desktop focus.
        unsafe {
            owner(self.game).0 == GetCurrentProcessId()
                && (self.window.fixture || GetForegroundWindow() == self.game)
                && self.window.live()
                && (self.client.hwnd == self.window.hwnd
                    || (self.client.live()
                        && IsChild(self.window.hwnd, self.client.hwnd).as_bool()))
                && IsWindowVisible(self.window.hwnd).as_bool()
                && IsWindowEnabled(self.window.hwnd).as_bool()
                && !IsIconic(self.window.hwnd).as_bool()
                && !cloaked(self.window.hwnd)
        }
    }

    fn control(&self, hwnd: HWND) -> Option<Control> {
        let (pid, thread) = owner(hwnd);
        // SAFETY: a hit, focus query, or remembered handle may be stale.
        // Never follow a child relationship into another application.
        unsafe {
            (thread != 0
                && pid == self.client.pid
                && (hwnd == self.client.hwnd || IsChild(self.client.hwnd, hwnd).as_bool())
                && IsWindowVisible(hwnd).as_bool()
                && IsWindowEnabled(hwnd).as_bool())
            .then_some(Control { hwnd, thread })
        }
    }

    fn valid(&self, destination: Control) -> bool {
        self.control(destination.hwnd) == Some(destination)
    }

    fn post(&self, destination: Control, message: u32, w: usize, l: LPARAM) -> bool {
        if !self.ready() || !self.valid(destination) {
            return false;
        }
        // SAFETY: only internally constructed, scalar client input messages.
        unsafe { PostMessageW(Some(destination.hwnd), message, WPARAM(w), l).is_ok() }
    }
}

impl Router {
    pub(crate) fn focus(&mut self, game: HWND, target: Rc<Window>) -> Result<(), String> {
        if self.current.as_ref().is_some_and(|session| {
            session.game == game && Rc::ptr_eq(&session.window, &target) && session.ready()
        }) {
            return Ok(());
        }
        self.blur();
        // SAFETY: no foreign window may be presented as the host game.
        if owner(game).0 != unsafe { GetCurrentProcessId() } || !target.live() {
            return Err("The game or selected window has closed.".into());
        }
        let calculator = calculator_client(&target);
        let client = calculator.as_ref().unwrap_or(&target).clone();
        let mut session = Session {
            game,
            window: target,
            chrome: class_name(client.hwnd).starts_with("Chrome_WidgetWin_"),
            calculator: calculator.is_some(),
            keypad: None,
            client,
            keyboard: None,
            pointer: Default::default(),
            keys: Default::default(),
        };
        if !session.ready() {
            return Err(
                "Return to the game and check for a minimized window or an open dialog.".into(),
            );
        }
        session.keyboard = session.initial_keyboard();
        if session.calculator {
            session.keypad = keypad::Keypad::open().ok();
        }
        self.current = Some(session);
        Ok(())
    }

    pub(crate) fn blur(&mut self) {
        if let Some(mut session) = self.current.take() {
            session.release();
        }
    }

    pub(crate) fn active(&self) -> bool {
        self.current.as_ref().is_some_and(Session::ready)
    }

    pub(crate) fn pointer(&mut self, code: i32, x: i32, y: i32, buttons: i32) -> bool {
        self.current
            .as_mut()
            .is_some_and(|session| session.pointer(code, x, y, buttons))
    }

    pub(crate) fn key(
        &mut self,
        vk: i32,
        unicode: i32,
        down: bool,
        mods: i32,
        repeat: bool,
    ) -> bool {
        self.current
            .as_mut()
            .is_some_and(|session| session.key(vk, unicode, down, mods, repeat))
    }

    pub(crate) fn text(&mut self, text: &str) -> bool {
        self.current
            .as_mut()
            .is_some_and(|session| session.text(text))
    }
}

impl Drop for Router {
    fn drop(&mut self) {
        self.blur();
    }
}
