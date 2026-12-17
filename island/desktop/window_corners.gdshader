shader_type canvas_item;
render_mode unshaded;

// The title and client have different UVs. Clip both in frame-local physical
// pixels so a cropped or letterboxed app keeps its original sampling grid.
uniform vec2 half_size;
uniform float radius;
varying vec2 offset;

void vertex() {
    offset = VERTEX - half_size;
}

void fragment() {
    // Cubic superellipse. Curvature eases to zero where it meets a straight edge.
    vec2 q = max(abs(offset) - half_size + radius, vec2(0.0)) / radius;
    float d = dot(q * q, q) - 1.0;
    COLOR.a *= clamp(0.5 - d / max(fwidth(d), 0.0001), 0.0, 1.0);
}
