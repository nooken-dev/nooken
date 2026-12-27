//! Copy a single unscaled surface directly into the negotiated bridge format.
//!
//! Wayland uses premultiplied channels. Compositing one such surface over the
//! private monitor's opaque black background leaves RGB intact and sets alpha
//! to 255. Smithay still owns damage, mapping lifetime and SIGBUS handling.

use std::io;

use smithay::{
    backend::renderer::{
        Color32F,
        damage::OutputDamageTracker,
        element::{Element, RenderElement, UnderlyingStorage, surface::WaylandSurfaceRenderElement},
        pixman::PixmanRenderer,
    },
    reexports::wayland_server::protocol::wl_shm::Format,
    utils::{Buffer, Rectangle, Transform},
    wayland::shm::{BufferAccessError, BufferData, with_buffer_contents},
};

use super::{Damage, Dimensions, PixelOrder, Pixels};

/// Only a completed pass advances damage history. Other scenes need Pixman.
pub(super) enum Pass {
    /// Scale, apply a source viewport, transform, blend or composite several elements.
    Composite,
    /// The destination contains the new scene, possibly without any changes.
    Complete(Option<Damage>),
}

/// The source layout after checking byte extents against the actual SHM pool.
struct Layout {
    /// Pool byte corresponding to the top left pixel of the output.
    offset: usize,
    /// Distance between consecutive scanlines including padding.
    stride: usize,
}

