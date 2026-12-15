use super::{Control, Session, class_name};
use windows::Win32::{
    Foundation::{HWND, LPARAM, POINT, WPARAM},
    Graphics::Gdi::{ClientToScreen, ScreenToClient},
    UI::{
        HiDpi::{
            DPI_AWARENESS_PER_MONITOR_AWARE, GetAwarenessFromDpiAwarenessContext,
            GetWindowDpiAwarenessContext, PhysicalToLogicalPointForPerMonitorDPI,
        },
        WindowsAndMessaging::*,
    },
};

#[derive(Default)]
pub(super) struct Pointer {
    grab: Option<Control>,
    held: u16,
    rich_selection: bool,
    button: Option<super::keypad::Button>,
}

// The same compact protocol as t3::pointer. The high word carries wheel
// displacement or XBUTTON number. The last value is a Win32 MK_* bit.
fn message(code: i32) -> Option<(u32, i16, u16)> {
    Some(match code {
        0 => (WM_MOUSEMOVE, 0, 0),
        1 => (WM_LBUTTONDOWN, 0, 1),
        -1 => (WM_LBUTTONUP, 0, 1),
        11 => (WM_LBUTTONDBLCLK, 0, 1),
        2 => (WM_RBUTTONDOWN, 0, 2),
        -2 => (WM_RBUTTONUP, 0, 2),
        12 => (WM_RBUTTONDBLCLK, 0, 2),
        3 => (WM_MBUTTONDOWN, 0, 16),
        -3 => (WM_MBUTTONUP, 0, 16),
        13 => (WM_MBUTTONDBLCLK, 0, 16),
        4 => (WM_MOUSEWHEEL, 120, 0),
        5 => (WM_MOUSEWHEEL, -120, 0),
        6 => (WM_MOUSEHWHEEL, -120, 0),
        7 => (WM_MOUSEHWHEEL, 120, 0),
        8 => (WM_XBUTTONDOWN, 1, 32),
        -8 => (WM_XBUTTONUP, 1, 32),
        9 => (WM_XBUTTONDOWN, 2, 64),
        -9 => (WM_XBUTTONUP, 2, 64),
        _ => return None,
    })
}

fn xy(p: POINT) -> Option<LPARAM> {
    let x = i16::try_from(p.x).ok()? as u16 as usize;
    let y = i16::try_from(p.y).ok()? as u16 as usize;
    Some(LPARAM((x | y << 16) as isize))
}

fn local(hwnd: HWND, mut point: POINT) -> Option<POINT> {
    // SAFETY: convert in place, and fail closed when a control disappeared.
    unsafe { ScreenToClient(hwnd, &mut point).as_bool().then_some(point) }
}

// WGC and the per-monitor-aware game use physical pixels. Windows does not
// virtualize hand-packed message parameters for a DPI-unaware recipient.
// Convert after hit-testing, which is done in the caller's coordinate space.
fn recipient_point(root: HWND, dest: HWND, screen: POINT, absolute: bool) -> Option<POINT> {
    // SAFETY: all conversions operate on our own POINT values. A drag can
    // leave the child, in which case use the top-level window's transform.
    unsafe {
        if GetAwarenessFromDpiAwarenessContext(GetWindowDpiAwarenessContext(dest))
            == DPI_AWARENESS_PER_MONITOR_AWARE
        {
            return if absolute {
                Some(screen)
            } else {
                local(dest, screen)
            };
        }
        let convert = |mut point: POINT| {
            (PhysicalToLogicalPointForPerMonitorDPI(Some(dest), &mut point).as_bool()
                || (dest != root
                    && PhysicalToLogicalPointForPerMonitorDPI(Some(root), &mut point).as_bool()))
            .then_some(point)
        };
        let p = convert(screen)?;
        if absolute {
            return Some(p);
        }
        let mut origin = POINT::default();
        ClientToScreen(dest, &mut origin).as_bool().then_some(())?;
        let origin = convert(origin)?;
        Some(POINT {
            x: p.x.checked_sub(origin.x)?,
            y: p.y.checked_sub(origin.y)?,
        })
    }
}

fn hit_client(hwnd: HWND, screen: POINT) -> bool {
    let Some(point) = recipient_point(hwnd, hwnd, screen, true).and_then(xy) else {
        return false;
    };
    let mut hit = 0;
    // SAFETY: bounded, scalar check on the selected window. Prevent native
    // frame dragging, resizing and caption buttons from becoming clicks.
    unsafe {
        SendMessageTimeoutW(
            hwnd,
            WM_NCHITTEST,
            WPARAM(0),
            point,
            SMTO_ABORTIFHUNG | SMTO_BLOCK | SMTO_ERRORONEXIT,
            25,
            Some(&mut hit),
        )
        .0 != 0
            && hit == HTCLIENT as usize
    }
}

