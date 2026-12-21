shader_type spatial;
render_mode cull_disabled;

#include "res://world/people/attention_turbulence.gdshaderinc"

uniform vec4 cloth : source_color;
uniform vec4 panel : source_color;
uniform vec4 trim : source_color;
uniform vec4 frame : source_color;
uniform vec4 ember : source_color;
uniform vec4 spark : source_color;
uniform float burn;

void fragment() {
	float section = fract(UV.x);
	float radius = UV.y;
	float seam = min(section, 1.0 - section);
	vec2 weave = radius * vec2(cos(UV.x * 0.785398), sin(UV.x * 0.785398));
	float scorch = 0.29 * (turbulence(weave * 6.8) - 0.5) + 0.08 * (noise_at(weave * 32.0) - 0.5);
	float border = radius + scorch - mix(-0.14, 1.19, burn);
	if (border < 0.0) { discard; }
	vec3 base = mix(cloth.rgb, panel.rgb, mod(floor(UV.x), 2.0));
	float piping = max(1.0 - smoothstep(0.008, 0.026, seam), smoothstep(0.873, 0.9, radius));
	vec2 diamond = abs(vec2((section - 0.5) * 0.66, radius - 0.71));
	float badge = 1.0 - smoothstep(0.08, 0.103, diamond.x + diamond.y);
	base = mix(base, trim.rgb, max(piping, badge));
	float charred = (1.0 - smoothstep(0.06, 0.21, border)) * smoothstep(0.0, 0.1, burn);
	float hot = (1.0 - smoothstep(0.0, 0.087, border)) * charred;
	ALBEDO = mix(base, frame.rgb, charred);
	EMISSION = base * 0.09 + mix(ember.rgb, spark.rgb, hot * hot) * hot * 2.8;
	ROUGHNESS = mix(0.35, 0.89, charred);
}
