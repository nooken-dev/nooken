shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;

// Project the brushwork onto the sculpt in local millimetres. XY moves the
// irises, Z closes the lids, W lifts the smile and cheeks.
uniform vec4 expression = vec4(0.);
const vec2 IRIS_RADII = vec2(24., 27.);
varying vec3 point;

void vertex() {
    point = VERTEX * 1000.;
}

float ink(float inside, float feather) {
    return smoothstep(-feather, feather, inside);
}

float oval(vec2 p, vec2 radii, float feather) {
    return ink((1. - length(p / radii)) * min(radii.x, radii.y), feather);
}

float wash(vec2 offset, vec2 radii) {
    vec2 q = offset / radii;
    return exp(-dot(q, q));
}

float flick(vec2 p, vec2 base, vec2 tip, float radius, float w) {
    vec2 line = tip - base;
    float t = clamp(dot(p - base, line) / dot(line, line), 0., 1.);
    return ink(radius * (1. - t) - distance(p, base + t * line), w);
}

vec3 iris(vec2 p, float width) {
    vec2 uv = p / IRIS_RADII;
    float r = length(uv);
    vec3 dark = vec3(.055, .085, .145);
    vec3 sea = mix(vec3(.21, .96, .84), vec3(.018, .22, .32), smoothstep(-.81, .48, uv.y));
    float tide = ink(.79 - r, .09) * smoothstep(.0, .58, -uv.y);
    sea += vec3(.08, .08, .01) * tide;
    vec3 color = mix(dark, sea, ink((.88 - r) * 24., width));
    vec2 pupil = (uv - vec2(0., .10)) * vec2(1.1, .92);
    color = mix(color, dark, ink((.54 - length(pupil)) * 24., width));
    // A cool crescent and two narrow spokes in the lower iris.
    float arc = ink((.068 - abs(r - .71)) * 24., width);
    arc *= smoothstep(.23, .56, -uv.y) * smoothstep(-.69, -.36, uv.x);
    color = mix(color, vec3(.83, 1., .64), .87 * arc);
    vec2 spoke = vec2(abs(p.x) - 11., p.y + 14.);
    color = mix(color, vec3(.74, 1., .85), .65 * oval(spoke, vec2(1.25, 3.4), width));
    color += .24 * vec3(.19, .8, 1.) * wash(p + vec2(11., -9.), vec2(10.));
    // The same window of light is reflected on the left of both eyes.
    float key = oval(p + vec2(9., -10.), vec2(7.6, 7.2), width);
    vec2 flare = abs(p - vec2(12., -8.));
    float fill = ink(3.7 - .85 * flare.x - .6 * flare.y, width);
    float pin = oval(p - vec2(4., 14.), vec2(2.2), width);
    return mix(color, vec3(1., 1., .97), max(key, max(fill, pin)));
}

vec3 eye(vec3 skin, vec2 p, float w) {
    vec3 lash = vec3(.155, .077, .126);
    float side = sign(p.x);
    vec2 q = vec2(abs(p.x) - 63., p.y + 16.);
    float x = q.x / 42.;
    float arch = pow(max(0., 1. - x * x), .72);
    float blink = expression.z;
    float closed = -9. + 8. * arch + 3. * x;
    float top = mix(5. * x + 25. * arch, closed, blink);
    float bottom = mix(5. * x - (23. - 3.5 * expression.w) * arch, closed, blink);
    float span = 42. - abs(q.x);
    float opening = ink(min(span, min(top - q.y, q.y - bottom)), w) * (1. - smoothstep(.89, 1., blink));
    vec3 white = mix(vec3(.81, .77, .86), vec3(1., .995, .98), ink(top - q.y - 8., w));
    vec2 gaze = vec2(p.x - side * 58., q.y - 1.6) - expression.xy;
    vec3 glass = mix(white, iris(gaze, w), oval(gaze, IRIS_RADII, w));
    vec3 color = mix(skin, glass, opening);
    // Upper lash, fine lower waterline and a short pair of swept outer tips.
    float taper = smoothstep(-1., -.35, x);
    float corner = smoothstep(-2., 9., span);
    float lower = (.7 + 1.65 * smoothstep(.0, .55, x)) * corner;
    float upper = (1. + 4.2 * taper) * corner;
    float edge = ink(min(span, lower - abs(q.y - bottom)), w);
    color = mix(color, vec3(.39, .16, .17), edge * (.4 + .6 * taper));
    float lid = ink(min(span, upper - abs(q.y - top - upper * .35)), w);
    float tail = flick(q, vec2(35., mix(17., -1.6, blink)), vec2(51., mix(20., 4., blink)), 4.4, w);
    float tip = flick(q, vec2(30., mix(21., -.8, blink)), vec2(40., mix(32., 9., blink)), 3.7, w);
    color = mix(color, lash, max(lid, max(tail, tip)));
    // Thin upper crease and a tapered, lifted brow.
    float pen = 1.35 * smoothstep(0., 18., 33. - abs(q.x));
    float crease = ink(min(33. - abs(q.x), pen - abs(q.y - top - 12.)), w);
    color = mix(color, vec3(.60, .24, .21), crease * .55 * (1. - blink));
    float lift = expression.w * (2.5 + side * 1.5);
    float brow = q.y - (53. + lift + 10. * arch + 5. * x + 1.6 * side);
    float brush = 4.4 * sqrt(max(0., 1. - x * x)) * (1. - .32 * x);
    float stroke = ink(min(span, brush - abs(brow)), w);
    return mix(color, vec3(.34, .13, .14), stroke);
}

