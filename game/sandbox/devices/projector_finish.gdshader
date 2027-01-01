shader_type spatial;

// The brushed alloy, plaster and light pipes share a single draw call.
varying vec3 device_position;

void vertex() {
    device_position = VERTEX;
}

vec3 linear_color(vec3 pigment) {
    return OUTPUT_IS_SRGB ? pigment : pow((pigment + .055) / 1.055, vec3(2.4));
}

float halo(float distance_to_center, float falloff) {
    float radius = distance_to_center * falloff;
    return exp(-radius * radius);
}

void fragment() {
    vec3 p = device_position;
    vec3 base = linear_color(COLOR.rgb);
    float polish = COLOR.a;
    float occlusion = 1.;
    vec3 spill = vec3(0.);
    if (p.y < .19) {
        // Ground each support and the short-throw projector on the cap.
        vec2 fitting = max(abs(vec2(abs(p.x), p.z) - vec2(2.03, -1.194)) - vec2(.222, .25), 0.);
        vec2 emitter = max(abs(p.xz - vec2(1.96, .93)) - vec2(.32, .29), 0.);
        float contact = max(halo(length(fitting), 8.), halo(length(emitter), 8.));
        occlusion -= .64 * contact;
        spill += vec3(.22, .064, .008) * halo(p.y - .105, 41.);
    }
    // Light from the recessed bars spills onto the edges of their channels.
    if (p.z < -1. && p.y > .28) {
        float post = halo(abs(p.x) - 2.03, 15.) * halo(p.z + 1.072, 12.);
        float nose = dot(p.yz - vec2(2.82, -1.53), vec2(.189, .982));
        float rail = halo(abs(p.x) - 2.325, 15.) * halo(nose - .083, 12.);
        spill += vec3(.31, .073, .011) * mix(post, rail, smoothstep(1.37, 1.54, p.y));
    }
    if (polish < .01) {
        spill += base * 1.43;
    }
    // Restrained reflections on the alloy stay visible from the back, too.
    float rim = 1. - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0., 1.);
    spill += vec3(.068, .059, .054) * polish * rim * rim;
    ALBEDO = base * occlusion;
    METALLIC = smoothstep(.38, .88, polish) * .48;
    ROUGHNESS = mix(.79, .225, polish);
    EMISSION = spill;
}
