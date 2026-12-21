//! Synthetic producer for the isolated GPU integration test. No WGC session.
use godot::prelude::*;
use std::time::Instant;
use windows::{
    Win32::{
        Foundation::{HMODULE, RECT},
        Graphics::{
            Direct3D::{D3D_DRIVER_TYPE_UNKNOWN, D3D_FEATURE_LEVEL_11_0},
            Direct3D11::*,
            Dxgi::{Common::*, *},
        },
    },
    core::Interface,
};

#[path = "../../../platform/bridge/src/desktop/gpu.rs"]
mod gpu;

struct Lab;

// SAFETY: the probe and all Godot calls run on the main thread.
#[gdextension]
unsafe impl ExtensionLibrary for Lab {}

#[derive(GodotClass)]
#[class(base=RefCounted,init)]
struct GpuProbe {
    base: Base<RefCounted>,
    feeds: [gpu::Surface; 10],
    index: usize,
    fake: Option<Bars>,
}

struct Bars {
    device: ID3D11Device,
    context: ID3D11DeviceContext,
    canvas: ID3D11DeviceContext1,
    src: ID3D11Texture2D,
    view: ID3D11RenderTargetView,
}

impl Bars {
    fn new(copy_only: bool) -> Result<Self, String> {
        let luid = gpu::adapter_luid()?;
        // SAFETY: use the rendering adapter. The source texture covers every
        // synthetic test case with a margin around the expected client area.
        unsafe {
            let factory: IDXGIFactory4 = CreateDXGIFactory1().unwrap();
            let adapter: IDXGIAdapter = factory.EnumAdapterByLuid(luid).unwrap();
            let (mut device, mut context) = (None, None);
            D3D11CreateDevice(
                &adapter,
                D3D_DRIVER_TYPE_UNKNOWN,
                HMODULE::default(),
                D3D11_CREATE_DEVICE_BGRA_SUPPORT,
                Some(&[D3D_FEATURE_LEVEL_11_0]),
                D3D11_SDK_VERSION,
                Some(&mut device),
                None,
                Some(&mut context),
            )
            .unwrap();
            let device = device.unwrap();
            let context = context.unwrap();
            let canvas = context.cast().unwrap();
            let mut src = None;
            device
                .CreateTexture2D(
                    &D3D11_TEXTURE2D_DESC {
                        Width: 3904,
                        Height: 2224,
                        MipLevels: 1,
                        ArraySize: 1,
                        Format: DXGI_FORMAT_B8G8R8A8_UNORM,
                        SampleDesc: DXGI_SAMPLE_DESC {
                            Count: 1,
                            Quality: 0,
                        },
                        BindFlags: if copy_only {
                            D3D11_BIND_RENDER_TARGET.0
                        } else {
                            (D3D11_BIND_RENDER_TARGET | D3D11_BIND_SHADER_RESOURCE).0
                        } as u32,
                        ..Default::default()
                    },
                    None,
                    Some(&mut src),
                )
                .unwrap();
            let src = src.unwrap();
            let mut view = None;
            device
                .CreateRenderTargetView(&src, None, Some(&mut view))
                .unwrap();
            let view = view.unwrap();
            context.ClearRenderTargetView(&view, &[1., 0., 1., 1.]);
            Ok(Self {
                device,
                context,
                canvas,
                src,
                view,
            })
        }
    }

    fn paint(&self, size: Vector2i, offset: usize) -> D3D11_BOX {
        let (x, y) = (31 + (offset % 4) as i32, 29 + (offset % 4) as i32);
        let colors = [
            [1., 0., 0., 1.],
            [0., 1., 0., 1.],
            [0., 0., 1., 1.],
            [0.5, 0.25, 0.75, 1.],
        ];
        for i in 0..4 {
            let rect = RECT {
                left: x + i * size.x / 4,
                right: x + (i + 1) * size.x / 4,
                top: y,
                bottom: y + size.y,
            };
            // SAFETY: each color bar is a subrectangle of this render target.
            unsafe {
                self.canvas.ClearView(
                    &self.view,
                    &colors[(i as usize + offset) % 4],
                    Some(&[rect]),
                )
            };
        }
        D3D11_BOX {
            left: x as u32,
            top: y as u32,
            right: (x + size.x) as u32,
            bottom: (y + size.y) as u32,
            front: 0,
            back: 1,
        }
    }
}

#[godot_api]
impl GpuProbe {
    #[func]
    fn select(&mut self, index: u32) {
        self.index = index as usize;
    }

    #[func]
    fn produce(&mut self, size: Vector2i, offset: u32, copy_only: bool) -> i64 {
        if !(1..=3840).contains(&size.x) || !(1..=2160).contains(&size.y) {
            return -2;
        }
        if self.fake.is_none() {
            match Bars::new(copy_only) {
                Ok(bars) => self.fake = Some(bars),
                Err(e) => {
                    godot_print!("GPU unavailable: {e}");
                    return -2;
                }
            }
        }
        let bars = self.fake.as_ref().unwrap();
        let region = bars.paint(size, offset as usize);
        let t = Instant::now();
        match self.feeds[self.index].present(&bars.device, &bars.context, &bars.src, region) {
            Ok(true) => t.elapsed().as_nanos() as i64,
            Ok(false) => -1,
            Err(e) => {
                godot_error!("{e}");
                -2
            }
        }
    }

    #[func]
    fn texture(&self) -> Variant {
        self.feeds[self.index].texture()
    }

    #[func]
    fn skipped(&self) -> i64 {
        self.feeds[self.index].dropped() as i64
    }

    #[func]
    fn close(&mut self) {
        self.feeds = Default::default();
        self.index = 0;
        self.fake = None;
    }
}
