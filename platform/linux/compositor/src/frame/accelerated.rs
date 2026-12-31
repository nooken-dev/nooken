//! Persistent offscreen composition, bounded asynchronous readback and immutable host loans.

use std::{
    collections::VecDeque,
    io,
    rc::Rc,
    time::{Duration, Instant},
};

use smithay::{
    backend::{
        allocator::Fourcc,
        egl::fence::EGLFence,
        renderer::{
            Bind, Color32F, ExportMem, Offscreen,
            damage::OutputDamageTracker,
            element::{
                Kind, RenderElement,
                solid::{SolidColorBuffer, SolidColorRenderElement},
            },
            gles::{GlesMapping, GlesRenderbuffer, GlesRenderer, GlesTarget},
            utils::RendererSurfaceStateUserData,
        },
    },
    utils::{Buffer, Rectangle, Transform},
    wayland::dmabuf::get_dmabuf,
};

use super::{Damage, Dimensions, Frames, PixelOrder, Pixels, elements_for};
use crate::{
    gpu::{Binding, driver_error},
    windows::Layer,
};

/// Shared-memory windows are already in CPU memory. Uploading an entire
/// frame only to read it back adds latency and a redundant round trip.
/// A single DMA-BUF, including on a popup or child, needs GPU composition.
pub(crate) fn needs_gpu(layers: &[Layer]) -> bool {
    layers.iter().any(|layer| {
        let mut needed = false;
        layer.window.with_surfaces(|_, surface| {
            if !needed && let Some(state) = surface.data_map.get::<RendererSurfaceStateUserData>() {
                needed = state
                    .lock()
                    .map_or(true, |state| state.buffer().is_some_and(|buffer| get_dmabuf(buffer).is_ok()));
            }
        });
        needed
    })
}

/// Older slots receive a complete image rather than retaining unbounded damage history.
const HISTORY: usize = 8;

/// A lost device must not leave a view stuck on its last image indefinitely.
const TRANSFER_LIMIT: Duration = Duration::from_secs(2);

/// One pending transfer per view. A GL pixel buffer object owns the detached readback.
struct Readback {
    /// Submission time bounds the initial wait and all later polls.
    submitted: Instant,
    /// A read may advance the frame once, before any pointer is lent to the host.
    inspected: bool,
    /// CPU slot chosen by the producer, never concurrently lent to Wayland.
    index: usize,
    /// Packed rectangular readback of the accumulated changes for this slot.
    mapping: GlesMapping,
    /// A fence avoids waiting for the previous composition in the ordinary polling path.
    fence: Option<EGLFence>,
    /// Accumulated stale area since this slot was last written.
    region: Damage,
    /// Changes relative to the previous published serial.
    damage: Damage,
    /// Convert RGBA on drivers without BGRA readback.
    swizzle: bool,
}

/// The current slot is complete outside this rectangle. The mapping owns the
/// read-only GL storage behind the pointer lent to the texture consumer.
struct MappedRegion {
    /// Keep the pixel buffer mapped until the host borrow ends.
    mapping: GlesMapping,
    /// Accumulated slot damage, which may exceed the latest scene damage.
    region: Damage,
    /// Smithay maps the GL buffer once. Moving the owner leaves that external
    /// address valid until the mapping drops. Only the ABI lends this pointer.
    data: *const u8,
}

/// One renderbuffer for the current mode. Publications only rotate CPU-backed images.
pub(super) struct Canvas {
    /// The image retains all pixels outside the damaged region.
    image: GlesRenderbuffer,
    /// Physical mode of this image.
    dimensions: Dimensions,
    /// Tracks the scene against the persistent GPU buffer.
    tracker: OutputDamageTracker,
    /// Most recent output-space changes, newest first.
    history: VecDeque<Damage>,
    /// Cleared on publication or unmap.
    pending: Option<Readback>,
    /// Only the texture bridge can consume a separate rectangle.
    split: bool,
    /// At most one completed readback is retained alongside the pending one.
    mapped: Option<MappedRegion>,
}

