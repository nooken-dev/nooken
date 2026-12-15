// Godot 4.8's D3D12 driver maps a BGRA sRGB view to an RGBA format on a
// BGRA allocation. Use a true RGBA texture so source_color is valid. The
// typed BGRA SRV already exposes logical RGBA components to this shader.
use super::{Result, dx};
use std::sync::OnceLock;
use windows::{
    Win32::Graphics::{Direct3D::Fxc::D3DCompile, Direct3D11::*},
    core::{PCSTR, s},
};

const SHADER: &str = r#"
    Texture2D<float4> capture : register(t0);
    RWTexture2D<unorm float4> output_image : register(u0);
    cbuffer Region : register(b0) { uint2 origin; uint2 extent; }

    [numthreads(8, 8, 1)]
    void main(uint3 p : SV_DispatchThreadID) {
        if (all(p.xy < extent))
            output_image[p.xy] = capture.Load(int3(origin + p.xy, 0));
    }
"#;

pub(super) struct Convert {
    shader: ID3D11ComputeShader,
    region: ID3D11Buffer,
    intermediate: Option<ID3D11Texture2D>,
}

fn compile() -> Result<Vec<u8>> {
    let mut blob = None;
    // SAFETY: only this static shader is compiled. The byte-code is
    // copied while its ID3DBlob is still alive.
    unsafe {
        D3DCompile(
            SHADER.as_ptr().cast(),
            SHADER.len(),
            PCSTR::null(),
            None,
            None,
            s!("main"),
            s!("cs_5_0"),
            0,
            0,
            &mut blob,
            None,
        )
        .map_err(dx)?;
        let blob = blob.ok_or("Missing desktop shader bytecode")?;
        Ok(
            std::slice::from_raw_parts(blob.GetBufferPointer().cast(), blob.GetBufferSize())
                .to_vec(),
        )
    }
}

impl Convert {
    pub(super) fn new(device: &ID3D11Device) -> Result<Self> {
        static CODE: OnceLock<Result<Vec<u8>>> = OnceLock::new();
        let bytes = CODE.get_or_init(compile).as_ref().map_err(Clone::clone)?;
        let (mut shader, mut region) = (None, None);
        // SAFETY: compiled bytecode and a constant buffer holding four
        // u32s, matching the HLSL declarations above.
        unsafe {
            device
                .CreateComputeShader(bytes, None, Some(&mut shader))
                .map_err(dx)?;
            device
                .CreateBuffer(
                    &D3D11_BUFFER_DESC {
                        ByteWidth: 16,
                        BindFlags: D3D11_BIND_CONSTANT_BUFFER.0 as u32,
                        ..Default::default()
                    },
                    None,
                    Some(&mut region),
                )
                .map_err(dx)?;
        }
        Ok(Self {
            shader: shader.ok_or("Missing desktop conversion shader")?,
            region: region.ok_or("Missing desktop crop buffer")?,
            intermediate: None,
        })
    }

    // Some producers only allow copy access. Lazily keep a shader-readable
    // image of the crop for that case. This stays on the same graphics card.
    fn intermediate(&mut self, device: &ID3D11Device, w: u32, h: u32) -> Result<&ID3D11Texture2D> {
        if self.intermediate.is_none() {
            let desc = D3D11_TEXTURE2D_DESC {
                Width: w,
                Height: h,
                MipLevels: 1,
                ArraySize: 1,
                Format: super::DXGI_FORMAT_B8G8R8A8_UNORM,
                SampleDesc: super::DXGI_SAMPLE_DESC {
                    Count: 1,
                    Quality: 0,
                },
                BindFlags: D3D11_BIND_SHADER_RESOURCE.0 as u32,
                ..Default::default()
            };
            // SAFETY: size is the validated crop. Convert belongs to one
            // allocation and is replaced on every size change.
            unsafe { device.CreateTexture2D(&desc, None, Some(&mut self.intermediate)) }
                .map_err(dx)?;
        }
        self.intermediate
            .as_ref()
            .ok_or_else(|| "Missing desktop crop texture".to_string())
    }

    pub(super) fn run(
        &mut self,
        device: &ID3D11Device,
        ctx: &ID3D11DeviceContext4,
        src: &ID3D11Texture2D,
        can_sample: bool,
        region: D3D11_BOX,
        out: &ID3D11UnorderedAccessView,
    ) -> Result<()> {
        let (w, h) = (region.right - region.left, region.bottom - region.top);
        let mut args = [region.left, region.top, w, h];
        // SAFETY: the dedicated WGC context is idle. Bind exactly one
        // view and buffer per slot and release the frame view directly
        // after dispatch so WGC can recycle the capture pool.
        unsafe {
            let input_tex = if can_sample {
                src
            } else {
                args = [0, 0, w, h];
                let cropped = self.intermediate(device, w, h)?;
                ctx.CopySubresourceRegion(cropped, 0, 0, 0, 0, src, 0, Some(&region));
                cropped
            };
            let mut input = None;
            device
                .CreateShaderResourceView(input_tex, None, Some(&mut input))
                .map_err(dx)?;
            ctx.UpdateSubresource(&self.region, 0, None, args.as_ptr().cast(), 0, 0);
            ctx.CSSetShader(&self.shader, None);
            ctx.CSSetShaderResources(0, Some(&[input]));
            ctx.CSSetConstantBuffers(0, Some(&[Some(self.region.clone())]));
            ctx.CSSetUnorderedAccessViews(0, 1, Some(&Some(out.clone())), None);
            ctx.Dispatch(w.div_ceil(8), h.div_ceil(8), 1);
            ctx.CSSetShaderResources(0, Some(&[None]));
            ctx.CSSetConstantBuffers(0, Some(&[None]));
            ctx.CSSetUnorderedAccessViews(0, 1, Some(&None), None);
            ctx.CSSetShader(None, None);
        }
        Ok(())
    }
}
