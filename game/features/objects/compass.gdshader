shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D favicon : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
varying vec3 globe_point;

void vertex() {
    globe_point = VERTEX;
}

void fragment() {
    vec3 direction = normalize(globe_point);
    float longitude = atan(direction.x, direction.z + 0.00001);
    float latitude = asin(clamp(direction.y, -1.0, 1.0));
    // Four impressions keep a mark in sight from either side of the shelf.
    vec2 ink_at = vec2((fract(longitude / (TAU * 0.25) + 0.5) - 0.5) * (TAU * 0.25), -latitude);
    vec2 corners = abs(ink_at) - vec2(0.40);
    float edge = length(max(corners, vec2(0.0))) + min(max(corners.x, corners.y), 0.0) - 0.19;
    // Derive the texture footprint before wrapping the angle across the seam.
    vec2 dx = dFdx(direction.xz);
    vec2 dy = dFdy(direction.xz);
    vec2 slope = vec2(direction.z, -direction.x) / max(dot(direction.xz, direction.xz), 0.01);
    vec2 angle_gradient = vec2(dot(dx, slope), dot(dy, slope));
    float fade = max(fwidth(latitude) + abs(angle_gradient.x) + abs(angle_gradient.y), 0.005);
    float badge = 1.0 - smoothstep(-fade, fade, edge);
    vec2 icon_uv = ink_at / 0.98 + 0.5;
    vec4 ink = textureGrad(favicon, clamp(icon_uv, vec2(0.0), vec2(1.0)),
        vec2(angle_gradient.x, -dFdx(latitude)) / 0.98,
        vec2(angle_gradient.y, -dFdy(latitude)) / 0.98);
    float inside = step(0.0, icon_uv.x) * step(0.0, icon_uv.y) * step(icon_uv.x, 1.0) * step(icon_uv.y, 1.0);
    vec4 average = textureLod(favicon, vec2(0.5), 6.0);
    vec3 ceramic = mix(vec3(0.32, 0.46, 0.54), average.rgb, 0.60);
    float brightness = dot(average.rgb, vec3(0.2126, 0.7152, 0.0722)) / max(average.a, 0.15);
    vec3 enamel = mix(vec3(0.94, 0.92, 0.84), vec3(0.13, 0.17, 0.22), smoothstep(0.65, 0.9, brightness));
    ALBEDO = mix(ceramic, mix(enamel, ink.rgb, ink.a * inside), badge);
    ROUGHNESS = 0.54;
    SPECULAR = 0.30;
}
