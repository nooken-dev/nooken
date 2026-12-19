shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

uniform vec4 depth;
uniform vec4 client_rect;
uniform float chrome_opacity;
varying vec3 sample_position;

void vertex() {
    float top = mix(depth.x, depth.y, UV.x);
    float bottom = mix(depth.w, depth.z, UV.x);
    float weight = 1.0 / mix(top, bottom, UV.y);
    sample_position = vec3(UV * weight, weight);
}

void fragment() {
    // Undo the weighting after interpolation so there is no seam between
    // the triangles while the window is still tilted.
    vec2 uv = sample_position.xy / sample_position.z;
    COLOR = texture(TEXTURE, uv);
    if (any(lessThan(uv, client_rect.xy)) || any(greaterThan(uv, client_rect.zw))) {
        COLOR *= chrome_opacity;
    }
}
