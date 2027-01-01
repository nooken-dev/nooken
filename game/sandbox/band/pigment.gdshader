shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;

vec3 linear_pigment(vec3 pigment) {
    return mix(pigment / 12.92, pow((pigment + .055) / 1.055, vec3(2.4)),
        step(vec3(.04045), pigment));
}

void fragment() {
    vec3 n = normalize(NORMAL);
    vec3 key = normalize(mat3(VIEW_MATRIX) * vec3(-.5, .85, .56));
    float facing = dot(n, key);
    float antialias = max(fwidth(facing) * .65, .025);
    float light = smoothstep(.2 - antialias, .2 + antialias, facing);
    vec3 pigment = COLOR.rgb * mix(vec3(.68, .61, .76), vec3(1.), light);
    pigment += COLOR.rgb * COLOR.a * .12 * smoothstep(.78, .94, facing);
    ALBEDO = OUTPUT_IS_SRGB ? pigment : linear_pigment(pigment);
}
