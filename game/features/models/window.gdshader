shader_type canvas_item;
render_mode unshaded;

uniform vec2 extent = vec2(920.0, 640.0);
void fragment() {
    vec2 d = (abs(UV - 0.5) - 0.5) * extent + vec2(25.0);
    float dist = length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0) - 25.0;
    COLOR.a *= 1.0 - smoothstep(-0.7, 0.7, dist);
}
