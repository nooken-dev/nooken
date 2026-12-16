//! Pointer feedback is independent of texture commits and keyboard focus.
//! The only bytes that can cross this boundary are a bounded cursor image.
use super::{Action, Client, Desktop, Motion, Server, files};
use godot::prelude::*;
use libloading::Library;

#[derive(Default)]
#[repr(C)]
struct Info {
    shape: i32,
    width: i32,
    height: i32,
    hotspot_x: i32,
    hotspot_y: i32,
    rgba: *const u8,
}

type ReadCursor = unsafe extern "C" fn(Server, u64, *mut Info) -> u64;

pub(super) struct Api {
    read: ReadCursor,
    hover: Motion,
    leave: Action,
}

impl Api {
    pub(super) fn load(lib: &Library) -> Option<Self> {
        // SAFETY: signatures match puffin_wayland.h. The enclosing Api
        // holds the library alive. Older builds have no cursor support.
        unsafe {
            Some(Self {
                read: *lib.get(b"pb_cursor\0").ok()?,
                hover: *lib.get(b"pb_hover\0").ok()?,
                leave: *lib.get(b"pb_pointer_leave\0").ok()?,
            })
        }
    }
}

impl Info {
    fn valid_image(&self) -> bool {
        (1..=128).contains(&self.width)
            && (1..=128).contains(&self.height)
            && (0..self.width).contains(&self.hotspot_x)
            && (0..self.height).contains(&self.hotspot_y)
            && !self.rgba.is_null()
    }
}

impl Desktop {
    fn hover_client(&mut self, slot: i64) -> Option<&mut Client> {
        let client = if self.picker.is_some() {
            self.input(slot)?
        } else {
            self.client(slot)?
        };
        (client.has_window() && !client.suspended && !client.covered && !client.server.is_null())
            .then_some(client)
    }

    // Unlike pointer(), this deliberately has no action capable of
    // transferring keyboard focus, scrolling, or pressing a mouse button.
    pub(crate) fn hover(&mut self, slot: i64, at: Vector2i) -> bool {
        if at.x < 0 || at.y < 0 {
            let client = if slot == files::SLOT {
                self.picker.as_mut().map(|picker| &mut picker.client)
            } else {
                self.client(slot)
            };
            if let Some(c) = client
                && !c.server.is_null()
                && let Some(api) = &c.api.cursor
            {
                // SAFETY: a live local seat. Leaving covered clients is valid.
                unsafe { (api.leave)(c.server) };
            }
            return false;
        }
        let Some(c) = self.hover_client(slot) else {
            return false;
        };
        let Some(api) = &c.api.cursor else {
            return false;
        };
        // SAFETY: compositor hit testing confines motion to this client.
        unsafe { (api.hover)(c.server, f64::from(at.x) + 0.5, f64::from(at.y) + 0.5) };
        true
    }

    pub(crate) fn cursor(&mut self, slot: i64, known: i64) -> Variant {
        let Some(c) = self.hover_client(slot) else {
            return false.to_variant();
        };
        let Some(api) = &c.api.cursor else {
            return false.to_variant();
        };
        let mut info = Info::default();
        // SAFETY: this client's compositor lends a snapshot until the next
        // dispatch. No app frame is polled or consumed while reading it.
        let rev = unsafe { (api.read)(c.server, known as u64, &mut info) } as i64;
        if rev == 0 {
            return false.to_variant();
        }
        if rev == known {
            return Variant::nil();
        }
        if info.shape != 0 || !info.valid_image() {
            let shape = match info.shape {
                n @ (-1 | 1..=34) => n,
                _ => 1,
            };
            return varray![rev, shape].to_variant();
        }
        let size = Vector2i::new(info.width, info.height);
        let hotspot = Vector2i::new(info.hotspot_x, info.hotspot_y);
        // SAFETY: dimensions and pointer checked above. pb_cursor returns
        // exactly width * height tightly packed straight-alpha RGBA pixels.
        let bytes = unsafe {
            std::slice::from_raw_parts(info.rgba, (info.width * info.height * 4) as usize)
        };
        varray![rev, 0, size, hotspot, &PackedByteArray::from(bytes)].to_variant()
    }
}

#[cfg(test)]
mod tests {
    use super::Info;

    #[test]
    fn reject_unbounded_images_and_out_of_range_hotspots() {
        let mut value = Info {
            width: 16,
            height: 16,
            ..Info::default()
        };
        assert!(!value.valid_image());
        let bytes = [0u8; 16 * 16 * 4];
        value.rgba = bytes.as_ptr();
        assert!(value.valid_image());
        for (w, h, x, y) in [
            (129, 1, 0, 0),
            (1, 129, 0, 0),
            (0, 16, 0, 0),
            (16, 16, -1, 1),
            (16, 16, 0, 16),
        ] {
            let invalid = Info {
                width: w,
                height: h,
                hotspot_x: x,
                hotspot_y: y,
                ..value
            };
            assert!(!invalid.valid_image());
        }
    }
}
