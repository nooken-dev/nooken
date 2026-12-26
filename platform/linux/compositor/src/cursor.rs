//! Cursor and drag icon images have independent revisions and never enter the window texture.

use smithay::{
    backend::renderer::{
        Bind, Color32F,
        damage::OutputDamageTracker,
        element::{
            Kind,
            surface::{WaylandSurfaceRenderElement, render_elements_from_surface_tree},
        },
        pixman::PixmanRenderer,
        utils::with_renderer_surface_state,
    },
    desktop::utils::send_frames_surface_tree,
    input::pointer::{CursorIcon, CursorImageStatus, CursorImageSurfaceData},
    output::Output,
    reexports::{
        pixman::{FormatCode, Image},
        wayland_server::protocol::wl_surface::WlSurface,
    },
    utils::{Logical, Point, Size, Transform},
    wayland::compositor::{SurfaceAttributes, with_states},
};
use std::time::Duration;

/// Stable protocol v1 shape numbers understood by the engine.
fn shape(icon: CursorIcon) -> i32 {
    use CursorIcon::{
        Alias, AllScroll, Cell, ColResize, ContextMenu, Copy, Crosshair, EResize, EwResize, Grab, Grabbing, Help, Move, NResize, NeResize,
        NeswResize, NoDrop, NotAllowed, NsResize, NwResize, NwseResize, Pointer, Progress, RowResize, SResize, SeResize, SwResize, Text,
        VerticalText, WResize, Wait, ZoomIn, ZoomOut,
    };
    match icon {
        ContextMenu => 2,
        Help => 3,
        Pointer => 4,
        Progress => 5,
        Wait => 6,
        Cell => 7,
        Crosshair => 8,
        Text => 9,
        VerticalText => 10,
        Alias => 11,
        Copy => 12,
        Move => 13,
        NoDrop => 14,
        NotAllowed => 15,
        Grab => 16,
        Grabbing => 17,
        EResize => 18,
        NResize => 19,
        NeResize => 20,
        NwResize => 21,
        SResize => 22,
        SeResize => 23,
        SwResize => 24,
        WResize => 25,
        EwResize => 26,
        NsResize => 27,
        NeswResize => 28,
        NwseResize => 29,
        ColResize => 30,
        RowResize => 31,
        AllScroll => 32,
        ZoomIn => 33,
        ZoomOut => 34,
        _ => 1,
    }
}

/// A validated, owned pointer image. Never lend guest memory directly to the game.
#[derive(PartialEq, Eq)]
pub(super) enum Picture {
    /// Protocol shape or -1 for a client-hidden pointer.
    Shape(i32),
    /// Straight-alpha pixels and bounded logical hotspot.
    Bitmap {
        /// Logical dimensions after applying viewport and buffer scale.
        size: Size<i32, Logical>,
        /// Logical location of the interaction point.
        hotspot: Point<i32, Logical>,
        /// Packed RGBA8, always exactly four bytes per pixel.
        pixels: Vec<u8>,
    },
}

/// Track a surface commit independently of the host's last read.
struct Sprite {
    /// Current client surface, absent for named and hidden pointers.
    surface: Option<WlSurface>,
    /// Client hotspot including any subsequent buffer offset.
    hotspot: Point<i32, Logical>,
    /// Avoid reimporting the same buffer on each host tick.
    dirty: bool,
    /// Last image made available to the game.
    picture: Picture,
    /// Zero is reserved for errors. One denotes a drag without an icon.
    revision: u64,
}

impl Default for Sprite {
    fn default() -> Self {
        Self {
            surface: None,
            hotspot: Point::default(),
            dirty: false,
            picture: Picture::Shape(1),
            revision: 1,
        }
    }
}

impl Sprite {
    /// Stable revision when a toolkit sets the same pointer over adjacent controls.
    fn publish(&mut self, picture: Picture) {
        if self.picture != picture {
            self.revision += 1;
            self.picture = picture;
        }
    }

    /// Disconnect a client-supplied surface and advertise a shape instead.
    fn named(&mut self, code: i32) {
        self.surface = None;
        self.dirty = false;
        self.publish(Picture::Shape(code));
    }

    /// Consume each surface offset once, including negative drag-icon offsets.
    fn committed(&mut self, surface: &WlSurface) {
        if self.surface.as_ref() != Some(surface) {
            return;
        }
        let offset = with_states(surface, |states| {
            states
                .cached_state
                .get::<SurfaceAttributes>()
                .current()
                .buffer_delta
                .take()
                .unwrap_or_default()
        });
        self.hotspot.x = self.hotspot.x.saturating_sub(offset.x);
        self.hotspot.y = self.hotspot.y.saturating_sub(offset.y);
        self.dirty = true;
    }

