//! Explicit, per-session selection handles. No implicit host clipboard connection.

use std::{
    ffi::{CStr, c_char},
    os::fd::{FromRawFd, OwnedFd},
    ptr,
};

use super::{Handle, Session, access, allocate, with_runtime};

/// Duplicate a caller-owned descriptor without taking ownership of it, even for an invalid input.
pub(super) fn duplicate(descriptor: i32) -> Option<OwnedFd> {
    // SAFETY: F_DUPFD_CLOEXEC accepts an integer and returns a fresh descriptor or -1.
    let copy = unsafe { libc::fcntl(descriptor, libc::F_DUPFD_CLOEXEC, 0) };
    if copy < 0 {
        return None;
    }
    // SAFETY: The unique successful duplicate is immediately transferred into OwnedFd.
    Some(unsafe { OwnedFd::from_raw_fd(copy) })
}

/// Allocate an isolated clipboard with no selected content.
#[unsafe(no_mangle)]
extern "C" fn pb_clipboard_create() -> Handle {
    access(|registry| {
        let identifier = allocate()?;
        registry.sessions.insert(identifier, Session::default());
        Some(ptr::without_provenance_mut(identifier))
    })
    .unwrap_or_default()
}

/// Join a launch to an explicit session before starting its clients.
#[unsafe(no_mangle)]
extern "C" fn pb_clipboard_join(handle: Handle, session: Handle) -> i32 {
    access(|registry| {
        let address = registry.addresses.get(&handle.addr())?;
        let shell = &mut registry.displays.get_mut(&address.display)?.shell;
        let session = registry.sessions.get_mut(&session.addr())?;
        Some(i32::from(shell.clipboard.join(session, &shell.display, &shell.seat)))
    })
    .unwrap_or_default()
}

/// Remove all peer offers and release private cached data.
#[unsafe(no_mangle)]
extern "C" fn pb_clipboard_destroy(session: Handle) {
    access(|registry| registry.sessions.remove(&session.addr()));
}

/// Zero when no client content is available to the game.
#[unsafe(no_mangle)]
extern "C" fn pb_clipboard_generation(session: Handle) -> u64 {
    access(|registry| registry.sessions.get(&session.addr()).map(Session::generation)).unwrap_or_default()
}

/// Only an explicit focused copy gesture permits host export.
#[unsafe(no_mangle)]
extern "C" fn pb_clipboard_copied(session: Handle) -> u64 {
    access(|registry| registry.sessions.get(&session.addr()).map(Session::copied)).unwrap_or_default()
}

/// Request the first available format without retaining any caller storage.
///
/// # Safety
/// The types array must contain count readable, terminated strings. The descriptor is borrowed.
#[unsafe(no_mangle)]
unsafe extern "C" fn pb_clipboard_read(session: Handle, types: *const *const c_char, count: i32, descriptor: i32) -> i32 {
    if types.is_null() || count <= 0 {
        return 0;
    }
    let Some(writer) = duplicate(descriptor) else { return 0 };
    // SAFETY: The length is positive and the input is an array for this call.
    let names = unsafe { std::slice::from_raw_parts(types, count.cast_unsigned() as usize) };
    let mut formats = Vec::with_capacity(names.len());
    for name in names {
        if name.is_null() {
            return 0;
        }
        // SAFETY: Each non-null array entry is terminated and readable for this call.
        let Ok(format) = unsafe { CStr::from_ptr(*name) }.to_str() else {
            return 0;
        };
        formats.push(format);
    }
    access(|registry| {
        let peer = registry.sessions.get_mut(&session.addr())?;
        i32::try_from(peer.read(&formats, writer)).ok()
    })
    .unwrap_or_default()
}

/// Offer one explicitly pasted host format only to the focused seat.
///
/// # Safety
/// For nonzero size, bytes must be readable for the duration of this call.
#[unsafe(no_mangle)]
unsafe extern "C" fn pb_clipboard_offer(handle: Handle, png: i32, bytes: *const u8, size: usize) -> i32 {
    let maximum = if png == 0 { 1 << 20 } else { 64 << 20 };
    if size > maximum || (size > 0 && bytes.is_null()) {
        return 0;
    }
    let content = if size == 0 {
        &[]
    } else {
        // SAFETY: Bounded length, non-null, and borrowed only during the call.
        unsafe { std::slice::from_raw_parts(bytes, size) }
    };
    with_runtime(handle, |runtime, identifier| {
        if runtime.shell.views.active != Some(identifier) {
            return 0;
        }
        let offered = runtime.shell.clipboard.offer(png != 0, content);
        runtime.flush();
        i32::from(offered)
    })
    .unwrap_or_default()
}
