shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Three pigment regions over the baked feather colours and local occlusion.
uniform vec3 mantle : source_color = vec3(.75,.48,.25);
uniform vec3 primaries : source_color = vec3(.32,.24,.28);
uniform vec3 bib : source_color = vec3(.93,.59,.25);
uniform float dusk = .0;
instance uniform vec4 pose = vec4(.0); // peck, takeoff, step, blink
instance uniform vec4 intent = vec4(.0); // gaze, wingbeat, calling, head tilt
instance uniform float phase = .0;
varying flat int pigment;

mat2 turn(float a) {
    return mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)));
}

void vertex() {
    pigment=int(round(UV.x*32.));
    int group=int(round(UV.y));
    vec3 p=VERTEX;
    vec3 n=NORMAL;
    float spread=pose.y;
    if (group==5 || group==6) {
        // Heel stays near the hip as each foot lifts. Fold both feet back
        // under the tail once the wings have opened.
        float side=group==5 ? -1. : 1.;
        float low=1.-smoothstep(.021,.099,p.y);
        p.y+=low*.025*max(.0,side*pose.z);
        p.z+=low*.033*side*pose.z;
        mat2 tuck=turn(1.22*spread);
        p.yz=tuck*(p.yz-vec2(.111,.003))+vec2(.111,.003);
        n.yz=tuck*n.yz;
    } else {
        if (group==1 || group==2 || group==8) {
            if (group==2) {
                p.y=mix(p.y,.297,.942*pose.w);
            }
            if (group==8) {
                p.y-=intent.z*.023*smoothstep(.168,.274,p.z);
            }
            vec3 pivot=vec3(.0,.263,.072);
            p-=pivot;
            mat2 look=turn(-intent.x*(1.-.773*pose.x));
            mat2 tilt=turn(intent.w*(1.-pose.x));
            p.xy=tilt*p.xy;
            n.xy=tilt*n.xy;
            p.xz=look*p.xz;
            n.xz=look*n.xz;
            p+=pivot;
        } else if (group==3 || group==4) {
            // Roll each folded panel flat, sweep the feathers outward about
            // the shoulder, then apply the lift stroke and spanwise flex.
            float side=group==3 ? -1. : 1.;
            vec3 hinge=vec3(.092*side,.194,.055);
            p-=hinge;
            mat2 roll=turn(1.33*side*spread);
            mat2 extend=turn(1.435*side*spread);
            p.xy=roll*p.xy;
            n.xy=roll*n.xy;
            p.xz=extend*p.xz;
            n.xz=extend*n.xz;
            float tip=smoothstep(.07,.31,abs(p.x));
            mat2 flap=turn(side*spread*(intent.y-.112*tip));
            p.xy=flap*p.xy;
            n.xy=flap*n.xy;
            p+=hinge;
        } else if (group==7) {
            mat2 wag=turn(.099*sin(TIME*4.37+phase)+spread*.172);
            p.yz=wag*(p.yz-vec2(.182,-.12))+vec2(.182,-.12);
            n.yz=wag*n.yz;
        }
        mat2 peck=turn(.82*pose.x-.12*spread);
        p.yz=peck*(p.yz-vec2(.134,.012))+vec2(.134,.012);
        n.yz=peck*n.yz;
        p.y+=.0028*sin(TIME*4.28+phase);
    }
    VERTEX=p;
    NORMAL=n;
}

void fragment() {
    vec3 color=COLOR.rgb;
    if (pigment==1) color*=mantle;
    if (pigment==2) color*=primaries;
    if (pigment==3) color*=bib;
    ALBEDO=color;
    ROUGHNESS=pigment==4 ? .235 : .773;
    SPECULAR=pigment==4 ? .238 : .055;
    EMISSION=color*(pigment==6 ? .534 : .114)*(1.-.718*dusk);
}