impl Canvas {
    /// Use an offscreen RGBA8 renderbuffer independent of the host image's byte order.
    fn new(renderer: &mut GlesRenderer, dimensions: Dimensions) -> io::Result<Self> {
        let image = renderer.create_buffer(Fourcc::Abgr8888, dimensions.size()).map_err(driver_error)?;
        Ok(Self {
            image,
            dimensions,
            tracker: OutputDamageTracker::new(dimensions.size(), 1.0, Transform::Normal),
            history: VecDeque::with_capacity(HISTORY),
            pending: None,
            split: false,
            mapped: None,
        })
    }

    /// Pack the front slot before a host loan. On rotation, save only pixels
    /// outside the next damage. That damage enters history for this slot, so
    /// every future reuse will refresh those pixels from the canvas, even
    /// when the slot ages out of history.
    fn resolve(&mut self, renderer: &mut GlesRenderer, slots: &mut [Rc<Pixels>], next: Option<Damage>) -> io::Result<()> {
        let Some(mapped) = self.mapped.take() else { return Ok(()) };
        if next.is_some_and(|damage| damage.contains_rect(mapped.region)) {
            return Ok(());
        }
        let front = slots
            .first_mut()
            .and_then(Rc::get_mut)
            .ok_or_else(|| io::Error::other("mapped frame is on loan"))?;
        let source = renderer.map_texture(&mapped.mapping).map_err(driver_error)?;
        write_region(front, mapped.region, source, false, next)
    }

    /// Submit a scene only when the damage tracker reports actual pixel changes.
    fn submit<Element: RenderElement<GlesRenderer>>(
        &mut self,
        renderer: &mut GlesRenderer,
        elements: &[Element],
        index: usize,
        order: PixelOrder,
        missed: Option<usize>,
    ) -> io::Result<()> {
        let mut target = renderer.bind(&mut self.image).map_err(driver_error)?;
        let age = usize::from(!self.history.is_empty());
        let output = self
            .tracker
            .render_output(renderer, &mut target, age, elements, Color32F::BLACK)
            .map_err(driver_error)?;
        let Some(damage) = output.damage.and_then(|regions| regions.iter().copied().reduce(Rectangle::merge)) else {
            return Ok(());
        };
        let region = match missed {
            Some(count) if count <= self.history.len() => self.history.iter().take(count).copied().fold(damage, Rectangle::merge),
            _ => Rectangle::from_size(self.dimensions.size()),
        };
        let (mapping, swizzle) = copy_region(renderer, &target, region, order)?;
        let fence = EGLFence::create(renderer.egl_context().display()).ok();
        renderer
            .with_context(|graphics| {
                // SAFETY: Smithay has made the associated EGL context current here.
                unsafe { graphics.Flush() };
            })
            .map_err(driver_error)?;
        self.pending = Some(Readback {
            submitted: Instant::now(),
            inspected: false,
            index,
            mapping,
            fence,
            region,
            damage,
            swizzle,
        });
        Ok(())
    }
}

/// Read only damaged pixels. GL implementations always support RGBA8 as the fallback.
fn copy_region(renderer: &mut GlesRenderer, target: &GlesTarget<'_>, damage: Damage, order: PixelOrder) -> io::Result<(GlesMapping, bool)> {
    let region: Rectangle<i32, Buffer> = Rectangle::new((damage.loc.x, damage.loc.y).into(), (damage.size.w, damage.size.h).into());
    if order == PixelOrder::Bgra
        && let Ok(mapping) = renderer.copy_framebuffer(target, region, Fourcc::Argb8888)
    {
        return Ok((mapping, false));
    }
    let mapping = renderer.copy_framebuffer(target, region, Fourcc::Abgr8888).map_err(driver_error)?;
    Ok((mapping, order == PixelOrder::Bgra))
}

