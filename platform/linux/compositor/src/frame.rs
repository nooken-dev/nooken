//! Private pixel storage. The producer can reuse a frame only after the last
//! host compositor loan has been released.

#[cfg(feature = "gpu")]
pub(super) mod accelerated;
mod single_surface;

use std::{io, os::fd::OwnedFd, rc::Rc};

use memmap2::MmapMut;
use rustix::fs::{MemfdFlags, ftruncate, memfd_create};
use smithay::{
    backend::renderer::{
        Bind, Color32F, ImportAll, Renderer, Texture,
        damage::OutputDamageTracker,
        element::{AsRenderElements, surface::WaylandSurfaceRenderElement},
        pixman::PixmanRenderer,
    },
    reexports::pixman::{FormatCode, Image},
    utils::{Logical, Physical, Rectangle, Size, Transform},
};

use crate::windows::Layer;

/// Physical output size validated before allocation, configuration and stride calculations.
///
/// ```
/// use nooken_wayland::Dimensions;
/// assert_eq!(Dimensions::new(1920, 1080).unwrap().stride(), 7680);
/// assert!(Dimensions::new(8192, 8192).is_none());
/// ```
///
/// ```compile_fail
/// use nooken_wayland::Dimensions;
/// let invalid = Dimensions { width: 0, height: 10 };
/// ```
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Dimensions {
    /// Width in whole client pixels.
    width: i32,
    /// Height in whole client pixels.
    height: i32,
}

impl Dimensions {
    /// Accept at most 8192 per axis and at most an 8192 by 4320 pixel budget.
    #[must_use]
    pub fn new(width: i32, height: i32) -> Option<Self> {
        ((1..=8192).contains(&width) && (1..=8192).contains(&height) && width * height <= 8192 * 4320).then_some(Self { width, height })
    }

    /// Bytes per row for either four-channel bridge format.
    #[must_use]
    pub const fn stride(self) -> i32 {
        self.width * 4
    }

    /// Number of bytes reserved in one sealed-size shared-memory file.
    pub(super) const fn length(self) -> i32 {
        self.stride() * self.height
    }

    /// Convert to a typed Smithay size. The private monitor has scale one.
    pub(super) fn size<Space>(self) -> Size<i32, Space> {
        (self.width, self.height).into()
    }

    /// Validate committed geometry before allowing it to replace a working mode.
    pub(super) fn from_logical(size: Size<i32, Logical>) -> Option<Self> {
        Self::new(size.w, size.h)
    }
}

/// Byte order negotiated once at display creation.
#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum PixelOrder {
    /// Portable client memory and the historic frame API.
    Rgba,
    /// Native Wayland ARGB on little-endian Linux, including the direct presenter.
    Bgra,
}

impl PixelOrder {
    /// Convert the byte order to Pixman's native word format.
    fn code(self) -> FormatCode {
        match self {
            Self::Rgba => FormatCode::A8B8G8R8,
            Self::Bgra => FormatCode::A8R8G8B8,
        }
    }
}

/// Storage for one tightly packed image. Field order drops Pixman before its mapping.
pub(super) struct Pixels {
    /// This image can only be bound mutably through an exclusively owned slot.
    image: Image<'static, 'static>,
    /// Page-aligned backing memory, owned for the image's full lifetime.
    memory: MmapMut,
    /// Descriptor shared only with the outer compositor.
    pub(super) file: OwnedFd,
    /// Verified extents of the backing allocation.
    pub(super) dimensions: Dimensions,
    /// The last published serial for this slot, including any mapped region.
    pub(super) serial: u64,
}

impl Pixels {
    /// Allocate private storage. Fail cleanly on resource exhaustion or allocation failure.
    pub(super) fn allocate(dimensions: Dimensions, order: PixelOrder) -> io::Result<Self> {
        let file = memfd_create(c"nooken-frame", MemfdFlags::CLOEXEC | MemfdFlags::ALLOW_SEALING)?;
        ftruncate(&file, u64::from(dimensions.length().cast_unsigned()))?;
        rustix::fs::fcntl_add_seals(
            &file,
            rustix::fs::SealFlags::SHRINK | rustix::fs::SealFlags::GROW | rustix::fs::SealFlags::SEAL,
        )?;
        // SAFETY: The size is now immutable and this process is the only writer.
        // The host receives a read-only wl_buffer loan held until release.
        let mut memory = unsafe { MmapMut::map_mut(&file)? };
        // Large resize buffers are touched end to end on the first paint.
        // Let Linux fault them in at huge-page granularity where available.
        // This is only a hint. The mapping also works with base pages.
        if memory.len() >= 2 * 1024 * 1024 {
            let _ = memory.advise(memmap2::Advice::HugePage);
        }
        // SAFETY: memfd storage is page-aligned, writable and exactly stride * height.
        // It remains mapped after moving Pixels and is dropped after the private image.
        let image = unsafe {
            Image::from_raw_mut(
                order.code(),
                dimensions.width.cast_unsigned() as usize,
                dimensions.height.cast_unsigned() as usize,
                memory.as_mut_ptr().cast(),
                dimensions.stride().cast_unsigned() as usize,
                false,
            )
        }
        .map_err(io::Error::other)?;
        Ok(Self {
            image,
            memory,
            file,
            dimensions,
            serial: 0,
        })
    }

    /// A bridge borrow ends at the next dispatch on the owning display.
    pub(super) fn data(&self) -> *const u8 {
        self.memory.as_ptr()
    }
}

/// Inclusive origin and exclusive end of changed output pixels.
pub(super) type Damage = Rectangle<i32, Physical>;

