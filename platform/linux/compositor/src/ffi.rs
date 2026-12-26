//! Main-thread ABI for the game extension. Opaque IDs are never dereferenced.
//! A stale handle, a handle belonging to another thread or reentry fails closed.

mod clipboard;
mod input;
mod window;

use std::{
    cell::RefCell,
    collections::HashMap,
    ffi::{c_char, c_void},
    ptr,
    sync::atomic::{AtomicUsize, Ordering},
};

use crate::{
    clipboard::Session,
    clock::Visibility,
    frame::{Dimensions, PixelOrder},
    runtime::Runtime,
    shell::Shell,
    windows::{PRIMARY, View, ViewId},
};

/// Handle tokens are address-sized for ABI compatibility. They carry no pointer provenance.
type Handle = *mut c_void;

/// Distinguish the display owner from the view within that display.
#[derive(Clone, Copy)]
struct Address {
    /// Authoritative display key. Only a primary handle can destroy the display.
    display: usize,
    /// Per-display identity, also used in window parent references.
    view: ViewId,
}

/// A registry per host thread enforces Wayland, renderer and `GDExtension` thread affinity.
#[derive(Default)]
struct Registry {
    /// Private display instances, each owning its directory and all guest sockets.
    displays: HashMap<usize, Runtime>,
    /// Includes the original display handle as view one.
    addresses: HashMap<usize, Address>,
    /// An explicit selection session spans only the displays joined by the host.
    sessions: HashMap<usize, Session>,
}

thread_local! {
    /// Never share a Wayland object or engine surface between threads.
    static THREAD: RefCell<Registry> = RefCell::new(Registry::default());
}

/// Generate globally unique non-null tokens, retiring the allocator on exhaustion.
fn allocate() -> Option<usize> {
    static NEXT: AtomicUsize = AtomicUsize::new(0x1000);
    NEXT.fetch_update(Ordering::Relaxed, Ordering::Relaxed, |value| value.checked_add(1))
        .ok()
}

/// Reject recursive borrows at the foreign interface without unwinding across C.
fn access<Result>(operation: impl FnOnce(&mut Registry) -> Option<Result>) -> Option<Result> {
    THREAD
        .try_with(|registry| {
            let mut state = registry.try_borrow_mut().ok()?;
            operation(&mut state)
        })
        .ok()
        .flatten()
}

/// Route a call to the correct independent scene, including the original while it owns siblings.
fn with_runtime<Result>(handle: Handle, operation: impl FnOnce(&mut Runtime, ViewId) -> Result) -> Option<Result> {
    access(|registry| {
        let address = registry.addresses.get(&handle.addr())?;
        let runtime = registry.displays.get_mut(&address.display)?;
        Some(operation(runtime, address.view))
    })
}

/// Read or update one view, excluding other views on the same display.
fn with_view<Result>(handle: Handle, operation: impl FnOnce(&mut View) -> Result) -> Option<Result> {
    with_runtime(handle, |runtime, identifier| runtime.shell.views.get_mut(identifier).map(operation)).flatten()
}

/// Deliver a client event and flush before returning to the game.
fn event(handle: Handle, operation: impl FnOnce(&mut Shell, ViewId)) {
    with_runtime(handle, |runtime, identifier| {
        operation(&mut runtime.shell, identifier);
        runtime.flush();
    });
}

/// ABI identification lets release and QA builds reject an accidentally loaded legacy library.
#[unsafe(no_mangle)]
extern "C" fn pb_compositor_backend() -> *const c_char {
    c"Smithay".as_ptr()
}

/// Binary interface introduced with the Rust display implementation.
#[unsafe(no_mangle)]
extern "C" fn pb_compositor_abi_version() -> u32 {
    1
}

/// Create a private display only after every requested dimension has been validated.
fn create(width: i32, height: i32, order: PixelOrder) -> Handle {
    access(|registry| {
        let dimensions = Dimensions::new(width, height)?;
        let runtime = Runtime::new(dimensions, order)
            .map_err(|error| eprintln!("Cannot open private display: {error}"))
            .ok()?;
        let display = allocate()?;
        registry.displays.insert(display, runtime);
        registry.addresses.insert(display, Address { display, view: PRIMARY });
        Some(ptr::without_provenance_mut(display))
    })
    .unwrap_or_default()
}

/// Create a display returning RGBA8 images.
#[unsafe(no_mangle)]
extern "C" fn pb_create(width: i32, height: i32) -> Handle {
    create(width, height, PixelOrder::Rgba)
}

/// Create a display returning native BGRA8 images suitable for direct presentation.
#[unsafe(no_mangle)]
extern "C" fn pb_create_bgra(width: i32, height: i32) -> Handle {
    create(width, height, PixelOrder::Bgra)
}