vec3 portrait(vec3 skin, vec2 p, float w) {
    // Soft, offset shadow from the central lock and the shorter split wisp.
    float center = (p.y - 4.) * .44 - abs(p.x - 19. + .27 * (p.y - 4.));
    float wisp = (p.y - 32.) * .39 - abs(p.x + 25. + .48 * (p.y - 32.));
    float sides = max(p.y + abs(.77 * p.x + 8.) - 108., abs(p.x) - 112.);
    float fringe = max(max(center, wisp), sides);
    skin = mix(skin, vec3(.85, .42, .34), .55 * ink(fringe, max(4., w)));
    vec2 cheek = vec2(abs(p.x) - 84., p.y + 59. - 4.5 * expression.w);
    float flush = wash(cheek, vec2(29., 15.));
    skin = mix(skin, vec3(1., .46, .41), .62 * flush);
    // A scatter of summer freckles and a little hatch of warm pink.
    float flecks = oval(cheek - vec2(-18., 1.), vec2(1.8), w);
    flecks += oval(cheek - vec2(-9., 5.), vec2(1.5), w);
    flecks += oval(cheek - vec2(-12., -4.), vec2(1.35), w);
    skin = mix(skin, vec3(.73, .28, .17), .75 * min(1., flecks));
    float slant = cheek.x - .46 * cheek.y - 8.;
    float hatch = min(abs(slant), abs(abs(slant) - 7.));
    float pen = ink(min(5. - abs(cheek.y), 1.2 - hatch), w);
    skin = mix(skin, vec3(.89, .26, .27), .6 * pen);
    // Tiny bridge gleam above an angular shadow under the nose.
    vec2 nose = p - vec2(0., -66.);
    skin = mix(skin, vec3(1., .57, .48), .4 * wash(nose, vec2(11., 10.)));
    float tip = flick(nose, vec2(1.5, -3.5), vec2(8., 1.), 3.1, w);
    skin = mix(skin, vec3(.72, .29, .22), tip);
    skin = mix(skin, vec3(1., .99, .88), oval(nose - vec2(-3., 3.), vec2(3.8, 2.6), w));
    // One corner turns up just a little farther than the other.
    float reach = 35. + 6.5 * expression.w;
    float x = p.x / reach;
    float curve = p.y + 105. - (8.5 + 5. * expression.w) * x * x - 1.9 * x;
    float lip = sqrt(max(0., 1. - x * x));
    skin = mix(skin, vec3(.97, .52, .49), .8 * wash(vec2(p.x, curve + 3.), vec2(23., 6.)));
    float smile = ink(min(reach - abs(p.x), (3.3 + expression.w) * lip - abs(curve)), w);
    skin = mix(skin, vec3(.33, .10, .15), smile);
    skin = mix(skin, vec3(1., .95, .81), .9 * oval(vec2(p.x - 1., curve + 8.), vec2(6., 1.6), w));
    return eye(skin, p, w);
}

void fragment() {
    vec3 n = normalize(NORMAL);
    vec3 light = normalize((VIEW_MATRIX * vec4(-4., 7., 4., 0.)).xyz + vec3(-.3, .48, .05));
    float sun = dot(n, light);
    float w = max(.2, .6 * max(fwidth(point.x), fwidth(point.y)));
    vec3 lit = vec3(1., .87, .741);
    vec3 shade = vec3(.97, .64, .535);
    // Preserve the warm return on the cheeks and under the little nose.
    float direct = ink(sun + .015, max(.055, fwidth(sun)));
    float bounce = .9 * smoothstep(67., 132., point.z);
    vec3 skin = mix(shade, lit, mix(direct, 1., bounce));
    skin += vec3(.018, .042, .057) * (sun - .4);
    float rim = dot(n, normalize(VIEW));
    skin = mix(vec3(.79, .38, .30), skin, smoothstep(.01, .25, rim));
    if (point.z > 20.) {
        skin = mix(skin, portrait(skin, point.xy, w), smoothstep(20., 66., point.z));
    }
    ALBEDO = OUTPUT_IS_SRGB ? skin : pow(max((skin + .055) / 1.055, vec3(0.)), vec3(2.4));
}
