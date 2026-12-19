shader_type canvas_item;
render_mode unshaded;

uniform vec2 contact = vec2(0.5, 0.76);
uniform vec2 footprint = vec2(0.30, 0.15);
uniform bool plinth = false;
uniform vec4 top_color : source_color;
uniform vec4 bottom_color : source_color;
uniform vec4 light_color : source_color;
uniform vec4 shadow_color : source_color;

void fragment() {
    vec2 p = UV - vec2(0.44, 0.42);
    vec3 sky = mix(top_color.rgb, bottom_color.rgb, smoothstep(-0.15, 1.15, UV.y));
    sky = mix(sky, light_color.rgb, 0.25 * light_color.a * exp(-5.6 * dot(p, p)));
    if (plinth) {
        vec2 q = (UV - contact) / footprint;
        float outer = exp(-1.18 * dot(q - vec2(0.14, 0.08), q - vec2(0.14, 0.08)));
        float shade = (1.0 - smoothstep(0.82, 1.09, length(q))) * 0.23 + outer * 0.40;
        sky = mix(sky, shadow_color.rgb, shade * shadow_color.a);
    }
    float noise = fract(52.982 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
    COLOR = vec4(sky + vec3((noise - 0.5) * 0.008), 1.0);
}
