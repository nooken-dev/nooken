//! BGRA8 WGC -> D3D11 crop + color conversion -> shared RGBA8 -> Godot.
//!
//! Runs on Godot's main/render thread. The rendering device owns the output,
//! so it can make both linear and sRGB views and track all resource barriers.
//! Only the intermediate images are external. No Image, pixel mapping, CPU
//! fence wait, or scripting-language frame buffer is involved.
#[path = "gpu/color.rs"]
mod color;

use godot::{
    classes::{ClassDb, Engine, RenderingServer},
    prelude::*,
};
use windows::{
    Win32::{
        Foundation::{CloseHandle, GENERIC_ALL, LUID},
        Graphics::{
            Direct3D11::{
                D3D11_BIND_SHADER_RESOURCE, D3D11_BOX, D3D11_TEXTURE2D_DESC, ID3D11Device,
                ID3D11Device5, ID3D11DeviceContext, ID3D11DeviceContext4, ID3D11Fence,
                ID3D11Texture2D, ID3D11UnorderedAccessView,
            },
            Direct3D12::*,
            Dxgi::{
                Common::{
                    DXGI_FORMAT_B8G8R8A8_UNORM, DXGI_FORMAT_R8G8B8A8_UNORM, DXGI_SAMPLE_DESC,
                },
                IDXGIDevice,
            },
        },
    },
    core::{GUID, Interface, PCWSTR},
};

type Result<T> = std::result::Result<T, String>;

fn dx(e: windows::core::Error) -> String {
    format!("Desktop GPU transfer: {e}")
}

// The small godot-rust feature set omits RenderingDevice and Texture2DRD.
// Resolve their public API through ClassDB, including the enum constants.
fn constant(name: &str) -> i64 {
    ClassDb::singleton().class_get_integer_constant("RenderingDevice", name)
}

fn driver(rd: &Variant, name: &str, rid: Rid) -> Result<*mut std::ffi::c_void> {
    let address = rd
        .call(
            "get_driver_resource",
            &[
                constant(name).to_variant(),
                rid.to_variant(),
                0.to_variant(),
            ],
        )
        .to::<i64>();
    if address == 0 {
        return Err(format!("Godot did not expose {name}"));
    }
    Ok(address as *mut _)
}

fn renderer() -> Result<(Variant, ID3D12Device)> {
    let mut rs = RenderingServer::singleton();
    if rs.get_current_rendering_driver_name() != "d3d12" {
        return Err("GPU desktop requires the D3D12 rendering driver".into());
    }
    if !rs.is_on_render_thread() {
        return Err("GPU desktop requires the default Godot render thread mode".into());
    }
    let rd = rs.call("get_rendering_device", &[]);
    if rd.is_nil() {
        return Err("Godot has no RenderingDevice".into());
    }
    let raw = driver(&rd, "DRIVER_RESOURCE_LOGICAL_DEVICE", Rid::Invalid)?;
    // SAFETY: the checked D3D12 driver returns a borrowed ID3D12Device*.
    // Clone the reference before leaving the render thread call.
    let device = unsafe { ID3D12Device::from_raw_borrowed(&raw) }
        .cloned()
        .ok_or("Missing D3D12 device")?;

    // In Godot 4.8 only the enhanced barrier path skips layout changes for
    // simultaneous-access resources. The legacy path assumes an external
    // texture initially in RENDER_TARGET, which a shared copy source isn't.
    let mut options = D3D12_FEATURE_DATA_D3D12_OPTIONS12::default();
    // SAFETY: the buffer matches the queried option and survives the call.
    unsafe {
        device
            .CheckFeatureSupport(
                D3D12_FEATURE_D3D12_OPTIONS12,
                (&raw mut options).cast(),
                size_of_val(&options) as u32,
            )
            .map_err(dx)?;
    }
    if !options.EnhancedBarriersSupported.as_bool() {
        return Err("GPU desktop requires D3D12 enhanced barriers".into());
    }
    Ok((rd, device))
}

