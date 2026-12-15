shader_type spatial;
render_mode unshaded, cull_back;

// LCD details remain legible when the whole panel occupies just a few pixels.
uniform int status = 0;
uniform float progress : hint_range(0., 1.) = 0.;
uniform vec3 accent : source_color = vec3(.28,.91,.76);
uniform bool has_image = false;
uniform sampler2D preview : source_color, filter_linear_mipmap, repeat_disable;

float stroke(vec2 p, vec2 a, vec2 b, float width) {
    vec2 axis = b - a;
    vec2 d = p - a - axis * clamp(dot(p - a,axis) / dot(axis,axis), 0., 1.);
    return 1. - smoothstep(width - .014, width + .014, length(d));
}

void fragment() {
    vec2 p = UV * vec2(2., 1.);
    vec3 ink = vec3(.88,1.,.96);
    vec3 col = mix(vec3(.011,.034,.071), vec3(.015,.112,.139), UV.y);
    if (status == 6) {
        // A linked bookmark, independent of the remote site's availability.
        vec2 t = p - vec2(1.,.5);
        mat2 rot = mat2(vec2(.826,.563),vec2(-.563,.826));
        t = rot*t;
        vec2 d = vec2(abs(t.x)-.33,t.y);
        float eye = abs(length(d - vec2(clamp(d.x,-.14,.14),0.)) - .18);
        float ring = 1.-smoothstep(.042,.066,eye);
        col = mix(col,accent,ring);
        col = mix(col,ink,stroke(t,vec2(-.238,0.),vec2(.238,0.),.046));
    } else if (status == 5) {
        float cross_mark = max(stroke(p,vec2(.806,.307),vec2(1.194,.693),.07),
                               stroke(p,vec2(1.194,.307),vec2(.806,.693),.07));
        col = mix(col,accent,cross_mark);
    } else if (status == 1 || status == 4) {
        float tick = max(stroke(p,vec2(.725,.531),vec2(.935,.714),.067),
                         stroke(p,vec2(.935,.714),vec2(1.29,.29),.067));
        col = mix(col,accent,tick);
    } else {
        if (has_image && p.x < .97) {
            vec4 art = texture(preview, clamp(p, vec2(0.), vec2(1.)));
            col = mix(col,art.rgb,art.a);
        } else {
            float body = step(abs(p.x-.5),.257)*step(abs(p.y-.578),.216);
            col = mix(col,accent,body*(.81+.19*cos(p.y*58.)));
            col = mix(col,ink,stroke(p,vec2(.19,.81),vec2(.81,.81),.036));
            col = mix(col,ink,stroke(p,vec2(.50,.12),vec2(.50,.288),.064));
        }
        float bars = max(stroke(p,vec2(1.12,.64),vec2(1.786,.64),.083),
                         stroke(p,vec2(1.12,.37),vec2(1.56,.37),.049));
        col = mix(col,vec3(.12,.28,.30),bars);
        col = mix(col,ink,stroke(p,vec2(1.12,.37),vec2(1.56,.37),.048));
        col = mix(col,accent,stroke(p,vec2(1.12,.64),vec2(1.121+.665*progress,.64),.082));
    }
    ALBEDO = col*1.16;
}
