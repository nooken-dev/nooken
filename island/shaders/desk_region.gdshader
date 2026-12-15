shader_type canvas_item;
render_mode unshaded;

// One live BGRA texture, two independently placed source regions in pixels.
// Keep the complete filtering footprint inside the requested region.
uniform vec4 source_pixels = vec4(0.0, 0.0, 1.0, 1.0);

void fragment() {
    vec2 px = clamp(UV * source_pixels.zw, vec2(0.5), source_pixels.zw - vec2(0.5));
    COLOR = vec4(texture(TEXTURE, (source_pixels.xy + px) * TEXTURE_PIXEL_SIZE).bgr, 1.0);
}
