// The camera may be above the open roof or outside a cut-away wall. Only
// rays leaving the room through a visible pane can reach the waterfront.
// Each run stores its signed wall plane in xy and its span along it in zw.
uniform vec4 panes[7];
uniform int pane_count;
uniform vec2 glass_height;

bool through_glass(vec3 eye, vec3 ray, float reach) {
    for (int i=0; i<pane_count; i++) {
        vec4 pane=panes[i];
        vec2 outward=sign(pane.xy);
        float speed=dot(outward,ray.xz);
        float gap=dot(outward,pane.xy-eye.xz);
        if (speed<=0. || gap<=0. || gap>=speed*reach) continue;
        vec3 hit=eye+ray*(gap/speed);
        float along=pane.x==0. ? hit.x : hit.z;
        if (along>=pane.z && along<=pane.w && hit.y>=glass_height.x && hit.y<=glass_height.y)
            return true;
    }
    return false;
}
