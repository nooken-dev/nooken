shader_type canvas_item;
uniform int finish = 0;

void fragment() {
    vec4 ink = texture(TEXTURE, UV);
    float y = dot(ink.rgb, vec3(.299, .587, .114));
    if (finish == 1) ink.rgb = ink.rgb * vec3(1.08,1.01,.86) + vec3(10.,4.,4.) / 255.;
    if (finish == 2) ink.rgb = ink.rgb * vec3(.89,1.02,1.10) + vec3(0.,4.,8.) / 255.;
    if (finish == 3) ink.rgb = y * vec3(1.02,.88,.78) + vec3(26.,17.,8.) / 255.;
    if (finish == 4) ink.rgb = vec3(y);
    COLOR = clamp(ink, vec4(0.), vec4(1.));
}
