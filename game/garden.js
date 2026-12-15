import * as T from 'three'
import {
  PI,
  abs,
  max,
  min,
  sin,
  cos,
  hypot,
  ground,
  cliffZ,
  cliffY,
  bridgeY,
  bridgeZ,
  road,
  smooth,
  noise,
  benches,
  mills,
} from './land.js'
import {
  Batch,
  V,
  dye,
  random as rand,
  pick,
  weathered,
  model,
  time,
  glow,
  night,
  fieldMaterial,
} from './palette.js'

class Leaves extends Batch {
  uvs = []
  addVertex(x, y, z, c, f, u, v, nx = 0, ny = 1, nz = 0) {
    this.positions.push(x, y, z)
    this.normals.push(nx, ny, nz)
    this.colors.push(c.r * f, c.g * f, c.b * f)
    this.uvs.push(u, v)
  }
  blade(x, y, z, h, w, lean, a, c, shade = 0.32) {
    const dx = cos(a) * w,
      dz = sin(a) * w,
      ex = cos(a + 1.57) * lean,
      ez = sin(a + 1.57) * lean
    const i = this.positions.length / 3
    this.addVertex(x - dx, y, z - dz, c, shade, 0, 0)
    this.addVertex(x + dx, y, z + dz, c, shade, 1, 0)
    this.addVertex(x + ex, y + h, z + ez, c, 1.25, 0.5, h * 2, 0.23 * sin(a), 0.95, 0.23 * cos(a))
    this.indices.push(i, i + 2, i + 1)
  }
  petal(x, y, z, h, radius, w, a, c, s = 1) {
    const i = this.positions.length / 3,
      dx = cos(a) * radius,
      dz = sin(a) * radius
    const wx = -sin(a) * w,
      wz = cos(a) * w
    this.addVertex(x, y, z, c, 0.8 * s, 0.5, 0.84)
    this.addVertex(x + dx * 0.6 - wx, y + h * 0.46, z + dz * 0.6 - wz, c, s, 0, 0.92)
    this.addVertex(x + dx, y + h, z + dz, c, s * 1.19, 0.5, 1)
    this.addVertex(x + dx * 0.6 + wx, y + h * 0.58, z + dz * 0.6 + wz, c, s, 1, 0.92)
    this.indices.push(i, i + 2, i + 1, i, i + 3, i + 2)
  }
  geometry() {
    const g = super.geometry()
    g.setAttribute('uv', new T.Float32BufferAttribute(this.uvs, 2))
    this.uvs = null
    return g
  }
}
export function meadow(scene) {
  const grass = new Leaves(),
    flowers = new Leaves()
  const gold = dye(0xff9e1d),
    green = dye(0x619338)
  const colors = [
    0xffcb2c, 0xfffaf2, 0xf46454, 0x9b65de, 0xe8a4f3, 0xfff08c, 0xfffcf2, 0xff9abf, 0xf4b633,
  ].map(dye)
  function flower(x, y, z, c, r) {
    const h = r * rand(2.77, 5.5),
      a = rand(0, 2 * PI)
    flowers.blade(x, y, z, h * 1.36, 0.007, 0, a, green)
    for (let i = 0; i < 6; i++)
      flowers.petal(x, y + h, z, r * rand(0.15, 0.6), r, 0.32 * r, (i * PI) / 3 + a, c, 1.27)
    flowers.petal(x - 0.4 * r, y + h + 0.009, z, 0.015, r * 0.8, 0.35 * r, 0, gold, 1.55)
  }
  for (let i = 0; i < 62800; i++) {
    const x = rand(-18, 18),
      z = rand(-10, 18),
      a = road(x, z),
      n = noise(x * 0.46, z * 0.46),
      y = ground(x, z)
    if (a < rand(0.94, 1.46) + 0.16 * n || y < 0.067 || (abs(z - bridgeZ) < 1.5 && abs(x) < 4.67)) continue
    const h = rand(0.095, 0.29) + 0.056 * n
    const c = dye(0x60952d).lerp(dye(0xc3dd4b), 0.52 + 0.32 * n + rand(-0.32, 0.25))
    for (let j = 0; j < 4; j++) {
      grass.blade(
        x + rand(-0.089, 0.089),
        y - 0.024,
        z + rand(-0.089, 0.089),
        h * rand(0.7, 1.3),
        rand(0.006, 0.014),
        rand(0.035, 0.108),
        rand(0, PI * 2),
        c
      )
    }
    if (i % 86 === 0) {
      const color = pick(colors)
      for (let k = 0; k < 5; k++) {
        const xx = x + rand(-0.34, 0.34),
          zz = z + rand(-0.34, 0.34)
        flower(xx, ground(xx, zz), zz, color, rand(0.042, 0.081))
      }
    }
    if (i % 39 === 0) {
      for (let j = 0; j < 8; j++)
        flowers.petal(
          x,
          y,
          z,
          rand(0.14, 0.39),
          rand(0.133, 0.26),
          rand(0.034, 0.074),
          j * 0.78,
          dye(0x518930).lerp(dye(0xa5c92d), rand())
        )
    }
  }
  for (const s of [-1, 1])
    for (let i = 0; i < 33; i++) {
      const x = s * rand(1.68, 3.22),
        z = rand(10.1, 14.1)
      flower(x, ground(x, z), z, pick(colors), rand(0.052, 0.091))
    }
  grass.finish(scene, fieldMaterial(0.071)).castShadow = false
  flowers.finish(scene, fieldMaterial(0.035)).castShadow = false
}
export function woods(scene, blockers) {
  const trees = new Batch(),
    leaves = new Leaves(),
    boughs = new Leaves()
  const green = [0x50813a, 0x649538, 0x8caa28, 0x376d37, 0x76a639, 0x488638].map(dye)
  const bark = [0x67422c, 0x71432a, 0x533327, 0x573723]
  const crown = new T.IcosahedronGeometry(1, 1)
  function oak(x, z, h, near = false) {
    const y = ground(x, z) - 0.12,
      r = h * 0.045
    const a = V(x, y, z),
      b = V(x + 0.21, y + h * 0.33, z - 0.09),
      c = V(x - 0.14, y + h * 0.58, z + 0.27)
    trees.stick(a, b, r * 1.25, pick(bark))
    trees.stick(b, c, r, pick(bark))
    if (near)
      for (let i = 0; i < 8; i++) {
        const t = (PI * i) / 4
        trees.stick(
          V(x, y + 0.54, z),
          V(x + cos(t) * r * 3, y + 0.05, z + sin(t) * r * 3),
          r * 0.55,
          pick(bark)
        )
      }
    const leaf = pick(green)
    for (let i = 0; i < 9; i++) {
      const t = i * 2.41,
        dist = h * (i < 6 ? 0.265 : 0.123)
      const d = V(x + dist * cos(t), y + h * rand(0.61, 0.73) + (i >= 6 ? h * 0.23 : 0), z + dist * sin(t))
      const mid = d.clone().lerp(i < 6 ? b : c, 0.49)
      mid.y -= h * 0.065
      trees.stick(i < 6 ? b : c, mid, r * 0.644, pick(bark))
      trees.stick(mid, d, r * 0.45, pick(bark))
      const rad = h * rand(0.168, 0.217)
      trees.add(
        crown,
        d.x,
        d.y,
        d.z,
        rad,
        rad * 0.746,
        rad,
        leaf.clone().multiplyScalar(0.69),
        [0, t, 0.25],
        0.79
      )
      for (let j = 0; j < (near ? 933 : 118); j++) {
        const az = rand(0, 6.28),
          v = rand(-1, 1),
          k = rad * rand(0.97, 1.29),
          w = Math.sqrt(1 - v * v) * k
        const offset = rand(0.139, 0.31) * (near ? 1 : 1.58)
        leaves.petal(
          d.x + cos(az) * w,
          d.y + v * k * 0.72,
          d.z + sin(az) * w,
          rand(-0.091, 0.199),
          offset,
          offset * 0.37,
          az + rand(-1.17, 1.17),
          leaf,
          rand(0.61, 1.27) + 0.35 * v
        )
      }
    }
    if (z > -17) blockers.push({ x, z, radius: r + 0.18 })
  }
  function fir(x, z, h, far = false, y = ground(x, z)) {
    const base = pick([0x264e3b, 0x226247, 0x265c40, 0x47743b, 0x3e673f, 0x375c3b])
    const c = dye(base),
      count = far ? 5 : 9
    if (!far) trees.stick(V(x, y - 0.27, z), V(x, y + h * 0.864, z), 0.035 * h, pick(bark))
    if (!far) blockers.push({ x, z, radius: 0.035 * h + 0.19 })
    for (let i = 0; i < count; i++) {
      const u = i / count,
        dy = y + h * (0.123 + u * 0.728),
        r = h * (0.197 - u * 0.164) * rand(0.86, 1.08),
        top = dy + h * (0.27 - u * 0.09),
        k = far ? 11 : 29
      const ring = []
      for (let j = 0; j < k; j++) {
        const t = (j * 2 * PI) / k,
          l = r * rand(0.68, 1.16)
        ring.push([x + l * cos(t), dy + rand(-0.036, 0.036) * h, z + l * sin(t)])
      }
      const color = c.clone().multiplyScalar(0.76 + 0.42 * u)
      for (let j = 0; j < k; j++) {
        const a = ring[j],
          b = ring[(j + 1) % k],
          ii = boughs.positions.length / 3
        const t = (j * 2 * PI) / k
        boughs.addVertex(...a, color, 0.61, 0, 1, cos(t), 0.55, sin(t))
        boughs.addVertex(...b, color, 0.72, 1, 1, cos(t), 0.55, sin(t))
        boughs.addVertex(x, top, z, color, 1.27, 0.5, 0, cos(t), 0.62, sin(t))
        boughs.indices.push(ii, ii + 2, ii + 1)
        if (!far) {
          const dist = r * rand(0.94, 1.18),
            v = 0.83
          boughs.petal(
            x + dist * 0.57 * cos(t),
            dy + 0.087 * h,
            z + dist * 0.57 * sin(t),
            -h * rand(0.067, 0.115),
            dist * 0.553,
            r * 0.16,
            t,
            color,
            rand(0.72, 1.31)
          )
        }
      }
    }
  }
  for (const [x, z, h] of [
    [-5.9, 12.8, 7.6],
    [6.09, 12.8, 7.83],
    [-12, 3, 7.5],
    [13, 5, 8],
    [14, -7.3, 6.4],
    [-16, -11, 9],
    [9, -12, 6.4],
    [-14, 16, 7],
    [18, 12, 5.2],
  ])
    oak(x, z, h, z > 9 && abs(x) < 8)
  for (const [x, z, h] of [
    [-6.93, 5.33, 5.58],
    [7.45, 4.48, 4.77],
    [-12.56, 7.87, 6.38],
    [-5.64, -10.41, 5.69],
    [6.6, -10.7, 6],
    [-12, 10, 5.61],
    [13, 11, 6.7],
    [-16, 1.5, 8.4],
    [14.3, 1.2, 6.1],
    [-9, 16, 5.7],
    [11, 17, 6.13],
    [-19, -6, 7],
    [17, -5, 6.2],
  ])
    fir(x, z, h)
  for (let i = 0; i < 540; i++) {
    const x = rand(-45, 45),
      z = rand(-53, 26)
    if (abs(x) < 19 && z > -17 && z < 20) continue
    if (ground(x, z) < 0.27 || (abs(x) < 5 && z < -22)) continue
    fir(x, z, rand(2.1, 5.37), true)
  }
  for (let x = -32; x < 33; x += rand(0.87, 2.5)) {
    if (abs(x) > 3.64) fir(x, cliffZ(x) - 1.5, rand(1.21, 3.61), true, cliffY(x))
  }
  trees.finish(scene)
  boughs.finish(scene, fieldMaterial(0.045))
  leaves.finish(scene, fieldMaterial(0.075))
}

