//! The chosen app is a real child of a private, transparent viewport.
//! Windows clips native drags to this parent. Only Godot's copy of its
//! pixels is visible, even between frames while moving the game window.
use super::{ACCESS, App, GONE, child::Attachment, owner};
use windows::{
    Win32::{
        Foundation::{COLORREF, HWND, RECT},
        UI::WindowsAndMessaging::*,
    },
    core::w,
};

pub(super) struct Viewport {
    pub(super) window: HWND,
    app: HWND,
    attachment: Option<Attachment>,
}
impl Viewport {
    pub(super) fn new(game: HWND, app: HWND, kind: App, rect: RECT) -> Result<Self, String> {
        let w = rect.right - rect.left;
        let h = rect.bottom - rect.top;
        // SAFETY: create an initially hidden host on this GUI thread. It's
        // never an owned window of the game, so a game crash can't destroy it.
        let window = unsafe {
            CreateWindowExW(
                WS_EX_TOOLWINDOW | WS_EX_CONTROLPARENT | WS_EX_LAYERED | WS_EX_TRANSPARENT,
                w!("STATIC"),
                w!(""),
                WS_POPUP | WS_CLIPCHILDREN | WS_CLIPSIBLINGS,
                rect.left,
                rect.top,
                w,
                h,
                None,
                None,
                None,
                None,
            )
        }
        .map_err(|_| "Couldn’t create the app viewport.")?;
        let mut view = Self {
            window,
            app,
            attachment: None,
        };
        // SAFETY: zero opacity applies to the desktop composition of our
        // own window. WGC receives its pixels before desktop blending.
        // Abort before touching the app if transparency isn't supported.
        unsafe {
            SetLayeredWindowAttributes(window, COLORREF(0), 0, LWA_ALPHA).map_err(|_| ACCESS)?;
        }
        view.attachment = Some(Attachment::attach(window, app, kind)?);
        view.fit(rect)?;
        // SAFETY: this hidden viewport has no desktop hit target. Keep
        // it behind the game, without activating the user's application.
        unsafe {
            SetWindowPos(
                window,
                Some(game),
                0,
                0,
                0,
                0,
                SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOOWNERZORDER | SWP_SHOWWINDOW,
            )
        }
        .map_err(|_| ACCESS)?;
        Ok(view)
    }

    pub(super) fn fit(&mut self, rect: RECT) -> Result<(), String> {
        self.attachment
            .as_mut()
            .ok_or(GONE)?
            .fit(rect.right - rect.left, rect.bottom - rect.top, 0)
    }
    pub(super) fn release(&mut self) -> Result<(), String> {
        if let Some(child) = &mut self.attachment {
            child.detach()?;
        }
        self.attachment = None;
        Ok(())
    }
}
impl Drop for Viewport {
    fn drop(&mut self) {
        let _ = self.release();
        self.attachment = None;
        // SAFETY: this thread created the viewport. Don't destroy a
        // parent if Windows has refused to release its foreign child.
        unsafe {
            if owner(self.window).0 == std::process::id()
                && !IsChild(self.window, self.app).as_bool()
            {
                let _ = DestroyWindow(self.window);
            }
        }
    }
}
