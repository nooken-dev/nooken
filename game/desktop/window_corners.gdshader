shader_type canvas_item;
render_mode unshaded;

// Use frame-local physical pixels for the mask and border. The client can be
// cropped or letterboxed without changing its sampling grid.
uniform vec2 half_size;
// Inset clients can use the same mask while drawing in logical coordinates.
uniform vec2 frame_origin = vec2(0.0);
uniform vec2 pixel_scale = vec2(1.0);
uniform float radius;
uniform float border_width;
uniform vec4 border_color : source_color;
// A translucent frame can supply separate title and paper opacities. Leave
// the stroke at its chosen opacity as the underlying fill changes.
uniform vec2 fill_opacity = vec2(1.0);
uniform float title_end = 0.0;
varying vec2 offset;

void vertex() {
    offset = VERTEX * pixel_scale + frame_origin - half_size;
}

float coverage(vec2 edge, float r) {
    if (r <= 0.0) {
        return clamp(0.5 - max(edge.x, edge.y), 0.0, 1.0);
    }
    // Cubic superellipse. Curvature eases to zero where it meets a straight edge.
    vec2 q = max(edge + r, vec2(0.0)) / r;
    float d = dot(q * q, q) - 1.0;
    return clamp(0.5 - d / max(fwidth(d), 0.0001), 0.0, 1.0);
}

void fragment() {
    vec2 edge = abs(offset) - half_size;
    if (border_width > 0.0) {
        float inner = coverage(edge + border_width, max(0.0, radius - border_width));
        float stroke = (1.0 - inner) * border_color.a;
        float opacity = offset.y + half_size.y < title_end ? fill_opacity.x : fill_opacity.y;
        COLOR.a *= mix(opacity, 1.0, stroke);
        COLOR.rgb = mix(COLOR.rgb, border_color.rgb, stroke);
    }
    COLOR.a *= coverage(edge, radius);
}
