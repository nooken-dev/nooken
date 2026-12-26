//! Keep a rounded frame on the *game* while it is presenting a Chromium
//! window. Chromium suspends pages completely covered by opaque rectangular
//! windows. A shaped frame lets the page keep painting behind the island.
//! No browser flags, preferences or native window styles are changed.
use super::rect;

use windows::Win32::{
    Foundation::{HWND, RECT},
    Graphics::Gdi::{CreateRoundRectRgn, DeleteObject, GetWindowRgnBox, RGN_ERROR, SetWindowRgn},
    UI::WindowsAndMessaging::IsWindow,
};

pub(crate) struct Corners {
    host: HWND,
    size: Option<(i32, i32)>,
    available: bool,
}

impl Corners {
    pub(crate) fn new(host: HWND, enabled: bool) -> Self {
        let mut bounds = RECT::default();
        // SAFETY: query the game only. Never replace an existing custom region.
        let available = enabled && unsafe { GetWindowRgnBox(host, &mut bounds) == RGN_ERROR };

        #[cfg(debug_assertions)]
        if std::env::var_os("NOOKEN_QA_T3_PID").is_some() {
            println!("Game frame available {:?}", available);
        }

        Self {
            host,
            size: None,
            available,
        }
    }

    pub(crate) fn fit(&mut self) {
        if !self.available {
            return;
        }

        let Some(r) = rect(self.host) else { return };
        let size = (r.right - r.left, r.bottom - r.top);

        if self.size == Some(size) || size.0 < 64 || size.1 < 64 {
            return;
        }

        // SAFETY: SetWindowRgn transfers ownership to the OS on success.
        // Outer frame only. The rectangular client stays at native size.
        unsafe {

            let shape = CreateRoundRectRgn(0, 0, size.0 + 1, size.1 + 1, 14, 14);

            if shape.is_invalid() {
                return;
            }

            if SetWindowRgn(self.host, Some(shape), true) == 0 {
                let _ = DeleteObject(shape.into());
            } else {

                self.size = Some(size);

                #[cfg(debug_assertions)]
                if std::env::var_os("NOOKEN_QA_T3_PID").is_some() {
                    println!(
                        "Set game shape to {:?} {:?}",
                        size,
                        GetWindowRgnBox(self.host, &mut RECT::default())
                    );
                }

            }

        }
    }
}

impl Drop for Corners {
    fn drop(&mut self) {
        // SAFETY: restore the original unshaped frame when leaving the desk.
        unsafe {
            if self.size.is_some() && IsWindow(Some(self.host)).as_bool() {
                SetWindowRgn(self.host, None, true);
            }
        }
    }
}
