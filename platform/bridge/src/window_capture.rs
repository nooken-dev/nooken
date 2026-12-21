//! Windows Graphics Capture, shared by the 2D desk and spatial monitors.
//! A device is shared across monitors. Each selected HWND gets its own
//! capture item, bounded frame pool and independent lifetime.
//! Keep the OS capture indicator. Never fall back to a desktop or monitor.
//! The desktop can consume the D3D11 surface directly. The compatible
//! fallback stages only the client rectangle, never a whole desktop.
use std::rc::Rc;
use windows::{
    Graphics::{
        Capture::{
            Direct3D11CaptureFrame, Direct3D11CaptureFramePool, GraphicsCaptureItem,
            GraphicsCaptureSession,
        },
        DirectX::{Direct3D11::IDirect3DDevice, DirectXPixelFormat},
        SizeInt32,
    },
    Win32::{
        Foundation::{
            E_FAIL, E_INVALIDARG, E_OUTOFMEMORY, HWND, LUID, POINT, RECT, RPC_E_CHANGED_MODE,
        },
        Graphics::{
            Direct3D::{D3D_DRIVER_TYPE_HARDWARE, D3D_DRIVER_TYPE_UNKNOWN},
            Direct3D11::{
                D3D11_BOX, D3D11_CPU_ACCESS_READ, D3D11_CREATE_DEVICE_BGRA_SUPPORT,
                D3D11_MAP_FLAG_DO_NOT_WAIT, D3D11_MAP_READ, D3D11_MAPPED_SUBRESOURCE,
                D3D11_SDK_VERSION, D3D11_TEXTURE2D_DESC, D3D11_USAGE_STAGING, D3D11CreateDevice,
                ID3D11Device, ID3D11DeviceContext, ID3D11Multithread, ID3D11Texture2D,
            },
            Dwm::{DWMWA_EXTENDED_FRAME_BOUNDS, DwmGetWindowAttribute},
            Dxgi::{
                Common::{DXGI_FORMAT_B8G8R8A8_UNORM, DXGI_SAMPLE_DESC},
                CreateDXGIFactory1, DXGI_ERROR_WAS_STILL_DRAWING, IDXGIAdapter, IDXGIDevice,
                IDXGIFactory1,
            },
            Gdi::ClientToScreen,
        },
        System::WinRT::{
            Direct3D11::{CreateDirect3D11DeviceFromDXGIDevice, IDirect3DDxgiInterfaceAccess},
            Graphics::Capture::IGraphicsCaptureItemInterop,
            RO_INIT_MULTITHREADED, RO_INIT_SINGLETHREADED, RoInitialize, RoUninitialize,
        },
        UI::WindowsAndMessaging::{GetClientRect, GetWindowRect},
    },
    core::{Error, Interface, Result as WinResult, factory},
};

const FORMAT: DirectXPixelFormat = DirectXPixelFormat::B8G8R8A8UIntNormalized;
const BUFFERS: i32 = 2;

pub(crate) struct Frame {
    pub(crate) width: i32,
    pub(crate) height: i32,
    pub(crate) bgra: Vec<u8>,
    pub(crate) qpc: i64,
}

// Balance even a successful S_FALSE initialization. Do not change the
// apartment already chosen by Godot or WebView2. HWND keeps Surface !Send.
struct Apartment;
impl Apartment {
    fn open() -> WinResult<Self> {
        // SAFETY: use the caller's current apartment and balance on this thread.
        unsafe {
            match RoInitialize(RO_INIT_SINGLETHREADED) {
                Err(e) if e.code() == RPC_E_CHANGED_MODE => RoInitialize(RO_INIT_MULTITHREADED)?,
                other => other?,
            }
        }
        Ok(Self)
    }
}
impl Drop for Apartment {
    fn drop(&mut self) {
        // SAFETY: one matching successful call in open().
        unsafe { RoUninitialize() }
    }
}