/// Select this adapter for the WGC D3D11 device, including on hybrid systems.
pub(super) fn adapter_luid() -> Result<LUID> {
    // SAFETY: renderer() returns a live native D3D12 device.
    Ok(unsafe { renderer()?.1.GetAdapterLuid() })
}

#[derive(Default)]
pub(super) struct Surface {
    live: Option<Live>,
    dropped: u64,
}

impl Surface {
    pub(super) fn texture(&self) -> Variant {
        self.live
            .as_ref()
            .map_or_else(Variant::nil, |l| l.texture.clone())
    }

    pub(super) fn dropped(&self) -> u64 {
        self.dropped
    }

    /// Returns false if both slots are in flight or another frame was
    /// submitted before Godot drew the last one. The caller can release the
    /// capture frame as soon as this returns.
    pub(super) fn present(
        &mut self,
        device: &ID3D11Device,
        context: &ID3D11DeviceContext,
        src: &ID3D11Texture2D,
        region: D3D11_BOX,
    ) -> Result<bool> {
        let mut desc = D3D11_TEXTURE2D_DESC::default();
        // SAFETY: src is a live WGC frame and the output descriptor is local.
        unsafe { src.GetDesc(&mut desc) };
        let size = crop_size(&desc, region)?;
        let can_sample = desc.BindFlags & D3D11_BIND_SHADER_RESOURCE.0 as u32 != 0;
        // SAFETY: both frame and texture are alive. CopySubresourceRegion
        // cannot be used between different D3D11 devices.
        if unsafe { src.GetDevice() }.map_err(dx)? != *device {
            return Err("Capture texture and D3D11 context differ".into());
        }
        if self
            .live
            .as_ref()
            .is_none_or(|l| l.size != size || l.device != *device)
        {
            let mut next = Live::new(device, context, size)?;
            next.copy(src, region, can_sample)?;
            self.live = Some(next);
            return Ok(true);
        }
        let live = self.live.as_mut().unwrap();
        let copied = live.copy(src, region, can_sample)?;
        if !copied {
            self.dropped += 1;
        }
        Ok(copied)
    }
}

fn crop_size(desc: &D3D11_TEXTURE2D_DESC, region: D3D11_BOX) -> Result<(u32, u32)> {
    if desc.Format != DXGI_FORMAT_B8G8R8A8_UNORM
        || desc.SampleDesc.Count != 1
        || desc.ArraySize != 1
    {
        return Err("Expected single-sample BGRA8 capture".into());
    }
    if region.front != 0
        || region.back != 1
        || region.left >= region.right
        || region.top >= region.bottom
        || region.right > desc.Width
        || region.bottom > desc.Height
    {
        return Err("Desktop crop outside the captured texture".into());
    }
    Ok((region.right - region.left, region.bottom - region.top))
}

struct Slot {
    write: ID3D11UnorderedAccessView,
    read: Rid,
    until: u64,
}

struct Live {
    device: ID3D11Device,
    context: ID3D11DeviceContext4,
    convert: color::Convert,
    queue: ID3D12CommandQueue,
    signal: ID3D11Fence,
    ready: ID3D12Fence,
    consumed: ID3D12Fence,
    size: (u32, u32),
    rd: Variant,
    texture: Variant,
    dst: Rid,
    slots: Vec<Slot>,
    serial: u64,
    last_draw: Option<i32>,
}

