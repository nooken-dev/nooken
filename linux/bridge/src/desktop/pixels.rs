//! Copy a private premultiplied BGRA compositor image into Godot's RGBA
//! staging array. Keep alpha and row order. Never modify a borrowed buffer.

#[inline(always)]
fn copy_pixels(src: &[u8], dst: &mut [u8]) {
    for (pixel, out) in src
        .as_chunks::<4>()
        .0
        .iter()
        .zip(dst.as_chunks_mut::<4>().0)
    {
        out.copy_from_slice(&[pixel[2], pixel[1], pixel[0], pixel[3]]);
    }
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2")]
unsafe fn copy_avx2(src: &[u8], dst: &mut [u8]) {
    use std::arch::x86_64::*;
    let order = _mm256_setr_epi8(
        2, 1, 0, 3, 6, 5, 4, 7, 10, 9, 8, 11, 14, 13, 12, 15, 2, 1, 0, 3, 6, 5, 4, 7, 10, 9, 8, 11,
        14, 13, 12, 15,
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
