//! A placement belongs to exactly one live binding. A Calculator is parked
//! under the client area of the game. Other apps opt in via a resize gesture.
//! No reparenting, injected input, hiding or persistent source style changes.
use super::{
    Window,
    foreground::{Handoff, input_time},
    input, windows_app,
};
use serde_json::{Value, json};
use std::{
    rc::Rc,
    time::{Duration, Instant},
};
use windows::Win32::{
    Foundation::{HWND, POINT, RECT},
    Graphics::Gdi::{ClientToScreen, MONITOR_DEFAULTTONULL, MonitorFromWindow},
    UI::{Input::KeyboardAndMouse::IsWindowEnabled, WindowsAndMessaging::*},
};

const INVALID: &str = "Choose a valid window size in pixels.";
const UNAVAILABLE: &str = "Restore this window and turn off Always on Top before resizing it.";
const ASYNC: SET_WINDOW_POS_FLAGS =
    SET_WINDOW_POS_FLAGS(SWP_NOACTIVATE.0 | SWP_ASYNCWINDOWPOS.0 | SWP_NOOWNERZORDER.0);

pub(super) fn topmost(hwnd: HWND) -> bool {
    // SAFETY: query only. Never insert a source in the always-on-top band.
    unsafe { GetWindowLongW(hwnd, GWL_EXSTYLE) as u32 & WS_EX_TOPMOST.0 != 0 }
}

fn movable(w: &Window) -> bool {
    // SAFETY: read the selected application's current state only.
    unsafe {
        w.live()
            && windows_app::eligible(w.hwnd)
            && !topmost(w.hwnd)
            && IsWindowEnabled(w.hwnd).as_bool()
            && !IsIconic(w.hwnd).as_bool()
            && !IsZoomed(w.hwnd).as_bool()
    }
}

pub(super) fn resizable(w: &Window) -> bool {
    // SAFETY: only normal top-level windows with a sizing border.
    movable(w) && unsafe { GetWindowLongW(w.hwnd, GWL_STYLE) as u32 & WS_THICKFRAME.0 != 0 }
}

fn sizing(thread: u32) -> bool {
    let mut info = GUITHREADINFO {
        cbSize: size_of::<GUITHREADINFO>() as u32,
        ..Default::default()
    };
    // SAFETY: read only this application's interactive move/size flag.
    unsafe { GetGUIThreadInfo(thread, &mut info).is_ok() && info.flags.contains(GUI_INMOVESIZE) }
}

fn host_rect(game: HWND) -> Option<RECT> {
    let mut area = RECT::default();
    let mut corner = POINT::default();
    // SAFETY: the game owns this HWND. Use its drawable client pixels, not
    // the title bar or DWM margins, including on negative-origin monitors.
    unsafe {
        if windows_app::owner(game).0 != std::process::id()
            || !IsWindowVisible(game).as_bool()
            || IsIconic(game).as_bool()
            || GetClientRect(game, &mut area).is_err()
            || !ClientToScreen(game, &mut corner).as_bool()
            || area.right < 64
            || area.bottom < 64
        {
            return None;
        }
    }
    Some(RECT {
        left: corner.x,
        top: corner.y,
        right: corner.x + area.right,
        bottom: corner.y + area.bottom,
    })
}

fn requested(text: &str) -> Result<(i32, i32), &'static str> {
    let (w, h) = text.split_once('x').ok_or(INVALID)?;
    let dimension = |s: &str| {
        s.parse::<i32>()
            .ok()
            .filter(|v| (1..=16384).contains(v))
            .ok_or(INVALID)
    };
    let size = (dimension(w)?, dimension(h)?);
    (size.0 * size.1 <= 8192 * 4320)
        .then_some(size)
        .ok_or(INVALID)
}

fn size(rect: RECT) -> (i32, i32) {
    (rect.right - rect.left, rect.bottom - rect.top)
}

fn fit(
    host: RECT,
    outer: RECT,
    client: (i32, i32),
    desired: (i32, i32),
) -> Option<(RECT, (i32, i32))> {
    const GUTTER: i32 = 12;
    let (w, h) = size(host);
    let (ow, oh) = size(outer);
    let frame = (ow - client.0, oh - client.1);
    if client.0 <= 0 || client.1 <= 0 || frame.0 < 0 || frame.1 < 0 {
        return None;
    }
    let width = (desired.0 + frame.0).min(w - 2 * GUTTER);
    let height = (desired.1 + frame.1).min(h - 2 * GUTTER);
    if width <= frame.0 || height <= frame.1 {
        return None;
    }
    let left = host.left + (w - width) / 2;
    let top = host.top + (h - height) / 2;
    Some((
        RECT {
            left,
            top,
            right: left + width,
            bottom: top + height,
        },
        (width - frame.0, height - frame.1),
    ))
}

