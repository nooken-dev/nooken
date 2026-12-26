shader_type spatial;
#include "res://assets/shaders/scenery_lighting.gdshaderinc"
render_mode diffuse_burley, cull_disabled, specular_schlick_ggx;

// A four-texel print per stitch and a mip chain keep small distant crests
// legible while leaving the square edges crisp near the camera.
uniform sampler2D embroidery : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 edging : source_color = vec3(.2,.7,.65);
uniform int piece = 0;

void vertex() {
    if (piece == 1) {
        // A crossbar cancels translation at the top. Two waves with
        // different periods leave shallow folds around the central mast.
        float phase = dot(MODEL_MATRIX[3].xz,vec2(1.33,.85));
        float t = TIME*2.03 + phase;
        float v = clamp(UV.y,0.,1.);
        float a = 10.3*UV.x + 2.9*v + t;
        float b = 17.8*UV.x - 3.1*v - t*.63;
        float lift = .025 + .030*sin(a) + .015*cos(b);
        VERTEX.z += v*lift;
        VERTEX.y += v*(.012*sin(t+UV.x*4.1) + .005*sin(b));
        VERTEX.x += v*v*.018*cos(.781*t);
        // Tilt the sewn edges with the wave and keep their sculpted normals.
        vec2 slope = vec2(v*(.267*sin(b)-.309*cos(a)),
                          lift+v*(.087*cos(a)+.0465*sin(b)));
        NORMAL = normalize(.864*NORMAL + vec3(slope*NORMAL.z,0.));
    }
}

void fragment() {
    float margin = piece == 1 ? .038 : .0;
    vec2 uv = (UV - margin) / (1. - 2.*margin);
    vec2 stitch = uv * 24.;
    vec2 dd = max(fwidth(stitch), vec2(.001));
    // Use derivative-aware edges so pixels don't sparkle as the camera pans.
    vec2 local = fract(stitch);
    vec2 band = min(vec2(1.), dd);
    vec2 aligned = floor(stitch) + .5 + max((local-1.)/band+.5,0.) - max(.5-local/band,0.);
    vec3 yarn = textureGrad(embroidery,aligned / 24.,dFdx(uv),dFdy(uv)).rgb;
    if (piece == 1) {
        vec2 e = min(UV, 1.-UV);
        float side = min(e.x, e.y);
        float aa = max(.0004,fwidth(side));
        float row = (e.x < e.y ? UV.y : UV.x) * 43.;
        float thread = (1.-smoothstep(.32,.44,abs(fract(row)-.5)))*
                       (1.-smoothstep(.003,.005+aa,abs(side-.018)))*
                       (1.-smoothstep(.33,.95,fwidth(row)));
        vec3 hem = mix(edging,vec3(1.,.85,.55),thread*.90);
        yarn = mix(hem,yarn,smoothstep(.038-aa,.038+aa,side));
    }
    if (piece != 2) {
        vec2 bed = smoothstep(vec2(.0),dd*.5 + .05,min(local,1.-local));
        float edge = (1.-bed.x*bed.y)*(1.-smoothstep(.13,.51,max(dd.x,dd.y)));
        vec2 silk = stitch*vec2(25.13274,31.41593);
        vec2 thread = (1.-smoothstep(vec2(.7),vec2(3.),fwidth(silk)))*sin(silk);
        yarn *= 1.02-.147*edge + .042*(thread.x+thread.y);
        ROUGHNESS = .909;
        SPECULAR = .129;
        RIM = .173;
        RIM_TINT = .65;
    } else {
        // The easel holds matte, brushed enamel rather than woven wool.
        float brush = stitch.y*22. + .5*sin(stitch.x*1.32);
        yarn *= 1. + .023*cos(brush)*(1.-smoothstep(.6,3.,fwidth(brush)));
        ROUGHNESS = .575;
        SPECULAR = .242;
    }
    // Alpha is the print weight over the sewn or enamel edge.
    yarn = mix(COLOR.rgb,yarn,COLOR.a);
    ALBEDO = yarn;
    EMISSION = .079*yarn;
}