impl Session {
    fn hit(&self, screen: POINT) -> Option<Control> {
        let mut dest = self.control(self.client.hwnd)?;
        // Chromium's renderer child is for accessibility and compatibility.
        // The browser widget receives both tab-strip and document input.
        if self.chrome || self.calculator {
            return Some(dest);
        }
        for _ in 0..24 {
            let p = local(dest.hwnd, screen)?;
            // SAFETY: this only searches immediate children of dest. A
            // desktop-wide WindowFromPoint would find the covering game.
            let child = unsafe {
                ChildWindowFromPointEx(
                    dest.hwnd,
                    p,
                    CWP_SKIPINVISIBLE | CWP_SKIPDISABLED | CWP_SKIPTRANSPARENT,
                )
            };
            if child == dest.hwnd || child.0.is_null() {
                break;
            }
            dest = self.control(child)?;
        }
        Some(dest)
    }

    pub(super) fn pointer(&mut self, code: i32, x: i32, y: i32, buttons: i32) -> bool {
        let Some((msg, extra, bit)) = message(code) else {
            return false;
        };
        if !self.ready() {
            self.pointer = Pointer::default();
            return false;
        }
        let down = code > 0 && bit != 0;
        let wheel = (4..=7).contains(&code);
        if code < 0 && self.pointer.held & bit == 0 {
            return false;
        }
        let (width, height) = self.window.client_size();
        if width <= 0
            || height <= 0
            || ((self.pointer.grab.is_none() || down || wheel)
                && (!(0..width).contains(&x) || !(0..height).contains(&y)))
        {
            return false;
        }
        let mut screen = POINT {
            x: x.clamp(0, width - 1),
            y: y.clamp(0, height - 1),
        };
        // SAFETY: coordinates are WGC client pixels, relative to the original
        // top-level window, regardless of its physical screen position.
        if !unsafe { ClientToScreen(self.window.hwnd, &mut screen) }.as_bool()
            || (down && !hit_client(self.window.hwnd, screen))
        {
            return false;
        }
        let Some(dest) = self.pointer.grab.or_else(|| self.hit(screen)) else {
            return false;
        };
        if !self.valid(dest) {
            self.pointer = Pointer::default();
            return false;
        }
        if self.pointer.button.is_some() {
            if code == -1
                && let Some(button) = self.pointer.button.take()
            {
                self.pointer = Pointer::default();
                return button.release(self, screen);
            }
            return code == 0;
        }
        if matches!(code, 1 | 11)
            && self.pointer.grab.is_none()
            && let Some(keypad) = &self.keypad
            && let Ok(Some(button)) = keypad.at(self, screen)
        {
            self.pointer.grab = Some(dest);
            self.pointer.held = bit;
            self.pointer.button = Some(button);
            return true;
        }
        let position = recipient_point(self.window.hwnd, dest.hwnd, screen, wheel);
        let Some(l) = position.and_then(xy) else {
            return false;
        };
        let held = if down {
            self.pointer.held | bit
        } else {
            self.pointer.held & !bit
        };
        let flags = ((buttons as u16 & 0x0c) | held) as usize | ((extra as u16 as usize) << 16);
        // Rich Edit drops capture on the first move when the physical mouse
        // belongs to the game. Its own Shift+press behavior extends selection
        // from the original caret, including wrapped text and reverse drags.
        let (msg, flags) = if code == 0 && held == 1 && self.pointer.rich_selection {
            (WM_LBUTTONDOWN, flags | 4)
        } else {
            (msg, flags)
        };
        if !self.post(dest, msg, flags, l) {
            return false;
        }
        self.pointer.held = held;
        self.pointer.grab = (held != 0).then_some(dest);
        if down {
            self.keyboard = Some(dest);
            self.pointer.rich_selection = code == 1
                && buttons & 8 == 0
                && class_name(dest.hwnd)
                    .to_ascii_lowercase()
                    .starts_with("richedit");
        }
        true
    }

    pub(super) fn release_pointer(&mut self) {
        if self.pointer.button.is_none()
            && let Some(dest) = self.pointer.grab.take()
        {
            // Cancel a drag on Escape without activating the button underneath.
            self.post(dest, WM_CANCELMODE, 0, LPARAM(0));
        }
        self.pointer = Pointer::default();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_client_pointer_messages() {
        assert_eq!(message(5), Some((WM_MOUSEWHEEL, -120, 0)));
        assert_eq!(message(-8), Some((WM_XBUTTONUP, 1, 32)));
        assert_eq!(message(11), Some((WM_LBUTTONDBLCLK, 0, 1)));
        for code in [WM_CLOSE, WM_KEYDOWN, WM_NCLBUTTONDOWN, WM_COMMAND] {
            assert!(message(code as i32).is_none());
        }
        assert_eq!(xy(POINT { x: -4, y: 12 }).unwrap().0, 0xcfffc);
        assert!(xy(POINT { x: 65536, y: 12 }).is_none());
    }
}
