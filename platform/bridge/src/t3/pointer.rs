//! Input for the composited client. Only dispatch pointer messages for the
//! selected live HWND, never into the foreground app or global input queue.
//! Windows handles keyboard layouts, shortcuts, accessibility and IME itself.
use super::{Session, owner};

use windows::Win32::{
    Foundation::{HWND, LPARAM, POINT, RECT, WPARAM},
    Graphics::{
        Dwm::{DWMWA_CAPTION_BUTTON_BOUNDS, DwmGetWindowAttribute},
        Gdi::{ClientToScreen, ScreenToClient},
    },
    UI::{HiDpi::GetDpiForWindow, Input::KeyboardAndMouse::IsWindowEnabled, WindowsAndMessaging::*},
};

#[derive(Default)]
pub(super) struct Pointer {
    pressed: Option<HWND>,
}

// Split client-side title furniture from the content. Godot lays out
// only the usable app-owned strip in its header, outside the content pane.
// The caption buttons never enter either displayed region.
pub(super) fn title_area(hwnd: HWND, width: i32, kind: super::App) -> (i32, i32) {
    let mut r = RECT::default();
    let mut p = POINT::default();
    let mut bounds = RECT::default();

    // SAFETY: reads only the selected window's frame metrics.
    unsafe {

        if GetWindowRect(hwnd, &mut r).is_err() || !ClientToScreen(hwnd, &mut p).as_bool() {
            return (0, 0);
        }

        let scale = (GetDpiForWindow(hwnd).max(96) as f64) / 96.;

        if (p.y - r.top) as f64 > scale * 16. {
            return (0, 0);
        }

        let mut w = (scale * 142.).round() as i32;

        let height = match kind {
            super::App::T3 => 52.,
            super::App::Chrome | super::App::Edge => 44.,
            super::App::WeChat => 40.,
        };

        let mut h = (scale * height).round() as i32;

        if DwmGetWindowAttribute(
            hwnd,
            DWMWA_CAPTION_BUTTON_BOUNDS,
            (&mut bounds as *mut RECT).cast(),
            size_of::<RECT>() as u32,
        )
        .is_ok()
        {

            let measured = p.x + width - r.left - bounds.left;

            if (w - 18..=w + 16).contains(&measured) {
                w = w.max(measured)
            }

            let bottom = bounds.bottom + r.top - p.y;

            if (h - 9..=h + 4).contains(&bottom) {
                h = h.max(bottom)
            }

        }

        (w.min(width / 3), h)

    }
}

fn xy(point: POINT) -> LPARAM {
    LPARAM((point.x as u16 as usize | ((point.y as u16 as usize) << 16)) as isize)
}

fn message(code: i32) -> Option<(u32, i32)> {
    Some(match code {
        0 => (WM_MOUSEMOVE, 0),
        1 => (WM_LBUTTONDOWN, 0),
        -1 => (WM_LBUTTONUP, 0),
        11 => (WM_LBUTTONDBLCLK, 0),
        2 => (WM_RBUTTONDOWN, 0),
        -2 => (WM_RBUTTONUP, 0),
        12 => (WM_RBUTTONDBLCLK, 0),
        3 => (WM_MBUTTONDOWN, 0),
        -3 => (WM_MBUTTONUP, 0),
        13 => (WM_MBUTTONDBLCLK, 0),
        4 => (WM_MOUSEWHEEL, 120),
        5 => (WM_MOUSEWHEEL, -120),
        6 => (WM_MOUSEHWHEEL, -120),
        7 => (WM_MOUSEHWHEEL, 120),
        8 => (WM_XBUTTONDOWN, 1),
        -8 => (WM_XBUTTONUP, 1),
        9 => (WM_XBUTTONDOWN, 2),
        -9 => (WM_XBUTTONUP, 2),
        _ => return None,
    })
}

impl Session {
    pub(super) fn on_pointer(&mut self, code: i32, x: i32, y: i32, keys: i32) -> bool {
        let Some((msg, high)) = message(code) else {
            return false;
        };

        let hwnd = self.app.hwnd;
        let (width, height) = self.last_frame;

        if !self.fitted || width < 1 || height < 1 || !self.app.live() {
            return false;
        }

        let wheel = (4..8).contains(&code);
        let down = code > 0 && !wheel;
        let release = code < 0;
        let mut client = RECT::default();

        let mut screen = POINT {
            x: x.clamp(0, width - 1),
            y: y.clamp(0, height - 1),
        };

        // SAFETY: this is the session's process and HWND, revalidated on
        // each event. Only scalar, explicitly listed messages are possible.
        unsafe {

            if IsIconic(hwnd).as_bool()
                || !IsWindowEnabled(hwnd).as_bool()
                || !IsWindowVisible(hwnd).as_bool()
                || GetClientRect(hwnd, &mut client).is_err()
                || client.right != width
                || client.bottom != height
                || !ClientToScreen(hwnd, &mut screen).as_bool()
            {

                self.pointer.pressed = None;
                return false;

            }

            if self.pointer.pressed.is_none() || down {

                if x < 0 || y < 0 || x >= width || y >= height {
                    return false;
                }

                if y < height.min(160) {

                    let (w, h) = self.title_area;

                    if y < h && x >= width - w {
                        return false;
                    }

                }

            }

            if down {

                let mut result = 0;

                // Don't turn a press on a native resize edge, draggable
                // title strip or system menu into a client interaction.
                if SendMessageTimeoutW(
                    hwnd,
                    WM_NCHITTEST,
                    WPARAM(0),
                    xy(screen),
                    SMTO_ABORTIFHUNG | SMTO_BLOCK | SMTO_ERRORONEXIT,
                    25,
                    Some(&mut result),
                )
                .0 == 0
                    || result != HTCLIENT as usize
                {
                    return false;
                }

                if self.focus().is_err() {
                    return false;
                }

            }

            let dest = self.pointer.pressed.unwrap_or(hwnd);

            if release {
                self.pointer.pressed = None;
            }

            if !self.app.live() || owner(dest) != (self.app.pid, self.app.thread) {
                return false;
            }

            let mut pos = screen;

            if !wheel && !ScreenToClient(dest, &mut pos).as_bool() {
                return false;
            }

            let buttons = (keys & 0x7f) as usize | ((high as u16 as usize) << 16);
            let ok = PostMessageW(Some(dest), msg, WPARAM(buttons), xy(pos)).is_ok();

            if ok && down {
                self.pointer.pressed = Some(dest);
            }

            ok

        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn limited_mouse_protocol() {
        assert_eq!(message(4), Some((WM_MOUSEWHEEL, 120)));
        assert_eq!(message(-1), Some((WM_LBUTTONUP, 0)));
        assert_eq!(message(11), Some((WM_LBUTTONDBLCLK, 0)));

        assert!(message(WM_CLOSE as i32).is_none());
        assert!(message(WM_KEYDOWN as i32).is_none());
        assert!(message(WM_NCLBUTTONDOWN as i32).is_none());

        assert_eq!(xy(POINT { x: -4, y: 12 }).0, 0xcfffc);
    }
}
