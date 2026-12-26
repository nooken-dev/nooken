#version 300 es
precision highp float;
precision highp int;

uniform sampler2D sea;
uniform float time;
uniform int weather;
in vec2 uv;
flat in float depth;
flat in int layer;
out vec4 color;

// Expanding, foreshortened rings appear at different times across the bay.
float splashes(vec2 p) {
  vec2 cell = p / vec2(44., 13.);
  vec2 id = floor(cell);
  vec3 seed = fract(vec3(id.xyx) * vec3(.1031, .1030, .0973));
  seed += dot(seed, seed.yzx + 33.33);
  seed = fract((seed.xxy + seed.yzz) * seed.zyx);
  float age = fract(time * 1.43 + seed.z);
  float dist = length(fract(cell) - (.23 + .54 * seed.xy));
  float ring = 1. - smoothstep(.008, .055, abs(dist - age * .24));
  return ring * (1. - age);
}

vec4 water() {
  float mask = texture(sea, uv).a;
  if (mask <= 0.) return vec4(0.);
  vec2 size = vec2(textureSize(sea, 0));
  vec2 p = uv * size;
  // Compress waves towards the horizon. Shift reflected light with the crests.
  float near = smoothstep(.0, .9, uv.y);
  p.y *= 1.9 - .8 * uv.y;
  float swell = sin(p.x * .024 + p.y * .28 - time * 2.1);
  float chop = sin(p.y * .87 + p.x * .058 + 1.8 * swell + time * 3.3);
  float crest = sin(p.y * 1.71 - p.x * .093 + 2. * chop - time * 4.6);
  vec2 shift = vec2(2.6 * swell + 1.7 * chop, 1.3 * chop + .8 * crest);
  shift *= (.42 + near) * (weather == 1 ? 1.35 : 1.);
  vec4 reflection = texture(sea, uv + shift / size);
  float glint = smoothstep(1.47, 2., crest + chop) * (.03 + near * .13);
  if (weather == 1) glint += .32 * splashes(p);
  vec3 light = reflection.rgb * (1. + .045 * chop) + glint * vec3(.8, .94, 1.);
  return vec4(light, mask * reflection.a);
}

void main() {
  vec2 local = uv * 2. - 1.;
  if (layer == 0) {
    color = water();
  } else if (layer == 1) {
    float streak = 1. - smoothstep(.04, .65, abs(local.x));
    float tail = uv.y * (1. - smoothstep(.84, 1., uv.y));
    color = vec4(.77, .9, 1., streak * tail * (.28 + .51 * depth));
  } else {
    float flake = 1. - smoothstep(.57 - .55 * depth, 1., length(local));
    color = vec4(1., 1., 1., flake * (.55 + .45 * depth));
  }
}