/// Borrow the absolute Wayland endpoint for child-process launch.
#[unsafe(no_mangle)]
extern "C" fn pb_socket(handle: Handle) -> *const c_char {
    with_runtime(handle, |runtime, _| runtime.socket.as_ptr()).unwrap_or_default()
}

/// True only after a verified render node has been advertised on this display.
#[unsafe(no_mangle)]
extern "C" fn pb_gpu(handle: Handle) -> i32 {
    #[cfg(feature = "gpu")]
    return with_runtime(handle, |runtime, _| i32::from(runtime.shell.graphics.renderer.is_some())).unwrap_or_default();
    #[cfg(not(feature = "gpu"))]
    {
        let _ = handle;
        0
    }
}

/// Reserve an X endpoint lazily, starting the compatibility server only on actual connection.
#[unsafe(no_mangle)]
extern "C" fn pb_xdisplay(handle: Handle) -> *const c_char {
    #[cfg(feature = "xwayland")]
    return with_runtime(handle, |runtime, _| runtime.reserve_x11()).unwrap_or_default();
    #[cfg(not(feature = "xwayland"))]
    {
        let _ = handle;
        ptr::null()
    }
}

/// The Xauthority path belongs only to the reserved endpoint of this private display.
#[unsafe(no_mangle)]
extern "C" fn pb_xauthority(handle: Handle) -> *const c_char {
    #[cfg(feature = "xwayland")]
    return with_runtime(handle, |runtime, _| {
        runtime.legacy.as_ref().map_or(ptr::null(), |server| server.authority().as_ptr())
    })
    .unwrap_or_default();
    #[cfg(not(feature = "xwayland"))]
    {
        let _ = handle;
        ptr::null()
    }
}

/// Permit compatibility sizing only when explicitly requested by the launcher.
#[unsafe(no_mangle)]
extern "C" fn pb_x11_ignore_max_size(handle: Handle) {
    with_runtime(handle, |runtime, _| runtime.shell.views.ignore_maximum = true);
}

/// Translate a recoverable dispatch error to the ABI's closed result.
fn dispatch(handle: Handle, visibility: Visibility) -> i32 {
    with_runtime(handle, |runtime, identifier| match runtime.dispatch(identifier, visibility) {
        Ok(status) => status,
        Err(error) => {
            if let Some(view) = runtime.shell.views.get_mut(identifier) {
                if !view.failed() {
                    eprintln!("Private display dispatch failed: {error}");
                }
                view.fail();
            }
            -1
        }
    })
    .unwrap_or(-1)
}

/// Advance a visible application's clock.
#[unsafe(no_mangle)]
extern "C" fn pb_poll(handle: Handle) -> i32 {
    dispatch(handle, Visibility::Visible)
}

/// Continue processing selection, input and lifecycle for a fully covered application.
#[unsafe(no_mangle)]
extern "C" fn pb_poll_covered(handle: Handle) -> i32 {
    dispatch(handle, Visibility::Covered)
}

/// Invalidate all sibling handles before releasing the display's sockets and protocol state.
#[unsafe(no_mangle)]
extern "C" fn pb_destroy(handle: Handle) {
    access(|registry| {
        let display = handle.addr();
        let runtime = registry.displays.remove(&display)?;
        registry.addresses.retain(|_, address| address.display != display);
        drop(runtime);
        // Smithay recycles client pools on a worker to keep unmapping out of
        // the animation path. Honor the ABI's synchronous teardown contract.
        if !smithay::wayland::shm::drain_shm_drops() {
            eprintln!("Wayland shared-memory retirement worker disconnected");
        }
        Some(())
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn invalid_handles_and_unrepresentable_sizes_fail_closed() {
        let stale = ptr::without_provenance_mut(usize::MAX);
        assert!(pb_create(-10, 4).is_null());
        assert!(pb_create_bgra(8192, 8192).is_null());
        assert_eq!(pb_poll(stale), -1);
        assert_eq!(pb_poll_covered(ptr::null_mut()), -1);
        assert!(pb_socket(stale).is_null());
        pb_destroy(stale);
    }

    #[test]
    fn handles_have_no_cross_thread_authority() {
        let identity = allocate().unwrap();
        THREAD.with_borrow_mut(|registry| {
            registry.addresses.insert(
                identity,
                Address {
                    display: identity,
                    view: PRIMARY,
                },
            );
        });
        std::thread::spawn(move || {
            assert!(THREAD.with_borrow(|registry| !registry.addresses.contains_key(&identity)));
            assert_ne!(allocate(), Some(identity));
        })
        .join()
        .unwrap();
        THREAD.with_borrow_mut(|registry| registry.addresses.remove(&identity));
    }
}
