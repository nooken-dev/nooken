shader_type spatial;

uniform float projection : hint_range(0., 1.) = 1.;
varying vec3 point;

void vertex() {
    point = VERTEX;
}

float spill(float offset, float scale) {
    float x = offset * scale;
    return exp(-x * x);
}

void fragment() {
    float charge = smoothstep(0., .28, projection);
    float radius = length(point.xz);
    float aa = max(fwidth(radius), .0001);
    float gloss = COLOR.a;
    vec3 metal = OUTPUT_IS_SRGB ? COLOR.rgb : pow((COLOR.rgb + .055) / 1.055, vec3(2.4));
    vec3 light = vec3(0.);
    vec3 mint = vec3(.287, 1., .95);
    vec3 amber = vec3(1., .29, .035);
    float edge = 1. - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0., 1.);

    // Copper reflections on the rolled edges and in the lamp recesses.
    if (point.y < .675) {
        float side = abs(abs(point.x) - abs(point.z));
        float port = max(0., side - .40);
        float slot = spill(port, 7.) * spill(point.y - .233, 12.);
        float badge = length(point.xy - vec2(0., .355));
        float note = point.z > 1.9 ? spill(badge - .17, 9.) + .54 * spill(badge, 9.) : 0.;
        light += amber * (.43 * slot + .21 * note) * (.36 + .64 * charge);
        metal *= .56 + .44 * smoothstep(.04, .27, point.y);
    } else {
        light += mint * .084 * spill(radius - 1.73, 15.) * charge;
    }

    if (gloss < .01) {
        light += metal * (COLOR.r > COLOR.b ? .35 + 1.76 * charge : 1.9 * charge);
        metal *= .12;
    } else if (gloss > .99) {
        // A circular diffuser with a bright beveled rim and an inner track.
        float rim = 1. - smoothstep(.012, .012 + aa, abs(radius - 1.613));
        float track = 1. - smoothstep(.009, .009 + aa, abs(radius - 1.044));
        float halo = .32 * spill(radius - 1.596, 8.) + .19 * spill(radius - 1.05, 10.);
        float sweep = spill(radius - projection * 2.22, 8.);
        light = mint * (.218 + .093 * edge + halo + .95 * rim + .48 * track + sweep) * charge;
        light += vec3(.35, .35, .29) * (rim + .7 * track) * charge;
    }
    light += vec3(.095, .077, .068) * gloss * edge * edge;
    ALBEDO = metal;
    SPECULAR = gloss > .99 ? .13 : .5;
    ROUGHNESS = gloss > .99 ? .54 : mix(.84, .24, gloss);
    METALLIC = gloss > .99 ? .01 : smoothstep(.3, .9, gloss) * .61;
    EMISSION = light;
}
