//! A reversible WS_CHILD lease for one selected top-level app window.
//! The caller owns the clipping viewport and must detach before destroying it.
//! Placement, maximized/minimized state and activation belong to the desk.
use super::{ACCESS, App, BUSY, GONE, Process, owner};
use windows::Win32::{
    Foundation::{ERROR_SUCCESS, GetLastError, HWND, RECT, SetLastError},
    System::Threading::GetCurrentProcessId,
    UI::{Input::KeyboardAndMouse::IsWindowEnabled, WindowsAndMessaging::*},
};

pub(super) struct Attachment {
    hwnd: HWND,
    source: (u32, u32),
    process: Process,
    viewport: HWND,
    host: (u32, u32),
    before: WINDOWINFO,
    armed: bool,
}

fn info(hwnd: HWND) -> Result<WINDOWINFO, String> {
    let mut data = WINDOWINFO {
        cbSize: size_of::<WINDOWINFO>() as u32,
        ..Default::default()
    };
    // SAFETY: writable, initialized WINDOWINFO. Both rectangles are in screen pixels.
    unsafe { GetWindowInfo(hwnd, &mut data) }.map_err(|_| GONE)?;
    Ok(data)
}

fn child_styles(before: &WINDOWINFO, kind: App) -> (u32, u32) {
    let mut style = (before.dwStyle | WS_CHILD | WS_CLIPSIBLINGS) & !(WS_POPUP | WS_VISIBLE);
    let mut extra = before.dwExStyle & !WS_EX_APPWINDOW;
    // Qt still subtracts the original frame when laying out its widgets.
    // Let it keep the frame and put it outside the clipping viewport. Chromium
    // draws its own buttons in client space, including Electron's title overlay.
    if !matches!(kind, App::WeChat) {
        style &= !(WS_CAPTION | WS_THICKFRAME | WS_SYSMENU | WS_MINIMIZEBOX | WS_MAXIMIZEBOX);
        extra &= !(WS_EX_WINDOWEDGE | WS_EX_CLIENTEDGE | WS_EX_DLGMODALFRAME);
    }
    (style.0, extra.0)
}

// A child is positioned relative to its parent's client origin. Use measured
// margins after changing styles, because DPI and custom nonclient calculations
// can invalidate AdjustWindowRect estimates. clip_top is already in pixels.
fn outer_rect(current: &WINDOWINFO, width: i32, height: i32, clip_top: i32) -> RECT {
    let w = current.rcWindow;
    let c = current.rcClient;
    RECT {
        left: w.left - c.left,
        top: w.top - c.top - clip_top,
        right: width + w.right - c.right,
        bottom: height + w.bottom - c.bottom - clip_top,
    }
}

impl Attachment {
    pub(super) fn attach(viewport: HWND, hwnd: HWND, kind: App) -> Result<Self, String> {
        let host = owner(viewport);
        let source = owner(hwnd);
        // SAFETY: only query the viewport owned by this process and the
        // normalized window already authorized and selected by the caller.
        if host.0 != unsafe { GetCurrentProcessId() } || host.1 == 0 || source.0 == host.0 {
            return Err(ACCESS.into());
        }
        let process = Process::open(source.0).ok_or(GONE)?;
        let before = info(hwnd)?;
        let area = info(viewport)?.rcClient;
        // SAFETY: read-only queries. Never take a dialog or an existing child.
        unsafe {
            if before.dwStyle.0 & (WS_CHILD | WS_MINIMIZE | WS_MAXIMIZE).0 != 0
                || GetParent(hwnd).is_ok()
                || !IsWindowVisible(hwnd).as_bool()
            {
                return Err(ACCESS.into());
            }
            if !IsWindowEnabled(hwnd).as_bool() || IsHungAppWindow(hwnd).as_bool() {
                return Err(BUSY.into());
            }
        }
        let (style, extra) = child_styles(&before, kind);
        let mut result = Self {
            hwnd,
            source,
            process,
            viewport,
            host,
            before,
            armed: false,
        };
        result.check()?;
        // Arm before the first mutation. A partial hide or style update
        // must also be reversible when SetParent never ran.
        result.armed = true;
        result.hide()?;
        result.style(GWL_STYLE, style)?;
        result.style(GWL_EXSTYLE, extra)?;
        result.check()?;
        // SAFETY: both identities were just verified. SetParent returns the
        // *previous* parent, which can be null on success. Check the relation.
        unsafe {
            let _ = SetParent(hwnd, Some(viewport));
            if GetAncestor(hwnd, GA_PARENT) != viewport {
                return Err(ACCESS.into());
            }
        }
        let width = area.right - area.left;
        let height = area.bottom - area.top;
        let mut flags = SWP_FRAMECHANGED | SWP_SHOWWINDOW;
        if width <= 0 || height <= 0 {
            flags |= SWP_NOSIZE;
        }
        result.place(
            RECT {
                right: width,
                bottom: height,
                ..Default::default()
            },
            flags,
        )?;
        result.check()?;
        let attached = info(hwnd)?;
        // SAFETY: a frame update can dispatch code in the target process.
        // Confirm the result even if every API reported success.
        if !attached.dwStyle.contains(WS_CHILD | WS_VISIBLE)
            || unsafe { GetAncestor(hwnd, GA_PARENT) } != viewport
        {
            return Err(ACCESS.into());
        }
        Ok(result)
    }

