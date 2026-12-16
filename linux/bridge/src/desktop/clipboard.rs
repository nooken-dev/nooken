//! One selection per running game, shared only by its private displays.
//! Payloads go directly between clients via Wayland, never through Godot.
use super::{Action, Server};
use libloading::Library;
use std::ffi::c_void;

type Create = unsafe extern "C" fn() -> *mut c_void;
type Join = unsafe extern "C" fn(Server, *mut c_void) -> i32;

pub(super) struct Clipboard {
    handle: *mut c_void,
    join: Join,
    destroy: Action,
}

impl Clipboard {
    pub(super) fn load(lib: &Library) -> Result<Option<Self>, String> {
        // SAFETY: matches puffin_wayland.h. The enclosing Api owns the library
        // and every Client holds an Rc<Api> until its display is destroyed.
        unsafe {
            let Ok(create) = lib.get::<Create>(b"pb_clipboard_create\0") else {
                return Ok(None); // legacy single-seat builds
            };
            let join = *lib
                .get::<Join>(b"pb_clipboard_join\0")
                .map_err(|e| e.to_string())?;
            let destroy = *lib
                .get::<Action>(b"pb_clipboard_destroy\0")
                .map_err(|e| e.to_string())?;
            let handle = create();
            if handle.is_null() {
                return Err("Couldn’t start the in-game clipboard.".into());
            }
            Ok(Some(Self {
                handle,
                join,
                destroy,
            }))
        }
    }

    pub(super) fn attach(&self, server: Server) -> bool {
        // SAFETY: only called at display creation, on the same thread.
        unsafe { (self.join)(server, self.handle) != 0 }
    }
}

impl Drop for Clipboard {
    fn drop(&mut self) {
        // SAFETY: all client displays have disconnected. Api drops the
        // library after this field, so the destructor is still callable.
        unsafe { (self.destroy)(self.handle) }
    }
}