pub(crate) struct Device {
    pub(crate) gpu: ID3D11Device,
    pub(crate) context: ID3D11DeviceContext,
    dx: IDirect3DDevice,
    _apartment: Apartment, // Last: COM references must drop first.
}
impl Device {
    pub(crate) fn new(luid: Option<LUID>) -> Result<Rc<Self>, String> {
        Self::open(luid).map(Rc::new).map_err(unavailable)
    }
    fn open(luid: Option<LUID>) -> WinResult<Self> {
        let apartment = Apartment::open()?;
        if !GraphicsCaptureSession::IsSupported()? {
            return Err(E_FAIL.into());
        }
        let mut device = None;
        // SAFETY: select the rendering adapter by exact locally unique ID
        // when sharing resources. Never import a handle on another adapter.
        let (gpu, context, dx) = unsafe {
            let mut adapter: Option<IDXGIAdapter> = None;
            if let Some(id) = luid {
                let factory: IDXGIFactory1 = CreateDXGIFactory1()?;
                for index in 0..32 {
                    let next = factory.EnumAdapters1(index)?;
                    if next.GetDesc1()?.AdapterLuid == id {
                        adapter = Some(next.cast()?);
                        break;
                    }
                }
                if adapter.is_none() {
                    return Err(E_FAIL.into());
                }
            }
            D3D11CreateDevice(
                adapter.as_ref(),
                if adapter.is_some() {
                    D3D_DRIVER_TYPE_UNKNOWN
                } else {
                    D3D_DRIVER_TYPE_HARDWARE
                },
                Default::default(),
                D3D11_CREATE_DEVICE_BGRA_SUPPORT,
                None,
                D3D11_SDK_VERSION,
                Some(&mut device),
                None,
                None,
            )?;
            let gpu = device.ok_or(E_FAIL)?;
            let dx = CreateDirect3D11DeviceFromDXGIDevice(&gpu.cast::<IDXGIDevice>()?)?;
            let context = gpu.GetImmediateContext()?;
            let _ = context
                .cast::<ID3D11Multithread>()?
                .SetMultithreadProtected(true);
            (gpu, context, dx.cast::<IDirect3DDevice>()?)
        };
        Ok(Self {
            gpu,
            context,
            dx,
            _apartment: apartment,
        })
    }
}
impl Drop for Device {
    fn drop(&mut self) {
        let _ = self.dx.Close();
    }
}

/// Holding the WinRT frame prevents buffer reuse until the consumer has
/// enqueued its GPU copy. No COM object or native pointer crosses into script.
pub(crate) struct Captured {
    pub(crate) texture: ID3D11Texture2D,
    pub(crate) region: D3D11_BOX,
    pub(crate) qpc: i64,
    _keep_alive: Direct3D11CaptureFrame,
}

pub(crate) struct Surface {
    hwnd: HWND,
    item: GraphicsCaptureItem,
    session: GraphicsCaptureSession,
    pool: Direct3D11CaptureFramePool,
    size: SizeInt32,
    readback: Option<Readback>,
    pub(crate) received: u64,
    pub(crate) dropped: u64,
    pub(crate) device: Rc<Device>,
}

fn unavailable(e: Error) -> String {
    // Only report the OS status code, never window, device or document details.
    format!(
        "Windows couldn’t display this app in the game (0x{:08X}).",
        e.code().0
    )
}

impl Surface {
    pub(crate) fn new(hwnd: HWND) -> Result<Self, String> {
        Self::with_device(hwnd, Device::new(None)?)
    }

    pub(crate) fn with_device(hwnd: HWND, device: Rc<Device>) -> Result<Self, String> {
        Self::open(hwnd, device).map_err(unavailable)
    }

    fn open(hwnd: HWND, device: Rc<Device>) -> WinResult<Self> {
        if hwnd.0.is_null() {
            return Err(E_INVALIDARG.into());
        }
        let interop = factory::<GraphicsCaptureItem, IGraphicsCaptureItemInterop>()?;
        // SAFETY: creation follows an explicit validated selection. The item
        // is bound to this window even if its HWND is later recycled.
        let item: GraphicsCaptureItem = unsafe { interop.CreateForWindow(hwnd)? };
        let size = item.Size()?;
        check_size(size)?;
        let pool =
            Direct3D11CaptureFramePool::CreateFreeThreaded(&device.dx, FORMAT, BUFFERS, size)?;
        let session = pool.CreateCaptureSession(&item)?;
        let surface = Self {
            hwnd,
            item,
            session,
            pool,
            size,
            readback: None,
            received: 0,
            dropped: 0,
            device,
        };
        surface.start()?;
        Ok(surface)
    }
    fn start(&self) -> WinResult<()> {
        self.session.SetIsCursorCaptureEnabled(false)?;
        // Older Windows builds capture only the chosen window by default.
        let _ = self.session.SetIncludeSecondaryWindows(false);
        // Avoid quantizing a 60 Hz source down to every third refresh on a
        // 160 Hz display. Older systems use their native WGC scheduling.
        let _ = self
            .session
            .SetMinUpdateInterval(windows::Foundation::TimeSpan { Duration: 10_000 });
        self.session.StartCapture()
    }