// Ferns, hanging moss and red-capped mushrooms mark the banks and the overlook.
export function banks(scene) {
  const detail = new Batch(),
    plants = new Leaves()
  const stone = new T.IcosahedronGeometry(1, 1)
  const base = new T.SphereGeometry(1, 12, 8, 0, PI * 2, 0, PI * 0.52)
  const dot = new T.SphereGeometry(1, 7, 4)
  const green = [0x557936, 0x78973a, 0x82a734, 0x497539, 0x4f722b]
  function fern(x, z, r) {
    const y = ground(x, z) - 0.027
    for (let j = 0; j < 17; j++) {
      const angle = j * 2.399,
        l = rand(0.4, 1.43) * r
      const c = dye(pick(green))
      for (let k = 0; k < 9; k++) {
        const t = k / 9,
          d = l * t,
          h = l * t * (2.17 - 1.68 * t)
        for (const s of [-1, 1])
          plants.petal(
            x + d * cos(angle),
            y + h,
            z + d * sin(angle),
            0.07 * r,
            r * (0.23 - 0.096 * t),
            0.044 * r,
            angle + s * 0.987,
            c,
            0.83 + t * 0.45
          )
      }
    }
  }
  for (let i = 0; i < 66; i++) {
    const x = rand(-11, 11),
      z = rand(-8, 14)
    if (road(x, z) > 1.62 && ground(x, z) > 0.05 && !benches.some((b) => hypot(x - b.x, z - b.z) < 2.14))
      fern(x, z, rand(0.22, 0.57))
  }
  for (let i = 0; i < 139; i++) {
    const x = rand(-28, 28),
      z = cliffZ(x) + rand(1.7, 2.57),
      y = cliffY(x)
    if (abs(x) < 4.29) continue
    const r = rand(0.1, 0.62)
    detail.add(stone, x, y, z, r * 1.68, r * 0.72, r, pick(green), [0, 0, 0.08], 0.81)
    for (let j = 0; j < 9; j++) {
      const a = x + rand(-0.53, 0.53),
        h = rand(0.27, 1.91)
      plants.blade(a, y, z + 0.35, -h, 0.097, 0.19, rand(-1, 1), dye(pick(green)), 0.91)
    }
  }
  for (const s of [-1, 1]) {
    for (let i = 0; i < 100; i++) {
      const z = rand(-32, -12),
        x = s * (Math.sqrt(max(0, 12.6 ** 2 - ((z + 24) * 0.79) ** 2)) + rand(-0.047, 2.3))
      const y = ground(x, z)
      const r = rand(0.35, 1.25)
      detail.add(stone, x, y, z, r, r * 0.77, r, pick(green), [0, 0, 0.1], 0.72)
    }
    for (let j = 0; j < 12; j++) {
      const x = s * rand(2.88, 3.71),
        z = rand(11.11, 13.7),
        y = ground(x, z),
        r = rand(0.076, 0.19)
      detail.stick(V(x, y, z), V(x, y + r * 1.73, z), r * 0.4, 0xfef1cb)
      detail.add(
        base,
        x,
        y + r * 1.56,
        z,
        r * 1.14,
        r * 0.91,
        r,
        pick([0xca3c12, 0xcf5019, 0xe3902d]),
        null,
        0.38
      )
      for (let i = 0; i < 5; i++) {
        const t = i * 1.257
        detail.add(
          dot,
          x + r * 0.77 * cos(t),
          y + 2.21 * r,
          z + r * 0.674 * sin(t),
          0.13 * r,
          0.073 * r,
          0.13 * r,
          0xffebac
        )
      }
    }
    for (let i = 0; i < 117; i++) {
      const x = s * rand(1.88, 4.5),
        z = rand(5.11, 14.22),
        y = ground(x, z)
      if (road(x, z) < 1.26 || (abs(z - 8.29) < 1.42 && abs(x) > 2.8)) continue
      const r = rand(0.07, 0.164)
      for (let j = 0; j < 13; j++)
        plants.petal(
          x,
          y,
          z,
          rand(0.089, 0.28),
          r * 2,
          0.34 * r,
          j * 0.488,
          dye(pick(green)),
          rand(0.72, 1.24)
        )
    }
  }
  detail.finish(scene)
  plants.finish(scene, fieldMaterial(0.036))
}

