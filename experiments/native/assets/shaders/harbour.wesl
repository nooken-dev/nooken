// The same photographic sky supplies the horizon and the moving water reflection.
import bevy_pbr::render::forward_io::VertexOutput;
import bevy_pbr::render::mesh_view_bindings::{view, globals};

@group(constants::MATERIAL_BIND_GROUP) @binding(0) var panorama: texture_2d<f32>;
@group(constants::MATERIAL_BIND_GROUP) @binding(1) var panorama_sampler: sampler;
@group(constants::MATERIAL_BIND_GROUP) @binding(2) var<uniform> settings: vec4<f32>;

fn sky(direction: vec3<f32>, blur: f32) -> vec3<f32> {
    let uv = vec2<f32>(fract(0.534 + atan2(direction.x, -direction.z) * 0.15915494),
                       0.5 - asin(clamp(direction.y,-1.0,1.0)) * 0.31830989);
    let radiance = textureSampleLevel(panorama,panorama_sampler,uv,blur).rgb;
    return radiance * (1.14 + 1.75 * pow(max(radiance.r,0.0),4.0));
}

@fragment
fn fragment(mesh: VertexOutput) -> @location(0) vec4<f32> {
    let pt=mesh.world_position.xyz;
    let ray=normalize(pt-view.world_position.xyz);
    if settings.x < 0.5 {
        return vec4<f32>(sky(ray,0.0),1.0);
    }
    let time=globals.time;
    let x=pt.xz;
    let drift=dot(x,vec2<f32>(0.93,0.35));
    let a=sin(drift*3.75+time*1.33+0.32*sin(4.12*x.y-time*0.75));
    let b=sin(dot(x,vec2<f32>(2.04,7.2))-2.1*time+0.7*a);
    let c=cos(dot(x,vec2<f32>(15.0,-12.96))+2.73*time+1.9*b);
    let d=cos(dot(x,vec2<f32>(26.5,42.1))-2.34*time+3.5*c);
    let amplitude=0.021+0.032*smoothstep(-0.19,-0.01,ray.y);
    let n=normalize(vec3<f32>((a+0.5*c+0.29*d)*amplitude,1.0,(b+0.36*c+0.14*d)*amplitude));
    let reflection=reflect(ray,n);
    let f=0.08+0.91*pow(1.0-max(dot(-ray,n),0.0),4.0);
    let base=mix(vec3<f32>(0.009,0.081,0.076),vec3<f32>(0.026,0.17,0.19),0.5+0.25*a+0.15*b);
    let sun=normalize(vec3<f32>(-0.48,0.22,-0.86));
    let glint=pow(max(dot(reflection,sun),0.0),580.0);
    return vec4<f32>(mix(base,sky(reflection,1.0),f)+vec3<f32>(3.5,2.51,1.3)*glint,1.0);
}
