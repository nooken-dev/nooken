shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

// Gather each panel towards its wall. More cloth collects at the hem than
// under the runners, and the folds keep their depth as the curtain travels.
uniform float opened = 1.;
uniform float evening = 0.;
uniform int weather = 0;
varying float wave;
varying float across;

void vertex() {
    float half_width = length(MODEL_MATRIX[0].xyz);
    float tie = smoothstep(.0,.39,abs(UV.y-.615));
    float gathered = .224+.152*tie+.086*UV.y;
    float extent = mix(half_width+.009,gathered,opened);
    across = UV.x * half_width;
    wave = across*26.3 + UV.y*.72*sin(UV.x*13.);
    VERTEX.x = UV.x*extent/half_width - .5;
    VERTEX.z += cos(wave)*(.037+.023*UV.y);
    VERTEX.y += UV.y*(.019*cos(wave)+.029*sin(3.14159*UV.x)*opened);
}

void fragment() {
    float fold = .5+.5*cos(wave+.52);
    float piping = 1.-smoothstep(.008,.013,abs(UV.y-.93));
    float seam = 1.-smoothstep(.001,.0035,abs(UV.y-.903));
    float tie = (1.-smoothstep(.019,.024,abs(UV.y-.615)))*smoothstep(.71,1.,opened);
    float hem = smoothstep(.963,.968,UV.y)+1.-smoothstep(.042,.046,UV.y);
    float selvedge = smoothstep(.983,.987,UV.x);
    vec3 fabric = mix(vec3(.012,.096,.147),vec3(.056,.358,.401),fold);
    fabric *= 1.-.35*hem-.17*selvedge;
    vec3 trim = vec3(.989,.568,.182)*(.54+.46*fold);
    fabric = mix(fabric,trim,max(tie,max(piping,seam)));
    float light = .74+.3*UV.y+.06*sin(across*6.);
    vec3 daylight = weather==0 ? vec3(1.,.983,.854) : vec3(.71,.82,.97);
    ALBEDO = fabric*light*mix(daylight,vec3(.297,.37,.57),evening);
}