impl Live {
    fn new(device: &ID3D11Device, context: &ID3D11DeviceContext, size: (u32, u32)) -> Result<Self> {
        let (rd, d12) = renderer()?;
        let device5: ID3D11Device5 = device.cast().map_err(dx)?;
        let immediate = context.cast::<ID3D11DeviceContext4>().map_err(dx)?;
        let raw = driver(&rd, "DRIVER_RESOURCE_COMMAND_QUEUE", Rid::Invalid)?;
        // SAFETY: Godot's main D3D12 graphics queue is borrowed, as above.
        let queue = unsafe { ID3D12CommandQueue::from_raw_borrowed(&raw) }
            .cloned()
            .ok_or("Missing D3D12 command queue")?;
        // SAFETY: both devices are live and the opened NT handle is closed
        // on success and error. OpenSharedFence takes its own reference.
        let (signal, ready, consumed) = unsafe {
            if context.GetDevice().map_err(dx)? != *device {
                return Err("Capture device and D3D11 context differ".into());
            }
            let dxgi = device.cast::<IDXGIDevice>().map_err(dx)?;
            if dxgi
                .GetAdapter()
                .and_then(|a| a.GetDesc())
                .map_err(dx)?
                .AdapterLuid
                != d12.GetAdapterLuid()
            {
                return Err("Capture and rendering GPUs differ".into());
            }
            let ready: ID3D12Fence = d12.CreateFence(0, D3D12_FENCE_FLAG_SHARED).map_err(dx)?;
            let consumed = d12.CreateFence(0, D3D12_FENCE_FLAG_NONE).map_err(dx)?;
            let handle = d12
                .CreateSharedHandle(&ready, None, GENERIC_ALL.0, PCWSTR::null())
                .map_err(dx)?;
            let mut signal = None;
            let opened = device5.OpenSharedFence(handle, &mut signal);
            let _ = CloseHandle(handle);
            opened.map_err(dx)?;
            (
                signal.ok_or("Could not share the D3D fence")?,
                ready,
                consumed,
            )
        };

        let convert = color::Convert::new(device)?;
        let dst = output(&rd, size)?;
        let mut live = Self {
            device: device.clone(),
            context: immediate,
            convert,
            queue,
            signal,
            ready,
            consumed,
            size,
            rd,
            texture: Variant::nil(),
            dst,
            slots: Vec::with_capacity(2),
            serial: 0,
            last_draw: None,
        };
        let raw = driver(&live.rd, "DRIVER_RESOURCE_TEXTURE", dst)?;
        // SAFETY: dst owns this ID3D12Resource. Godot defers freeing it
        // until the frame's commands finish. SetPrivateDataInterface holds
        // COM references to the imported resources for precisely that long,
        // even if the monitor closes or resizes in the submission frame.
        let owner = unsafe { ID3D12Resource::from_raw_borrowed(&raw) }
            .ok_or("Missing destination resource")?;
        unsafe {
            owner
                .SetPrivateDataInterface(&READY, &live.ready)
                .map_err(dx)?;
            owner
                .SetPrivateDataInterface(&CONSUMED, &live.consumed)
                .map_err(dx)?;
        }
        for key in SLOTS {
            live.slots
                .push(slot(&live.rd, &d12, &device5, owner, key, size)?);
        }
        live.texture = ClassDb::singleton().instantiate("Texture2DRD");
        live.texture.call("set_texture_rd_rid", &[dst.to_variant()]);
        if live.texture.call("get_texture_rd_rid", &[]).to::<Rid>() != dst {
            return Err("Godot rejected the desktop texture".into());
        }
        Ok(live)
    }

