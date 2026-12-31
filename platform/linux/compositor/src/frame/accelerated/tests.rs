//! Exercise actual GL rendering and readback on software EGL in CI as well as hardware hosts.

use super::*;
use smithay::backend::egl::{EGLDisplay, native::EGLSurfacelessDisplay};

#[test]
fn readback_preserves_channels_corners_and_loaned_slots() {
    let host_binding = Binding::save().unwrap();
    let _ = &host_binding;
    // SAFETY: The test process owns this display until all images and the renderer drop.
    let display = unsafe { EGLDisplay::new(EGLSurfacelessDisplay) }.unwrap();
    let mut renderer = crate::gpu::renderer_for(&display).unwrap();
    probe(&mut renderer).unwrap();
    for order in [PixelOrder::Rgba, PixelOrder::Bgra] {
        compare_split_and_packed_frames(&mut renderer, order);
        let mut frames = Frames::new(order);
        let size = Dimensions::new(43, 31).unwrap();
        let mut patch = SolidColorBuffer::new((2, 3), Color32F::new(1.0, 0.0, 0.0, 1.0));
        let marker = SolidColorBuffer::new((1, 1), Color32F::new(0.0, 1.0, 0.0, 1.0));
        let elements = |patch: &SolidColorBuffer| {
            [
                SolidColorRenderElement::from_buffer(patch, (37, 3), 1.0, 1.0, Kind::Unspecified),
                SolidColorRenderElement::from_buffer(&marker, (0, 30), 1.0, 1.0, Kind::Unspecified),
            ]
        };
        frames.submit(&mut renderer, size, &elements(&patch)).unwrap();
        let loan = Rc::clone(frames.current().unwrap());
        let first = (43 * 3 + 37) * 4;
        let red = if order == PixelOrder::Rgba {
            [255, 0, 0, 255]
        } else {
            [0, 0, 255, 255]
        };
        assert_eq!(loan.memory[first..first + 4], red);
        for iteration in 0..12 {
            let blue = iteration % 2 == 0;
            let color = if blue {
                Color32F::new(0.0, 0.0, 1.0, 1.0)
            } else {
                Color32F::new(1.0, 0.0, 0.0, 1.0)
            };
            patch.set_color(color);
            frames.submit(&mut renderer, size, &elements(&patch)).unwrap();
            frames.acquire(&mut renderer, false).unwrap();
            let published = frames.current().unwrap().serial;
            frames.acquire(&mut renderer, false).unwrap();
            assert_eq!(frames.current().unwrap().serial, published);
            assert!(frames.complete(&mut renderer, true).unwrap());
            let current = frames.current().unwrap();
            assert_eq!(current.serial, iteration + 2);
            let expected = if blue { [red[2], red[1], red[0], red[3]] } else { red };
            assert_eq!(current.memory[first..first + 4], expected);
            assert_eq!(current.memory[43 * 30 * 4..43 * 30 * 4 + 4], [0, 255, 0, 255]);
            assert_eq!(loan.memory[first..first + 4], red);
            assert_eq!(frames.damage, Some(Damage::new((37, 3).into(), (2, 3).into())));
        }
        frames.submit(&mut renderer, size, &elements(&patch)).unwrap();
        assert!(frames.complete(&mut renderer, false).unwrap());
        assert_eq!(frames.current().unwrap().serial, 13);
        assert!(frames.slots.len() <= 3);
    }
}

