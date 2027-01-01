shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;

varying vec3 lens_local;

void vertex() {
    lens_local = VERTEX;
}

void fragment() {
    vec3 n = normalize(NORMAL);
    vec3 local = normalize(lens_local);
    vec3 eye = normalize(VIEW);
    vec3 key = normalize(mat3(VIEW_MATRIX) * vec3(-.55, .85, .72));
    vec3 fill = normalize(mat3(VIEW_MATRIX) * vec3(.72, .20, -.40));
    float rim = pow(1.0 - max(dot(n, eye), 0.0), 3.6);
    float highlight = max(dot(n, normalize(eye + key)), 0.0);
    float bounce = max(dot(n, normalize(eye + fill)), 0.0);
    float horizon = smoothstep(-.18, .28, local.y);
    float stripe = (local.y + .11 + local.x * .13) * 7.8;
    float belt = exp(-stripe * stripe);
    vec3 glass = mix(vec3(.14, .26, .37), vec3(.29, .27, .49), horizon);
    glass += vec3(.49, .78, .83) * smoothstep(.57, .985, local.z);
    glass += vec3(.23, .26, .35) * pow(highlight, 8.0);
    glass += vec3(.67, .78, .90) * pow(highlight, 94.0);
    glass += vec3(.16, .31, .35) * pow(bounce, 17.0);
    glass += vec3(.08, .18, .22) * belt + vec3(.29, .53, .63) * rim;
    ALBEDO = OUTPUT_IS_SRGB ? glass : pow((glass + .055) / 1.055, vec3(2.4));
}
