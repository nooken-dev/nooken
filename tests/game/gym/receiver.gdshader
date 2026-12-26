shader_type spatial;
render_mode shadow_to_opacity, cull_back, specular_disabled;

// Just the cast shadow. The studio backdrop remains unlit.
void fragment() {
    ALBEDO = vec3(.086, .041, .017);
    ROUGHNESS = 1.;
    ALPHA = .29;
}
