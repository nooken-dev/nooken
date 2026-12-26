shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

uniform float opened = 1.;
uniform float evening = 0.;
uniform int weather = 0;
varying float wash;

void vertex() {
    // The second UV set holds the gathered position along and out from the
    // track. The first stays bound to the cloth through the whole draw.
    vec3 gathered = vec3(UV2.x, VERTEX.y + .1 * COLOR.b, UV2.y);
    VERTEX = mix(VERTEX, gathered, opened);
    wash = mix(COLOR.r, COLOR.g, opened);
}

// Fraction of a pixel covered by one ribbon, including subpixel widths.
float band(float offset, float radius, float pixel) {
    return clamp((radius - abs(offset)) / pixel + .5, 0., min(1., 2. * radius / pixel));
}

void fragment() {
    vec2 pixel = max(fwidth(UV), vec2(.002, .001));
    float fold = mix(clamp(wash, 0., 1.), .53, smoothstep(.037, .19, pixel.x));
    float hem = 1. - band(UV.y - .498, .453, pixel.y);
    float facing = band(UV.x, .047, pixel.x);
    float piping = band(UV.y - .93, .010, pixel.y);
    float stitch = band(UV.y - .903, .002, pixel.y);
    float tie = band(UV.y - .615, .022, pixel.y) * smoothstep(.71, 1., opened);

    vec3 fabric = mix(vec3(.010,.075,.124), vec3(.063,.392,.416), fold);
    fabric *= 1. - .31 * hem - .17 * facing;
    vec3 trim = vec3(.989,.548,.165) * (.59 + .41 * fold);
    fabric = mix(fabric, trim, max(tie, max(piping, stitch)));
    vec3 daylight = weather == 0 ? vec3(1.,.983,.854) : vec3(.71,.82,.97);
    ALBEDO = fabric * (.80 + .24 * UV.y) * mix(daylight, vec3(.297,.37,.57), evening);
}
