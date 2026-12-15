shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// One immutable mesh, six lacquer palettes. Drawer number, glide, paper lift,
// and swing of the curved brass pull are local to the individual cabinet.
uniform vec4 dyes[21];
instance uniform vec4 filing = vec4(0.);

varying flat int finish;
varying vec3 tint;
varying vec3 position;

mat2 turn(float a) {
    vec2 axis = vec2(cos(a), sin(a));
    return mat2(axis, vec2(-axis.y, axis.x));
}

void vertex() {
    position = VERTEX;
    finish = clamp(int(round(UV.x * 32.)), 0, 26);
    int joint = int(round(-UV.y));
    int drawer = joint % 10;
    int row = (drawer - 1) / 2;
    if (drawer > 0 && drawer == int(filing.x)) {
        float middle = .866 - .273 * float(row);
        if (joint > 20) {
            vec2 pivot = vec2(middle - .037, .302);
            mat2 swing = turn(-.52 * filing.w);
            VERTEX.yz = pivot + swing * (VERTEX.yz - pivot);
            NORMAL.yz = swing * NORMAL.yz;
        } else if (joint > 10) {
            vec2 pivot = vec2(middle, .172);
            mat2 peek = turn(-.15 * filing.z);
            VERTEX.yz = pivot + peek * (VERTEX.yz - pivot);
            NORMAL.yz = peek * NORMAL.yz;
            VERTEX.y += filing.z * .169;
        }
        VERTEX.z += .222 * filing.y;
    }

    const int palette[27] = int[27](0,1,1,1,2,2,3,3,5,6,7,13,0,4,10,0,0,0,0,0,0,0,0,1,5,13,5);
    vec3 dye = dyes[palette[finish]].rgb;
    if (finish == 23) {
        dye = mix(dyes[1].rgb, dyes[2].rgb, row == 2 ? .32 : .53);
        if (row == 0) {
            dye = mix(dyes[5].rgb, dyes[6].rgb, .13);
        }
    } else if (finish == 25) {
        dye *= vec3(.52, .342, .218);
    } else if (finish == 11) {
        dye = mix(dye, vec3(.99,.68,.29), .27);
    }
    if ((finish >= 1 && finish <= 9) || finish == 23 || finish == 26) {
        dye = pow(max(dye,vec3(.003)),vec3(.757));
    }
    tint = COLOR.rgb * dye;
}

float grain(vec3 p) {
    // Sun-bleached rings, kept quiet on distant thumbnails.
    float v = (p.y + .93 * p.z) * 119.;
    float n = cos(9.54 * p.x + .062 * v);
    float flow = v + .91 * sin(.095 * v + 12. * p.x) + .71 * n;
    float visible = 1. - smoothstep(.67, 3.41, fwidth(flow));
    float lines = .056 * sin(flow) + .026 * cos(flow * 2.3);
    return 1.02 + .028 * cos(flow * .48) + visible * (lines - .09 * smoothstep(.8, 1., sin(flow*.75)));
}

void fragment() {
    vec3 c = tint;
    float sheen = .266;
    float rough = .65;
    float bounce = .061;
    if ((finish >= 1 && finish <= 9) || finish == 23) {
        vec3 p = position;
        if (finish == 2 || finish == 5 || finish == 7 || finish == 8 || finish == 9) {
            p = p.yxz;
        }
        if (finish == 3) {
            p = p.zyx;
        }
        c *= grain(p);
        rough = .482;
    } else if (finish == 11 || finish == 25) {
        METALLIC = .447;
        rough = finish == 11 ? .312 : .397;
        sheen = .47;
        bounce = .148;
    } else if (finish == 26) {
        rough = .265;
        sheen = .508;
    } else if (finish == 17) {
        rough = .907;
        sheen = .142;
    }
    ROUGHNESS = rough;
    SPECULAR = sheen;
    ALBEDO = c;
    EMISSION = c * bounce;
}