    fn live(&self) -> bool {
        self.process.running() && owner(self.hwnd) == self.source
    }

    fn check(&self) -> Result<(), String> {
        if !self.live() || owner(self.viewport) != self.host {
            return Err(GONE.into());
        }
        Ok(())
    }

    fn style(&self, index: WINDOW_LONG_PTR_INDEX, value: u32) -> Result<(), String> {
        if !self.live() {
            return Err(GONE.into());
        }
        // SAFETY: only the two 32-bit style fields are written. A previous
        // style of zero is valid, so disambiguate it from an API failure.
        unsafe {
            SetLastError(ERROR_SUCCESS);
            if SetWindowLongW(self.hwnd, index, value as i32) == 0
                && GetLastError() != ERROR_SUCCESS
            {
                return Err(ACCESS.into());
            }
        }
        Ok(())
    }

    fn place(&self, r: RECT, flags: SET_WINDOW_POS_FLAGS) -> Result<(), String> {
        if !self.live() {
            return Err(GONE.into());
        }
        // SAFETY: never change activation, owner or Z order. Keep this call
        // synchronous so a queued resize cannot run after the window is free.
        unsafe {
            SetWindowPos(
                self.hwnd,
                None,
                r.left,
                r.top,
                r.right - r.left,
                r.bottom - r.top,
                flags | SWP_NOACTIVATE | SWP_NOOWNERZORDER | SWP_NOZORDER,
            )
        }
        .map_err(|_| ACCESS.into())
    }

    fn hide(&self) -> Result<(), String> {
        self.place(RECT::default(), SWP_NOMOVE | SWP_NOSIZE | SWP_HIDEWINDOW)
    }

    pub(super) fn fit(&mut self, width: i32, height: i32, clip_top: i32) -> Result<(), String> {
        // WM_SIZE carries a 16-bit client width and height.
        const SIZES: std::ops::RangeInclusive<i32> = 1..=u16::MAX as i32;
        if !self.armed
            || !SIZES.contains(&width)
            || !SIZES.contains(&height)
            || !(0..height).contains(&clip_top)
        {
            return Err(ACCESS.into());
        }
        self.check()?;
        let current = info(self.hwnd)?;
        // SAFETY: do not move an app which reparented itself, or disturb a
        // modal interaction. Check live geometry even if our target is unchanged.
        unsafe {
            if GetAncestor(self.hwnd, GA_PARENT) != self.viewport
                || current.dwStyle.0 & WS_CHILD.0 == 0
            {
                return Err(ACCESS.into());
            }
            if !IsWindowEnabled(self.hwnd).as_bool() || IsHungAppWindow(self.hwnd).as_bool() {
                return Ok(());
            }
        }
        let host = info(self.viewport)?.rcClient;
        let c = current.rcClient;
        if c.left == host.left
            && c.top == host.top - clip_top
            && c.right - c.left == width
            && c.bottom - c.top == height
        {
            return Ok(());
        }
        self.place(
            outer_rect(&current, width, height, clip_top),
            SET_WINDOW_POS_FLAGS(0),
        )
    }

