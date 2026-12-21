shader_type canvas_item;

varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	// Retain more detail from the finer mip level while minifying an illustrated badge.
	COLOR = tint * texture(TEXTURE, UV, -0.65);
}
