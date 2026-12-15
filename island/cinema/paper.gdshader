shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// A lightly illuminated textile print at rest. The ordinary video material
// replaces this shader during playback.
uniform sampler2D artwork : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

void fragment() {
    vec2 mm = UV * vec2(1568., 882.);
    vec2 border = min(mm, vec2(1568., 882.) - mm);
    float inset = mix(.802, 1., smoothstep(.0, 14., min(border.x, border.y)));
    vec2 thread = mm * 1.94;
    vec2 fade = 1. - smoothstep(vec2(.783), vec2(3.117), fwidth(thread));
    float weave = dot(cos(thread), fade) * .042;
    vec3 color = texture(artwork, UV).rgb * inset * (1. + weave);
    ALBEDO = color * .59;
    EMISSION = color * .495;
    ROUGHNESS = .834;
    SPECULAR = .106;
}
