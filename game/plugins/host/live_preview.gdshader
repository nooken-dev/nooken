shader_type spatial;

uniform mat4 preview_space;
uniform float cutoff;
uniform vec4 paint : source_color = vec4(1.0);
uniform sampler2D albedo_map : source_color, hint_default_white;
uniform bool vertex_paint = false;
uniform float metallic_amount = 0.0;
uniform float roughness_amount = 0.7;
varying float height;

void vertex() {
    height = (preview_space * vec4(VERTEX, 1.0)).y;
}

void fragment() {
    if (height > cutoff) discard;
    ALBEDO = paint.rgb * texture(albedo_map, UV).rgb * (vertex_paint ? COLOR.rgb : vec3(1.0));
    METALLIC = metallic_amount;
    ROUGHNESS = roughness_amount;
}
