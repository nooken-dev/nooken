shader_type spatial;
render_mode unshaded, cull_front, blend_add, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled;

// Only rasterize the sunlit window prisms. Clip each ray against its entry
// plane and the first opaque surface so a desk or a wall ends the shaft.
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec3 light_color : source_color = vec3(1.,.81,.51);
uniform float strength = 0.;
uniform float opened = 1.;
varying vec3 eye;
varying vec3 exit_point;
varying float width;

void vertex() {
    eye = (inverse(MODEL_MATRIX)*vec4(CAMERA_POSITION_WORLD,1.)).xyz;
    exit_point = VERTEX;
    width = length(MODEL_MATRIX[0].xyz);
}

void fragment() {
    float depth = textureLod(scene_depth,SCREEN_UV,0.).r;
    vec4 surface = INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,depth,1.);
    float end = min(1.,surface.z/(surface.w*VERTEX.z));
    vec3 line = exit_point-eye;
    vec3 t = (-.5*sign(line)-eye) / (line+vec3(.000001));
    float start = max(.0,max(t.x,max(t.y,t.z)));
    if (end<=start) discard;
    vec3 segment = (end-start)*line;
    float length_m = length(mat3(MODEL_MATRIX)*segment);
    vec3 mid = eye+line*start;
    // Integrate soft gaps between the panes. Increasing the penumbra
    // towards the floor avoids hard stripes on the furniture.
    float light = 0.;
    const int SAMPLES = 8;
    for(int i=0;i<SAMPLES;i++) {
        vec3 p=mid+segment*((float(i)+.5)/float(SAMPLES));
        float distance_in=p.z+.5;
        float s=width*(.5-abs(p.x));
        float clear=smoothstep(.0,.28,s-(.5*width*(1.-opened)+.274*opened));
        float bar=abs(fract(s*.5+.5)-.5)*2.;
        float pane=smoothstep(.022,.35+.28*distance_in,bar);
        float vertical=smoothstep(.0,.158,.5-abs(p.y));
        float fade=1.-smoothstep(.0,.99,distance_in);
        light+=clear*vertical*(.14+.86*pane)*fade;
    }
    ALBEDO=light_color;
    ALPHA=min(.39,light/float(SAMPLES)*length_m*strength);
}