    fn copy(&mut self, src: &ID3D11Texture2D, region: D3D11_BOX, can_sample: bool) -> Result<bool> {
        let drawn = Engine::singleton().get_frames_drawn();
        if self.last_draw == Some(drawn) {
            return Ok(false);
        }
        // SAFETY: on the main/render thread a change in frames_drawn means
        // the preceding draw graph was submitted to this queue. Signal
        // behind it before considering its slot for another D3D11 write.
        let completed = unsafe {
            if self.last_draw.take().is_some() {
                self.queue.Signal(&self.consumed, self.serial).map_err(dx)?;
            }
            self.consumed.GetCompletedValue()
        };
        if completed == u64::MAX {
            return Err("D3D12 device was removed".into());
        }
        let Some(slot) = self.slots.iter_mut().find(|slot| slot.until <= completed) else {
            return Ok(false);
        };
        self.convert.run(
            &self.device,
            &self.context,
            src,
            can_sample,
            region,
            &slot.write,
        )?;
        self.serial += 1;
        // SAFETY: crop_size validated the BGRA subresource. The slot has
        // no pending readers. Flush submits the D3D11 dispatch + signal. Wait
        // is queued on the GPU before Godot submits this frame's RD copy.
        unsafe {
            self.context.Signal(&self.signal, self.serial).map_err(dx)?;
            self.context.Flush();
            self.queue.Wait(&self.ready, self.serial).map_err(dx)?;
        }
        let extent = Vector3::new(self.size.0 as f32, self.size.1 as f32, 1.);
        let error = self
            .rd
            .call(
                "texture_copy",
                &[
                    slot.read.to_variant(),
                    self.dst.to_variant(),
                    Vector3::ZERO.to_variant(),
                    Vector3::ZERO.to_variant(),
                    extent.to_variant(),
                    0.to_variant(),
                    0.to_variant(),
                    0.to_variant(),
                    0.to_variant(),
                ],
            )
            .to::<i64>();
        if error != 0 {
            return Err(format!("Godot desktop texture copy failed ({error})"));
        }
        slot.until = self.serial;
        self.last_draw = Some(drawn);
        Ok(true)
    }
}

impl Drop for Live {
    fn drop(&mut self) {
        if !self.texture.is_nil() {
            self.texture
                .call("set_texture_rd_rid", &[Rid::Invalid.to_variant()]);
        }
        for slot in &self.slots {
            self.rd.call("free_rid", &[slot.read.to_variant()]);
        }
        self.rd.call("free_rid", &[self.dst.to_variant()]);
    }
}

const READY: GUID = GUID::from_u128(0xabd9ee07_0059_4434_a7f8_81b70f2d2820);
const CONSUMED: GUID = GUID::from_u128(0xabd9ee07_0059_4434_a7f8_81b70f2d2821);
const SLOTS: [GUID; 2] = [
    GUID::from_u128(0xabd9ee07_0059_4434_a7f8_81b70f2d2822),
    GUID::from_u128(0xabd9ee07_0059_4434_a7f8_81b70f2d2823),
];

fn output(rd: &Variant, (w, h): (u32, u32)) -> Result<Rid> {
    let format = ClassDb::singleton().instantiate("RDTextureFormat");
    let rgba = constant("DATA_FORMAT_R8G8B8A8_UNORM");
    let srgb = constant("DATA_FORMAT_R8G8B8A8_SRGB");
    let usage = constant("TEXTURE_USAGE_SAMPLING_BIT") | constant("TEXTURE_USAGE_CAN_COPY_TO_BIT");
    format.call("set_width", &[w.to_variant()]);
    format.call("set_height", &[h.to_variant()]);
    format.call("set_format", &[rgba.to_variant()]);
    format.call("set_usage_bits", &[usage.to_variant()]);
    format.call("add_shareable_format", &[rgba.to_variant()]);
    format.call("add_shareable_format", &[srgb.to_variant()]);
    let view = ClassDb::singleton().instantiate("RDTextureView");
    let dst = rd.call("texture_create", &[format, view]).to::<Rid>();
    if dst.is_invalid() {
        return Err("Could not allocate a Godot desktop texture".into());
    }
    Ok(dst)
}

