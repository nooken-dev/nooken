shader_type canvas_item;
render_mode unshaded;

// The overlay copies the scene before the backdrop is drawn. Fill the
// preview with a centered crop, preserving the camera's aspect ratio.
uniform sampler2D island : hint_screen_texture, repeat_disable, filter_linear;
uniform vec2 extent;
uniform float radius;

void fragment() {
    vec2 span = extent * SCREEN_PIXEL_SIZE;
    vec2 crop = span / max(span.x, span.y);
    vec2 uv = vec2(0.5) + (UV - vec2(0.5)) * crop;
    vec2 edge = abs(UV - vec2(0.5)) * extent - extent * 0.5 + vec2(radius);
    float d = length(max(edge, vec2(0.0))) + min(max(edge.x, edge.y), 0.0) - radius;
    COLOR = vec4(textureLod(island, uv, 0.0).rgb, COLOR.a * (1.0 - smoothstep(-1.0, 0.0, d)));
}
