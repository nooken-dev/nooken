// Four random numbers per instance. X/Z are fixed on a world-space tile.
// Re-centering wraps only the outer, already faded edge of the field.
uniform vec2 focus = vec2(.0);
uniform float evening = .0;
uniform sampler2D weather_cover : hint_default_black, repeat_disable, filter_nearest;
const float FIELD = 34.;
const float HEIGHT = 9.25;

vec2 field_position(vec4 sample_data) {
    return focus+mod(sample_data.xy*FIELD-focus+FIELD*.5,vec2(FIELD))-FIELD*.5;
}

float field_weight(vec2 p) {
    vec2 d=abs(focus-p);
    return 1.-smoothstep(12.1,16.81,max(d.x,d.y));
}

vec4 field_cover(vec2 p) {
    return textureLod(weather_cover,p/48.+.5,0.);
}

float rain_rate(vec4 k) {
    return .91+.452*k.w;
}

