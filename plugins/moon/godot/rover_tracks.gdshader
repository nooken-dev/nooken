shader_type spatial;
render_mode diffuse_burley, specular_disabled, fog_disabled, depth_draw_never;

uniform float elapsed;
uniform float lifetime;
varying float wear;

void vertex() {
    wear = 1.0 - smoothstep(lifetime * .68, lifetime, elapsed - INSTANCE_CUSTOM.x);
}

void fragment() {
    vec2 edge = smoothstep(vec2(.0), vec2(.19), min(UV, 1.0 - UV));
    float lug = 1.0 - smoothstep(.15, .24, abs(UV.y - .52 - .39 * abs(UV.x - .5)));
    float shoulders = smoothstep(.24, .46, abs(UV.x - .5));
    ALBEDO = mix(vec3(.14,.15,.21), vec3(.25,.25,.32), shoulders);
    ROUGHNESS = 1.0;
    ALPHA = wear * edge.x * edge.y * (.39 + .43 * lug);
}
