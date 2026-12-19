shader_type canvas_item;
render_mode unshaded;

uniform vec4 inverse_depth;
uniform vec4 source_rect;
varying vec3 sample_position;

void vertex() {
    float top = mix(inverse_depth.x, inverse_depth.y, UV.x);
    float bottom = mix(inverse_depth.w, inverse_depth.z, UV.x);
    float weight = mix(top, bottom, UV.y);
    sample_position = vec3(UV * weight, weight);
}

void fragment() {
    // Undo the weighting after interpolation so there is no seam between
    // the triangles while the window is still tilted.
    vec2 uv = sample_position.xy / sample_position.z;
    COLOR = texture(TEXTURE, source_rect.xy + uv * source_rect.zw);
}
