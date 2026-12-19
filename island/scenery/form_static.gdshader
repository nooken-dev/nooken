shader_type spatial;
#include "res://shaders/scenery_lighting.gdshaderinc"
render_mode diffuse_burley, specular_schlick_ggx;

#define FORM_STATIC

#include "res://scenery/form_vertex.gdshaderinc"
#include "res://scenery/form_paint.gdshaderinc"

void fragment() {
	paint_form(COLOR.rgb, ALBEDO, EMISSION, ROUGHNESS, SPECULAR, METALLIC);
}
