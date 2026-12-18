shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// A narrow, camera-readable ribbon between the solved paw and the matching
// point on the glass. Its ends remain in 3D when the camera moves.
uniform vec3 target;
uniform float energy;

varying vec2 along;
void vertex() {
    along = vec2(UV.x*1.18-.09,UV.y*2.-1.);
    vec3 segment = mat3(MODELVIEW_MATRIX)*target;
    vec3 point = MODELVIEW_MATRIX[3].xyz + segment*along.x;
    vec2 normal = vec2(-segment.y,segment.x)/max(.001,length(segment.xy));
    point.xy += normal*(.095*along.y);
    POSITION = PROJECTION_MATRIX*vec4(point,1.);
}

void fragment() {
    float t = along.x;
    float d = abs(along.y);
    float aa = fwidth(d);
    float inside = smoothstep(-.01,.09,t)*(1.-smoothstep(.91,1.01,t));
    float pulse = fract(t*4.-TIME*2.9);
    float spark = exp2(-105.*(pulse-.5)*(pulse-.5));
    float thread = 1.-smoothstep(.019,.027+aa,d);
    float light = exp2(-19.*d*d);
    float tip = exp2(-4.1*(128.*t*t+d*d));
    float power = inside*(thread*(.21+.8*spark)+light*(.063+.39*spark))+tip;
    ALBEDO = mix(vec3(.04,1.1,1.31),vec3(.78,1.7,1.98),spark+tip*.2);
    ALPHA = power*energy;
}
