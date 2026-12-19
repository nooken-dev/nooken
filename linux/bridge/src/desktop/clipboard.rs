//! One selection per running game, shared only by its private displays.
//! Payloads go directly between clients via Wayland, never through Godot.
use super::{Action, Server};
use libloading::Library;
use std::ffi::c_void;

type Create = unsafe extern "C" fn() -> *mut c_void;
type Join = unsafe extern "C" fn(Server, *mut c_void) -> i32;
#[cfg(feature = "godot")]
type Generation = unsafe extern "C" fn(*mut c_void) -> u64;
#[cfg(feature = "godot")]
type Read = unsafe extern "C" fn(*mut c_void, *const *const std::ffi::c_char, i32, i32) -> i32;
#[cfg(feature = "godot")]
type Offer = unsafe extern "C" fn(Server, i32, *const u8, usize) -> i32;

pub(super) struct Clipboard {
    handle: *mut c_void,
    join: Join,
    destroy: Action,
    #[cfg(feature = "godot")]
    generation: Option<Generation>,
    #[cfg(feature = "godot")]
    read: Option<Read>,
    #[cfg(feature = "godot")]
    copied: Option<Generation>,
    #[cfg(feature = "godot")]
    offer: Option<Offer>,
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
                #[cfg(feature = "godot")]
                generation: lib
                    .get::<Generation>(b"pb_clipboard_generation\0")
                    .ok()
                    .map(|s| *s),
                #[cfg(feature = "godot")]
                read: lib.get::<Read>(b"pb_clipboard_read\0").ok().map(|s| *s),
                #[cfg(feature = "godot")]
                copied: lib
                    .get::<Generation>(b"pb_clipboard_copied\0")
                    .ok()
                    .map(|s| *s),
                #[cfg(feature = "godot")]
                offer: lib.get::<Offer>(b"pb_clipboard_offer\0").ok().map(|s| *s),
            }))
        }
    }

    pub(super) fn attach(&self, server: Server) -> bool {
        // SAFETY: only called at display creation, on the same thread.
        unsafe { (self.join)(server, self.handle) != 0 }
    }

    #[cfg(feature = "godot")]
    pub(super) fn generation(&self) -> u64 {
        // SAFETY: the session outlives this call on its dispatch thread.
        self.generation.map_or(0, |get| unsafe { get(self.handle) })
    }

    #[cfg(feature = "godot")]
    pub(super) fn copied(&self) -> u64 {
        // SAFETY: the session outlives this call on its dispatch thread.
        self.copied.map_or(0, |get| unsafe { get(self.handle) })
    }

    #[cfg(feature = "godot")]
    pub(super) fn can_import(&self) -> bool {
        self.offer.is_some()
    }

    #[cfg(feature = "godot")]
    pub(super) fn offer(&self, server: Server, png: bool, data: &[u8]) {
        if let Some(offer) = self.offer {
            // SAFETY: the client owns server, and the compositor copies data.
            unsafe { offer(server, i32::from(png), data.as_ptr(), data.len()) };
        }
    }

    #[cfg(feature = "godot")]
    pub(super) fn request(
        &self,
        types: &[&std::ffi::CStr],
        fd: std::os::fd::BorrowedFd<'_>,
    ) -> Option<usize> {
        use std::os::fd::AsRawFd;
        let read = self.read?;
        let names: Vec<_> = types.iter().map(|name| name.as_ptr()).collect();
        // SAFETY: the C side borrows the names and duplicates the fd before returning.
        let index = unsafe {
            read(
                self.handle,
                names.as_ptr(),
                names.len() as i32,
                fd.as_raw_fd(),
            )
        };
        usize::try_from(index).ok()?.checked_sub(1)
    }
}

impl Drop for Clipboard {
    fn drop(&mut self) {
        // SAFETY: all client displays have disconnected. Api drops the
        // library after this field, so the destructor is still callable.
        unsafe { (self.destroy)(self.handle) }
    }
}
