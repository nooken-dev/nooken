shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never, shadows_disabled;
void fragment() {
    float rim = pow(1.-max(0.,dot(NORMAL,VIEW)),2.5);
    vec3 half_angle = normalize(VIEW+vec3(-.74,1.14,.1));
    float glint = smoothstep(.984,.996,dot(NORMAL,half_angle));
    ALBEDO = mix(vec3(.24,.72,.94),vec3(1.5,1.9,2.),rim+glint);
    ALPHA = min(.88,.043+.86*rim+.53*glint);
}
