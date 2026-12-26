// Godot's WebGL path normally adds the sun's shadowed contribution after
// converting the other lights to sRGB. Combine the Moon's two directions
// and ambient light in one linear pass so ACES sees the whole exposure.
varying vec3 lunar_glow;
varying float lunar_specular;

vec3 lunar_linear(vec3 color) {
    return mix(color / 12.92, pow((color + .055) / 1.055, vec3(2.4)), step(vec3(.04045), color));
}

vec3 lunar_srgb(vec3 color) {
    return max(vec3(0.), 1.055 * pow(max(vec3(0.), color), vec3(1. / 2.4)) - .055);
}

// Burley diffuse, GGX highlight and Schlick Fresnel, in view space.
vec3 sunlit(vec3 n, vec3 v, vec3 l, vec3 base, float rough, vec3 f0) {
    float nl = max(0., dot(n, l));
    float nv = max(.001, dot(n, v));
    vec3 half_angle = normalize(l + v);
    float nh = max(0., dot(n, half_angle));
    float lh = max(0., dot(l, half_angle));
    float edge = 2. * rough * lh * lh - .5;
    vec3 diffuse = base * (1. + edge * pow(1. - nl, 5.)) * (1. + edge * pow(1. - nv, 5.));
    float a = max(.035, rough * rough);
    float d = nh * nh * (a * a - 1.) + 1.;
    float visibility = .5 / max(.001, mix(2. * nl * nv, nl + nv, a));
    vec3 fresnel = mix(f0, vec3(1.), pow(1. - lh, 5.));
    return nl * (diffuse + fresnel * visibility * a * a / (d * d));
}

void light() {
    vec3 matte = ALBEDO * (1. - METALLIC);
    vec3 f0 = mix(vec3(.16 * lunar_specular * lunar_specular), ALBEDO, METALLIC);
    // Cinematic lighting from Moon.globe.relight. The base light is the
    // shadow-casting sun, the second direction is the game's blue rim.
    vec3 ambient = lunar_linear(vec3(154., 174., 255.) / 255.) * .41;
    vec3 edge = lunar_linear(vec3(129., 202., 255.) / 255.) * .76;
    vec3 back = mat3(VIEW_MATRIX) * vec3(.47932, .51504, -.71063);
    vec3 light_sum = ambient * matte + lunar_glow;
    light_sum += LIGHT_COLOR * (ATTENUATION / PI) * sunlit(NORMAL, VIEW, LIGHT, matte, ROUGHNESS, f0);
    light_sum += edge * sunlit(NORMAL, VIEW, back, matte, ROUGHNESS, f0 * .41);
    SPECULAR_LIGHT += light_sum;
}
