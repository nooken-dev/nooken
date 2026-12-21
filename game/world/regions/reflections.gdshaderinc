// Static colour and front-depth projections from the authored meshes. The
// reflected ray and its wave distortion are evaluated in world coordinates.
// No screen copy, extra camera, render pass, or dynamic reflection buffer.
uniform sampler2D harbour_map : hint_default_black, filter_linear_mipmap, repeat_disable;
uniform vec4 berths[5];
uniform vec2 landmark_position=vec2(.0);
uniform bool harbour_reflections=false;

// Upper sheet stores premultiplied colour and coverage. Lower sheet stores
// depth and lantern brightness. Leave room for mip filtering across tiles.
vec2 harbour_uv(int slot,vec2 point,vec3 dimensions) {
    vec2 image=vec2(.5+point.x/dimensions.x,1.-(point.y-dimensions.z)/dimensions.y);
    if (min(image.x,image.y)<.0 || max(image.x,image.y)>1.) return vec2(.009,.008);
    vec2 origin=vec2(float(slot%2),float(slot/2));
    return (origin+clamp(image,vec2(.016,.032),vec2(.984,.968)))*vec2(.5,.125);
}

void reflect_view(inout vec3 sea,inout float lantern,int slot,vec2 p,vec2 eye,
                  float height,vec2 chop,float wave,vec3 dims) {
    bool headland=slot<5;
    bool pier=slot==7;
    float sign_z=headland ? 1. : sign(eye.y);
    float d=p.y*sign_z;
    float view=(eye.y-p.y)*sign_z;
    float reach=headland ? 14. : 6.84;
    if (view<.16 || d<-.41 || d>reach) return;
    vec2 slope=vec2(p.x-eye.x,height)/view;
    float angle=1.-smoothstep(.83,1.763,abs(slope.x));
    float skim=1.-smoothstep(.721,2.322,slope.y);
    float count=angle*skim*(1.-smoothstep(reach*.54,reach,d));
    if (count<.012) return;
    float top=headland ? -.83 : (pier ? -.453 : .0);
    vec2 origin=vec2(p.x,top);
    // Correct reflection distance for the relief of the cliff, bridge or hull.
    // Apertures like the underside of a bridge stay transparent.
    float datum=headland ? 1.396 : (pier ? 1.236 : .42);
    vec2 ray=slope+chop*(headland ? 1. : .48);
    vec2 q=origin+ray*max(.0,d-datum);
    float lod=clamp(.558+view*.069+d*.064+(headland ? .0 : .379),.449,2.66);
    vec2 attr_offset=vec2(.0,.5);
    vec4 probe=textureLod(harbour_map,harbour_uv(slot,q,dims)+attr_offset,lod);
    float depth_value=probe.r/max(.04,probe.a);
    float valid=smoothstep(.167,.879,probe.a);
    float face=mix(datum,(depth_value-.445)*15.873,valid*.55);
    float travel=d-face;
    vec2 at=origin+ray*max(.0,travel);
    vec4 reflection=textureLod(harbour_map,harbour_uv(slot,at,dims),lod);
    float mask=reflection.a*smoothstep(-.56,.29,travel);
    float visibility=count*(1.-.467*precipitation.x);
    float glimmer=.421+.137*wave;
    vec3 tint=reflection.rgb/max(.05,reflection.a)*vec3(.755,.803,.872)+sea*.099;
    tint=mix(tint,vec3(.463,.58,.677),.237*precipitation.y);
    sea=mix(sea,tint,mask*visibility*glimmer);
    if (evening>.12) {
        vec2 rough=q+vec2(chop.x*.349,abs(chop.y)*max(.0,d)*1.419);
        float trail=textureLod(harbour_map,harbour_uv(slot,rough,dims)+attr_offset,lod+.28).g;
        float warm=max(probe.g,trail*.846);
        lantern+=smoothstep(.027,.648,warm)*visibility*(.215+.78*smoothstep(.175,.784,wave));
    }
}

float reflected_harbour(inout vec3 sea,vec2 p,vec3 camera,vec3 swell_field,float time) {
    float glow=.0;
    float height=max(.098,camera.y+.83);
    float wave=swell_field.z;
    vec3 v=swell_field-.5;
    float line=sin(14.11*p.y+1.719*p.x+v.y*6.22+time*2.49);
    vec2 chop=vec2(v.z*.147+v.y*.055,v.z*.249+v.y*.138+line*.031);
    chop*=1.+.532*precipitation.x;
    if (p.y< -17. && abs(p.x)<22.) {
        reflect_view(sea,glow,region_id,p-landmark_position,camera.xz-landmark_position,
                    height,chop,wave,vec3(22.,10.5,-1.));
    }
    if (p.y>18.8 && p.y<30. && abs(p.x)<9.) {
        reflect_view(sea,glow,7,vec2(p.y-24.38,-p.x),vec2(camera.z-24.38,-camera.x),
                    height,chop,wave,vec3(10.4,3.6,-1.));
    }
    int berth=p.y>18. ? (p.x<6. ? 0 : 2) : (p.x< -22. ? 3 : (p.x>20. ? 4 : 1));
    vec4 boat=berths[berth];
    vec2 delta=p-boat.xy;
    if (dot(delta,delta)<52.) {
        bool skiff=berth==0;
        float a=boat.z-(skiff ? 1.570796 : .0);
        mat2 frame=mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)))/boat.w;
        reflect_view(sea,glow,skiff ? 6 : 5,frame*delta,frame*(camera.xz-boat.xy),
                    height/boat.w,chop,wave,vec3(4.6,skiff ? 2.5 : 4.6,-.5));
    }
    return glow;
}