    /// Render only when a caller asks for the changed image. Bound allocation before import.
    fn refresh(&mut self, renderer: BitmapRenderer<'_>, limit: i32) {
        if !std::mem::take(&mut self.dirty) {
            return;
        }
        let Some(surface) = &self.surface else { return };
        let Some(size) = with_renderer_surface_state(surface, |state| state.surface_size()).flatten() else {
            self.publish(Picture::Shape(-1));
            return;
        };
        if !(1..=limit).contains(&size.w) || !(1..=limit).contains(&size.h) {
            self.publish(Picture::Shape(1));
            return;
        }
        let Some(pixels) = renderer.render(surface, size) else {
            self.publish(Picture::Shape(1));
            return;
        };
        let hotspot = (self.hotspot.x.clamp(0, size.w - 1), self.hotspot.y.clamp(0, size.h - 1)).into();
        self.publish(Picture::Bitmap { size, hotspot, pixels });
    }
}

/// Distinct image streams for the cursor and a simultaneous application drag.
#[derive(Default)]
pub(super) struct PointerImages {
    /// Per-seat cursor, initialized to the protocol arrow.
    cursor: Sprite,
    /// Drag icon, independent from the cursor shape and application damage.
    icon: Sprite,
}

impl PointerImages {
    /// A client can request a hidden pointer, a protocol shape or a custom bitmap.
    pub(super) fn set_cursor(&mut self, image: CursorImageStatus) {
        match image {
            CursorImageStatus::Hidden => self.cursor.named(-1),
            CursorImageStatus::Named(icon) => self.cursor.named(shape(icon)),
            CursorImageStatus::Surface(surface) => {
                self.cursor.hotspot = with_states(&surface, |states| {
                    states
                        .data_map
                        .get::<CursorImageSurfaceData>()
                        .and_then(|data| data.lock().ok())
                        .map(|data| data.hotspot)
                        .unwrap_or_default()
                });
                self.cursor.surface = Some(surface.clone());
                self.cursor.committed(&surface);
            }
        }
    }

    /// Install the drag surface for this gesture. A client may drag without an icon.
    pub(super) fn set_drag(&mut self, surface: Option<WlSurface>) {
        self.icon.named(1);
        self.icon.hotspot = Point::default();
        if let Some(surface) = surface {
            self.icon.surface = Some(surface.clone());
            self.icon.committed(&surface);
        }
    }

    /// Commits to unrelated windows cannot change the pointer revision.
    pub(super) fn commit(&mut self, surface: &WlSurface) {
        self.cursor.committed(surface);
        self.icon.committed(surface);
    }

    /// Discard stale surface handles immediately on client disconnect.
    pub(super) fn destroy(&mut self, surface: &WlSurface) {
        for sprite in [&mut self.cursor, &mut self.icon] {
            if sprite.surface.as_ref() == Some(surface) {
                sprite.named(1);
            }
        }
    }

    /// Release frame callbacks on animated cursors even when the underlying window is idle.
    pub(super) fn dispatch(&self, output: &Output, time: Duration) {
        for surface in [&self.cursor.surface, &self.icon.surface].into_iter().flatten() {
            send_frames_surface_tree(surface, output, time, None, |_, _| Some(output.clone()));
        }
    }

    /// Borrow only when the consumer has not already seen the revision.
    pub(super) fn read(&mut self, renderer: BitmapRenderer<'_>, known: u64, drag: bool) -> (u64, Option<&Picture>) {
        let sprite = if drag { &mut self.icon } else { &mut self.cursor };
        sprite.refresh(renderer, if drag { 1024 } else { 128 });
        if drag && matches!(sprite.picture, Picture::Shape(_)) {
            return (1, None);
        }
        (sprite.revision, (sprite.revision != known).then_some(&sprite.picture))
    }
}

/// Keep ordinary shared-memory cursors on the CPU. A GPU-only surface requires
/// a short-lived transparent target on the display's own renderer.
pub(super) struct BitmapRenderer<'renderer> {
    /// Reuse the display's software renderer.
    pub(super) software: &'renderer mut PixmanRenderer,
    /// Present only on a DMA-BUF capable display.
    #[cfg(feature = "gpu")]
    pub(super) accelerated: Option<&'renderer mut smithay::backend::renderer::gles::GlesRenderer>,
}

impl BitmapRenderer<'_> {
    /// Import the root through a compatible renderer and return straight-alpha pixels.
    fn render(self, surface: &WlSurface, size: Size<i32, Logical>) -> Option<Vec<u8>> {
        #[cfg(feature = "gpu")]
        if let Some(renderer) = self.accelerated
            && with_renderer_surface_state(surface, |state| {
                state
                    .buffer()
                    .is_some_and(|buffer| smithay::wayland::dmabuf::get_dmabuf(buffer).is_ok())
            })
            .unwrap_or(false)
        {
            return accelerated_bitmap(renderer, surface, size);
        }
        render_bitmap(self.software, surface, size)
    }
}

