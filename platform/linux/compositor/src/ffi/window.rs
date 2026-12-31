//! View ownership, presentation and window lifecycle on the stable host interface.

use std::{ffi::c_char, ptr, rc::Rc};

use smithay::utils::{Physical, Size};

use super::{Address, Dimensions, Handle, PRIMARY, PixelOrder, Shell, View, Visibility, access, allocate, event, with_runtime, with_view};

/// Layout of `pb_window_info` in the host extension. IDs are local to the launch.
#[repr(C)]
struct WindowInfo {
    /// Identifier assigned at map time.
    identifier: u64,
    /// Zero for an independent window.
    parent: u64,
    /// Initial committed width.
    width: i32,
    /// Initial committed height.
    height: i32,
}

/// Share one protocol connection and seat across independently placed toplevels.
#[unsafe(no_mangle)]
extern "C" fn pb_windows_enable(handle: Handle) {
    with_runtime(handle, |runtime, _| runtime.shell.views.split = true);
}

/// Claim one new mapped scene. The owner must release its opaque handle.
///
/// # Safety
/// A non-null output must be writable for one `WindowInfo`.
#[unsafe(no_mangle)]
unsafe extern "C" fn pb_window_take(handle: Handle, output: *mut WindowInfo) -> Handle {
    if output.is_null() {
        return ptr::null_mut();
    }
    access(|registry| {
        let display = registry.addresses.get(&handle.addr())?.display;
        let runtime = registry.displays.get_mut(&display)?;
        let (view, parent, dimensions) = runtime.shell.views.take()?;
        let key = allocate()?;
        registry.addresses.insert(key, Address { display, view });
        let size: Size<i32, Physical> = dimensions.size();
        let info = WindowInfo {
            identifier: view.number(),
            parent: parent.map_or(0, super::ViewId::number),
            width: size.w,
            height: size.h,
        };
        // SAFETY: Checked non-null and the caller provides a writable record.
        unsafe { output.write(info) };
        Some(ptr::without_provenance_mut(key))
    })
    .unwrap_or_default()
}

/// Releasing the original view leaves its root handle usable for sibling lifetime management.
#[unsafe(no_mangle)]
extern "C" fn pb_window_release(handle: Handle) {
    access(|registry| {
        let address = *registry.addresses.get(&handle.addr())?;
        let runtime = registry.displays.get_mut(&address.display)?;
        runtime.shell.focus(address.view, false);
        runtime.shell.leave(address.view);
        runtime.shell.views.release(address.view);
        if address.view != PRIMARY {
            registry.addresses.remove(&handle.addr());
        }
        runtime.flush();
        Some(())
    });
}

/// The game uses these flags to route modal focus and avoid resizing fixed dialogs.
#[unsafe(no_mangle)]
extern "C" fn pb_window_flags(handle: Handle) -> i32 {
    with_runtime(handle, |runtime, identifier| {
        runtime.shell.views.flags(identifier, &runtime.shell.display)
    })
    .unwrap_or_default()
}

/// Borrow the last complete view buffer through the next dispatch on any sibling.
///
/// # Safety
/// Non-null output arguments must each be writable for a single value of their type.
#[unsafe(no_mangle)]
unsafe extern "C" fn pb_frame(handle: Handle, width: *mut i32, height: *mut i32, serial: *mut u64) -> *const u8 {
    // SAFETY: The caller provides the same outputs. Null requires a packed frame.
    unsafe { pb_frame_parts(handle, width, height, serial, ptr::null_mut()) }
}

/// Optional rectangle overriding the same coordinates in the base image.
#[repr(C)]
#[derive(Default)]
struct FrameRegion {
    /// Packed rows in the display's byte order, or null for a complete base.
    pixels: *const u8,
    /// Left, top, exclusive right and exclusive bottom in physical pixels.
    bounds: [i32; 4],
}

/// Both scene damage and slot readback use exclusive right and bottom edges.
fn bounds(region: crate::frame::Damage) -> [i32; 4] {
    [
        region.loc.x,
        region.loc.y,
        region.loc.x + region.size.w,
        region.loc.y + region.size.h,
    ]
}

impl FrameRegion {
    /// Return no override for software compositions and packed consumers.
    fn for_view(view: &View) -> Self {
        #[cfg(feature = "gpu")]
        if let Some((region, pixels)) = view.frames.mapped_region() {
            return Self {
                pixels,
                bounds: bounds(region),
            };
        }
        #[cfg(not(feature = "gpu"))]
        let _ = view;
        Self::default()
    }
}

