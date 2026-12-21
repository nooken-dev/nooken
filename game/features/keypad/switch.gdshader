shader_type spatial;
// One draw for all moving keys. Custom data stores the key's pigment in
// linear RGB and an integer atlas cell. The base mesh carries baked AO.
uniform sampler2D stamps : filter_linear_mipmap_anisotropic, repeat_disable;
varying flat vec4 dye;
varying vec2 top_uv;
varying float top;
void vertex() {
    dye = INSTANCE_CUSTOM;
    top_uv = VERTEX.xz / 0.067 + 0.5;
    top = smoothstep(-0.0014, -0.0002, VERTEX.y);
}
void fragment() {
    float id = floor(dye.w + 0.5);
    vec2 offset = vec2(mod(id, 8.0), floor(id / 8.0));
    vec2 uv = (offset + clamp(top_uv, vec2(0.018), vec2(0.982))) / vec2(8.0, 4.0);
    float ink = texture(stamps, uv).a * top;
    vec3 base = COLOR.rgb * dye.rgb;
    ALBEDO = mix(base, vec3(0.016, 0.032, 0.046), ink);
    SPECULAR = 0.36;
    ROUGHNESS = mix(0.35, 0.63, ink);
}
