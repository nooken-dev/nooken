//! Single-owner libmpv v2 interface. All native handles live on the decoder
//! thread, and callbacks never enter Godot or touch scene nodes.
use super::clean_label;
use libloading::Library;
use std::{
    ffi::{CStr, CString, c_char, c_void},
    ptr::{self, null_mut},
};
type Ptr = *mut c_void;
type Str = *const c_char;
pub(super) enum Notice {
    Quit,
    Start(i64),
    End { id: i64, reason: i32 },
    Loaded,
    Restart,
    None,
}

#[repr(C)]
struct EndFile {
    reason: i32,
    error: i32,
    id: i64,
}
#[repr(C)]
struct Param {
    i: i32,
    data: Ptr,
}
impl Param {
    fn end() -> Self {
        Self {
            i: 0,
            data: null_mut(),
        }
    }
    fn data<T>(i: i32, x: &mut T) -> Self {
        Self {
            i,
            data: ptr::from_mut(x).cast(),
        }
    }
    fn text(i: i32, x: &CStr) -> Self {
        Self {
            i,
            data: x.as_ptr().cast_mut().cast(),
        }
    }
}
#[repr(C)]
struct Event {
    id: i32,
    error: i32,
    userdata: u64,
    data: Ptr,
}
struct Api {
    _lib: Library,
    create: unsafe extern "C" fn() -> Ptr,
    init: unsafe extern "C" fn(Ptr) -> i32,
    destroy: unsafe extern "C" fn(Ptr),
    set_option: unsafe extern "C" fn(Ptr, Str, Str) -> i32,
    set_property: unsafe extern "C" fn(Ptr, Str, Str) -> i32,
    get_property: unsafe extern "C" fn(Ptr, Str, i32, Ptr) -> i32,
    get_string: unsafe extern "C" fn(Ptr, Str) -> *mut c_char,
    free: unsafe extern "C" fn(Ptr),
    command: unsafe extern "C" fn(Ptr, *const Str) -> i32,
    wait: unsafe extern "C" fn(Ptr, f64) -> *const Event,
    render_create: unsafe extern "C" fn(*mut Ptr, Ptr, *mut Param) -> i32,
    render_update: unsafe extern "C" fn(Ptr) -> u64,
    render: unsafe extern "C" fn(Ptr, *mut Param) -> i32,
    render_free: unsafe extern "C" fn(Ptr),
}
fn err(e: impl std::fmt::Display) -> String {
    e.to_string()
}
impl Api {
    fn load() -> Result<Self, String> {
        #[cfg(windows)]
        let path = dirs::data_local_dir()
            .ok_or("Missing local app directory.")?
            .join("GameOSTools/mpv-20261210/libmpv-2.dll");
        #[cfg(windows)]
        if !path.is_file() {
            return Err("Install the GameOS media runtime with Setup before playing tapes.".into());
        }
        #[cfg(target_os = "linux")]
        let path = "libmpv.so.2";
        #[cfg(target_os = "macos")]
        let path = "/opt/homebrew/lib/libmpv.2.dylib";
        // SAFETY: use the verified bootstrap on Windows or the system's
        // libmpv v2 SONAME on Linux. Verify the ABI before using the symbols.
        // Keep the library alive for at least as long as every function pointer.
        unsafe {
            let lib = Library::new(path).map_err(err)?;
            let version = *lib
                .get::<unsafe extern "C" fn() -> u32>(b"mpv_client_api_version")
                .map_err(err)?;
            if version() >> 16 != 2 {
                return Err("The media runtime is incompatible.".into());
            }
            Ok(Self {
                create: *lib.get(b"mpv_create").map_err(err)?,
                init: *lib.get(b"mpv_initialize").map_err(err)?,
                destroy: *lib.get(b"mpv_terminate_destroy").map_err(err)?,
                set_option: *lib.get(b"mpv_set_option_string").map_err(err)?,
                set_property: *lib.get(b"mpv_set_property_string").map_err(err)?,
                get_property: *lib.get(b"mpv_get_property").map_err(err)?,
                get_string: *lib.get(b"mpv_get_property_string").map_err(err)?,
                free: *lib.get(b"mpv_free").map_err(err)?,
                command: *lib.get(b"mpv_command").map_err(err)?,
                wait: *lib.get(b"mpv_wait_event").map_err(err)?,
                render_create: *lib.get(b"mpv_render_context_create").map_err(err)?,
                render_update: *lib.get(b"mpv_render_context_update").map_err(err)?,
                render: *lib.get(b"mpv_render_context_render").map_err(err)?,
                render_free: *lib.get(b"mpv_render_context_free").map_err(err)?,
                _lib: lib,
            })
        }
    }
}

