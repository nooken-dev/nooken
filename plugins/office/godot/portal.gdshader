shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;

uniform float strength = 0.;
uniform float opening = 0.;

void fragment() {
    vec2 edge = min(UV,1. - UV);
    float trim = max(exp(-edge.x * 56.),exp(-edge.y * 47.));
    float run = .5 + .5 * sin(23. * UV.y - TIME * 7. + UV.x * 9.);
    vec2 column = vec2(UV.x * 13.,UV.y * 11.);
    column.y += TIME * (1.5 + fract(floor(column.x) * .754) * 3.);
    vec2 cell = floor(column);
    vec2 p = fract(column) - vec2(.2 + .6 * fract(dot(cell,vec2(.639,.361))),.5);
    float embers = exp(-dot(p * vec2(1.,.57),p * vec2(1.,.57)) * 210.);
    float shimmer = .09 + .18 * (1. - UV.y) + .15 * run * trim;
    ALBEDO = mix(vec3(.92,.44,.12),vec3(1.45,1.22,.59),clamp(trim + embers,0.,1.));
    ALPHA = strength * (trim * .81 + opening * (embers * .62 + shimmer));
}
