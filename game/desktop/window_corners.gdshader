shader_type canvas_item;
render_mode unshaded;

// Use frame-local physical pixels for the mask and border. The client can be
// cropped or letterboxed without changing its sampling grid.
uniform vec2 half_size;
uniform float radius;
uniform float border_width;
uniform vec4 border_color : source_color;
varying vec2 offset;

void vertex() {
    offset = VERTEX - half_size;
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
        COLOR.rgb = mix(COLOR.rgb, border_color.rgb, (1.0 - inner) * border_color.a);
    }
    COLOR.a *= coverage(edge, radius);
}
