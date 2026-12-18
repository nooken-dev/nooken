shader_type spatial;

uniform sampler2D artwork : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec2 size_m;
uniform float centre_x = .5;
uniform bool display = false;
uniform bool enamel = false;
uniform bool blank = false;

void fragment() {
    if (blank) {
        ALBEDO = vec3(.96,.94,.86);
        ROUGHNESS = .88;
    } else if (enamel) {
        // A dry-erase face with a fine dot grid that fades at room scale.
        vec2 grid = UV * vec2(32., 18.);
        float pixel = max(fwidth(grid.x), fwidth(grid.y));
        float dot_radius = length(fract(grid) - .5);
        float mark = (1. - smoothstep(.035 - pixel, .035 + pixel, dot_radius))
                   * (1. - smoothstep(.06, .18, pixel));
        ALBEDO = mix(vec3(.94, .975, .963), vec3(.37, .55, .56), mark);
        EMISSION = ALBEDO * .085;
        ROUGHNESS = .48;
        SPECULAR = .17;
    } else {
        vec2 at = vec2(centre_x + (UV.x - .5) * size_m.x / size_m.y * .5625, UV.y);
        vec3 ink = texture(artwork, at).rgb;
        if (display) {
            ALBEDO = ink * .12;
            EMISSION = ink * .93;
            ROUGHNESS = .35;
            SPECULAR = .17;
        } else {
            vec2 thread = UV * size_m * 1080.;
            vec2 fade = 1. - smoothstep(vec2(.7), vec2(3.), fwidth(thread));
            ALBEDO = ink * (1. + .038 * dot(cos(thread), fade));
            EMISSION = ink * .09;
            ROUGHNESS = .89;
            SPECULAR = .11;
        }
    }
}