    // Recreate alone may consume the only presentation of a static page
    // at its new size. Bind a new session to the *same* authorized item,
    // reusing our existing device, to request a fresh complete first frame.
    fn refit(&mut self, size: SizeInt32) -> WinResult<()> {
        check_size(size)?;
        self.readback = None;
        self.session.Close()?;
        self.pool.Close()?;
        self.pool =
            Direct3D11CaptureFramePool::CreateFreeThreaded(&self.device.dx, FORMAT, BUFFERS, size)?;
        self.session = self.pool.CreateCaptureSession(&self.item)?;
        self.size = size;
        self.start()
    }

    pub(crate) fn refresh(&mut self) -> Result<(), String> {
        self.item
            .Size()
            .and_then(|size| self.refit(size))
            .map_err(unavailable)
    }

    pub(crate) fn poll(&mut self) -> Result<Option<Frame>, String> {
        // Collect an outstanding copy even if the application stopped drawing.
        let mut ready = None;
        if let Some(readback) = &mut self.readback
            && readback.pending
        {
            ready = readback
                .try_read(&self.device.context)
                .map_err(unavailable)?;
            if ready.is_none() {
                return Ok(None);
            }
        }
        if let Some(frame) = self.receive()? {
            let (w, h) = (
                frame.region.right - frame.region.left,
                frame.region.bottom - frame.region.top,
            );
            if ready
                .as_ref()
                .is_some_and(|old| (old.width, old.height) != (w as i32, h as i32))
            {
                ready = None;
                self.dropped += 1;
            }
            self.stage(&frame)?;
        }
        Ok(ready)
    }

    pub(crate) fn stage(&mut self, frame: &Captured) -> Result<(), String> {
        let region = frame.region;
        let (width, height) = (region.right - region.left, region.bottom - region.top);
        if self
            .readback
            .as_ref()
            .is_none_or(|r| (r.width, r.height) != (width, height))
        {
            self.readback =
                Some(Readback::new(&self.device.gpu, width, height).map_err(unavailable)?);
        }
        let readback = self.readback.as_mut().expect("staging surface");
        readback.submit(&self.device.context, frame);
        Ok(())
    }

    pub(crate) fn receive(&mut self) -> Result<Option<Captured>, String> {
        self.next().map_err(unavailable)
    }

    fn next(&mut self) -> WinResult<Option<Captured>> {
        let mut frame = None;
        for _ in 0..BUFFERS {
            match self.pool.TryGetNextFrame() {
                Ok(next) => {
                    self.received += 1;
                    if frame.replace(next).is_some() {
                        self.dropped += 1;
                    }
                }
                // windows-rs translates a successful null result to Error::empty.
                Err(e) if e.code().is_ok() => break,
                Err(e) => return Err(e),
            }
        }
        let Some(frame) = frame else { return Ok(None) };
        let size = frame.ContentSize()?;
        if size.Width <= 0 || size.Height <= 0 {
            self.dropped += 1;
            return Ok(None);
        }
        if size != self.size {
            check_size(size)?;
            drop(frame);
            self.dropped += 1;
            self.refit(size)?;
            return Ok(None);
        }
        let Some(region) = client_region(self.hwnd, size) else {
            self.dropped += 1;
            return Ok(None);
        };
        let qpc = frame.SystemRelativeTime()?.Duration;
        let access = frame.Surface()?.cast::<IDirect3DDxgiInterfaceAccess>()?;
        let mut desc = D3D11_TEXTURE2D_DESC::default();
        // SAFETY: the WinRT frame owns the surface. Check bounds and format
        // before either renderer submits work to the D3D11 immediate context.
        let texture = unsafe {
            let src: ID3D11Texture2D = access.GetInterface()?;
            src.GetDesc(&mut desc);
            if desc.Width < region.right
                || desc.Height < region.bottom
                || desc.Format != DXGI_FORMAT_B8G8R8A8_UNORM
                || desc.SampleDesc.Count != 1
            {
                return Err(E_INVALIDARG.into());
            }
            src
        };
        Ok(Some(Captured {
            texture,
            region,
            qpc,
            _keep_alive: frame,
        }))
    }
}

impl Drop for Surface {
    fn drop(&mut self) {
        let _ = self.session.Close();
        let _ = self.pool.Close();
    }
}

fn check_size(size: SizeInt32) -> WinResult<()> {
    // Bound driver allocations before creating a pool, including during
    // resize. Allow ultrawide spans and an 8K display plus its frame.
    if !(1..=16384).contains(&size.Width)
        || !(1..=16384).contains(&size.Height)
        || i64::from(size.Width) * i64::from(size.Height) > 8192 * 4320
    {
        Err(E_INVALIDARG.into())
    } else {
        Ok(())
    }
}