/// Track damage against one view's own buffer history, even for sibling windows.
pub(super) struct Frames {
    /// Persistent GPU target and the outstanding pixel-buffer read, if enabled.
    #[cfg(feature = "gpu")]
    accelerated: Option<accelerated::Canvas>,
    /// Per-display color order.
    order: PixelOrder,
    /// Most recently completed slot, always at the front.
    slots: Vec<Rc<Pixels>>,
    /// Damage history survives when no new composition is needed.
    tracker: Option<OutputDamageTracker>,
    /// Serial remains monotonic through resize, unmap and remap.
    serial: u64,
    /// Last published output-space bounds, invalidated on unmap.
    pub(super) damage: Option<Damage>,
}

impl Frames {
    /// Start with no allocation until the first mapped surface.
    pub(super) fn new(order: PixelOrder) -> Self {
        Self {
            #[cfg(feature = "gpu")]
            accelerated: None,
            order,
            slots: Vec::new(),
            tracker: None,
            serial: 0,
            damage: None,
        }
    }

    /// Keep loans alive outside the scene while invalidating the old content.
    pub(super) fn clear(&mut self) {
        #[cfg(feature = "gpu")]
        {
            self.accelerated = None;
        }
        self.slots.clear();
        self.tracker = None;
        self.damage = None;
    }

    /// Retrieve the published slot, including while a configure awaits pixels.
    /// A texture read can override part of it with a mapped GPU region. Packed
    /// reads and presenter loans resolve that region before exposing the slot.
    pub(super) fn current(&self) -> Option<&Rc<Pixels>> {
        self.slots.first().filter(|frame| frame.serial != 0)
    }

    /// Composite front-to-back layers, skipping idle output and preserving undamaged pixels.
    ///
    /// Allocation and renderer errors retire this view through the ordinary poll result.
    pub(super) fn paint(&mut self, renderer: &mut PixmanRenderer, dimensions: Dimensions, layers: &[Layer]) -> io::Result<()> {
        let elements = elements_for(renderer, layers);
        if elements.is_empty() {
            return Ok(());
        }
        // A DMA-BUF surface can become a shared-memory surface at any commit.
        // Retire its completed GPU history before tracking software buffer ages.
        #[cfg(feature = "gpu")]
        if self.accelerated.is_some() {
            self.clear();
        }
        let index = self.writable_slot(dimensions)?;
        let target = Rc::get_mut(&mut self.slots[index]).ok_or_else(|| io::Error::other("frame still on loan"))?;
        let age = if target.serial == 0 {
            0
        } else {
            usize::try_from(self.serial - target.serial + 1).unwrap_or(0)
        };
        let tracker = self
            .tracker
            .get_or_insert_with(|| OutputDamageTracker::new(dimensions.size(), 1.0, Transform::Normal));
        let damage = match single_surface::paint(renderer, &elements, tracker, age, target, self.order)? {
            single_surface::Pass::Complete(damage) => damage,
            single_surface::Pass::Composite => {
                let mut framebuffer = renderer.bind(&mut target.image).map_err(io::Error::other)?;
                tracker
                    .render_output(renderer, &mut framebuffer, age, &elements, Color32F::BLACK)
                    .map_err(io::Error::other)?
                    .damage
                    .and_then(|regions| regions.iter().copied().reduce(Rectangle::merge))
            }
        };
        let Some(damage) = damage else {
            return Ok(());
        };
        self.serial += 1;
        target.serial = self.serial;
        self.damage = Some(damage);
        self.slots.swap(0, index);
        Ok(())
    }

    /// Reuse the newest unloaned slot. A mode change invalidates all old buffer ages.
    fn writable_slot(&mut self, dimensions: Dimensions) -> io::Result<usize> {
        if self.slots.first().is_some_and(|slot| slot.dimensions != dimensions) {
            self.clear();
        }
        if let Some(index) = self.slots.iter().position(|slot| Rc::strong_count(slot) == 1) {
            return Ok(index);
        }
        let index = self.slots.len();
        self.slots.push(Rc::new(Pixels::allocate(dimensions, self.order)?));
        Ok(index)
    }
}

/// Derive drawing and popup locations from the same coordinates used for hit testing.
pub(super) fn elements_for<Backend>(renderer: &mut Backend, layers: &[Layer]) -> Vec<WaylandSurfaceRenderElement<Backend>>
where
    Backend: Renderer + ImportAll,
    Backend::TextureId: Texture + Clone + 'static,
{
    let mut elements = Vec::with_capacity(layers.len());
    for layer in layers.iter().rev() {
        let location = layer.origin.to_physical(1);
        let mut surfaces = layer
            .window
            .render_elements::<WaylandSurfaceRenderElement<Backend>>(renderer, location, 1.0.into(), 1.0);
        elements.append(&mut surfaces);
    }
    elements
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn dimensions_bound_file_offsets_and_reject_wrapping_sizes() {
        assert!(Dimensions::new(i32::MAX, i32::MAX).is_none());
        assert!(Dimensions::new(-1, 1080).is_none());
        assert!(Dimensions::new(0, 1).is_none());
        assert_eq!(Dimensions::new(8192, 4320).unwrap().length(), 141_557_760);
    }

    #[test]
    fn an_outstanding_loan_cannot_be_overwritten_or_lost_on_resize() {
        let mut frames = Frames::new(PixelOrder::Bgra);
        let dimensions = Dimensions::new(87, 23).unwrap();
        assert_eq!(frames.writable_slot(dimensions).unwrap(), 0);
        let loan = frames.slots[0].clone();
        assert_eq!(frames.writable_slot(dimensions).unwrap(), 1);
        let changed = Dimensions::new(31, 19).unwrap();
        assert_eq!(frames.writable_slot(changed).unwrap(), 0);
        assert_eq!(loan.dimensions, dimensions);
        assert_eq!(frames.slots.len(), 1);
    }
}