export function motes(scene) {
  const g = new T.BufferGeometry(),
    a = []
  for (let i = 0; i < 300; i++) a.push(rand(-18, 18), rand(0.2, 4), rand(-16, 13))
  g.setAttribute('position', new T.Float32BufferAttribute(a, 3))
  const mat = new T.ShaderMaterial({
    transparent: true,
    depthWrite: false,
    blending: T.AdditiveBlending,
    uniforms: { time, night },
    vertexShader: `
    uniform float time,night; varying float k;
    void main(){
      vec3 p=position;
      p.x+=.68*sin(time*.81+p.z*9.);
      p.y+=1.3+.69*cos(time*.966+p.x)+max(0.,p.z*.19);
      p.z+=.6*sin(time+p.x);
      vec4 v=modelViewMatrix*vec4(p,1.);
      k=smoothstep(.25,.99,sin(time*1.66+position.z*124.))*smoothstep(1.,5.,-v.z);
      gl_PointSize=clamp(103./-v.z,2.,24.);
      gl_Position=projectionMatrix*v;
    }`,
    fragmentShader: `varying float k; uniform float night;
    void main(){
      float r=length(gl_PointCoord-.5);
      float a=(1.-smoothstep(0.,.5,r))*.46 + .89*(1.-smoothstep(.013,.126,r));
      gl_FragColor=vec4(1.,.928,.332,k*a*(.29+night*.86));
    }`,
  })
  scene.add(new T.Points(g, mat))
}
