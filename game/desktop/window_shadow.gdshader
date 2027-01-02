shader_type canvas_item;
render_mode unshaded;

uniform vec2 half_size;
uniform float radius;
uniform float spread;
uniform int quality;
uniform bool hollow = false;
varying vec2 offset;

void vertex() {
    offset = VERTEX - half_size;
}

void fragment() {
    vec2 q = abs(offset) - half_size + radius;
    vec2 corner = max(q, vec2(0.0));
    // Match the cubic corners of the frame so the shadow meets the border.
    float d = pow(dot(corner * corner, corner), 1.0 / 3.0) + min(max(q.x, q.y), 0.0) - radius;
    float t = clamp(d / spread, 0.0, 1.0);
    float fade = 1.0 - t;
    if (quality == 1) {
        fade = 1.0 - smoothstep(0.0, 1.0, t);
    } else if (quality == 2) {
        // Normalize the Gaussian to zero at the edge of the shadow.
        fade = (exp(-4.0 * t * t) - exp(-4.0)) / (1.0 - exp(-4.0));
    }
    // Translucent panes must not pick up the shadow behind the corner.
    if (hollow) {
        fade *= clamp(d + 0.5, 0.0, 1.0);
    }
    COLOR.a *= fade;
}