/// Check the complete extent before copying or lending a mapped rectangle.
fn validate_region(slot: &Pixels, region: Damage, bytes: &[u8]) -> io::Result<()> {
    let bounds = Damage::from_size(slot.dimensions.size());
    if !bounds.contains_rect(region) || region.size.w <= 0 || region.size.h <= 0 {
        return Err(io::Error::other("invalid readback region"));
    }
    if bytes.len() != (region.size.w * region.size.h * 4).cast_unsigned() as usize {
        return Err(io::Error::other("invalid readback length"));
    }
    Ok(())
}

/// Copy packed rows to the slot. On retirement, skip the intersection with
/// the next damage, even when the video moved or shrank by just a few pixels.
fn write_region(slot: &mut Pixels, region: Damage, bytes: &[u8], swizzle: bool, next: Option<Damage>) -> io::Result<()> {
    validate_region(slot, region, bytes)?;
    let stride = slot.dimensions.stride().cast_unsigned() as usize;
    let start = region.loc.y.cast_unsigned() as usize * stride + region.loc.x.cast_unsigned() as usize * 4;
    let length = region.size.w.cast_unsigned() as usize * 4;
    let skip = next.and_then(|damage| region.intersection(damage)).map(|overlap| {
        let top = (overlap.loc.y - region.loc.y).cast_unsigned() as usize;
        let left = (overlap.loc.x - region.loc.x).cast_unsigned() as usize * 4;
        let rows = top..top + overlap.size.h.cast_unsigned() as usize;
        let columns = left..left + overlap.size.w.cast_unsigned() as usize * 4;
        (rows, columns)
    });
    for (row, source) in bytes.chunks_exact(length).enumerate() {
        let offset = start + row * stride;
        let destination = &mut slot.memory[offset..offset + length];
        if let Some((rows, columns)) = &skip
            && rows.contains(&row)
        {
            // Only native-order mappings are ever retained.
            destination[..columns.start].copy_from_slice(&source[..columns.start]);
            destination[columns.end..].copy_from_slice(&source[columns.end..]);
            continue;
        }
        destination.copy_from_slice(source);
        if swizzle {
            for pixel in destination.chunks_exact_mut(4) {
                pixel.swap(0, 2);
            }
        }
    }
    Ok(())
}

impl Frames {
    /// The mapping and the slot are lent together for the same serial.
    pub(crate) fn mapped_region(&self) -> Option<(Damage, *const u8)> {
        let mapped = self.accelerated.as_ref()?.mapped.as_ref()?;
        Some((mapped.region, mapped.data))
    }

    /// A fence can signal after dispatch but before the host asks for pixels.
    /// Never advance a serial after the host has borrowed it during this poll.
    pub(crate) fn acquire(&mut self, renderer: &mut GlesRenderer, split: bool) -> io::Result<()> {
        let Some(canvas) = &mut self.accelerated else { return Ok(()) };
        canvas.split = split;
        if let Some(transfer) = &mut canvas.pending
            && !std::mem::replace(&mut transfer.inspected, true)
        {
            self.complete(renderer, false)?;
        }
        if let Some(canvas) = &mut self.accelerated
            && !canvas.split
            && canvas.mapped.is_some()
        {
            let host_binding = Binding::save()?;
            let _ = &host_binding;
            canvas.resolve(renderer, &mut self.slots, None)?;
        }
        Ok(())
    }