impl Layout {
    /// Require the entire buffer to map one-to-one onto a surface covering the output.
    fn checked(source: BufferData, length: usize, geometry: Damage, output: Dimensions) -> Option<Self> {
        if !matches!(source.format, Format::Argb8888 | Format::Xrgb8888)
            || !geometry.contains_rect(Damage::from_size(output.size()))
            || source.width != geometry.size.w
            || source.height != geometry.size.h
            || source.stride < source.width.checked_mul(4)?
        {
            return None;
        }
        // The full padded buffer must fit both the signed wl_shm pool size and this mapping.
        let end = source.offset.checked_add(source.stride.checked_mul(source.height)?)?;
        if usize::try_from(end).ok()? > length {
            return None;
        }
        let offset = usize::try_from(source.offset).ok()?;
        let stride = usize::try_from(source.stride).ok()?;
        // Containment puts the origin at or before (0, 0) and every visible
        // row inside the checked extent. Smithay damage is already output-relative.
        let left = geometry.loc.x.unsigned_abs() as usize;
        let top = geometry.loc.y.unsigned_abs() as usize;
        Some(Self {
            offset: offset + top * stride + left * 4,
            stride,
        })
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
                // SAFETY: The validated layout covers the entire monitor.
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

/// Only output clipping is allowed. The source must start at the buffer origin.
fn unscaled(geometry: Damage, source_bounds: Rectangle<f64, Buffer>, transform: Transform, alpha: f32) -> bool {
    let size = geometry.size.to_f64();
    source_bounds == Rectangle::from_size((size.w, size.h).into()) && transform == Transform::Normal && alpha.to_bits() == 1.0_f32.to_bits()
}

/// Clipped surfaces previously went through `render_output` over black. Keep
/// that history so switching back to Pixman cannot force an extra repaint.
fn track_damage<'a>(
    tracker: &'a mut OutputDamageTracker,
    age: usize,
    elements: &[impl Element],
    clipped: bool,
) -> io::Result<&'a [Damage]> {
    let clear_color = clipped.then_some(Color32F::BLACK);
    let (regions, _) = tracker
        .damage_output_with_clear_color(age, elements, clear_color)
        .map_err(io::Error::other)?;
    Ok(regions.map_or(&[], Vec::as_slice))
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
    let geometry = surface.geometry(1.0.into());
    if !unscaled(geometry, surface.src(), surface.transform(), surface.alpha()) {
        return Ok(Pass::Composite);
    }
    let Some(UnderlyingStorage::Wayland(buffer)) = surface.underlying_storage(renderer) else {
        return Ok(Pass::Composite);
    };
    match with_buffer_contents(buffer, |pool, length, source| {
        let Some(layout) = Layout::checked(source, length, geometry, target.dimensions) else {
            return Ok(Pass::Composite);
        };
        let regions = track_damage(tracker, age, elements, geometry != bounds)?;
        let mut changed: Option<Damage> = None;
        for damage in regions.iter().filter_map(|region| region.intersection(bounds)) {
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
        let geometry = Damage::from_size(dimensions.size());
        assert!(Layout::checked(valid, 259, geometry, dimensions).is_some());
        assert!(Layout::checked(valid, 258, geometry, dimensions).is_none());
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
            assert!(Layout::checked(invalid, 512, geometry, dimensions).is_none());
        }
    }

    #[test]
    fn only_a_full_one_to_one_source_can_be_clipped() {
        let geometry = Damage::new((-10, -10).into(), (1240, 810).into());
        let source_bounds = Rectangle::from_size((1240.0, 810.0).into());
        assert!(unscaled(geometry, source_bounds, Transform::Normal, 1.0));
        for transform in [Transform::_90, Transform::_180, Transform::Flipped, Transform::Flipped270] {
            assert!(!unscaled(geometry, source_bounds, transform, 1.0));
        }
        for alpha in [0.5, f32::NAN] {
            assert!(!unscaled(geometry, source_bounds, Transform::Normal, alpha));
        }
        for viewport in [
            Rectangle::new((0.5, 0.0).into(), source_bounds.size),
            Rectangle::from_size((1220.0, 790.0).into()),
            Rectangle::from_size((1240.0, 810.25).into()),
        ] {
            assert!(!unscaled(geometry, viewport, Transform::Normal, 1.0));
        }
        let buffer = BufferData {
            width: 1240,
            height: 810,
            stride: 4960,
            offset: 0,
            ..source()
        };
        let output = Dimensions::new(1220, 790).unwrap();
        let layout = Layout::checked(buffer, 4960 * 810, geometry, output).unwrap();
        assert_eq!(layout.offset, 10 * 4960 + 40);
    }

    #[test]
    fn reject_uncovered_edges_and_invalid_source_extents() {
        let output = Dimensions::new(15, 2).unwrap();
        let geometry = Damage::new((-2, -1).into(), (19, 3).into());
        for origin in [(1, 0), (0, 1), (-5, 0), (0, -2), (i32::MIN, 0), (0, i32::MAX)] {
            assert!(Layout::checked(source(), 259, Damage::new(origin.into(), geometry.size), output).is_none());
        }
        for invalid in [
            BufferData { width: 15, ..source() },
            BufferData { height: 2, ..source() },
            BufferData { stride: 75, ..source() },
            BufferData {
                offset: i32::MAX,
                ..source()
            },
            BufferData {
                stride: i32::MAX,
                ..source()
            },
        ] {
            assert!(Layout::checked(invalid, 259, geometry, output).is_none());
        }
        assert!(Layout::checked(source(), 258, geometry, output).is_none());
        let wide = BufferData {
            width: i32::MAX,
            ..source()
        };
        let geometry = Damage::new((0, 0).into(), (wide.width, wide.height).into());
        assert!(Layout::checked(wide, usize::MAX, geometry, output).is_none());
    }

    #[test]
    fn clipped_rows_match_a_scalar_crop_on_full_and_partial_updates() {
        let output = Dimensions::new(17, 3).unwrap();
        let bounds = Damage::from_size(output.size());
        for (left, top, offset, stride) in [(0, 0, 5, 92), (3, 1, 7, 100), (6, 4, 13, 96)] {
            let geometry = Damage::new((-left, -top).into(), (23, 7).into());
            let buffer = BufferData {
                width: 23,
                height: 7,
                offset,
                stride,
                ..source()
            };
            let mut pool = vec![0; usize::try_from(offset + stride * 7).unwrap()];
            let layout = Layout::checked(buffer, pool.len(), geometry, output).unwrap();
            for order in [PixelOrder::Rgba, PixelOrder::Bgra] {
                let mut target = Pixels::allocate(output, order).unwrap();
                let mut expected = vec![0; target.memory.len()];
                for (red, region) in [
                    (32, bounds),
                    (64, Damage::new((2, 1).into(), (9, 1).into())),
                    (96, Damage::new((14, 2).into(), (8, 4).into())),
                ] {
                    for row in 0..7 {
                        for column in 0..23 {
                            let start = usize::try_from(offset + row * stride + column * 4).unwrap();
                            pool[start..start + 4].copy_from_slice(&[u8::try_from(column).unwrap(), u8::try_from(row).unwrap(), red, 128]);
                        }
                    }
                    let damage = region.intersection(bounds).unwrap();
                    // SAFETY: The live array covers the checked layout and damage is clipped.
                    unsafe { layout.paint(pool.as_ptr(), &mut target, order, damage) };
                    for row in 0..output.height {
                        for column in 0..output.width {
                            if damage.contains((column, row)) {
                                let start = usize::try_from((row * output.width + column) * 4).unwrap();
                                let mut pixel = [u8::try_from(column + left).unwrap(), u8::try_from(row + top).unwrap(), red, 255];
                                if order == PixelOrder::Rgba {
                                    pixel.swap(0, 2);
                                }
                                expected[start..start + 4].copy_from_slice(&pixel);
                            }
                        }
                    }
                    assert_eq!(target.memory[..], expected);
                }
            }
        }
    }

    #[test]
    fn a_hidden_layer_after_a_clipped_copy_does_not_publish_a_new_frame() {
        use smithay::backend::renderer::{
            Bind,
            element::{
                Kind,
                solid::{SolidColorBuffer, SolidColorRenderElement},
            },
        };

        let output = Dimensions::new(17, 3).unwrap();
        let mut tracker = OutputDamageTracker::new(output.size(), 1.0, Transform::Normal);
        let front = SolidColorBuffer::new((23, 7), Color32F::BLACK);
        let behind = SolidColorBuffer::new((2, 1), Color32F::BLACK);
        let layers = [
            SolidColorRenderElement::from_buffer(&front, (-3, -1), 1.0, 1.0, Kind::Unspecified),
            SolidColorRenderElement::from_buffer(&behind, (2, 1), 1.0, 1.0, Kind::Unspecified),
        ];
        let first = track_damage(&mut tracker, 0, &layers[..1], true).unwrap();
        assert_eq!(first, [Damage::from_size(output.size())]);
        let mut renderer = PixmanRenderer::new().unwrap();
        let mut target = Pixels::allocate(output, PixelOrder::Bgra).unwrap();
        let mut framebuffer = renderer.bind(&mut target.image).unwrap();
        let next = tracker
            .render_output(&mut renderer, &mut framebuffer, 1, &layers, Color32F::BLACK)
            .unwrap();
        assert!(next.damage.is_none());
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
        let geometry = Damage::from_size(dimensions.size());
        for format in [Format::Argb8888, Format::Xrgb8888] {
            let layout = Layout::checked(BufferData { format, ..source() }, pool.len(), geometry, dimensions).unwrap();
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
