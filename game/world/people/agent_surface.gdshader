shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D artwork : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
instance uniform vec4 coat_color : source_color = vec4(1.0);
instance uniform float coat_enabled = 0.0;
instance uniform vec2 lids = vec2(0.0);

#include "agent_lid.gdshaderinc"

void fragment() {
	vec3 paint = texture(artwork, UV).rgb;
	// Use the authored garment mask. Preserve the knitted texture's value
	// while avoiding a tint on exposed fur, the face or held equipment.
	float value = dot(paint, vec3(0.2126, 0.7152, 0.0722));
	vec3 dyed = coat_color.rgb * (0.47 + 0.83 * sqrt(value));
	paint = agent_lid(paint, UV2, COLOR.rgb, lids);
	ALBEDO = mix(paint, dyed, COLOR.a * coat_enabled);
	ROUGHNESS = 0.74;
	SPECULAR = 0.24;
}
