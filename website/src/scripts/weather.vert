#version 300 es
precision highp float;

uniform vec2 viewport;
uniform vec4 bay;
uniform float time;
uniform int weather;
out vec2 uv;
flat out float depth;
flat out int layer;

// A stable seed per particle keeps wind, size and speed independent of frame rate.
vec3 random3(float id) {
  vec3 p = fract(vec3(id) * vec3(.1031, .1030, .0973));
  p += dot(p, p.yzx + 33.33);
  return fract((p.xxy + p.yzz) * p.zyx);
}

void main() {
  uv = vec2(gl_VertexID & 1, gl_VertexID >> 1);
  vec2 pos;
  // The first quad carries the water. All following quads are drops or flakes.
  layer = gl_InstanceID == 0 ? 0 : weather;
  depth = 0.;
  if (layer == 0) {
    pos = bay.xy + uv * bay.zw;
  } else {
    vec3 seed = random3(float(gl_InstanceID));
    depth = seed.z * seed.z;
    bool rain = layer == 1;
    float speed = rain ? mix(530., 1390., depth) : mix(32., 124., depth);
    vec2 field = viewport + 96.;
    float fall = time * speed;
    float phase = seed.x * 51. + seed.y * 23.;
    float gust = sin(time * .84 + phase);
    vec2 corner = uv * 2. - 1.;
    vec2 offset;
    float drift;
    if (rain) {
      float wind = -.24 + .045 * sin(time * .8) + .035 * gust;
      drift = -.24 * fall + 19. * gust;
      offset = corner * vec2(.85 + .7 * depth, speed * .012);
      offset.x += wind * offset.y;
    } else {
      drift = fall * .18 + 25. * gust + 8. * sin(time * 1.63 + phase);
      fall += 7. * cos(time * .75 + phase);
      offset = corner * (1.3 + 3.6 * depth);
      offset.x *= .78 + .22 * sin(phase + time * 2.3);
    }
    pos = mod(seed.xy * field + vec2(drift, fall), field) - 48. + offset;
  }
  gl_Position = vec4((pos / viewport * 2. - 1.) * vec2(1., -1.), 0., 1.);
}
