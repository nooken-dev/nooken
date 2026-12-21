shader_type canvas_item;
render_mode blend_mul, unshaded;
uniform float amount=.12;
void fragment(){
    vec2 d=abs(UV-.5)*1.55;
    float dark=dot(d,d);
    float vignette=dark*dark*amount;
    COLOR=vec4(1.-vignette,1.-vignette*.93,1.-vignette*.77,1.);
}
