//! Input, cursor and drag API. Ownership checks remain inside the seat handlers.

use crate::{cursor::Picture, shell::Shell};
use std::{
    ffi::{CStr, c_char},
    ptr,
};

use super::{Handle, access, event, with_runtime};

/// Transfer seat focus, releasing any held keys and buttons first.
#[unsafe(no_mangle)]
extern "C" fn pb_focus(handle: Handle, active: i32) {
    event(handle, |shell, identifier| shell.focus(identifier, active != 0));
}

/// Motion delivered only to the active scene.
#[unsafe(no_mangle)]
extern "C" fn pb_motion(handle: Handle, horizontal: f64, vertical: f64) {
    event(handle, |shell, identifier| {
        if shell.views.active == Some(identifier) {
            shell.hover(identifier, (horizontal, vertical).into());
        }
    });
}

/// Permit a cursor change over an unfocused scene without granting it keyboard focus.
#[unsafe(no_mangle)]
extern "C" fn pb_hover(handle: Handle, horizontal: f64, vertical: f64) {
    event(handle, |shell, identifier| shell.hover(identifier, (horizontal, vertical).into()));
}

/// Withdraw the pointer target unless an implicit button grab is in progress.
#[unsafe(no_mangle)]
extern "C" fn pb_pointer_leave(handle: Handle) {
    event(handle, Shell::leave);
}

/// Forward a single mouse transition.
#[unsafe(no_mangle)]
extern "C" fn pb_button(handle: Handle, code: i32, down: i32) {
    event(handle, |shell, identifier| {
        shell.button(identifier, code.cast_unsigned(), down != 0);
    });
}

/// Legacy wheel events always use 15 pixels per notch.
#[unsafe(no_mangle)]
extern "C" fn pb_scroll(handle: Handle, horizontal: f64, vertical: f64) {
    pb_scroll_from(handle, horizontal, vertical, 0);
}

/// Preserve the physical wheel or touchpad source.
#[unsafe(no_mangle)]
extern "C" fn pb_scroll_from(handle: Handle, horizontal: f64, vertical: f64, source: i32) {
    event(handle, |shell, identifier| {
        shell.scroll(identifier, horizontal, vertical, source == 1);
    });
}

/// Apply the host's keypad state before delivering a physical key.
#[unsafe(no_mangle)]
extern "C" fn pb_set_num_lock(handle: Handle, enabled: i32) {
    event(handle, |shell, identifier| shell.num_lock(identifier, enabled != 0));
}

/// Send a physical evdev code to the currently focused client.
#[unsafe(no_mangle)]
extern "C" fn pb_key(handle: Handle, code: i32, down: i32) {
    event(handle, |shell, identifier| shell.key(identifier, code.cast_unsigned(), down != 0));
}

/// The host copies custom images before the next dispatch.
#[repr(C)]
#[derive(Default)]
struct CursorInfo {
    /// Shape number, -1 hidden, or zero for a custom texture.
    shape: i32,
    /// Logical bitmap width.
    width: i32,
    /// Logical bitmap height.
    height: i32,
    /// Logical horizontal offset.
    hotspot_x: i32,
    /// Logical vertical offset.
    hotspot_y: i32,
    /// Borrowed straight-alpha RGBA8 pixels or null.
    pixels: *const u8,
}

impl From<&Picture> for CursorInfo {
    fn from(picture: &Picture) -> Self {
        match picture {
            Picture::Shape(shape) => Self {
                shape: *shape,
                ..Self::default()
            },
            Picture::Bitmap { size, hotspot, pixels } => Self {
                shape: 0,
                width: size.w,
                height: size.h,
                hotspot_x: hotspot.x,
                hotspot_y: hotspot.y,
                pixels: pixels.as_ptr(),
            },
        }
    }
}

