shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;

uniform sampler2D frame : source_color, repeat_disable, filter_linear;
uniform vec4 crop;
uniform float projection : hint_range(0., 1.) = 1.;

void fragment() {
    // Keep the projected bounds stable for camera focus during the upward scan.
    float height = 1. - UV.y;
    if (height > projection) {
        discard;
    }
    // Keep linear filtering inside the picture even on a magnified crop.
    vec2 inset = .5 / vec2(textureSize(frame, 0));
    vec2 uv = clamp(crop.xy + UV * crop.zw, crop.xy + inset, crop.xy + crop.zw - inset);
    ALBEDO = texture(frame, uv).rgb;
}