/// Borrow the completed readback directly for synchronous texture uploads.
///
/// # Safety
/// Each non-null output must be writable for one value. Both pixel pointers
/// expire on the next poll, packed frame request, presentation or destruction.
#[unsafe(no_mangle)]
unsafe extern "C" fn pb_frame_parts(
    handle: Handle,
    width: *mut i32,
    height: *mut i32,
    serial: *mut u64,
    region: *mut FrameRegion,
) -> *const u8 {
    if width.is_null() || height.is_null() || serial.is_null() {
        return ptr::null();
    }
    with_runtime(handle, |runtime, identifier| {
        let Some(view) = runtime.host_view(identifier, !region.is_null()) else {
            return ptr::null();
        };
        let Some(frame) = view.frames.current().filter(|_| !view.failed()) else {
            return ptr::null();
        };
        let size: Size<i32, Physical> = frame.dimensions.size();
        // SAFETY: Each argument was checked for null and is writable by contract.
        unsafe {
            width.write(size.w);
            height.write(size.h);
            serial.write(frame.serial);
            if !region.is_null() {
                region.write(FrameRegion::for_view(view));
            }
        }
        frame.data()
    })
    .unwrap_or_default()
}

/// Read the output-space damage belonging to exactly the requested revision.
///
/// # Safety
/// A non-null output must point to at least four writable integers.
#[unsafe(no_mangle)]
unsafe extern "C" fn pb_damage(handle: Handle, serial: u64, output: *mut [i32; 4]) -> i32 {
    if output.is_null() {
        return 0;
    }
    with_view(handle, |view| {
        let Some(region) = view
            .frames
            .damage
            .filter(|_| !view.failed() && view.frames.current().is_some_and(|frame| frame.serial == serial))
        else {
            return 0;
        };
        // SAFETY: output is a non-null writable four-integer record per the C ABI.
        unsafe { output.write(bounds(region)) };
        1
    })
    .unwrap_or_default()
}

/// Present only matching, focused, native-format frames on the engine's Wayland connection.
///
/// # Safety
/// Non-null handles must refer to the engine's live `wl_display` and its `wl_surface`.
/// Calls run on the host display thread while its renderer is paused. The surface
/// must live through this call. Pass null to retire before replacing it. The host
/// display must outlive the private view and its presentation event queue.
#[unsafe(no_mangle)]
unsafe extern "C" fn pb_present(handle: Handle, display: Handle, surface: Handle, width: i32, height: i32) -> i32 {
    with_runtime(handle, |runtime, identifier| {
        let eligible = !display.is_null()
            && !surface.is_null()
            && runtime.shell.views.order == PixelOrder::Bgra
            && runtime.shell.views.active == Some(identifier);
        let Some(view) = runtime.host_view(identifier, false) else {
            return -1;
        };
        let result = match view.frames.current() {
            Some(frame)
                if eligible
                    && !view.failed()
                    && view.main().is_some()
                    && view.visibility == Visibility::Visible
                    && Some(frame.dimensions) == Dimensions::new(width, height) =>
            {
                // SAFETY: The game guarantees both live handles above. The immutable
                // frame loan survives until the host's asynchronous buffer release.
                unsafe { view.presenter.submit(display, surface, Rc::clone(frame), view.frames.damage) }
            }
            _ => -1,
        };
        if result < 0 {
            view.presenter.retire();
        }
        result
    })
    .unwrap_or(-1)
}

/// Return an empty string for a hidden, destroyed or unknown scene.
#[unsafe(no_mangle)]
extern "C" fn pb_title(handle: Handle) -> *const c_char {
    with_view(handle, |view| view.title().as_ptr()).unwrap_or(c"".as_ptr())
}

/// Borrow the application identity separately from the title.
#[unsafe(no_mangle)]
extern "C" fn pb_app_id(handle: Handle) -> *const c_char {
    with_view(handle, |view| view.app_id().as_ptr()).unwrap_or(c"".as_ptr())
}

/// Identify hidden/remapped windows even when the entire swap occurred in one dispatch.
#[unsafe(no_mangle)]
extern "C" fn pb_window_generation(handle: Handle) -> u64 {
    with_view(handle, |view| View::generation(view)).unwrap_or_default()
}

/// Consume a native minimize request without unmapping the client.
#[unsafe(no_mangle)]
extern "C" fn pb_take_minimize(handle: Handle) -> i32 {
    with_view(handle, |view| i32::from(std::mem::take(&mut view.requests.minimize))).unwrap_or_default()
}

/// Consume a single validated client-side decoration move request.
#[unsafe(no_mangle)]
extern "C" fn pb_take_move(handle: Handle) -> i32 {
    with_view(handle, |view| i32::from(std::mem::take(&mut view.requests.moving))).unwrap_or_default()
}

/// Keep a terminal's sub-cell margins on the requested canvas.
#[unsafe(no_mangle)]
extern "C" fn pb_terminal_grid(handle: Handle) {
    with_view(handle, |view| view.terminal_grid = true);
}

/// Reject invalid host resize dimensions without disrupting the previous frame.
#[unsafe(no_mangle)]
extern "C" fn pb_resize(handle: Handle, width: i32, height: i32) {
    if let Some(size) = Dimensions::new(width, height) {
        event(handle, |shell, identifier| shell.resize(identifier, size));
    }
}

/// A close request leaves the display alive until the application finishes its dialogs.
#[unsafe(no_mangle)]
extern "C" fn pb_close(handle: Handle) {
    event(handle, Shell::close);
}
