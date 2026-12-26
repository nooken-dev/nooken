// Open sea under a place's panorama, so a steep or high view never looks past the painting.
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, shadows_disabled, depth_draw_never, blend_mix;

uniform vec4 sea : source_color = vec4(0.067, 0.498, 0.757, 1.0);
uniform vec4 tint : source_color = vec4(1.0);
uniform vec4 horizon : source_color = vec4(0.74, 0.84, 0.89, 1.0);
// Ripples fade out between these distances from the camera, into the foot of the panorama.
uniform vec2 feather = vec2(22.4, 32.8);
uniform float time_scale = 1.0;

varying vec3 world;

void vertex() {
    world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    POSITION = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
    POSITION.z = POSITION.w * 0.000002;
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

// Short horizontal glints, fixed to the world so the water stays put as you move.
float glints(vec2 p, float t) {
    vec2 cell = floor(p);
    vec2 local = fract(p) - 0.5;
    float h = hash(cell);
    local.x += sin(t * 0.7 + h * 6.28) * 0.12;
    float streak = smoothstep(0.42, 0.0, abs(local.x) * (0.9 + h)) * smoothstep(0.08, 0.0, abs(local.y + (h - 0.5) * 0.5));
    return streak * step(0.35, h);
}

void fragment() {
    float t = TIME * time_scale;
    vec2 p = world.xz;
    float light = glints(p * vec2(0.55, 1.6), t) * 0.21 + glints(p * vec2(0.9, 2.6) + 17.0, t * 1.3) * 0.12;
    float dark = glints(p * vec2(0.4, 1.2) + 41.0, t * 0.8) * 0.15;
    vec3 colour = sea.rgb + vec3(0.42, 0.56, 0.45) * light - vec3(0.03, 0.17, 0.2) * dark;
    float reach = length(world.xz - (inverse(VIEW_MATRIX) * vec4(0.0, 0.0, 0.0, 1.0)).xz);
    // Like the Atrium's waterBelow: the ripples keep their colour and only thin out at the edge,
    // so the near sea meets the painted sea without a pale band.
    ALBEDO = colour * tint.rgb;
    ALPHA = 1.0 - smoothstep(feather.y * 0.92, feather.y * 1.25, reach);
}