fn normal_position(hwnd: HWND) -> Option<WINDOWPLACEMENT> {
    let mut position = WINDOWPLACEMENT {
        length: size_of::<WINDOWPLACEMENT>() as u32,
        ..Default::default()
    };
    // SAFETY: length matches the provided buffer.
    unsafe { GetWindowPlacement(hwnd, &mut position) }.ok()?;
    Some(position)
}

fn same_action(elapsed: Duration, previous: u32, current: Option<u32>) -> bool {
    elapsed <= Duration::from_millis(350) && current == Some(previous)
}

pub(super) struct Placement {
    game: HWND,
    pub(super) window: Rc<Window>,
    calculator: bool,
    attached: bool,
    home: Option<(RECT, RECT)>,
    last_host: Option<RECT>,
    next_check: Instant,
    action: Option<(Instant, u32)>,
    handoff: Option<Handoff>,
}

impl Placement {
    pub(super) fn new(game: HWND, window: Rc<Window>) -> Self {
        let calculator = input::calculator_client(&window).is_some();
        Self {
            game,
            window,
            calculator,
            attached: false,
            home: None,
            last_host: None,
            next_check: Instant::now(),
            action: None,
            handoff: None,
        }
    }

    fn active(&self) -> bool {
        // SAFETY: only debug allowlisted fixtures may run without game focus.
        self.window.fixture || unsafe { GetForegroundWindow() == self.game }
    }

    pub(super) fn attach(&mut self) {
        if self.calculator && !self.attached {
            self.attached = true;
            self.last_host = None;
            self.next_check = Instant::now();
            self.tick();
        }
    }

    pub(super) fn resize(&mut self, text: &str) -> Result<Value, String> {
        let desired = requested(text)?;
        if !self.active() || !resizable(&self.window) {
            return Err(UNAVAILABLE.into());
        }
        let host = host_rect(self.game).ok_or("Return to the game first.")?;
        let (width, height) = self.place(host, Some(desired))?;
        self.attached = true;
        Ok(json!({"requested":true, "width":width, "height":height}))
    }

    // Store apps can activate their own frame asynchronously on an Invoke.
    // Only compensate for that exact window and the same physical input.
    pub(super) fn begin_action(&mut self) {
        if self.calculator && self.attached && !self.window.fixture && self.active() {
            self.action = input_time().map(|t| (Instant::now(), t));
            self.next_check = Instant::now();
        }
    }

    // A native UI action can raise the app without changing foreground.
    // Check only in the brief response interval. A separate Z-only request
    // cannot undo a pending asynchronous resize or fight a later Alt+Tab.
    fn check_layer(&self) {
        let w = &self.window;
        // SAFETY: walk a bounded number of predecessors, looking only for
        // the selected source. Never reposition any other HWND.
        unsafe {
            if topmost(self.game) || GetWindow(w.hwnd, GW_HWNDPREV).ok() == Some(self.game) {
                return;
            }
            let mut current = self.game;
            for _ in 0..64 {
                let Ok(above) = GetWindow(current, GW_HWNDPREV) else {
                    break;
                };
                if above == w.hwnd {
                    if movable(w) && self.active() {
                        let _ = SetWindowPos(
                            w.hwnd,
                            Some(self.game),
                            0,
                            0,
                            0,
                            0,
                            ASYNC | SWP_NOMOVE | SWP_NOSIZE,
                        );
                    }
                    break;
                }
                current = above;
            }
        }
    }

    pub(super) fn tick(&mut self) {
        if !self.attached {
            return;
        }
        let now = Instant::now();
        if self.handoff.as_ref().is_some_and(Handoff::finished) {
            self.handoff = None;
        }
        if let Some((when, stamp)) = self.action {
            // SAFETY: never switch away from an unrelated foreground window.
            let foreground = unsafe { GetForegroundWindow() };
            if !same_action(now.duration_since(when), stamp, input_time()) {
                self.action = None;
            } else if !foreground.is_invalid() && foreground != self.game {
                self.action = None;
                if foreground == self.window.hwnd && self.handoff.is_none() {
                    self.handoff = Some(Handoff::start(self.game, &self.window, Some(stamp)));
                    self.next_check = now;
                }
            }
        }
        if now < self.next_check {
            return;
        }
        self.next_check = now + Duration::from_millis(65);
        if !self.active() {
            self.last_host = None;
            return;
        }
        if let Some(host) = host_rect(self.game) {
            if self.last_host != Some(host) {
                let _ = self.place(host, None);
            } else if self.action.is_some() {
                self.check_layer();
            }
        }
    }

