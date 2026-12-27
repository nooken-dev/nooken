// Every grove keeps its painted value range and hand-baked occlusion. The
// local pigment shifts with the habitat, with a separate tint for conifers.
uniform int region_id = 0;
uniform sampler2D strokes : repeat_enable, filter_linear_mipmap;
instance uniform float canopy = .0;
varying flat float grove;

float grove_seed(vec2 world) {
    vec3 p=fract(world.xyx*vec3(.1123,.1361,.1699));
    p+=dot(p,p.yzx+31.7);
    return fract((p.x+p.z)*p.y);
}

vec3 region_leaves(vec3 original) {
    if (canopy>4.) return original;
    if (region_id==0) {
        if (canopy < .5) return original * vec3(.73,.82,.89);
        vec3 tint = mix(vec3(.51,.78,.96), vec3(1.33,1.11,.69), grove);
        return original*tint;
    }
    float high=max(original.r,max(original.g,original.b));
    if (canopy<.5) {
        if (region_id==1) return original*vec3(.817,1.01,1.18);
        if (region_id==2) return original*vec3(.826,.973,1.51);
        if (region_id==3) return mix(original,high*vec3(1.189,.803,.124),.453);
        return mix(original,high*vec3(.199,.747,.557),.719);
    }
    bool pine=canopy>1.5 && canopy<2.5;
    if (region_id==1) {
        vec3 tropical=mix(vec3(.117,.978,.438),vec3(.381,1.067,.164),grove);
        return mix(original,high*tropical,pine?.521:.707);
    }
    if (region_id==2) {
        vec3 mountain=mix(vec3(.103,.766,.578),vec3(.293,.931,.316),grove);
        return mix(original,high*mountain,pine?.893:.638);
    }
    if (region_id==3) {
        if (pine) return mix(original,high*vec3(.498,.754,.397),.719);
        vec3 russet=mix(vec3(1.439,.136,.029),vec3(1.619,.434,.034),smoothstep(.1,.53,grove));
        russet=mix(russet,vec3(1.582,.808,.048),smoothstep(.524,.903,grove));
        return min(vec3(1.02),high*russet);
    }
    vec3 shadow=mix(vec3(.149,.616,.691),vec3(.27,.807,.451),grove);
    return mix(original,high*shadow,pine?.928:.793);
}
