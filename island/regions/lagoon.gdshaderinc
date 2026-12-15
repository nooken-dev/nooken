uniform int region_id = 0;

vec3 region_water(vec3 original, float edge, float swell_level, vec2 p, float t) {
    if (region_id==0) return original;
    vec3 shallow=vec3(.26,.778,.584);
    vec3 middle=vec3(.015,.589,.58);
    vec3 deep=vec3(.012,.314,.592);
    if (region_id==2) {
        shallow=vec3(.122,.472,.41);
        middle=vec3(.024,.289,.344);
        deep=vec3(.022,.144,.278);
    } else if (region_id==3) {
        shallow=vec3(.359,.533,.313);
        middle=vec3(.13,.367,.324);
        deep=vec3(.028,.224,.297);
    } else if (region_id==4) {
        shallow=vec3(.107,.347,.365);
        middle=vec3(.047,.214,.312);
        deep=vec3(.039,.103,.218);
    }
    vec3 lagoon=mix(shallow,middle,smoothstep(.166,2.47,edge));
    vec3 sea=mix(lagoon,deep,smoothstep(1.021,9.292,edge+2.33*swell_level));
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
