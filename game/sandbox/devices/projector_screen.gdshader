shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;

uniform bool selected = false;

void fragment() {
    vec2 edge = min(UV, 1.0 - UV) * vec2(1.78, 1.0);
    float border = 1.0 - smoothstep(.002, .006, min(edge.x, edge.y));
    float corners = 1.0 - smoothstep(.025, .13, max(edge.x, edge.y));
    float wash = exp(-dot((UV - vec2(.5, .85)) * vec2(1.7, 2.7),
        (UV - vec2(.5, .85)) * vec2(1.7, 2.7)));
    vec3 idle = mix(vec3(.062, .075, .123), vec3(.109, .191, .274), wash);
    vec3 rim = mix(vec3(.24, .58, .73), vec3(.69, .95, 1.0), corners);
    vec3 pigment = mix(idle, rim, border * (selected ? 1.0 : .75));
    ALBEDO = OUTPUT_IS_SRGB ? pigment : pow((pigment + .055) / 1.055, vec3(2.4));
}
