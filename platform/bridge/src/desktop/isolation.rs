//! Some Chromium clients deliberately stop painting when covered. A shaped
//! game frame and a one-time relative Z-order change on bind/focus let an
//! otherwise covered window continue rendering. Never move or resize a
//! source, change its native styles or repeatedly fight a user's Alt+Tab.
use super::{Feed, Window, windows_app};
use crate::t3::frame::Corners;
use std::collections::BTreeMap;
use windows::Win32::{
    Foundation::{HWND, RECT},
    Graphics::Gdi::{MONITOR_DEFAULTTONULL, MonitorFromWindow},
    UI::WindowsAndMessaging::*,
};

pub(super) fn offscreen(w: &Window) -> bool {
    // SAFETY: a monitor query for this capture source alone.
    w.live() && unsafe { MonitorFromWindow(w.hwnd, MONITOR_DEFAULTTONULL).is_invalid() }
}

#[derive(Default)]
pub(super) struct Visibility {
    pub(super) game: HWND,
    frame: Option<Corners>,
    active: bool,
    last: Option<i64>,
}

impl Visibility {
    pub(super) fn update(
        &mut self,
        feeds: &BTreeMap<i64, Feed>,
        requested: Option<i64>,
        explicit: bool,
    ) {
        let candidate =
            |f: &&Feed| f.chrome && !matches!(f.state, "error" | "closed") && f.window.live();
        let Some(source) = requested
            .or(self.last)
            .and_then(|n| feeds.get(&n))
            .filter(candidate)
            .or_else(|| feeds.values().find(candidate))
        else {
            self.frame = None;
            self.active = false;
            self.last = None;
            return;
        };
        if self.game.is_invalid() || windows_app::owner(self.game).0 != std::process::id() {
            return;
        }
        self.frame
            .get_or_insert_with(|| Corners::new(self.game, true))
            .fit();
        // SAFETY: only this game and the explicitly selected Chromium source.
        // Never raise an app into view outside the game, touch an always-on-top
        // or minimized window, or transfer foreground/keyboard ownership.
        unsafe {
            let active = GetForegroundWindow() == self.game || source.window.fixture;
            let arrange = active && (explicit || !self.active);
            self.active = active;
            if !arrange {
                return;
            }
            if let Some(id) = requested
                && feeds.get(&id).is_some_and(|f| f.chrome)
            {
                self.last = Some(id);
            }
            let hwnd = source.window.hwnd;
            let mut host = RECT::default();
            let mut app = RECT::default();
            if !source.window.live()
                || !IsWindowVisible(hwnd).as_bool()
                || IsIconic(hwnd).as_bool()
                || IsIconic(self.game).as_bool()
                || !IsWindowVisible(self.game).as_bool()
                || (GetWindowLongW(hwnd, GWL_EXSTYLE) | GetWindowLongW(self.game, GWL_EXSTYLE))
                    as u32
                    & WS_EX_TOPMOST.0
                    != 0
                || GetWindowRect(self.game, &mut host).is_err()
                || GetWindowRect(hwnd, &mut app).is_err()
                || app.left < host.left
                || app.top < host.top
                || app.right > host.right
                || app.bottom > host.bottom
                || GetWindow(hwnd, GW_HWNDPREV).ok() == Some(self.game)
            {
                return;
            }
            let _ = SetWindowPos(
                hwnd,
                Some(self.game),
                0,
                0,
                0,
                0,
                SWP_NOACTIVATE | SWP_ASYNCWINDOWPOS | SWP_NOSIZE | SWP_NOMOVE | SWP_NOOWNERZORDER,
            );
        }
    }
}
