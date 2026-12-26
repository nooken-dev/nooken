// Shared grain for painted wood, tiles, vegetation and water.
float paint_seed(vec2 p) {
    vec3 q = fract(p.xyx * vec3(.1031, .1030, .0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float paint_noise(vec2 p) {
    // Add offsets as integers. A fused float add and multiply can otherwise
    // give the same corner two different seeds on opposite sides of a seam.
    ivec2 i = ivec2(floor(p));
    vec2 f = fract(p);
    f = f*f*(3. - 2.*f);
    float a = paint_seed(vec2(i));
    float b = paint_seed(vec2(i + ivec2(1, 0)));
    float c = paint_seed(vec2(i + ivec2(0, 1)));
    float d = paint_seed(vec2(i + ivec2(1)));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}