/// Use the same EGL display as the other readback tests. RGBA always supports
/// direct mapping. A driver without BGRA readback also exercises the fallback.
fn compare_split_and_packed_frames(renderer: &mut GlesRenderer, order: PixelOrder) {
    let mut packed = Frames::new(order);
    let mut split = Frames::new(order);
    let mut patch = SolidColorBuffer::new((23, 17), Color32F::BLACK);
    let marker = SolidColorBuffer::new((2, 2), Color32F::new(0.0, 1.0, 0.0, 1.0));
    let mut loan: Option<(Rc<Pixels>, Vec<u8>)> = None;
    for step in 0_u8..16 {
        let size = Dimensions::new(if step < 12 { 43 } else { 41 }, 31).unwrap();
        let origin = if (6..9).contains(&step) { (14, 12) } else { (3, 5) };
        patch.set_color(Color32F::new(f32::from(step + 1) / 16.0, 0.0, 0.75, 1.0));
        let elements = [
            SolidColorRenderElement::from_buffer(&patch, origin, 1.0, 1.0, Kind::Unspecified),
            SolidColorRenderElement::from_buffer(&marker, (0, 29), 1.0, 1.0, Kind::Unspecified),
        ];
        for frames in [&mut packed, &mut split] {
            frames.submit(renderer, size, &elements).unwrap();
            assert!(frames.complete(renderer, true).unwrap());
        }
        split.acquire(renderer, true).unwrap();
        assert_eq!(split.damage, packed.damage);
        let expected = packed.current().unwrap();
        let front = split.current().unwrap();
        assert_eq!(front.serial, expected.serial);
        assert_eq!(front.dimensions, size);
        let mut actual = front.memory.to_vec();
        if let Some((region, data)) = split.mapped_region() {
            assert!(region.contains_rect(split.damage.unwrap()));
            let mapped = split.accelerated.as_ref().unwrap().mapped.as_ref().unwrap();
            let source = renderer.map_texture(&mapped.mapping).unwrap();
            assert_eq!(source.as_ptr(), data);
            let length = region.size.w.cast_unsigned() as usize * 4;
            let stride = size.stride().cast_unsigned() as usize;
            for (row, bytes) in source.chunks_exact(length).enumerate() {
                let offset = (region.loc.y.cast_unsigned() as usize + row) * stride + region.loc.x.cast_unsigned() as usize * 4;
                actual[offset..offset + length].copy_from_slice(bytes);
            }
            // Repeated video damage should leave the CPU slot untouched.
            if step == 5 {
                assert_ne!(&front.memory[..], actual.as_slice());
            }
        } else {
            assert!(order == PixelOrder::Bgra || step == 0 || step == 12);
        }
        assert_eq!(actual.as_slice(), &expected.memory[..]);
        if step == 7 {
            // A packed request in the same dispatch must see that exact serial.
            split.acquire(renderer, false).unwrap();
            assert!(split.mapped_region().is_none());
            let current = split.current().unwrap();
            assert_eq!(current.serial, expected.serial);
            assert_eq!(&current.memory[..], actual.as_slice());
            loan = Some((Rc::clone(current), actual));
            split.acquire(renderer, true).unwrap();
        }
        if let Some((held, bytes)) = &loan {
            assert_eq!(&held.memory[..], bytes.as_slice());
        }
    }
}

#[test]
fn retirement_restores_only_pixels_outside_the_following_damage() {
    let size = Dimensions::new(11, 9).unwrap();
    let mut image = Pixels::allocate(size, PixelOrder::Bgra).unwrap();
    let old = Damage::new((1, 2).into(), (8, 6).into());
    let source: Vec<_> = (1_u8..=192).collect();
    for next in [
        Damage::new((2, 3).into(), (5, 3).into()),
        Damage::new((0, 4).into(), (7, 5).into()),
        Damage::new((3, 0).into(), (8, 8).into()),
        Damage::new((9, 1).into(), (1, 1).into()),
        old,
    ] {
        image.memory.fill(0);
        write_region(&mut image, old, &source, false, Some(next)).unwrap();
        for row in 0_i32..9 {
            for column in 0_i32..11 {
                let point = (column, row);
                let offset = (row * 11 + column).cast_unsigned() as usize * 4;
                if old.contains(point) && !next.contains(point) {
                    let index = ((row - 2) * 8 + column - 1).cast_unsigned() as usize * 4;
                    assert_eq!(image.memory[offset..offset + 4], source[index..index + 4]);
                } else {
                    assert_eq!(image.memory[offset..offset + 4], [0; 4]);
                }
            }
        }
    }
}

#[test]
fn malformed_readbacks_cannot_escape_the_sealed_destination() {
    let size = Dimensions::new(3, 4).unwrap();
    let mut image = Pixels::allocate(size, PixelOrder::Bgra).unwrap();
    let region = Damage::new((2, 3).into(), (1, 1).into());
    assert!(write_region(&mut image, region, &[1, 2, 3], true, None).is_err());
    let outside = Damage::new((2, 3).into(), (2, 1).into());
    assert!(write_region(&mut image, outside, &[0; 8], false, None).is_err());
    write_region(&mut image, region, &[1, 2, 3, 4], true, None).unwrap();
    assert_eq!(&image.memory[44..], &[3, 2, 1, 4]);
}