// WGC usually reports DWM's visible frame. Other window styles expose the
// full Win32 frame or client directly. Match by size before applying insets
// so a move or resize racing the compositor cannot shift the click target.
fn client_region(hwnd: HWND, size: SizeInt32) -> Option<D3D11_BOX> {
    let mut client = RECT::default();
    let mut origin = POINT::default();
    let mut outer = RECT::default();
    let mut visible = RECT::default();
    // SAFETY: all outputs are initialized, writable and live for these calls.
    unsafe {
        GetClientRect(hwnd, &mut client).ok()?;
        if !ClientToScreen(hwnd, &mut origin).as_bool() {
            return None;
        }
        client = RECT {
            left: origin.x,
            top: origin.y,
            right: origin.x.checked_add(client.right)?,
            bottom: origin.y.checked_add(client.bottom)?,
        };
        if let Some(region) = crop(size, client, client) {
            return Some(region);
        }
        if DwmGetWindowAttribute(
            hwnd,
            DWMWA_EXTENDED_FRAME_BOUNDS,
            (&mut visible as *mut RECT).cast(),
            size_of::<RECT>() as u32,
        )
        .is_ok()
            && let Some(region) = crop(size, client, visible)
        {
            return Some(region);
        }
        GetWindowRect(hwnd, &mut outer).ok()?;
    }
    crop(size, client, outer)
}

fn crop(size: SizeInt32, client: RECT, frame: RECT) -> Option<D3D11_BOX> {
    if frame.right.checked_sub(frame.left)? != size.Width
        || frame.bottom.checked_sub(frame.top)? != size.Height
        || client.left < frame.left
        || client.top < frame.top
        || client.right > frame.right
        || client.bottom > frame.bottom
        || client.right <= client.left
        || client.bottom <= client.top
    {
        return None;
    }
    Some(D3D11_BOX {
        left: (client.left - frame.left) as u32,
        top: (client.top - frame.top) as u32,
        right: (client.right - frame.left) as u32,
        bottom: (client.bottom - frame.top) as u32,
        front: 0,
        back: 1,
    })
}

struct Readback {
    texture: ID3D11Texture2D,
    width: u32,
    height: u32,
    pending: bool,
    qpc: i64,
}

impl Readback {
    fn new(gpu: &ID3D11Device, width: u32, height: u32) -> WinResult<Self> {
        let desc = D3D11_TEXTURE2D_DESC {
            Width: width,
            Height: height,
            ArraySize: 1,
            MipLevels: 1,
            Format: DXGI_FORMAT_B8G8R8A8_UNORM,
            SampleDesc: DXGI_SAMPLE_DESC {
                Count: 1,
                Quality: 0,
            },
            Usage: D3D11_USAGE_STAGING,
            CPUAccessFlags: D3D11_CPU_ACCESS_READ.0 as u32,
            ..Default::default()
        };
        let mut texture = None;
        // SAFETY: allocate a CPU-readable single subresource, initialized by submit().
        unsafe { gpu.CreateTexture2D(&desc, None, Some(&mut texture))? };
        Ok(Self {
            texture: texture.ok_or(E_FAIL)?,
            width,
            height,
            pending: false,
            qpc: 0,
        })
    }

    fn submit(&mut self, context: &ID3D11DeviceContext, frame: &Captured) {
        // SAFETY: the captured region has been validated and its dimensions
        // match our staging resource. No swapchain Present submits this work.
        unsafe {
            context.CopySubresourceRegion(
                &self.texture,
                0,
                0,
                0,
                0,
                &frame.texture,
                0,
                Some(&frame.region),
            );
            context.Flush();
        }
        self.pending = true;
        self.qpc = frame.qpc;
    }

    fn try_read(&mut self, context: &ID3D11DeviceContext) -> WinResult<Option<Frame>> {
        debug_assert!(self.pending);
        let mut mapped = D3D11_MAPPED_SUBRESOURCE::default();
        // SAFETY: only this immediate context uses the staging texture.
        // Each successful Map is paired with Unmap even on allocation failure.
        unsafe {
            match context.Map(
                &self.texture,
                0,
                D3D11_MAP_READ,
                D3D11_MAP_FLAG_DO_NOT_WAIT.0 as u32,
                Some(&mut mapped),
            ) {
                Err(e) if e.code() == DXGI_ERROR_WAS_STILL_DRAWING => return Ok(None),
                other => other?,
            }
            let pixels = packed_pixels(&mapped, self.width, self.height);
            context.Unmap(&self.texture, 0);
            self.pending = false;
            Ok(Some(Frame {
                width: self.width as i32,
                height: self.height as i32,
                bgra: pixels?,
                qpc: self.qpc,
            }))
        }
    }
}