    fn place(
        &mut self,
        host: RECT,
        desired: Option<(i32, i32)>,
    ) -> Result<(i32, i32), &'static str> {
        let w = &self.window;
        let mut outer = RECT::default();
        // SAFETY: read only the chosen app's screen bounds. Do not interrupt
        // an interactive drag or change the state of a maximized app.
        if !movable(w) || sizing(w.thread) || unsafe { GetWindowRect(w.hwnd, &mut outer) }.is_err()
        {
            return Err(UNAVAILABLE);
        }
        let client = w.client_size();
        let (mut target, pixels) =
            fit(host, outer, client, desired.unwrap_or(client)).ok_or(INVALID)?;
        if pixels != client && !resizable(w) {
            return Err(UNAVAILABLE);
        }
        let (width, height) = size(target);
        // QA sometimes keeps the host on a non-existent display. Leave its
        // allowlisted source at the original origin for UI Automation.
        if w.fixture && unsafe { MonitorFromWindow(self.game, MONITOR_DEFAULTTONULL).is_invalid() }
        {
            target.left = outer.left;
            target.top = outer.top;
            target.right = outer.left + width;
            target.bottom = outer.top + height;
        }
        let original = if self.home.is_none() && outer != target {
            Some((
                outer,
                normal_position(w.hwnd).ok_or(UNAVAILABLE)?.rcNormalPosition,
            ))
        } else {
            None
        };
        let after = if topmost(self.game) {
            HWND_BOTTOM
        } else {
            self.game
        };
        if !w.live() || !self.active() {
            return Err(UNAVAILABLE);
        }
        // SAFETY: post to the selected app's UI thread without taking keyboard
        // focus. WGC's next image is authoritative for any app-enforced minima.
        unsafe {
            SetWindowPos(
                w.hwnd,
                Some(after),
                target.left,
                target.top,
                width,
                height,
                ASYNC,
            )
        }
        .map_err(|_| "Windows refused to position this window.")?;
        self.home = self.home.or(original);
        self.last_host = Some(host);
        Ok(pixels)
    }

    pub(super) fn restore(&mut self) {
        self.handoff = None;
        self.action = None;
        self.attached = false;
        let Some((rect, normal)) = self.home.take() else {
            return;
        };
        let w = &self.window;
        if !w.live() || sizing(w.thread) {
            return;
        }
        // SAFETY: return the same pinned window to its pre-binding geometry.
        // Preserve a later user minimize/maximize and its workspace coordinates.
        unsafe {
            if IsIconic(w.hwnd).as_bool() || IsZoomed(w.hwnd).as_bool() {
                if let Some(mut position) = normal_position(w.hwnd) {
                    position.rcNormalPosition = normal;
                    position.flags |= WPF_ASYNCWINDOWPLACEMENT;
                    let _ = SetWindowPlacement(w.hwnd, &position);
                }
            } else {
                let (width, height) = size(rect);
                let _ = SetWindowPos(
                    w.hwnd,
                    None,
                    rect.left,
                    rect.top,
                    width,
                    height,
                    ASYNC | SWP_NOZORDER,
                );
            }
        }
    }
}

impl Drop for Placement {
    fn drop(&mut self) {
        self.restore();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn later_user_input_or_an_expired_action_prevents_focus_return() {
        let recent = Duration::from_millis(30);
        assert!(same_action(recent, 11, Some(11)));
        assert!(!same_action(recent, 11, Some(12)));
        assert!(!same_action(recent, 11, None));
        assert!(!same_action(Duration::from_secs(1), 11, Some(11)));
    }

    #[test]
    fn resize_validates_sizes_before_multiplication() {
        assert_eq!(requested("620x840"), Ok((620, 840)));
        for invalid in [
            "0x8",
            "1x-1",
            "4,5",
            "640x480x32",
            "16385x1",
            "8192x4321",
            "2147483647x2",
        ] {
            assert!(requested(invalid).is_err(), "{invalid}");
        }
    }

    #[test]
    fn window_bounds_preserve_native_pixels_and_account_for_frame() {
        let host = RECT {
            left: -1920,
            top: 20,
            right: 0,
            bottom: 1100,
        };
        let outer = RECT {
            left: 15,
            top: 15,
            right: 431,
            bottom: 748,
        };
        let (target, pixels) = fit(host, outer, (400, 700), (672, 920)).unwrap();
        assert_eq!(size(target), (688, 953));
        assert_eq!(pixels, (672, 920));
        assert_eq!((target.left, target.top), (-1304, 83));
        let (target, pixels) = fit(host, outer, (400, 700), (3840, 2160)).unwrap();
        assert_eq!(pixels, (1880, 1023));
        assert_eq!((target.left, target.top), (-1908, 32));
        assert_eq!((target.right, target.bottom), (-12, 1088));
        assert_eq!(fit(host, outer, (0, 0), (1, 1)), None);
    }
}
