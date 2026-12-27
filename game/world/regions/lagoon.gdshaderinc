uniform int region_id = 0;

// Bay supplies each region's palette before the moving shelf is painted.
// Keep that coastline intact underneath Coral Cove's caustics.
vec3 region_water(vec3 sea, float edge, vec2 p, float t) {
    if (region_id==1) {
        float fade=1.-smoothstep(.037,.134,length(fwidth(p)));
        float rays=sin(6.841*p.x+.86*t+1.184*sin(p.y*2.84));
        rays+=sin(5.859*p.y-.54*t+.947*cos(p.x*4.121));
        rays+=.73*sin(3.117*p.x+2.78*p.y+t*.773);
        float lines=1.-smoothstep(.0,.294,abs(rays));
        sea+=vec3(.057,.096,.071)*lines*fade*(1.-smoothstep(.891,5.23,edge));
    }
    return sea;
}