// SAFETY: the caller must hold a successful READ map of this exact single-
// sample BGRA texture until the copy finishes. Row padding is never read.
unsafe fn packed_pixels(
    mapped: &D3D11_MAPPED_SUBRESOURCE,
    width: u32,
    height: u32,
) -> WinResult<Vec<u8>> {
    let stride = (width as usize).checked_mul(4).ok_or(E_INVALIDARG)?;
    let pitch = mapped.RowPitch as usize;
    let rows = height as usize;
    if mapped.pData.is_null()
        || pitch < stride
        || stride == 0
        || rows == 0
        || pitch
            .checked_mul(rows)
            .is_none_or(|n| n > isize::MAX as usize)
    {
        return Err(E_INVALIDARG.into());
    }
    let len = stride * rows;
    let mut pixels = Vec::<u8>::new();
    pixels.try_reserve_exact(len).map_err(|_| E_OUTOFMEMORY)?;
    let from = mapped.pData.cast::<u8>();
    let to = pixels.as_mut_ptr();
    // SAFETY: the driver map and fresh allocation are disjoint. Initialize
    // every output byte exactly once before setting the vector length.
    unsafe {
        if pitch == stride {
            std::ptr::copy_nonoverlapping(from, to, len);
        } else {
            for y in 0..rows {
                std::ptr::copy_nonoverlapping(from.add(y * pitch), to.add(y * stride), stride);
            }
        }
        pixels.set_len(len);
    }
    Ok(pixels)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn size(width: i32, height: i32) -> SizeInt32 {
        SizeInt32 {
            Width: width,
            Height: height,
        }
    }
    fn rect(left: i32, top: i32, right: i32, bottom: i32) -> RECT {
        RECT {
            left,
            top,
            right,
            bottom,
        }
    }

    #[test]
    fn crop_matches_visible_or_raw_frame_on_another_display() {
        // Client-drawn tabs reach the top edge. The invisible system resize
        // border is seven pixels wider than the visible DWM border.
        let outer = rect(-1872, -40, -172, 860);
        let visible = rect(-1865, -40, -179, 853);
        let client = rect(-1864, -40, -180, 852);
        for (bounds, image, x) in [
            (outer, size(1700, 900), 8),
            (visible, size(1686, 893), 1),
            (client, size(1684, 892), 0),
        ] {
            let region = crop(image, client, bounds).unwrap();
            assert_eq!((region.left, region.top, region.front), (x, 0, 0));
            assert_eq!(
                (region.right, region.bottom, region.back),
                (x + 1684, 892, 1)
            );
        }
    }

    #[test]
    fn excludes_a_system_title_bar_and_rejects_inconsistent_geometry() {
        let bounds = rect(214, 86, 1214, 786);
        let image = size(1000, 700);
        let client = rect(222, 117, 1206, 778);
        let region = crop(image, client, bounds).unwrap();
        assert_eq!(
            (region.left, region.top, region.right, region.bottom),
            (8, 31, 992, 692)
        );
        assert!(crop(size(999, 700), client, bounds).is_none());
        assert!(crop(image, rect(0, 117, 1206, 778), bounds).is_none());
        assert!(crop(image, rect(222, 117, 1206, 787), bounds).is_none());
        assert!(crop(image, rect(222, 117, 222, 778), bounds).is_none());
    }

    #[test]
    fn rejects_invalid_and_oversize_pool_sizes() {
        for (w, h) in [(1920, 1080), (7696, 4336), (10240, 1440)] {
            check_size(size(w, h)).unwrap();
        }
        for (w, h) in [(0, 100), (600, -1), (i32::MAX, 1), (16384, 16384)] {
            assert!(check_size(size(w, h)).is_err());
        }
    }

    #[test]
    fn tightly_packs_odd_width_bgra_rows_without_copying_padding() {
        let row = [9, 51, 220, 255, 254, 11, 21, 245, 8, 9, 10, 255];
        let mut expected = row.to_vec();
        expected.extend(row.map(|v| !v));
        for pitch in [row.len(), 16, 256] {
            let mut bytes = vec![0xA4; pitch + row.len()];
            bytes[..row.len()].copy_from_slice(&row);
            bytes[pitch..].copy_from_slice(&expected[row.len()..]);
            let map = D3D11_MAPPED_SUBRESOURCE {
                pData: bytes.as_mut_ptr().cast(),
                RowPitch: pitch as u32,
                ..Default::default()
            };
            // SAFETY: two initialized three-pixel rows, deliberately no
            // trailing padding on the second row.
            assert_eq!(unsafe { packed_pixels(&map, 3, 2) }.unwrap(), expected);
        }
    }
}
