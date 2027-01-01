shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;

#include "res://sandbox/band/scan.gdshaderinc"

void vertex() {
    // Keep the interference bands continuous across independently moving joints.
    height = dot(height_axis, MODEL_MATRIX * vec4(VERTEX, 1.));
}

vec3 linear_pigment(vec3 pigment) {
    return mix(pigment / 12.92, pow((pigment + .055) / 1.055, vec3(2.4)),
        step(vec3(.04045), pigment));
}

void fragment() {
    vec3 n = normalize(NORMAL);
    vec3 key = normalize(mat3(VIEW_MATRIX) * vec3(-.5, .85, .56));
    float facing = dot(n, key);
    float antialias = max(fwidth(facing) * .65, .025);
    float light = smoothstep(.2 - antialias, .2 + antialias, facing);
    vec3 pigment = COLOR.rgb * mix(vec3(.68, .61, .76), vec3(1.), light);
    pigment += COLOR.rgb * COLOR.a * .12 * smoothstep(.78, .94, facing);
    if (hologram) {
        float distance = scan_distance();
        if (scan_hidden(distance)) discard;
        // Preserve the opaque depth of the instruments, limbs and facial detail.
        // Sky light and the cyan return from the platter meet at grazing angles.
        vec3 view = normalize(VIEW);
        float grazing = 1. - clamp(dot(n, view), 0., 1.);
        float rim = smoothstep(.26, .97, grazing) * mix(.07, 1., UV.x);
        float up = dot(n, mat3(VIEW_MATRIX) * vec3(0., 1., 0.));
        float bounce = smoothstep(.05, .91, -up);
        float low = 1. - smoothstep(.0, 1.28, height);
        float phase = height * 19.;
        float scan = (.5 + .5 * cos(phase * 6.283185)) * (1. - smoothstep(.20, .48, fwidth(phase)));
        vec3 diffuse = COLOR.rgb * mix(vec3(.43, .48, .68), vec3(1.1, 1.03, .98),
            smoothstep(-.75, .94, facing));
        float sheen = pow(max(dot(n, normalize(view + key)), 0.), 18.);
        pigment = mix(diffuse, vec3(.21, .64, .70), .17 + .25 * low);
        pigment += vec3(.19, .75, .77) * (.16 * bounce + .031 * scan + .18 * low);
        pigment += vec3(.70, 1., 1.) * (.13 * sheen + .61 * rim);
        float trace = smoothstep(-.44, -.02, distance) * (1. - smoothstep(.01, .13, distance));
        pigment = mix(pigment, vec3(.48, 1.15, 1.20), 1. - smoothstep(-.1, .02, distance));
        pigment += vec3(.36, .78, .84) * trace;
    }
    ALBEDO = OUTPUT_IS_SRGB ? pigment : linear_pigment(pigment);
}
