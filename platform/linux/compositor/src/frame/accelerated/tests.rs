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
            frames.acquire(&mut renderer).unwrap();
            let published = frames.current().unwrap().serial;
            frames.acquire(&mut renderer).unwrap();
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

#[test]
fn malformed_readbacks_cannot_escape_the_sealed_destination() {
    let size = Dimensions::new(3, 4).unwrap();
    let mut image = Pixels::allocate(size, PixelOrder::Bgra).unwrap();
    let region = Damage::new((2, 3).into(), (1, 1).into());
    assert!(write_region(&mut image, region, &[1, 2, 3], true).is_err());
    let outside = Damage::new((2, 3).into(), (2, 1).into());
    assert!(write_region(&mut image, outside, &[0; 8], false).is_err());
    write_region(&mut image, region, &[1, 2, 3, 4], true).unwrap();
    assert_eq!(&image.memory[44..], &[3, 2, 1, 4]);
}