    pub(super) fn detach(&mut self) -> Result<(), String> {
        if !self.armed || !self.live() {
            self.armed = false;
            return Ok(());
        }
        // SAFETY: check the actual parent rather than relying on an attach
        // stage. A failed attachment may already have changed native state.
        let parent = unsafe { GetAncestor(self.hwnd, GA_PARENT) };
        if parent == self.viewport {
            self.check()?;
            let _ = self.hide();
            self.check()?;
            // SAFETY: release only our own parent relationship. GetParent can
            // still return the desktop until WS_CHILD is cleared below.
            unsafe {
                let _ = SetParent(self.hwnd, None);
            }
        }
        if !self.live() {
            self.armed = false;
            return Ok(());
        }
        // SAFETY: an unowned top-level window has the desktop as GA_PARENT.
        let parent = unsafe { GetAncestor(self.hwnd, GA_PARENT) };
        if parent == self.viewport {
            let _ = self.place(RECT::default(), SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
            return Err(ACCESS.into());
        }
        if !parent.is_invalid() && parent != unsafe { GetDesktopWindow() } {
            // The app moved itself to a different host. Do not steal it.
            self.armed = false;
            return Err(ACCESS.into());
        }
        // A modal may have disabled the app after attachment. Preserve that
        // live bit. Never enable its parent or dismiss a dialog here.
        // SAFETY: read only the current source's style bits.
        let disabled = unsafe { GetWindowLongW(self.hwnd, GWL_STYLE) } as u32 & WS_DISABLED.0;
        let style = (self.before.dwStyle.0 & !(WS_VISIBLE | WS_DISABLED).0) | disabled;
        let normal = self.style(GWL_STYLE, style);
        let extra = self.style(GWL_EXSTYLE, self.before.dwExStyle.0);
        // Always attempt to show it, even if a preceding style restore failed.
        // Use the pre-lease normal rectangle as a fallback until the caller
        // reapplies the true placement, including maximized state.
        let shown = self.place(self.before.rcWindow, SWP_FRAMECHANGED | SWP_SHOWWINDOW);
        normal.and(extra).and(shown)?;
        if self.live() {
            let restored = info(self.hwnd)?;
            // SAFETY: validate that Windows really made this an unowned window.
            if (restored.dwStyle.0 & (WS_VISIBLE | WS_CHILD).0) != WS_VISIBLE.0
                || unsafe { GetParent(self.hwnd) }.is_ok()
            {
                return Err(ACCESS.into());
            }
            // Chrome can keep its child border after the original outer rectangle
            // and styles return. Recalculate once while visible if that happened.
            if restored.rcWindow == self.before.rcWindow
                && restored.rcClient != self.before.rcClient
            {
                self.place(RECT::default(), SWP_NOMOVE | SWP_NOSIZE | SWP_FRAMECHANGED)?;
            }
        }
        self.armed = false;
        Ok(())
    }
}

impl Drop for Attachment {
    fn drop(&mut self) {
        // Retrying is safe while the HWND still belongs to the same thread.
        // Never spin on a native error during shutdown.
        if self.detach().is_err() && self.armed {
            let _ = self.detach();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn preserve_qt_frame_and_clip_chromium_controls() {
        let before = WINDOWINFO {
            dwStyle: WS_VISIBLE | WS_POPUP | WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN,
            dwExStyle: WS_EX_APPWINDOW | WS_EX_WINDOWEDGE | WS_EX_NOREDIRECTIONBITMAP,
            ..Default::default()
        };
        let shared = WS_CHILD | WS_CLIPSIBLINGS | WS_CLIPCHILDREN;
        let (qt, extra) = child_styles(&before, App::WeChat);
        assert_eq!(qt, (shared | WS_OVERLAPPEDWINDOW).0);
        assert_eq!(extra, (WS_EX_WINDOWEDGE | WS_EX_NOREDIRECTIONBITMAP).0);
        for kind in [App::T3, App::Chrome, App::Edge] {
            assert_eq!(
                child_styles(&before, kind),
                (shared.0, WS_EX_NOREDIRECTIONBITMAP.0)
            );
        }
    }

    #[test]
    fn measured_frame_and_top_clip_are_both_outside_viewport() {
        let window = WINDOWINFO {
            rcWindow: RECT {
                left: -2100,
                top: 100,
                right: -1200,
                bottom: 700,
            },
            rcClient: RECT {
                left: -2092,
                top: 131,
                right: -1208,
                bottom: 692,
            },
            ..Default::default()
        };
        // Ignore the previous screen origin. Keep the full client dimensions.
        let r = outer_rect(&window, 902, 612, 40);
        assert_eq!((r.left, r.top), (-8, -71));
        assert_eq!((r.right - r.left, r.bottom - r.top), (918, 651));
    }
}