    /// Keep only one outstanding readback. When busy, the renderer coalesces later changes.
    pub(crate) fn complete(&mut self, renderer: &mut GlesRenderer, wait: bool) -> io::Result<bool> {
        let Some(canvas) = &mut self.accelerated else { return Ok(true) };
        let Some(transfer) = &canvas.pending else { return Ok(true) };
        let timeout = if wait { TRANSFER_LIMIT } else { Duration::ZERO };
        if let Some(fence) = &transfer.fence
            && !fence.client_wait(Some(timeout), false).map_err(driver_error)?
        {
            if wait || transfer.submitted.elapsed() >= TRANSFER_LIMIT {
                return Err(io::Error::new(io::ErrorKind::TimedOut, "frame readback stalled"));
            }
            return Ok(false);
        }
        let host_binding = Binding::save()?;
        let _ = &host_binding;
        let Some(transfer) = canvas.pending.take() else { return Ok(true) };
        let bytes = renderer.map_texture(&transfer.mapping).map_err(driver_error)?;
        canvas.resolve(renderer, &mut self.slots, Some(transfer.damage))?;
        let slot = self
            .slots
            .get_mut(transfer.index)
            .and_then(Rc::get_mut)
            .ok_or_else(|| io::Error::other("GPU destination is on loan"))?;
        let split = canvas.split && !transfer.swizzle;
        if split {
            validate_region(slot, transfer.region, bytes)?;
        } else {
            write_region(slot, transfer.region, bytes, transfer.swizzle, None)?;
        }
        let data = bytes.as_ptr();
        self.serial += 1;
        slot.serial = self.serial;
        self.damage = Some(transfer.damage);
        self.slots.swap(0, transfer.index);
        if split {
            canvas.mapped = Some(MappedRegion {
                mapping: transfer.mapping,
                region: transfer.region,
                data,
            });
        }
        if canvas.history.len() == HISTORY {
            canvas.history.pop_back();
        }
        canvas.history.push_front(transfer.damage);
        Ok(true)
    }

    /// Use a different CPU slot from the published front until the new transfer has completed.
    fn submit<Element: RenderElement<GlesRenderer>>(
        &mut self,
        renderer: &mut GlesRenderer,
        dimensions: Dimensions,
        elements: &[Element],
    ) -> io::Result<()> {
        if self.accelerated.as_ref().is_none_or(|canvas| canvas.dimensions != dimensions) {
            self.clear();
            self.accelerated = Some(Canvas::new(renderer, dimensions)?);
        }
        let index = if let Some(index) = self
            .slots
            .iter()
            .enumerate()
            .find(|(index, slot)| (*index != 0 || slot.serial == 0) && Rc::strong_count(slot) == 1)
            .map(|(index, _)| index)
        {
            index
        } else {
            self.slots.push(Rc::new(Pixels::allocate(dimensions, self.order)?));
            self.slots.len() - 1
        };
        let slot = &self.slots[index];
        let missed = (slot.serial != 0)
            .then(|| usize::try_from(self.serial - slot.serial).ok())
            .flatten();
        let canvas = self.accelerated.as_mut().ok_or_else(|| io::Error::other("no accelerated canvas"))?;
        canvas.submit(renderer, elements, index, self.order, missed)?;
        if self.current().is_none() {
            self.complete(renderer, true)?;
        }
        Ok(())
    }

    /// Preserve the host's current GL state, including on import or allocation failures.
    pub(crate) fn paint_accelerated(&mut self, renderer: &mut GlesRenderer, dimensions: Dimensions, layers: &[Layer]) -> io::Result<()> {
        let host_binding = Binding::save()?;
        let _ = &host_binding;
        let elements = elements_for(renderer, layers);
        if elements.is_empty() {
            return Ok(());
        }
        self.submit(renderer, dimensions, &elements)
    }
}

/// Verify orientation, channel order and readback support before accepting any DMA-BUF.
pub(crate) fn probe(renderer: &mut GlesRenderer) -> io::Result<()> {
    let size = Dimensions::new(3, 2).ok_or_else(|| io::Error::other("invalid probe mode"))?;
    let red = SolidColorBuffer::new((1, 1), Color32F::new(1.0, 0.0, 0.0, 1.0));
    let element = SolidColorRenderElement::from_buffer(&red, (0, 0), 1.0, 1.0, Kind::Unspecified);
    let mut frames = Frames::new(PixelOrder::Rgba);
    frames.submit(renderer, size, &[element])?;
    let slot = frames.current().ok_or_else(|| io::Error::other("no EGL probe pixels"))?;
    if slot.memory[..4] != [255, 0, 0, 255] || slot.memory[12..16] != [0, 0, 0, 255] {
        return Err(io::Error::other("unexpected EGL pixel layout"));
    }
    Ok(())
}

#[cfg(test)]
mod tests;