fn slot(
    rd: &Variant,
    d12: &ID3D12Device,
    d11: &ID3D11Device5,
    owner: &ID3D12Resource,
    key: GUID,
    (w, h): (u32, u32),
) -> Result<Slot> {
    let heap = D3D12_HEAP_PROPERTIES {
        Type: D3D12_HEAP_TYPE_DEFAULT,
        CreationNodeMask: 1,
        VisibleNodeMask: 1,
        ..Default::default()
    };
    let desc = D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
        Width: w as u64,
        Height: h,
        DepthOrArraySize: 1,
        MipLevels: 1,
        Format: DXGI_FORMAT_R8G8B8A8_UNORM,
        SampleDesc: DXGI_SAMPLE_DESC {
            Count: 1,
            Quality: 0,
        },
        // OpenSharedResource1 needs render-target capability even though
        // only the UAV is used. The two fences still serialize all accesses.
        Flags: D3D12_RESOURCE_FLAG_ALLOW_SIMULTANEOUS_ACCESS
            | D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS
            | D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET,
        ..Default::default()
    };
    // SAFETY: same adapter, one non-MSAA subresource. Both APIs operate
    // on the same allocation. The temporary NT handle is always closed.
    let (write, native) = unsafe {
        let mut texture: Option<ID3D12Resource> = None;
        d12.CreateCommittedResource(
            &heap,
            D3D12_HEAP_FLAG_SHARED,
            &desc,
            D3D12_RESOURCE_STATE_COMMON,
            None,
            &mut texture,
        )
        .map_err(dx)?;
        let texture = texture.ok_or("Missing D3D12 desktop texture")?;
        let handle = d12
            .CreateSharedHandle(&texture, None, GENERIC_ALL.0, PCWSTR::null())
            .map_err(dx)?;
        let opened = d11.OpenSharedResource1::<ID3D11Texture2D>(handle);
        let _ = CloseHandle(handle);
        owner.SetPrivateDataInterface(&key, &texture).map_err(dx)?;
        let mut view = None;
        d11.CreateUnorderedAccessView(&opened.map_err(dx)?, None, Some(&mut view))
            .map_err(dx)?;
        (view.ok_or("Missing shared UAV")?, texture)
    };
    let read = rd
        .call(
            "texture_create_from_extension",
            &[
                constant("TEXTURE_TYPE_2D").to_variant(),
                constant("DATA_FORMAT_R8G8B8A8_UNORM").to_variant(),
                constant("TEXTURE_SAMPLES_1").to_variant(),
                constant("TEXTURE_USAGE_CAN_COPY_FROM_BIT").to_variant(),
                (native.as_raw() as i64).to_variant(),
                w.to_variant(),
                h.to_variant(),
                1.to_variant(),
                1.to_variant(),
            ],
        )
        .to::<Rid>();
    if read.is_invalid() {
        return Err("Could not import the D3D12 desktop texture".into());
    }
    Ok(Slot {
        write,
        read,
        until: 0,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn crop_is_a_nonempty_single_plane_region() {
        let desc = D3D11_TEXTURE2D_DESC {
            Width: 201,
            Height: 140,
            ArraySize: 1,
            Format: DXGI_FORMAT_B8G8R8A8_UNORM,
            SampleDesc: DXGI_SAMPLE_DESC {
                Count: 1,
                Quality: 0,
            },
            ..Default::default()
        };
        let crop = D3D11_BOX {
            left: 8,
            top: 9,
            front: 0,
            right: 201,
            bottom: 140,
            back: 1,
        };
        assert_eq!(crop_size(&desc, crop), Ok((193, 131)));
        for bad in [
            D3D11_BOX {
                right: crop.left,
                ..crop
            },
            D3D11_BOX { bottom: 0, ..crop },
            D3D11_BOX { right: 202, ..crop },
            D3D11_BOX {
                bottom: 141,
                ..crop
            },
            D3D11_BOX { back: 2, ..crop },
            D3D11_BOX { front: 1, ..crop },
        ] {
            assert!(crop_size(&desc, bad).is_err());
        }
        for bad in [
            D3D11_TEXTURE2D_DESC {
                Format: DXGI_FORMAT_R8G8B8A8_UNORM,
                ..desc
            },
            D3D11_TEXTURE2D_DESC {
                ArraySize: 2,
                ..desc
            },
            D3D11_TEXTURE2D_DESC {
                SampleDesc: DXGI_SAMPLE_DESC {
                    Count: 2,
                    Quality: 0,
                },
                ..desc
            },
        ] {
            assert!(crop_size(&bad, crop).is_err());
        }
    }
}