pub(super) struct Decoder {
    api: Api,
    mpv: Ptr,
    render: Ptr,
}
impl Drop for Decoder {
    fn drop(&mut self) {
        // SAFETY: single-threaded owner. The context must die before the client.
        unsafe {
            if !self.render.is_null() {
                (self.api.render_free)(self.render)
            }
            (self.api.destroy)(self.mpv);
        }
    }
}
impl Decoder {
    pub(super) fn new(silent: bool) -> Result<Self, String> {
        let api = Api::load()?;
        // SAFETY: create returns an owned handle or null, released in Drop.
        let mpv = unsafe { (api.create)() };
        if mpv.is_null() {
            return Err("The tape deck couldn't start.".into());
        }
        let mut decoder = Self {
            api,
            mpv,
            render: null_mut(),
        };
        for (k, v) in [
            (c"config", c"no"),
            (c"load-scripts", c"no"),
            (c"ytdl", c"no"),
            (c"input-default-bindings", c"no"),
            (c"sub-auto", c"no"),
            (c"audio-file-auto", c"no"),
            (c"audio-display", c"no"),
            (c"cover-art-auto", c"no"),
            (c"embeddedfonts", c"no"),
            (c"audio-pitch-correction", c"yes"),
            (c"sub-font-size", c"40"),
            (c"load-unsafe-playlists", c"no"),
            (c"access-references", c"no"),
            (c"keep-open", c"yes"),
            (c"vo", c"libmpv"),
            (c"osd-level", c"0"),
            (c"volume", c"0"),
            (c"pause", c"yes"),
            (c"vd-lavc-threads", c"6"),
            (c"demuxer-lavf-o", c"protocol_whitelist=[file,data,crypto]"),
        ] {
            // SAFETY: handle is live, option strings are static and NUL-terminated.
            let rc = unsafe { (decoder.api.set_option)(mpv, k.as_ptr(), v.as_ptr()) };
            if rc < 0 && k != c"load-unsafe-playlists" {
                return Err(format!(
                    "Unsupported media option {} ({rc}).",
                    k.to_string_lossy()
                ));
            }
        }
        if silent {
            // SAFETY: static C strings. Native QA must never open an output device.
            if unsafe { (decoder.api.set_option)(mpv, c"ao".as_ptr(), c"null".as_ptr()) } < 0 {
                return Err("Cannot initialize silent playback.".into());
            }
        }
        let mut options = [Param::text(1, c"sw"), Param::end()];
        // SAFETY: synchronous init uses only stack-owned parameters. No render
        // callback points back into Godot, even during GDExtension shutdown.
        unsafe {
            if (decoder.api.init)(mpv) < 0 {
                return Err("Could not initialize playback.".into());
            }
            if (decoder.api.render_create)(&mut decoder.render, mpv, options.as_mut_ptr()) < 0 {
                return Err("Could not initialize the TV screen.".into());
            }
        }
        Ok(decoder)
    }
    pub(super) fn execute(&self, parts: &[&str]) -> Result<(), String> {
        let values = parts
            .iter()
            .map(|s| CString::new(*s).map_err(err))
            .collect::<Result<Vec<_>, _>>()?;
        let ptrs: Vec<Str> = values
            .iter()
            .map(|c| c.as_ptr())
            .chain([ptr::null()])
            .collect();
        // SAFETY: the null-terminated list and the C strings live for this call.
        let rc = unsafe { (self.api.command)(self.mpv, ptrs.as_ptr()) };
        if rc < 0 {
            Err(format!("Could not {} ({rc}).", parts[0]))
        } else {
            Ok(())
        }
    }
    pub(super) fn property(&self, key: &CStr, value: &str) -> Result<(), String> {
        let s = CString::new(value).map_err(err)?;
        // SAFETY: synchronous property conversion from a live C string.
        if unsafe { (self.api.set_property)(self.mpv, key.as_ptr(), s.as_ptr()) } < 0 {
            return Err(format!("Unable to change {}.", key.to_string_lossy()));
        }
        Ok(())
    }
    pub(super) fn number(&self, key: &CStr) -> f64 {
        let mut v = 0f64;
        // SAFETY: MPV_FORMAT_DOUBLE = 5, exact type of the local output.
        unsafe {
            (self.api.get_property)(self.mpv, key.as_ptr(), 5, ptr::from_mut(&mut v).cast());
        }
        if v.is_finite() { v } else { 0. }
    }
    pub(super) fn flag(&self, key: &CStr) -> bool {
        let mut flag = 0i32;
        // SAFETY: MPV_FORMAT_FLAG = 3, writes a C int.
        unsafe {
            (self.api.get_property)(self.mpv, key.as_ptr(), 3, ptr::from_mut(&mut flag).cast());
        }
        flag != 0
    }
    /// MPV_FORMAT_INT64. A missing or unavailable property has no value.
    pub(super) fn integer(&self, key: &CStr) -> Option<i64> {
        let mut number = 0_i64;
        // SAFETY: MPV_FORMAT_INT64 = 4, matching the local output.
        let rc = unsafe {
            (self.api.get_property)(self.mpv, key.as_ptr(), 4, ptr::from_mut(&mut number).cast())
        };
        (rc >= 0).then_some(number)
    }