/// Read the tiny overlay independently so a cursor change never triggers a window upload.
#[cfg(feature = "gpu")]
fn accelerated_bitmap(
    renderer: &mut smithay::backend::renderer::gles::GlesRenderer,
    surface: &WlSurface,
    size: Size<i32, Logical>,
) -> Option<Vec<u8>> {
    use smithay::backend::{
        allocator::Fourcc,
        renderer::{
            ExportMem, Offscreen,
            gles::{GlesRenderbuffer, GlesRenderer},
        },
    };
    let host_binding = crate::gpu::Binding::save().ok()?;
    let _ = &host_binding;
    let elements: Vec<WaylandSurfaceRenderElement<GlesRenderer>> =
        render_elements_from_surface_tree(renderer, surface, (0, 0), 1.0, 1.0, Kind::Cursor);
    if elements.is_empty() {
        return None;
    }
    let physical = size.to_physical(1);
    let mut image: GlesRenderbuffer = renderer.create_buffer(Fourcc::Abgr8888, (size.w, size.h).into()).ok()?;
    let mut target = renderer.bind(&mut image).ok()?;
    let mut tracker = OutputDamageTracker::new(physical, 1.0, Transform::Normal);
    tracker
        .render_output(renderer, &mut target, 0, &elements, Color32F::TRANSPARENT)
        .ok()?;
    let area = smithay::utils::Rectangle::from_size((size.w, size.h).into());
    let mapping = renderer.copy_framebuffer(&target, area, Fourcc::Abgr8888).ok()?;
    let mut pixels = renderer.map_texture(&mapping).ok()?.to_vec();
    if pixels.len() != size.w.cast_unsigned() as usize * size.h.cast_unsigned() as usize * 4 {
        return None;
    }
    unpremultiply(&mut pixels);
    Some(pixels)
}

/// Apply the same surface transform and viewport as the window renderer against transparency.
fn render_bitmap(renderer: &mut PixmanRenderer, surface: &WlSurface, size: Size<i32, Logical>) -> Option<Vec<u8>> {
    let width = size.w.cast_unsigned() as usize;
    let height = size.h.cast_unsigned() as usize;
    let mut image = Image::new(FormatCode::A8B8G8R8, width, height, true).ok()?;
    let elements: Vec<WaylandSurfaceRenderElement<PixmanRenderer>> =
        render_elements_from_surface_tree(renderer, surface, (0, 0), 1.0, 1.0, Kind::Cursor);
    if elements.is_empty() || image.stride() != width * 4 {
        return None;
    }
    let mut tracker = OutputDamageTracker::new(size.to_physical(1), 1.0, Transform::Normal);
    {
        let mut target = renderer.bind(&mut image).ok()?;
        tracker
            .render_output(renderer, &mut target, 0, &elements, Color32F::TRANSPARENT)
            .ok()?;
    }
    // SAFETY: The validated 32-bit Pixman image is still owned here, tightly
    // packed, and unbound. Copy before the local image is dropped.
    let mut pixels = unsafe { std::slice::from_raw_parts(image.data().cast::<u8>(), width * height * 4) }.to_vec();
    unpremultiply(&mut pixels);
    Some(pixels)
}

/// Convert premultiplied compositor channels to the game's straight alpha texture format.
fn unpremultiply(pixels: &mut [u8]) {
    for pixel in pixels.chunks_exact_mut(4) {
        let alpha = u16::from(pixel[3]);
        if alpha == 255 {
            continue;
        }
        for channel in &mut pixel[..3] {
            let value = (u16::from(*channel) * 255 + alpha / 2).checked_div(alpha).unwrap_or(0);
            *channel = u8::try_from(value).unwrap_or(255);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cursor_channels_become_straight_alpha_and_invalid_values_saturate() {
        let mut pixels = [1, 2, 3, 0, 64, 128, 180, 128, 8, 13, 2, 255];
        unpremultiply(&mut pixels);
        assert_eq!(pixels, [0, 0, 0, 0, 128, 255, 255, 128, 8, 13, 2, 255]);
    }

    #[test]
    fn duplicate_shape_does_not_increment_revision() {
        let mut sprite = Sprite::default();
        sprite.named(9);
        let revision = sprite.revision;
        sprite.named(9);
        assert_eq!(sprite.revision, revision);
        sprite.named(-1);
        assert_eq!(sprite.revision, revision + 1);
    }
}
