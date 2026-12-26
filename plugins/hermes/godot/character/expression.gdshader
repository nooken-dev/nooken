shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// The matte enamel on the face has a separate finish inside the eyes.
// The Blender colour's alpha byte binds each surface to its moving landmark.
// On the head and smile, pose holds jaw, smile, purse and corner bias.
// On the eyes it holds blink, horizontal and vertical gaze, and lid tension.
instance uniform vec4 pose = vec4(.0);
instance uniform vec4 brow = vec4(.0);
instance uniform float side = .0;

varying flat int optical;
varying vec3 cornea;

float cheek(vec2 p) {
	p.y += .009;
	vec2 t = p * p;
	return .3455 - dot(t, vec2(.82, 1.03) + t * vec2(8.2, 11.)) - 8. * t.x * t.y;
}

float muzzle(vec2 p) {
	p.y += .157;
	return .3194 + (.438 - 1.294 * p.y) * p.y - .89 * p.x * p.x;
}

float globe(vec2 p) {
	p = (p - vec2(.0, .003)) / vec2(.070, .083);
	return .0037 + .0238 * max(.0, 1. - dot(p, p));
}

void vertex() {
	int part = int(round(COLOR.a * 255.));
	optical = 0;
	cornea = vec3(.0);
	if (part == 6) {
		float hinge = pose.x * smoothstep(.14, .28, -VERTEX.y);
		VERTEX.yz += hinge * vec2(-.014, .007);
	} else if (part == 7 || part == 11) {
		float start = cheek(VERTEX.xy);
		if (part == 7) {
			vec2 arch = VERTEX.x < .0 ? brow.xz : brow.yw;
			VERTEX.y += arch.x + arch.y * (VERTEX.x - .129 * sign(VERTEX.x));
		} else {
			VERTEX.y += .008 * pose.y;
		}
		VERTEX.z += cheek(VERTEX.xy) - start;
	} else if ((part >= 8 && part <= 10) || part == 12) {
		// Keep both lip contours and the teeth and tongue in a common frame.
		vec2 offset = part == 9 || part == 10 ? vec2(.0, -.157) : vec2(.0);
		vec2 mouth = VERTEX.xy + offset;
		float start = muzzle(mouth);
		float u = mouth.x / .047;
		mouth.y = -.157 + (mouth.y + .162) * mix(.212, 1., pose.x)
			+ (.005 + .004 * pose.y - .007 * pose.z) * u * u + pose.w * .004 * u;
		mouth.x *= .855 + .145 * pose.y - .23 * pose.z;
		VERTEX.xy = mouth - offset;
		VERTEX.z += muzzle(mouth) - start;
		if (part == 12) {
			NORMAL = normalize(vec3(.0, -.438 + 2.588 * (mouth.y + .157), 1.));
		}
		if (part == 9) {
			VERTEX.z -= .025 * (1. - smoothstep(.2, .46, pose.x));
			VERTEX.y -= .003 * pose.x;
		} else if (part == 10) {
			VERTEX.z -= .023 * (1. - smoothstep(.06, .37, pose.x));
		}
	} else if (part != 255) {
		vec2 center = vec2(.129 * side, -.039);
		vec2 p = VERTEX.xy;
		float retreat = smoothstep(.68, .97, pose.x);
		if (part <= 3) {
			if (part != 1) {
				VERTEX.xy += pose.yz;
				optical = 1;
				vec2 lens = vec2(.016 * side, .017) + pose.yz;
				float depth = cheek(center + lens) - .316 + .018 - .034 * retreat;
				cornea = (MODELVIEW_MATRIX * vec4(lens, depth - .103, 1.)).xyz;
			}
			VERTEX.z -= .034 * retreat + .003;
		} else {
			float tension = .032 * max(.0, pose.w) + .009 * min(.0, pose.w);
			// Fold the upper and lower margins around the eye to a shared line.
			// Only the inner rim travels the entire arc.
			bool upper = part < 100;
			float margin = part <= 5 ? 1. : float(part - (upper ? 20 : 100)) / 64.;
			float u = clamp(p.x / .071, -1., 1.);
			float arc = sqrt(max(.0, 1. - u * u));
			float open = (upper ? .069 : -.069) * arc + .002 + .004 * u * u;
			float shut = .006 + (-.015 + tension) * arc;
			float travel = shut - open;
			if (part == 5) {
				float end = smoothstep(.036, .070, abs(p.x));
				travel = mix(-.066 + .85 * tension, -.042 + .35 * tension, end);
			}
			VERTEX.y += margin * pose.x * travel;
			VERTEX.z += (globe(VERTEX.xy) + .007 + .006 * pose.x) * (1. - .86 * retreat) - globe(p);
			if (part > 5) {
				vec2 skin = VERTEX.xy + center + vec2(.0, .009);
				vec2 bend = skin * (vec2(1.73, 1.95) + skin * skin * 30.);
				NORMAL = normalize(vec3(bend + VERTEX.xy * margin * (1.24 - retreat), 1.));
			}
		}
		VERTEX.z += cheek(VERTEX.xy + center) - cheek(p + center);
	}
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = .68;
	if (optical == 1) {
		// Two soft reflected lights move with the camera and the cornea.
		// Project onto a continuous curved surface across the inset pupil.
		vec3 p = VERTEX - cornea;
		vec3 tangent = p - VIEW * dot(p, VIEW);
		vec3 dome = normalize(tangent + VIEW * sqrt(max(.0, .103 * .103 - dot(tangent, tangent))));
		vec3 ray = reflect(-VIEW, dome);
		NORMAL = normalize(mix(NORMAL, dome, .67));
		float sky = length(ray - mat3(VIEW_MATRIX) * normalize(vec3(-.52, .62, .87)));
		float bounce = length(ray - mat3(VIEW_MATRIX) * normalize(vec3(.12, -.65, .88)));
		float width = clamp(fwidth(sky) * .55, .014, .47);
		float spot = 1. - smoothstep(.271 - width, .271 + width, sky);
		float gleam = 1. - smoothstep(.131 - width, .131 + width, bounce);
		ALBEDO = mix(ALBEDO, vec3(1., .94, .82), max(spot, .96 * gleam));
		ROUGHNESS = .31;
		SPECULAR = .31;
	}
}
