shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never;

// Distances stay anchored to the stroke as the camera and Kitt move.
uniform vec3 stroke;

void fragment() {
    float s = UV.x;
    float t = stroke.z;
    float to_tip = stroke.y - s;
    float behind = s - stroke.x;
    float aa = max(fwidth(UV.y)*0.55, 0.008);
    float front = smoothstep(0.20,0.34,to_tip);
    float fade = smoothstep(0.03,0.42,behind) * front;
    float reveal = smoothstep(0.0,0.13,t-0.038*min(behind,5.0));
    float across = abs(UV.y);
    float tide = pow(0.5+0.5*cos(s*4.5-t*5.6), 5.0);
    float roll = 0.05*sin(s*5.4-t*4.7);
    // A fine mint thread with rounded enamel dashes and travelling glints.
    float dash = (fract((s-t*0.34)/0.43)-0.5)*0.43;
    float bead = length(vec2(max(abs(dash)-0.085,0.0)/0.145, across));
    float d = min(bead-0.29-roll, across-0.092);
    float edge = 1.0-smoothstep(0.12-aa,0.12+aa,d);
    float body = 1.0-smoothstep(-aa,aa,d);
    float halo = (1.0-smoothstep(0.26,1.0,across))*(0.3+0.18*tide);
    vec3 sea = vec3(0.008,0.235,0.203);
    vec3 enamel = mix(vec3(0.32,1.04,0.83), vec3(1.44,1.39,0.97), 0.5+0.5*tide);
    float spark = abs(fract(s*0.58-t*0.67)-0.5)*9.6 + across*0.85;
    float star = 1.0-smoothstep(0.43-aa,0.43+aa,spark);
    ALBEDO = mix(mix(sea, enamel, body),vec3(1.7,1.48,0.7),star);
    ALPHA = max(max(edge,halo),star) * fade * reveal;
}
