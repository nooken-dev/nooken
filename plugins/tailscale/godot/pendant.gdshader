shader_type spatial;

// Brass, enamel and cord share a single draw. UV2 stores their finishes.
void fragment() {
    ALBEDO = COLOR.rgb;
    METALLIC = UV2.x;
    ROUGHNESS = UV2.y;
}