    pub(super) fn text(&self, key: &CStr) -> String {
        // SAFETY: a successful call gives us a NUL-terminated mpv allocation.
        // Bound retained metadata before copying and free every returned string.
        unsafe {
            let s = (self.api.get_string)(self.mpv, key.as_ptr());
            if s.is_null() {
                return String::new();
            }
            let bytes = CStr::from_ptr(s).to_bytes();
            let text = clean_label(&String::from_utf8_lossy(&bytes[..bytes.len().min(640)]));
            (self.api.free)(s.cast());
            text
        }
    }

    pub(super) fn poll(&self, timeout: f64) -> Notice {
        // SAFETY: the mpv v2 event and its data last until the next wait.
        // START_FILE and END_FILE payloads share these documented C prefixes.
        unsafe {
            let event = &*(self.api.wait)(self.mpv, timeout);
            match event.id {
                1 => Notice::Quit,
                6 if !event.data.is_null() => Notice::Start(*event.data.cast::<i64>()),
                7 if !event.data.is_null() => {
                    let end = &*event.data.cast::<EndFile>();
                    Notice::End {
                        id: end.id,
                        reason: end.reason,
                    }
                }
                8 => Notice::Loaded,
                21 => Notice::Restart,
                _ => Notice::None,
            }
        }
    }
    pub(super) fn changed(&self) -> bool {
        // SAFETY: the context only runs on this thread.
        unsafe { (self.api.render_update)(self.render) & 1 != 0 }
    }
    pub(super) fn frame(&self, buf: &mut Vec<u32>, width: usize) -> Result<(), String> {
        let height = width * 9 / 16;
        buf.resize(width * height, 0);
        let mut size = [width as i32, height as i32];
        let mut stride = width * 4;
        let mut block = 0i32;
        let mut parameters = [
            Param::data(17, &mut size),
            Param::text(18, c"rgb0"),
            Param::data(19, &mut stride),
            Param {
                i: 20,
                data: buf.as_mut_ptr().cast(),
            },
            Param::data(12, &mut block),
            Param::end(),
        ];
        // SAFETY: buffer is u32 aligned and contains width*height pixels.
        // The size, format, stride and pixel storage outlive the render call.
        if unsafe { (self.api.render)(self.render, parameters.as_mut_ptr()) } < 0 {
            return Err("Video frame unavailable.".into());
        }
        for pixel in buf {
            *pixel |= 0xff00_0000
        }
        Ok(())
    }
}
