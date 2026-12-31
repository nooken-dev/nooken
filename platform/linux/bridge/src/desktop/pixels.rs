//! Copy a private premultiplied BGRA compositor image into Godot's RGBA
//! staging array. Keep alpha and row order. Never modify a borrowed buffer.

/// One frame-sized allocation per desktop. Alternate two small payloads so
/// the caller can still hold its previous packet while requesting the next.
#[cfg(any(feature = "godot", test))]
#[derive(Default)]
pub(super) struct Staging<T> {
    small: [Option<(i64, T)>; 2],
    large: Option<(i64, T)>,
}

#[cfg(any(feature = "godot", test))]
impl<T: Default> Staging<T> {
    /// Return storage and the delivered byte count. Godot still detaches on mutable
    /// access if an earlier packet is queued on the render thread.
    pub(super) fn buffer(&mut self, slot: i64, frame_len: usize, damage: Option<Damage>) -> (&mut T, usize) {
        const SMALL: usize = 64 * 1024;

        let len = damage.map_or(frame_len, Damage::len);

        let entry = if len <= SMALL {

            if frame_len <= SMALL && self.large.as_ref().is_some_and(|(owner, _)| *owner == slot) {
                self.large = None;
            }

            self.small.swap(0, 1);
            &mut self.small[0]

        } else {
            &mut self.large
        };

        let (owner, buffer) = entry.get_or_insert_with(|| (slot, T::default()));

        *owner = slot;
        (buffer, len)
    }

    /// Drop the bridge's reference when the last user of a buffer leaves.
    pub(super) fn retain(&mut self, mut live: impl FnMut(i64) -> bool) {
        for entry in self.small.iter_mut().chain([&mut self.large]) {
            if entry.as_ref().is_some_and(|(slot, _)| !live(*slot)) {
                *entry = None;
            }
        }
    }
}

