//! SCStream callbacks stay on their own queue. Only the main thread accesses
//! AppKit or Godot. The Objective-C session owns streams and opaque window IDs.
use godot::prelude::*;
#[path = "claude.rs"]
mod claude;
use serde_json::Value;
use std::{
    ffi::{CStr, CString, c_char, c_void},
    ptr,
    time::Instant,
};

unsafe extern "C" {
    fn pb_create() -> *mut c_void;
    fn pb_destroy(session: *mut c_void);
    fn pb_command(
        session: *mut c_void,
        cmd: *const c_char,
        id: i64,
        arg: *const c_char,
    ) -> *mut c_char;
    fn pb_free(data: *mut c_char);
    fn pb_acquire(session: *mut c_void, id: i64, info: *mut i64, previous: i64) -> *mut c_void;
    fn pb_copy(frame: *mut c_void, data: *mut u8, len: usize, y: usize, rows: usize) -> bool;
    fn pb_pointer(session: *mut c_void, id: i64, code: i32, x: i32, y: i32, mask: i32) -> bool;
    fn pb_scroll(
        session: *mut c_void,
        id: i64,
        x: i32,
        y: i32,
        dx: i32,
        dy: i32,
        mods: i32,
    ) -> bool;
    fn pb_key(
        session: *mut c_void,
        id: i64,
        key: i32,
        unicode: i32,
        down: bool,
        mods: i32,
        echo: bool,
    ) -> bool;
    fn pb_text(session: *mut c_void, id: i64, text: *const c_char) -> bool;
}

#[derive(Default)]
pub(crate) struct Desktop(*mut c_void, claude::Launches);

impl Desktop {
    pub(crate) fn command(
        &mut self,
        _: i64,
        action: &str,
        id: i64,
        argument: &str,
    ) -> Result<Value, String> {
        let cmd = CString::new(action).map_err(|_| "Invalid action")?;
        let prepared = self.1.request(action, argument)?;
        let arg =
            CString::new(prepared.as_deref().unwrap_or(argument)).map_err(|_| "Invalid window")?;
        // SAFETY: session is created lazily, exclusively accessed by this
        // bridge and released in Drop. Each command returns an owned C string.
        unsafe {
            if self.0.is_null() {
                self.0 = pb_create();
            }
            let data = pb_command(self.0, cmd.as_ptr(), id, arg.as_ptr());
            if data.is_null() {
                return Err("The Mac window service is unavailable.".into());
            }
            let value = serde_json::from_slice(CStr::from_ptr(data).to_bytes());
            pb_free(data);
            let mut reply = value.map_err(|_| "Invalid Mac window response.".to_string())?;
            self.1.observe(action, &mut reply);
            Ok(reply)
        }
    }

    pub(crate) fn frame(&mut self, id: i64) -> VarArray {
        self.texture_frame(id, 0)
    }

    pub(crate) fn texture_frame(&mut self, id: i64, previous: i64) -> VarArray {
        let start = Instant::now();
        let mut info = [0i64; 6];
        // SAFETY: pb_acquire retains one complete, size-checked BGRA buffer.
        // pb_copy bounds-checks, converts directly to Godot RGBA and releases
        // the buffer even on failure. There is no unsynchronized size query.
        let frame = unsafe { pb_acquire(self.0, id, info.as_mut_ptr(), previous) };
        if frame.is_null() {
            return VarArray::default();
        }
        let [w, h, number, age, y, rows] = info;
        let mut data = PackedByteArray::new();
        data.resize((w * rows * 4) as usize);
        let len = data.len();
        if !unsafe {
            pb_copy(
                frame,
                data.as_mut_slice().as_mut_ptr(),
                len,
                y as usize,
                rows as usize,
            )
        } {
            return VarArray::default();
        }
        let mut packet = varray![
            Vector2i::new(w as i32, h as i32),
            &data,
            number,
            age,
            start.elapsed().as_micros() as i64
        ];
        if rows != h {
            packet.push(&Rect2i::from_components(0, y as i32, w as i32, rows as i32).to_variant());
        }
        packet
    }

    pub(crate) fn pointer(&mut self, id: i64, code: i32, x: i32, y: i32, buttons: i32) -> bool {
        unsafe { pb_pointer(self.0, id, code, x, y, buttons) }
    }

    pub(crate) fn scroll(&mut self, id: i64, at: Vector2i, delta: Vector2i, mods: i32) -> bool {
        unsafe { pb_scroll(self.0, id, at.x, at.y, delta.x, delta.y, mods) }
    }

    pub(crate) fn key(
        &mut self,
        id: i64,
        key: i32,
        unicode: i32,
        down: bool,
        mods: i32,
        echo: bool,
    ) -> bool {
        unsafe { pb_key(self.0, id, key, unicode, down, mods, echo) }
    }

    pub(crate) fn text(&mut self, id: i64, text: &str) -> bool {
        CString::new(text).is_ok_and(|s| unsafe { pb_text(self.0, id, s.as_ptr()) })
    }
}

impl Drop for Desktop {
    fn drop(&mut self) {
        unsafe { pb_destroy(std::mem::replace(&mut self.0, ptr::null_mut())) }
    }
}
