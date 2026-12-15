shader_type spatial;
render_mode diffuse_burley;
varying vec3 part;

// A small burnished print bed. The shared 48-segment cylinder becomes a
// rounded rectangle with a rolled upper edge and a dark rubber foot.
void vertex() {
    vec2 d = 2.0 * VERTEX.xz;
    if (dot(d, d) > 0.01) {
        float norm = pow(dot(pow(abs(d), vec2(7.0)), vec2(1.0)), 1.0 / 7.0);
        vec2 p = d / norm;
        float lip = 1.0 - 0.046 * smoothstep(0.30, 0.50, VERTEX.y);
        float foot = 0.93 + 0.07 * smoothstep(-0.50, -0.30, VERTEX.y);
        VERTEX.xz = 0.5 * p * lip * foot;
        if (abs(NORMAL.y) < 0.25) {
            NORMAL.xz = normalize(sign(p) * pow(abs(p), vec2(6.0)));
        }
    }
    part = VERTEX * vec3(0.54, 0.064, 0.37);
}

void fragment() {
    vec3 slate = vec3(0.061, 0.115, 0.131);
    vec3 gold = vec3(0.89, 0.47, 0.115);
    vec3 body = mix(vec3(0.022, 0.031, 0.044), slate, smoothstep(-0.023, -0.015, part.y));
    float band = smoothstep(0.010, 0.013, part.y) * (1.0 - smoothstep(0.024, 0.027, part.y));
    body = mix(body, gold, band);
    if (part.y > 0.0318) {
        vec2 q = part.xz / 0.055;
        vec2 edge = abs(fract(q + 0.5) - 0.5) / max(vec2(0.035), fwidth(q));
        float grid = (1.0 - smoothstep(0.0, 0.57, min(edge.x, edge.y))) *
            (1.0 - smoothstep(0.15, 0.56, length(fwidth(q))));
        body = mix(slate, vec3(0.30, 0.52, 0.47), grid * 0.63);
        float screw = length(abs(part.xz) - vec2(0.224, 0.141));
        body = mix(body, gold, 1.0 - smoothstep(0.007, 0.012, screw));
    }
    ALBEDO = body;
    ROUGHNESS = mix(0.61, 0.34, band);
}
