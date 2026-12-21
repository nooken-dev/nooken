shader_type spatial;
render_mode unshaded, cull_back;
uniform sampler2D artwork:source_color, filter_linear, repeat_disable;
uniform float ratio=1.;
uniform bool display=false;
uniform bool windows_bgra=false;
uniform float client_top=0.;
uniform vec3 mat:source_color=vec3(.94,.91,.85);
void fragment(){
    vec2 stretch=vec2(max(1.,ratio),max(1.,1./ratio));
    vec2 at=(UV-.5)*stretch+.5;
    vec2 sample_at=clamp(at,vec2(.0002),vec2(.9998));
    if(windows_bgra){sample_at.y=mix(client_top,1.,sample_at.y);}
    vec4 pixel=texture(artwork,sample_at);
    if(windows_bgra){ pixel=vec4(pixel.bgr,1.0); }
    float shown=step(0.,at.x)*step(at.x,1.)*step(0.,at.y)*step(at.y,1.);
    vec3 c=mix(mat,pixel.rgb,shown*pixel.a);
    if(display){
        c*=.98+.018*cos(UV.y*523.);
        c+=vec3(.037,.057,.086)*pow(1.-UV.y,3.);
    }
    ALBEDO=c*(display?1.13:.94);
}
