shader_type spatial;
render_mode diffuse_burley;
// Scale marks, two fine gilt hoops and inset ivory enamel on the platter.
varying vec3 local;
uniform float radius = 1.0;

void vertex() {
    local = VERTEX / radius;
}

float rule(float line, float dist, float width) {
    float pixel = max(fwidth(dist), 0.0004);
    return 1.0 - smoothstep(width, width + pixel, abs(dist - line));
}

void fragment() {
    float dist = length(local.xz);
    float heading = atan(local.x, local.z) / TAU;
    float tick = abs(fract(heading * 72.0 + 0.5) - 0.5);
    float long_tick = step(abs(fract(heading * 12.0 + 0.5) - 0.5), 0.06);
    float reach = mix(0.946, 0.915, long_tick);
    vec3 enamel = vec3(0.435, 0.375, 0.217) * (0.80 + 0.20 * smoothstep(0.20, 0.92, dist));
    vec3 brass = vec3(0.265, 0.153, 0.021);
    float trim = rule(0.887, dist, 0.0016) + rule(0.969, dist, 0.003);
    float marks = (1.0 - smoothstep(0.012, 0.023 + fwidth(tick), tick)) *
        smoothstep(reach, reach + 0.004, dist) * (1.0 - smoothstep(0.966, 0.969, dist));
    ALBEDO = mix(enamel, brass, clamp(trim + marks, 0.0, 1.0));
    ROUGHNESS = 0.62;
}
