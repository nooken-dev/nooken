shader_type spatial;
render_mode world_vertex_coords, cull_disabled, vertex_lighting, diffuse_lambert, specular_disabled;
#include "res://assets/shaders/paint_noise.gdshaderinc"
#include "res://world/regions/ground.gdshaderinc"
#include "res://world/scenery/sward.gdshaderinc"

uniform sampler2D clearance : repeat_disable, filter_linear;
uniform sampler2D weather_cover : hint_default_black, repeat_disable, filter_linear;
uniform float span;
uniform int field_count;
uniform vec2 feet = vec2(-50.);
uniform vec3 slide = vec3(0.);
uniform sampler2D preview_boxes : repeat_disable, filter_nearest;
uniform int preview_count = 0;
uniform vec2 precipitation = vec2(0.);
uniform float evening = 0.;
varying vec3 pigment;
varying vec2 cap;

const float PRESS_RADIUS = .19;
const float RELEASE_RADIUS = .74;

// Treat each footprint as a step stretched over a rounded rectangle.
// Use the nearest contact so overlapping steps never push a blade twice.
vec2 contact_offset(vec2 base) {
	vec2 nearest = base - feet;
	for (int i = 0; i < preview_count; i++) {
		vec4 box = texelFetch(preview_boxes, ivec2(0,i), 0);
		vec2 delta = base - box.xy;
		// Skip distant pieces before fetching their orientation.
		vec2 reach = box.zw + RELEASE_RADIUS;
		if (dot(delta,delta) > dot(reach,reach)) continue;
		vec4 axes = texelFetch(preview_boxes, ivec2(1,i), 0);
		mat2 rotation = mat2(axes.xy, axes.zw);
		vec2 core = max(box.zw - PRESS_RADIUS, vec2(0.));
		vec2 offset = delta - rotation * clamp(delta * rotation, -core, core);
		if (dot(offset,offset) < dot(nearest,nearest)) nearest = offset;
	}
	return nearest;
}

void vertex() {
	// Only the extra tufts wrap. Moving the camera never moves a blade.
	// All vertices of a blade use the same root for coverage and weather.
	bool detail = INSTANCE_ID >= field_count;
	vec2 base = (MODEL_MATRIX*vec4(UV.x,0.,UV.y,1.)).xz;
	vec2 offset = (VERTEX.xz-base) * (detail ? 1. : .72);
	if (detail) {
		base += span * round((feet-MODEL_MATRIX[3].xz)/span);
	}
	float level = textureLod(clearance,base/vec2(48.,40.)+.5,0.).r;
	vec3 field = meadow_field(base);
	float height = smoothstep(.22,.74,field.x+.31*(field.y-.5));
	height = .35 + .65*height;
	height *= 1.-smoothstep(.025,.25,field.z);
	height *= smoothstep(.27,.87,level);
	// The fade ends before the outermost root of a detail plot can wrap.
	if (detail) height *= 1.-smoothstep(4.,span*.5-1.2,distance(base,feet));
	vec2 step_dir = contact_offset(base);
	float pressure = 1.-smoothstep(PRESS_RADIUS,RELEASE_RADIUS,length(step_dir));
	// Fold the blades over a wider area as the travelling courier braces.
	if (slide.z > 0.) {
		pressure = max(pressure,slide.z*(1.-smoothstep(.58,1.18,distance(base,slide.xy))));
	}
	float phase = TIME*1.74 + dot(base,vec2(.73,.54));
	float wind = sin(phase) + .49*sin(phase*1.73+COLOR.g*.69);
	vec2 lean = vec2(.203,.089)*wind + step_dir*pressure*1.56;
	float blade = VERTEX.y * height;
	float y = blade*(1.-pressure*(.78+.18*slide.z)) - .016 - (1.-level)/7.;
	vec2 pos = base + offset*min(1.,height*3.) + lean*blade;
	VERTEX = vec3(pos.x,y,pos.y);
	vec3 lawn = meadow_wash(field);
	// UV2 measures the width from the blade centre and height from its root.
	// The ellipse meets the triangle edges tangentially at 90% height.
	cap = (UV2 - vec2(0.,.86)) / vec2(.348,.14);
	float tip = smoothstep(.0,.23,VERTEX.y);
	pigment = lawn * (.59 + .31*COLOR.r + .65*tip);
	pigment += vec3(.055,.064,.009)*tip*COLOR.g;
	if (precipitation.x + precipitation.y > 0.) {
		float cover = textureLod(weather_cover,base/48.+.5,0.).g;
		vec2 wet = precipitation * (1.-smoothstep(.0,.92,cover));
		pigment *= vec3(1.) - wet.x*vec3(.29,.21,.12);
		pigment = mix(pigment, vec3(.71,.823,.914), wet.y*(.56+.38*tip));
	}
}

void fragment() {
	if (cap.y > .286 && dot(cap,cap) > 1.) discard;
	ALBEDO = pigment;
	EMISSION = pigment*.075*(1.-evening*.79);
	ROUGHNESS = 1.;
}
