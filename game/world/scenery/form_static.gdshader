shader_type spatial;
#include "res://assets/shaders/scenery_lighting.gdshaderinc"
render_mode diffuse_burley, specular_schlick_ggx;

#define FORM_STATIC

#include "res://world/scenery/form_vertex.gdshaderinc"
#include "res://world/scenery/form_paint.gdshaderinc"

void fragment() {
	paint_form(COLOR.rgb, ALBEDO, EMISSION, ROUGHNESS, SPECULAR, METALLIC);
	FINISH_PAINT(local_pos, float(pigment >= 12 && pigment <= 15))
}
