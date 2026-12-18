shader_type spatial;

// An opaque print in the enamel. Only the rear cap has UVs inside the logo.
uniform sampler2D logo : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 logo_rect = vec4(0.0);
uniform vec2 logo_scale = vec2(1.0);
uniform vec2 back_aspect = vec2(1.0);
varying vec2 stamp;

void vertex() {
    // Gentle top-to-bottom shading across the otherwise flat molded panel.
    if (UV.x >= 0.0) {
        COLOR.rgb *= mix(1.17, 0.88, UV.y);
    }
    stamp = (UV - 0.5) * back_aspect * logo_scale / 0.26;
}

void fragment() {
    ALBEDO = COLOR.rgb;
    ROUGHNESS = 0.48;
    if (logo_rect.z > 0.0 && max(abs(stamp.x), abs(stamp.y)) < 0.5) {
        vec4 ink = texture(logo, logo_rect.xy + (stamp + 0.5) * logo_rect.zw);
        float tone = dot(ink.rgb, vec3(0.2126, 0.7152, 0.0722));
        vec3 pigment = mix(vec3(tone), ink.rgb, 0.72);
        ALBEDO = mix(COLOR.rgb, pigment, 0.5 * ink.a);
        ROUGHNESS += 0.16 * ink.a;
    }
}
