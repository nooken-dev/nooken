shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://assets/shaders/scenery_lighting.gdshaderinc"

// A continuous substrate beneath Builder's individual, removable floor tiles.
// The room boundaries match layout.gd. Coordinates are in metres.
uniform bool upstairs = false;
varying vec2 at;

void vertex() {
    at = VERTEX.xz;
}

float seed(vec2 p) {
    vec3 q = fract(p.xyx * vec3(.1031, .1137, .0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float rule(float distance_to_center, float radius, float aa) {
    return 1. - smoothstep(radius - aa, radius + aa, abs(distance_to_center));
}

float joints(vec2 p, float aa) {
    vec2 edge = abs(fract(p + .5) - .5);
    return rule(min(edge.x, edge.y), .006, aa);
}

// Quarter-turned wool squares. Keep the weave soft in the overhead view.
vec3 wool(vec2 p, vec3 dye, float aa) {
    vec2 tile = floor(p);
    float id = seed(tile);
    float strand = mod(tile.x + tile.y, 2.) == 0. ? p.x : p.y;
    float warp = sin(strand * 121. + 3. * id);
    float weft = sin(strand * 63. + 7. * id);
    float grain = .026 * (warp + weft) * (1. - smoothstep(.005, .026, aa));
    return dye * (.95 + .1 * id + grain - .10 * joints(p, aa));
}

vec3 oak(vec2 p, vec2 half_pixel) {
    // Keep the 4 mm gap between boards equally wide at the staggered ends.
    vec2 scale = vec2(.5, 4.);
    vec2 q = p * scale;
    q.x += floor(q.y) * .37;
    vec2 edge = fract(q) - .5;
    vec2 gap = (.5 - abs(edge)) / scale;
    vec2 coverage = .5 + (.002 - gap) / (2. * half_pixel);
    vec2 joint = clamp(coverage, vec2(0.), min(vec2(1.), .002 / half_pixel));

    // Blend the neighbouring shade only where the pixel crosses a joint.
    vec2 fade = smoothstep(-half_pixel, half_pixel, -gap);
    vec2 across = fade.x > fade.y ? vec2(sign(edge.x), 0.) : vec2(.37, 1.) * sign(edge.y);
    float id = mix(seed(floor(q)), seed(floor(q + across)), max(fade.x, fade.y));
    float line = p.y * 82. + 1.7 * sin(7. * p.x + id * 4.) + 2. * sin(34. * p.y);
    float grain = .036 * sin(line) * (1. - smoothstep(.009, .034, half_pixel.y))
                + .023 * cos(line * 2.3) * (1. - smoothstep(.003, .013, half_pixel.y));
    vec3 plank = mix(vec3(.52,.265,.119), vec3(.82,.52,.263), id);
    return plank * (1. + grain - .18 * max(joint.x, joint.y));
}

vec3 tile(vec2 p, vec3 body, float aa) {
    float variation = seed(floor(p));
    float chips = seed(floor(p * 52.)) - .5;
    float flecks = (1. - smoothstep(.008, .025, aa)) * .092 * chips;
    return body * (.963 + .07 * variation + flecks - .25 * joints(p, aa));
}

// Inlaid brass compass rose at the lift lobby. The longer points follow
// the aisles and the double border lines continue along the floor.
vec3 compass(vec2 p, vec3 base, vec3 dye, float aa) {
    float r = length(p);
    if (r > 1.42 + aa) {
        return base;
    }
    vec3 brass = vec3(.98,.612,.216);
    vec3 face = dye * (.88 + .12 * smoothstep(.32, 1.4, r));
    float angle = atan(p.y, p.x + .00001);
    float slice = mod(angle + PI / 8., PI / 4.) - PI / 8.;
    float ray = cos(angle * 4.) > 0. ? 1.08 : .84;
    vec2 point = vec2(cos(slice), abs(sin(slice))) * r;
    float edge = point.x / ray + point.y * 4.4;
    vec3 blade = slice < 0. ? vec3(1.,.89,.61) : brass * .72;
    face = mix(face, blade, 1. - smoothstep(1. - aa * 4., 1. + aa * 4., edge));
    float mark = rule(sin(angle * 16.) * r, .17, aa * 14.) * rule(r - 1.19, .047, aa);
    float rings = max(rule(r - 1.35, .03, aa), rule(r - 1.09, .013, aa));
    rings = max(rings, max(mark, rule(r - .145, .026, aa)));
    face = mix(face, brass, rings);
    return mix(base, face, 1. - smoothstep(1.42 - aa, 1.42 + aa, r));
}

void fragment() {
    vec2 p = at;
    vec2 half_pixel = max(vec2(.0001), fwidth(p) * .55);
    float aa = max(half_pixel.x, half_pixel.y);
    vec3 dye = upstairs ? vec3(.063,.127,.236) : vec3(.032,.243,.232);
    vec3 carpet = upstairs ? vec3(.301,.368,.47) : vec3(.306,.456,.434);
    vec3 cream = vec3(.807,.728,.577);
    vec3 floor_color;
    float surface = .82;

    if (p.y >= 2. && p.x >= 10.) {
        vec2 q = p * 2.;
        vec2 cell = floor(q);
        float relief = mod(cell.x + cell.y, 4.);
        vec3 paint = relief == 0. ? vec3(.494,.703,.649) : vec3(.757,.813,.764);
        // One tile of teal around the washroom, filtered at Builder scale.
        vec2 edge = abs(q - vec2(26., 14.)) - vec2(4.5, 8.5);
        float band = max(rule(edge.x, .5, 2. * half_pixel.x), rule(edge.y, .5, 2. * half_pixel.y));
        paint = mix(paint, dye * 1.36, band);
        floor_color = tile(q, paint, 2. * aa);
        surface = .4;
    } else if (p.y >= 2. && p.x <= -8.) {
        floor_color = oak(p.yx, half_pixel.yx);
        surface = .5;
    } else if (p.y >= 2.) {
        floor_color = tile(p, cream, aa);
        float border = min(abs(abs(p.x) - 1.75), abs(p.y - 3.25));
        floor_color = mix(floor_color, dye, rule(border, .051, aa));
        floor_color = mix(floor_color, vec3(.755,.471,.178), rule(border - .102, .015, aa));
        floor_color = compass(p - vec2(0., 8.65), floor_color, dye, aa);
        // The exit still has a visible threshold when the near wall cuts away.
        vec2 sill = vec2(abs(p.x), p.y - 11.52);
        float mat = max(sill.x - .94, abs(sill.y) - .4);
        float arrows = rule(abs(sill.y + sill.x * .48 - .119) - .135, .043, aa);
        arrows *= 1. - smoothstep(.32 - aa, .32 + aa, sill.x);
        vec3 runner = mix(dye, vec3(.97,.784,.441), max(arrows, rule(mat + .056,.015,aa)));
        floor_color = mix(floor_color, runner, 1. - smoothstep(-aa, aa, mat));
        surface = .43;
    } else if (p.y < -4. && (p.x < (upstairs ? -6. : -4.) || (upstairs && p.x >= 4.))) {
        floor_color = oak(p, half_pixel);
        surface = .54;
    } else {
        bool meeting = p.y < -4. && (upstairs || p.x >= 6.);
        vec3 paint = meeting ? mix(dye, carpet, .36) : carpet;
        floor_color = wool(p, paint, aa);
    }
    vec2 wall = vec2(16.,12.) - abs(p);
    floor_color *= .77 + .23 * smoothstep(0., .32, min(wall.x, wall.y));
    if (OUTPUT_IS_SRGB) {
        floor_color = pow(floor_color, vec3(1. / 2.2));
    }
    ALBEDO = floor_color;
    ROUGHNESS = surface;
    SPECULAR = .19;
}
