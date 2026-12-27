// Shared with the island. The linear channels hold broad washes, flat
// brush marks, leaf dabs and fine grain. Sample in metres on the object
// so doors, drawers and moving furniture carry their paint with them.
uniform sampler2D strokes : repeat_enable, filter_linear_mipmap;

vec3 brush_tint(vec4 mark) {
	float value = dot(mark.rga - .5, vec3(.19,.29,.16));
	return vec3(1.) + vec3(1.23,.97,.68)*value;
}

vec3 stained_wood(vec2 plank) {
	vec4 mark = texture(strokes, plank*vec2(.21,1.17));
	float line = plank.y*92. + 5.*mark.r + 1.7*mark.a;
	float edge = 1. - smoothstep(.58,2.6,fwidth(line));
	float grain = .044*sin(line) - .085*smoothstep(.72,.98,sin(.51*line));
	return brush_tint(mark) * (1.01 + edge*grain);
}