/// Read an independent image stream, leaving the output untouched for known revisions.
///
/// # Safety
/// A non-null output must be writable for one cursor record.
unsafe fn read_picture(handle: Handle, known: u64, output: *mut CursorInfo, drag: bool) -> u64 {
    if output.is_null() {
        return 0;
    }
    with_runtime(handle, |runtime, identifier| {
        if drag && (runtime.shell.views.active != Some(identifier) || !runtime.shell.input.drag.active()) {
            return 0;
        }
        let renderer = crate::cursor::BitmapRenderer {
            software: &mut runtime.renderer,
            #[cfg(feature = "gpu")]
            accelerated: runtime.shell.graphics.renderer.as_mut(),
        };
        let (revision, picture) = runtime.shell.input.images.read(renderer, known, drag);
        if let Some(picture) = picture {
            // SAFETY: output was checked above and is writable per the caller contract.
            unsafe { output.write(CursorInfo::from(picture)) };
        }
        revision
    })
    .unwrap_or_default()
}

/// Borrow the seat cursor when it changes.
///
/// # Safety
/// The output must be null or writable for one `pb_cursor_info`.
#[unsafe(no_mangle)]
unsafe extern "C" fn pb_cursor(handle: Handle, known: u64, output: *mut CursorInfo) -> u64 {
    // SAFETY: The caller upholds the same output contract.
    unsafe { read_picture(handle, known, output, false) }
}

/// Zero denotes no drag, one a drag without a supplied icon.
///
/// # Safety
/// The output must be null or writable for one `pb_cursor_info`.
#[unsafe(no_mangle)]
unsafe extern "C" fn pb_drag_image(handle: Handle, known: u64, output: *mut CursorInfo) -> u64 {
    // SAFETY: The caller upholds the same output contract.
    unsafe { read_picture(handle, known, output, true) }
}

/// Never allow one application's seat to enter a different private display.
#[unsafe(no_mangle)]
extern "C" fn pb_drag_hover(handle: Handle, target: Handle, horizontal: f64, vertical: f64) -> i32 {
    access(|registry| {
        let origin = registry.addresses.get(&handle.addr())?;
        let destination = registry.addresses.get(&target.addr())?;
        if origin.display != destination.display {
            return None;
        }
        let runtime = registry.displays.get_mut(&origin.display)?;
        let result = runtime
            .shell
            .drag_hover(origin.view, destination.view, (horizontal, vertical).into());
        runtime.flush();
        Some(result)
    })
    .unwrap_or_default()
}

/// Borrow the live copy-capable MIME types until the next dispatch.
///
/// # Safety
/// The count output must be null or writable for one `size_t`.
#[unsafe(no_mangle)]
unsafe extern "C" fn pb_drag_types(handle: Handle, count: *mut usize) -> *const *const c_char {
    if count.is_null() {
        return ptr::null();
    }
    let (length, formats) = with_runtime(handle, |runtime, identifier| {
        let types = runtime.shell.input.drag.types();
        if runtime.shell.views.active != Some(identifier) || types.is_empty() {
            (0, ptr::null())
        } else {
            (types.len(), types.as_ptr())
        }
    })
    .unwrap_or_default();
    // SAFETY: count was checked above and is writable per the caller contract.
    unsafe { count.write(length) };
    formats
}

/// Preview or perform an explicit island drop.
///
/// # Safety
/// The MIME string must be null or terminated and a nonnegative descriptor must be live.
#[unsafe(no_mangle)]
unsafe extern "C" fn pb_drag_copy(handle: Handle, mime: *const c_char, descriptor: i32) -> i32 {
    if mime.is_null() {
        return 0;
    }
    // SAFETY: The caller supplies a readable, terminated MIME name.
    let Ok(format) = unsafe { CStr::from_ptr(mime) }.to_str() else {
        return 0;
    };
    let writer = if descriptor < 0 {
        None
    } else {
        let Some(writer) = super::clipboard::duplicate(descriptor) else {
            return 0;
        };
        Some(writer)
    };
    with_runtime(handle, |runtime, identifier| {
        let result = runtime.shell.drag_copy(identifier, format, writer);
        runtime.flush();
        i32::from(result)
    })
    .unwrap_or_default()
}

/// Finish an outstanding copy only after the host has drained its reader.
#[unsafe(no_mangle)]
extern "C" fn pb_drag_copy_finish(handle: Handle) {
    event(handle, |shell, _| shell.input.drag.finish());
}