#[inline(always)]
fn copy_pixels(src: &[u8], dst: &mut [u8]) {
    for (pixel, out) in src.as_chunks::<4>().0.iter().zip(dst.as_chunks_mut::<4>().0) {
        out.copy_from_slice(&[pixel[2], pixel[1], pixel[0], pixel[3]]);
    }
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2")]
unsafe fn copy_avx2(src: &[u8], dst: &mut [u8]) {
    use std::arch::x86_64::*;

    let order = _mm256_setr_epi8(
        2, 1, 0, 3, 6, 5, 4, 7, 10, 9, 8, 11, 14, 13, 12, 15, 2, 1, 0, 3, 6, 5, 4, 7, 10, 9, 8, 11, 14, 13, 12, 15,
    );
    let (bulk, tail) = src.as_chunks::<32>();
    let (out, rest) = dst.as_chunks_mut::<32>();

    for (s, d) in bulk.iter().zip(out) {
        // SAFETY: both chunks contain 32 disjoint bytes. Neither pointer
        // needs vector alignment. The lane shuffle never mixes pixels.
        unsafe {

            let pixels = _mm256_loadu_si256(s.as_ptr().cast());

            _mm256_storeu_si256(d.as_mut_ptr().cast(), _mm256_shuffle_epi8(pixels, order));

        }
    }

    copy_pixels(tail, rest);
}

pub(super) fn swizzle(src: &[u8], dst: &mut [u8]) {
    assert_eq!(src.len(), dst.len());

    assert!(src.len().is_multiple_of(4));

    #[cfg(target_arch = "x86_64")]
    if is_x86_feature_detected!("avx2") {
        // SAFETY: AVX2 was detected for this CPU and OS.
        return unsafe { copy_avx2(src, dst) };
    }

    copy_pixels(src, dst);
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Arc;

    #[test]
    fn full_frames_survive_a_run_of_small_patches() {
        let mut staging = Staging::<Option<i64>>::default();

        *staging.buffer(10, 3_855_200, None).0 = Some(42);

        let damage = Damage::checked((960, 660), [11, 9, 87, 45], 1, 2);

        for slot in 0..10 {

            let (patch, len) = staging.buffer(slot, 960 * 660 * 4, damage);

            assert_eq!(len, 10_944);

            assert_eq!(patch.replace(slot), (slot >= 2).then_some(slot - 2));

        }

        assert_eq!(*staging.buffer(10, 3_855_200, None).0, Some(42));
    }

    #[test]
    fn a_small_patch_keeps_the_frame_buffer_but_a_small_window_does_not() {
        let mut staging = Staging::<Arc<()>>::default();
        let frame = Arc::downgrade(staging.buffer(2, 3_855_200, None).0);
        let damage = Damage::checked((1220, 790), [10, 8, 12, 10], 1, 2);

        staging.buffer(2, 3_855_200, damage);

        assert!(frame.upgrade().is_some());

        staging.buffer(2, 128 * 128 * 4, None);

        assert!(frame.upgrade().is_none());
    }

    #[test]
    fn retiring_a_staging_buffer_does_not_invalidate_a_pending_packet() {
        let mut staging = Staging::<Arc<Vec<u8>>>::default();
        let (first, _) = staging.buffer(3, 3_855_200, None);

        Arc::make_mut(first).push(7);

        let pending = first.clone();
        let (second, _) = staging.buffer(4, 3_855_200, None);

        Arc::make_mut(second)[0] = 9;

        let released = Arc::downgrade(second);

        let live = Arc::downgrade(staging.buffer(5, 10_944, None).0);

        staging.retain(|slot| slot != 3);

        assert!(released.upgrade().is_some());

        staging.retain(|slot| slot == 5);

        assert!(released.upgrade().is_none());
        assert!(live.upgrade().is_some());

        assert_eq!(pending.as_slice(), &[7]);
    }

    #[test]
    fn odd_widths_unaligned_buffers_and_alpha() {
        for width in [0, 1, 7, 8, 9, 17, 1748, 3841] {

            let len = 4 * width * 3;
            let bytes: Vec<u8> = (0..len + 1).map(|i| (i * 79 + 1) as u8).collect();
            let src = &bytes[1..];
            let mut dst = vec![0x42; len + 5];

            swizzle(src, &mut dst[2..2 + len]);

            assert_eq!(&dst[..2], &[0x42; 2]);
            assert_eq!(&dst[len + 2..], &[0x42; 3]);

            let mut expected = src.to_vec();

            for pixel in expected.as_chunks_mut::<4>().0 {
                pixel.swap(0, 2);
            }

            assert_eq!(&dst[2..2 + len], expected);

            copy_pixels(&expected, &mut dst[3..3 + len]);

            assert_eq!(&dst[3..3 + len], src);

        }
    }
}

/// A small change to the last delivered scene. A missed compositor commit
/// invalidates the rectangle even when the host still has the right size.
#[derive(Clone, Copy)]
pub(super) struct Damage {
    pub x: i32,
    pub y: i32,
    pub width: i32,
    pub height: i32,
}

impl Damage {
    pub fn from_bounds((width, height): (i32, i32), [x, y, right, bottom]: [i32; 4]) -> Option<Self> {
        if x < 0 || y < 0 || right <= x || bottom <= y || right > width || bottom > height {
            return None;
        }

        Some(Self {
            x,
            y,
            width: right - x,
            height: bottom - y,
        })
    }

    pub fn contains(self, inner: Self) -> bool {
        self.x <= inner.x
            && self.y <= inner.y
            && inner.x + inner.width <= self.x + self.width
            && inner.y + inner.height <= self.y + self.height
    }

    pub fn checked((width, height): (i32, i32), bounds: [i32; 4], previous: u64, serial: u64) -> Option<Self> {
        if previous == 0 || previous.checked_add(1) != Some(serial) {
            return None;
        }

        // The extra GPU copy is only worthwhile for small updates.
        let rect = Self::from_bounds((width, height), bounds)?;

        (rect.width * rect.height <= width * height / 4).then_some(rect)
    }

    pub fn len(self) -> usize {
        (self.width * self.height * 4) as usize
    }

    pub fn copy(self, src: &[u8], stride_px: i32, out: &mut [u8], bgra: bool) {
        let start = ((self.y * stride_px + self.x) * 4) as usize;
        let stride = (stride_px * 4) as usize;

        for (row, dst) in out.chunks_exact_mut((self.width * 4) as usize).enumerate() {

            let pos = start + stride * row;
            let bytes = &src[pos..pos + dst.len()];

            if bgra {
                swizzle(bytes, dst);
            } else {
                dst.copy_from_slice(bytes);
            }

        }
    }
}

/// Packed native GPU pixels overriding part of the slot. The readback covers
/// the current damage plus any updates missed while another slot was in use.
#[derive(Clone, Copy)]
pub(super) struct Readback<'a> {
    pub area: Damage,
    pub bytes: &'a [u8],
}

