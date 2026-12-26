//! Copy a single unscaled surface directly into the negotiated bridge format.
//!
//! Wayland uses premultiplied channels. Compositing one such surface over the
//! private monitor's opaque black background leaves RGB intact and sets alpha
//! to 255. Smithay still owns damage, mapping lifetime and SIGBUS handling.

use std::io;

use smithay::{
    backend::renderer::{
        damage::OutputDamageTracker,
        element::{Element, RenderElement, UnderlyingStorage, surface::WaylandSurfaceRenderElement},
        pixman::PixmanRenderer,
    },
    reexports::wayland_server::protocol::wl_shm::Format,
    utils::{Rectangle, Transform},
    wayland::shm::{BufferAccessError, BufferData, with_buffer_contents},
};

use super::{Damage, Dimensions, PixelOrder, Pixels};

/// Only a completed pass advances damage history. Other scenes need Pixman.
pub(super) enum Pass {
    /// Scale, crop, transform, blend or composite several elements.
    Composite,
    /// The destination contains the new scene, possibly without any changes.
    Complete(Option<Damage>),
}

/// The source layout after checking byte extents against the actual SHM pool.
struct Layout {
    /// Start of the first scanline in the pool.
    offset: usize,
    /// Distance between consecutive scanlines including padding.
    stride: usize,
}

impl Layout {
    /// Require an exact, four-byte-per-pixel surface within the mapping.
    fn checked(source: BufferData, length: usize, output: Dimensions) -> Option<Self> {
        if !matches!(source.format, Format::Argb8888 | Format::Xrgb8888)
            || source.width != output.width
            || source.height != output.height
            || source.stride < output.stride()
        {
            return None;
        }
        let offset = usize::try_from(source.offset).ok()?;
        let stride = usize::try_from(source.stride).ok()?;
        let rows = usize::try_from(source.height).ok()?;
        (offset.checked_add(stride.checked_mul(rows)?)? <= length).then_some(Self { offset, stride })
    }

    /// Copy the intersections only, preserving previous contents between regions.
    ///
    /// # Safety
    /// `pool` must be the live mapping for this validated layout and destination size.
    /// `damage` must lie within the validated output.
    unsafe fn paint(&self, pool: *const u8, output: &mut Pixels, order: PixelOrder, damage: Damage) {
        #[cfg(target_arch = "x86_64")]
        if std::is_x86_feature_detected!("avx2") {
            // SAFETY: The host supports AVX2 and the mapping contract is unchanged.
            return unsafe { self.copy_vectorized(pool, output, order, damage) };
        }
        // SAFETY: The caller guarantees a live pool and a clipped rectangle.
        unsafe { self.copy_pixels(pool, output, order, damage) };
    }

    /// Let LLVM combine the word operations into wide byte shuffles on x86-64.
    ///
    /// # Safety
    /// Requires AVX2 and the same validated mapping and bounds as [`Self::paint`].
    #[cfg(target_arch = "x86_64")]
    #[target_feature(enable = "avx2")]
    unsafe fn copy_vectorized(&self, pool: *const u8, output: &mut Pixels, order: PixelOrder, damage: Damage) {
        // SAFETY: This is the same copy loop with a different CPU feature set.
        unsafe { self.copy_pixels(pool, output, order, damage) };
    }

    /// Blend premultiplied pixels into the opaque target in a single pass.
    ///
    /// # Safety
    /// Requires the same validated mapping and bounds as [`Self::paint`].
    #[inline]
    unsafe fn copy_pixels(&self, pool: *const u8, output: &mut Pixels, order: PixelOrder, damage: Damage) {
        let output_stride = output.dimensions.stride().cast_unsigned() as usize;
        let left = damage.loc.x.cast_unsigned() as usize * 4;
        let top = damage.loc.y.cast_unsigned() as usize;
        let width = damage.size.w.cast_unsigned() as usize * 4;
        let height = damage.size.h.cast_unsigned() as usize;
        for row in top..top + height {
            let source = self.offset + row * self.stride + left;
            let start = row * output_stride + left;
            let destination = &mut output.memory[start..start + width];
            for (index, pixel) in destination.as_chunks_mut::<4>().0.iter_mut().enumerate() {
                // SAFETY: Both rectangles have identical verified dimensions.
                // Damage is clipped to the monitor before painting. Read by
                // value without taking a reference into client-writable memory.
                let word = unsafe { pool.add(source + index * 4).cast::<u32>().read_unaligned() };
                // A single word store lets LLVM vectorize consecutive pixels.
                let channels = match order {
                    PixelOrder::Bgra => word,
                    PixelOrder::Rgba => word.swap_bytes() >> 8,
                };
                *pixel = (channels | 0xff00_0000).to_le_bytes();
            }
        }
    }
}

