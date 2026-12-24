//! Window and geometry helpers for native child views.
use raw_window_handle::{HandleError, HasWindowHandle, RawWindowHandle, Win32WindowHandle, WindowHandle};
use std::num::NonZeroIsize;
use windows::Win32::{Foundation::HWND, System::Threading::GetCurrentThreadId, UI::WindowsAndMessaging::GetWindowThreadProcessId};
use wry::dpi::{PhysicalPosition, PhysicalSize};

pub(crate) struct Parent(pub(crate) NonZeroIsize);

impl HasWindowHandle for Parent {
    fn window_handle(&self) -> Result<WindowHandle<'_>, HandleError> {
        // SAFETY: verified to belong to the calling thread; the game owns the HWND
        // until the child view closes. Wry uses it to create a child.
        unsafe { Ok(WindowHandle::borrow_raw(RawWindowHandle::Win32(Win32WindowHandle::new(self.0)))) }
    }
}

pub(crate) fn rect(a: [i32; 4]) -> wry::Rect {
    wry::Rect {
        position: PhysicalPosition::new(a[0], a[1]).into(),
        size: PhysicalSize::new(a[2].max(1) as u32, a[3].max(1) as u32).into(),
    }
}

pub(crate) fn game_window(parent: i64) -> Result<Parent, String> {
    let parent = Parent(NonZeroIsize::new(parent as isize).ok_or("The game window is missing.")?);

    // SAFETY: only compare the thread ID. Don't pass arbitrary windows to Wry.
    if unsafe { GetWindowThreadProcessId(HWND(parent.0.get() as *mut _), None) != GetCurrentThreadId() } {
        return Err("The child view must be created on the game window's thread.".into());
    }

    Ok(parent)
}