#[cfg(any(feature = "godot", test))]
impl<'a> Readback<'a> {
    /// Convert each output pixel once, reading only the margins from the base.
    pub fn copy_rgba(self, base: &[u8], width: i32, out: &mut [u8]) {
        let stride = width as usize * 4;
        let start = self.area.y as usize * stride;
        let end = start + self.area.height as usize * stride;
        let row = self.area.width as usize * 4;

        swizzle(&base[..start], &mut out[..start]);
        swizzle(&base[end..], &mut out[end..]);

        if row == stride {
            return swizzle(self.bytes, &mut out[start..end]);
        }

        let left = self.area.x as usize * 4;
        let right = left + row;

        for (index, source) in self.bytes.chunks_exact(row).enumerate() {

            let offset = start + index * stride;
            let original = &base[offset..offset + stride];
            let target = &mut out[offset..offset + stride];

            swizzle(&original[..left], &mut target[..left]);
            swizzle(source, &mut target[left..right]);
            swizzle(&original[right..], &mut target[right..]);

        }
    }

    /// The damage query verified that the entire patch lies in this mapping.
    pub fn patch(self, mut damage: Damage) -> (Damage, &'a [u8], i32) {
        damage.x -= self.area.x;
        damage.y -= self.area.y;

        (damage, self.bytes, self.area.width)
    }
}

#[cfg(test)]
mod updates {
    use super::*;

    #[test]
    fn mapped_rows_replace_only_their_rectangle_in_a_full_packet_or_patch() {
        let size = (37, 13);
        let base: Vec<u8> = (0..37 * 13 * 4).map(|byte| (byte * 13 + 5) as u8).collect();

        for bounds in [[0, 0, 37, 13], [0, 3, 37, 11], [2, 1, 35, 12], [0, 0, 7, 9], [36, 12, 37, 13]] {

            let area = Damage::from_bounds(size, bounds).unwrap();
            let bytes: Vec<u8> = (0..area.len()).map(|byte| (byte * 29 + 17) as u8).collect();
            let readback = Readback { area, bytes: &bytes };
            let mut expected = base.clone();

            for row in 0..area.height {

                let start = ((area.y + row) * size.0 + area.x) as usize * 4;
                let len = area.width as usize * 4;
                let source = row as usize * len;

                expected[start..start + len].copy_from_slice(&bytes[source..source + len]);

            }

            for pixel in expected.chunks_exact_mut(4) {
                pixel.swap(0, 2);
            }

            let mut full = vec![0; base.len()];

            readback.copy_rgba(&base, size.0, &mut full);

            assert_eq!(full, expected);

            let patch = Damage::checked(size, [bounds[2] - 1, bounds[3] - 1, bounds[2], bounds[3]], 7, 8).unwrap();
            let offset = ((patch.y * size.0 + patch.x) * 4) as usize;

            assert!(area.contains(patch));

            let (local, source, stride) = readback.patch(patch);
            let mut pixel = [0; 4];

            local.copy(source, stride, &mut pixel, true);

            assert_eq!(pixel, expected[offset..offset + 4]);

        }

        let interior = Damage::from_bounds(size, [1, 1, 35, 11]).unwrap();

        assert!(!interior.contains(Damage::from_bounds(size, [0, 1, 2, 3]).unwrap()));
        assert!(!interior.contains(Damage::from_bounds(size, [1, 1, 36, 11]).unwrap()));
    }

    #[test]
    fn copy_only_a_contiguous_clipped_window_update() {
        let current = (19, 8);
        let box_px = [8, 2, 19, 5];
        let rect = Damage::checked(current, box_px, 6, 7).unwrap();

        assert_eq!(rect.len(), 11 * 3 * 4);

        let pixels: Vec<u8> = (0..19 * 8 * 4).map(|i| (i * 7) as u8).collect();
        let mut out = vec![0; rect.len()];

        for bgra in [true, false] {

            rect.copy(&pixels, 19, &mut out, bgra);

            let mut expected = Vec::new();

            for row in 2..5 {
                for col in 8..19 {

                    let at = (row * 19 + col) * 4;
                    let mut pixel = pixels[at..at + 4].to_vec();

                    if bgra {
                        pixel.swap(0, 2);
                    }

                    expected.extend(pixel);

                }
            }

            assert_eq!(out, expected);

        }

        for previous in [0, 4, 7, u64::MAX] {
            assert!(Damage::checked(current, box_px, previous, 7).is_none());
        }

        for invalid in [
            [0, 0, 19, 8],
            [0, 0, 19, 7],
            [-1, 0, 1, 3],
            [0, -1, 1, 3],
            [0, 0, 0, 1],
            [0, 1, 1, 0],
            [0, 0, 20, 1],
            [0, 0, 1, 9],
            [0, 0, i32::MAX, i32::MAX],
        ] {
            assert!(Damage::checked(current, invalid, 6, 7).is_none());
        }

        assert!(Damage::checked(current, [18, 7, 19, 8], 6, 7).is_some());
    }
}