/// Avoid a clear and a second full-frame alpha blend on a plain SHM toplevel.
///
/// Failure to access a managed buffer retires its invalid frame. A different
/// storage type or geometry follows the ordinary Smithay composition path.
pub(super) fn paint(
    renderer: &mut PixmanRenderer,
    elements: &[WaylandSurfaceRenderElement<PixmanRenderer>],
    tracker: &mut OutputDamageTracker,
    age: usize,
    target: &mut Pixels,
    order: PixelOrder,
) -> io::Result<Pass> {
    let [surface] = elements else {
        return Ok(Pass::Composite);
    };
    let bounds = Damage::from_size(target.dimensions.size());
    if surface.geometry(1.0.into()) != bounds
        || surface.src() != Rectangle::from_size(target.dimensions.size().to_f64())
        || surface.transform() != Transform::Normal
        || surface.alpha().to_bits() != 1.0_f32.to_bits()
    {
        return Ok(Pass::Composite);
    }
    let Some(UnderlyingStorage::Wayland(buffer)) = surface.underlying_storage(renderer) else {
        return Ok(Pass::Composite);
    };
    match with_buffer_contents(buffer, |pool, length, source| {
        let Some(layout) = Layout::checked(source, length, target.dimensions) else {
            return Ok(Pass::Composite);
        };
        let (regions, _) = tracker.damage_output(age, elements).map_err(io::Error::other)?;
        let mut changed: Option<Damage> = None;
        for damage in regions.into_iter().flatten().filter_map(|region| region.intersection(bounds)) {
            // SAFETY: This mapping is guarded by Smithay until the callback
            // returns. The layout was checked against this exact pool and size.
            unsafe { layout.paint(pool, target, order, damage) };
            changed = Some(changed.map_or(damage, |total| total.merge(damage)));
        }
        Ok(Pass::Complete(changed))
    }) {
        Ok(result) => result,
        Err(BufferAccessError::NotManaged) => Ok(Pass::Composite),
        Err(error) => Err(io::Error::other(error)),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Use an odd address and a padded row to exercise non-contiguous clients.
    fn source() -> BufferData {
        BufferData {
            width: 19,
            height: 3,
            offset: 7,
            stride: 84,
            format: Format::Argb8888,
        }
    }

    #[test]
    fn mismatched_extents_and_foreign_formats_cannot_enter_the_copy_path() {
        let dimensions = Dimensions::new(19, 3).unwrap();
        let valid = source();
        assert!(Layout::checked(valid, 259, dimensions).is_some());
        assert!(Layout::checked(valid, 258, dimensions).is_none());
        for invalid in [
            BufferData { stride: 75, ..valid },
            BufferData { stride: -1, ..valid },
            BufferData { offset: -1, ..valid },
            BufferData { width: 20, ..valid },
            BufferData { height: 4, ..valid },
            BufferData {
                format: Format::Rgb565,
                ..valid
            },
        ] {
            assert!(Layout::checked(invalid, 512, dimensions).is_none());
        }
    }

    #[test]
    fn only_damaged_pixels_are_blended_over_black_in_the_requested_order() {
        let dimensions = Dimensions::new(19, 3).unwrap();
        let mut pool = [0; 259];
        for row in 0..3 {
            for column in 0..19 {
                let offset = 7 + 84 * row + column * 4;
                pool[offset..offset + 4].copy_from_slice(&(0x8020_1050_u32 + u32::try_from(column).unwrap()).to_ne_bytes());
            }
        }
        for format in [Format::Argb8888, Format::Xrgb8888] {
            let layout = Layout::checked(BufferData { format, ..source() }, pool.len(), dimensions).unwrap();
            for order in [PixelOrder::Rgba, PixelOrder::Bgra] {
                let mut target = Pixels::allocate(dimensions, order).unwrap();
                target.memory.fill(42);
                let damage = Damage::new((2, 1).into(), (17, 2).into());
                // SAFETY: This live array has the tested size, padding and offset.
                unsafe { layout.paint(pool.as_ptr(), &mut target, order, damage) };
                let mut portable = Pixels::allocate(dimensions, order).unwrap();
                portable.memory.fill(42);
                // SAFETY: The reference loop reads the same verified array and rectangle.
                unsafe { layout.copy_pixels(pool.as_ptr(), &mut portable, order, damage) };
                assert_eq!(portable.memory[..], target.memory[..]);
                for (position, pixel) in target.memory.chunks_exact(4).enumerate() {
                    let column = u8::try_from(position % 19).unwrap();
                    let expected = if position < 19 || column < 2 {
                        [42; 4]
                    } else if order == PixelOrder::Rgba {
                        [32, 16, 80 + column, 255]
                    } else {
                        [80 + column, 16, 32, 255]
                    };
                    assert_eq!(pixel, expected);
                }
            }
        }
    }
}
