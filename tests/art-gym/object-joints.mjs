// Decode baked hinge and flex channels into the real position/normal buffers.
// This also moves the wireframe, UV, normal and silhouette inspection views.
import { MathUtils, Vector3 } from 'three'

const { cos, sin, abs, PI, round, floor, sign } = Math
const fract = x => x - floor(x)
const smooth = MathUtils.smoothstep

function hinge(p, n, a, b, angle, ax = 0, bx = 0) {
  const c = cos(angle), s = sin(angle)
  const u = p[a] - ax, v = p[b] - bx
  p[a] = ax + c * u - s * v
  p[b] = bx + s * u + c * v
  const prev = n[a]
  n[a] = c * prev - s * n[b]
  n[b] = s * prev + c * n[b]
}

function christmas(p, n, color, tag, v, t, f) {
  const j = round(-v)
  const phase = t * 1.64
  if (j === 1) hinge(p, n, 'x', 'z', -1.45 * f, -.57, 2.16)
  if (j === 2 || j === 9) {
    const y = j === 2 ? 1.1 : .92, z = j === 2 ? .32 : 0
    const nod = j === 2 ? -.17 * Math.max(0, sin(phase)) ** 4 : .047 * sin(phase)
    hinge(p, n, 'y', 'z', nod, y, z)
    hinge(p, n, 'x', 'z', .195 * sin(phase * .79), 0, z)
  }
  if (j === 3) hinge(p, n, 'x', 'z', .46 * sin(phase * 3), 0, -.52)
  if (j === 4) {
    const x = round(p.x / .193) * .193
    hinge(p, n, 'x', 'y', .098 * sin(phase * 1.64 + x * 7), x, .553)
  }
  if (j === 5) hinge(p, n, 'x', 'z', -t * .98)
  if (j === 6) hinge(p, n, 'x', 'y', .106 * sin(phase * 2.73), 0, 1.359)
  if (j === 7 || j === 10) hinge(p, n, 'x', 'y', j === 7 ? .63 - t * .05 : -.86 - t * .6, 0, 1.684)
  if (j === 8) hinge(p, n, 'x', 'z', .16 * sin(phase * 1.47))
  if (tag === 4) color.multiplyScalar(1.17 + .41 * sin(phase * 1.47 + v + p.y * .15))
  if (tag === 8) {
    const pulse = .95 + .16 * sin(phase * 6 + p.x * 23) + .08 * cos(t * 15)
    const tip = smooth(p.y, .347, .82)
    p.y += tip * .19 * (pulse - 1)
    p.x += tip * .024 * sin(phase * 4 + p.x * 11 + p.y * 5)
    color.multiplyScalar(2 * pulse)
  }
  if (tag === 9) {
    const age = fract(t * .52 + v)
    const k = (.5 + age) * sin(PI * age)
    p.set((p.x + .023) * k - .023 + .031 * sin(6 * age), (p.y - .231) * k + .229 + age * .17, p.z * k)
  }
  if (tag === 10) {
    const age = fract(t * .32 + v)
    const dir = t * 1.12 + v * 124.4
    const r = (.077 + .083 * fract(v * 13.7)) * sin(PI * (.17 + age * .75))
    p.x += cos(dir) * r
    p.z += sin(dir) * r
    p.y += .153 - age * .301
  }
  if (tag === 11) {
    const i = floor(v), volley = floor(i / 32)
    const age = fract(t / 5.4 + volley / 3 - fract(v) * .055)
    const lift = Math.min(age / .179, 1), flight = Math.max(0, age - .179)
    const arc = i * 2.39996, y = (i % 32) / 15.5 - 1, r = Math.sqrt(Math.max(0, 1 - y * y))
    const radius = (1 - Math.exp(-flight * 7)) * 1.31
    p.y -= .863
    p.multiplyScalar(1 - smooth(age, .42, .64))
    p.y += .863 + (2.74 + .43 * volley) * lift * (2 - lift) + y * radius - 7.1 * flight * flight
    p.x += (volley - 1) * .76 * lift * (2 - lift) + cos(arc) * r * radius
    p.z += sin(arc) * r * radius
  }
}

function wildlife(p, n, kind, v, t, f) {
  const j = round(v), side = sign(p.x)
  if (kind === 'gull' || kind === 'butterfly') {
    const insect = kind === 'butterfly'
    const flap = sin(t * (insect ? 22 : 7.7) + sin(t * 2.19) * .81)
    const angle = insect ? .43 + .91 * flap : .022 + .45 * flap * Math.sqrt(v)
    hinge(p, n, 'x', 'y', side * angle)
  } else if (kind === 'fritillary') {
    const beat = t * 29.7 + 1.8 * sin(t * 2.15)
    const a = .436 + .797 * (sin(beat) + .11 * sin(beat * 2))
    if (j === 3 || j === 4) hinge(p, n, 'x', 'y', j === 3 ? -a : a)
  } else if (kind === 'sanderling') {
    if (j === 1 || j === 2 || j === 8) hinge(p, n, 'x', 'z', .46 * sin(t * 3), 0, .072)
    if (j !== 5 && j !== 6) hinge(p, n, 'y', 'z', .82 * f ** 6, .114, .018)
  } else if (j === 1 || j === 2) {
    const step = t * 24 + (j === 1 ? 0 : PI)
    const foot = 1 - smooth(p.y, .004, .030)
    p.z += foot * .008 * sin(step)
    p.y += foot * .005 * Math.max(0, cos(step))
  } else if (j === 3) {
    const tip = smooth(abs(p.x), .013, .064)
    p.x += .006 * tip * sin(t * 5.6 + side)
    p.z += .005 * tip * cos(t * 3.3 + side)
  } else if (j === 4) hinge(p, n, 'x', 'y', side * (.38 + .65 * sin(t * 86)), side * .014, .022)
  else if (j === 6) hinge(p, n, 'x', 'y', .08 * sin(t * 7.4), 0, .037)
}

function interior(p, n, color, kind, tag, v, t, f) {
  const j = round(-v)
  if (kind === 'cabinet') {
    const drawer = j % 10
    if (drawer !== 1 + floor(t / 4) % 6) return
    const pivot = .866 - .273 * floor((drawer - 1) / 2)
    if (j > 20) hinge(p, n, 'y', 'z', -.52 * f, pivot - .037, .302)
    else if (j > 10) {
      hinge(p, n, 'y', 'z', -.15 * f, pivot, .172)
      p.y += f * .169
    }
    p.z += .222 * f
  } else if (j === 6) hinge(p, n, 'x', 'z', -1.35 * sin(t * 1.45))
  else if (j >= 4) p.z += f * (j === 4 || (j >= 7 && j < 12) ? .149 : .106)
  else if (j > 0) hinge(p, n, 'x', 'y', -2 * PI * (36600 + t) / [0,43200,3600,60][j], 0, .39)
  else if (v > 0) {
    const wave = t * 1.91 + p.y * 2.35
    p.x += v * (.014 * sin(wave) + .005 * cos(wave * 2.18))
    p.z += v * .006 * sin(wave * .847)
  }
  if (tag === 20 && f < .7) color.addScalar(.46)
}

function outdoors(p, n, color, kind, tag, v, t, f) {
  if (v < -.5) {
    if (kind === 'windmill') hinge(p, n, 'x', 'y', t * .711 + .148 * sin(t * .75), 0, 2)
    else hinge(p, n, 'x', 'z', -f * 1.473, -.667, 1.988)
  } else if (kind === 'cherry_tree' && tag === 26) {
    const age = fract(t * (.11 + .042 * fract(v * 47.1)) + v)
    const angle = v * 125.47 + age * 2.216, r = .629 + .761 * fract(v * 143.28)
    const tumble = angle + age * 12.94
    p.y -= 1.37
    p.multiplyScalar(smooth(age, 0, .064) * (1 - smooth(age, .817, .998)))
    hinge(p, n, 'x', 'z', angle)
    hinge(p, n, 'x', 'y', tumble)
    p.x += r * cos(angle) + .159 * sin(tumble)
    p.y += 2.53 * (1 - age) + .061 * cos(angle * 3.1) + .064
    p.z += r * sin(angle) + .173 * cos(tumble)
  } else if (kind === 'koi_pond' && tag === 25) {
    const age = fract(t * (1.46 + .611 * fract(5.17 * v)) + v)
    p.x += (fract(v * 17.494) - .5) * (.462 + .29 * age)
    p.z += .431 * age * fract(15.241 * v) + .014
    p.y += (.31 + .509 * fract(v * 8.61)) * age * (1 - age)
  } else if (kind === 'koi_pond' && tag === 24) {
    p.x += .009 * sin(t * 4.84 + p.y * 21 + p.z * 12)
    p.y += .013 * sin(t * 6.3 + p.x * 27 + p.z * 13.4)
  } else if (kind === 'stone_lantern' && (tag === 8 || tag === 9)) {
    color.addScalar(.25 + .12 * sin(t * 5.6))
  } else if (v > 0) {
    const a = t * 1.754 + p.x * .729 + p.z * .542
    p.x += v * (.035 * sin(a) + .018 * sin(1.742 * a))
    p.y += v * .005 * cos(a * 1.7)
    p.z += v * .021 * cos(a * 1.081)
  }
}

function mask(item, mesh) {
  const { kind, group, motion } = item
  if (mesh.userData.print != null && kind === 'garden_flag') return 'flag'
  if (mesh.name.startsWith('Curtain')) return 'curtain'
  if (mesh.name === 'Wings') return 'sprite'
  if (kind === 'throat') return 'portal'
  if (group === 'Christmas' && mesh.name !== 'snow_globe_glass') return 'holiday'
  if (group === 'Wildlife') return 'wildlife'
  if (group === 'Interiors' || kind === 'cabinet') return 'hardware'
  if (group === 'Garden' || motion === 'Breeze' || kind === 'house' || kind === 'shop') return 'garden'
  if (group === 'Coast' || motion === 'Waves') return 'water'
  return ''
}

export function articulation(item, root) {
  const steps = [], processed = new Set()
  root.traverse(mesh => {
    if (!mesh.isMesh || processed.has(mesh.geometry)) return
    const action = mask(item, mesh)
    if (!action) return
    processed.add(mesh.geometry)
    const { position, normal, color, uv, uv1 } = mesh.geometry.attributes
    const base = position.clone(), normals = normal.clone(), tint = color.clone()
    const p = new Vector3(), n = new Vector3(), c = new Vector3()
    const selected = []
    for (let i = 0; i < base.count; i++) {
      const v = uv.getY(i), tag = round(uv.getX(i) * 32)
      if (v === 0 && (action === 'wildlife' || (action === 'garden' && tag !== 8 && tag !== 9)
        || (action === 'hardware' && tag !== 20) || (action === 'holiday' && ![4,8,9,10,11].includes(tag)))) continue
      selected.push(i)
    }
    if (!selected.length) return
    const painted = ['garden','holiday','hardware','water'].includes(action)
    const { kind } = item
    steps.push((t, f) => {
      for (const i of selected) {
        const u = uv.getX(i), v = uv.getY(i), tag = round(u * 32)
        p.fromBufferAttribute(base, i)
        n.fromBufferAttribute(normals, i)
        c.fromBufferAttribute(tint, i)
        switch (action) {
          case 'holiday': christmas(p, n, c, tag, v, t, f); break
          case 'wildlife': wildlife(p, n, kind, v, t, f); break
          case 'hardware': interior(p, n, c, kind, tag, v, t, f); break
          case 'garden': outdoors(p, n, c, kind, tag, v, t, f); break
          case 'flag': {
            const wind = t * 2.03
            const a = 10.3 * u + 2.9 * v + wind, b = 17.8 * u - 3.1 * v - wind * .63
            const lift = .025 + .030 * sin(a) + .015 * cos(b)
            p.z += v * lift
            p.y += v * (.012 * sin(wind + u * 4.1) + .005 * sin(b))
            p.x += v * v * .018 * cos(.781 * wind)
            n.x += v * (.267 * sin(b) - .309 * cos(a)) * n.z / .864
            n.y += (lift + v * (.087 * cos(a) + .0465 * sin(b))) * n.z / .864
            n.normalize()
            break
          }
          case 'curtain':
            p.x = p.x * f + uv1.getX(i) * (1 - f)
            p.z = p.z * f + uv1.getY(i) * (1 - f)
            break
          case 'sprite': hinge(p, n, 'x', 'z', sign(p.x) * .55 * sin(14 * t)); break
          case 'portal': {
            const a = fract(u) * 2 * PI
            const s = Math.max(0, v), turn = 2.35 * t
            const ripple = 1 + .026 * sin(3 * a + turn + 6 * s) + .016 * cos(5 * a - turn * 1.63 - 9 * s)
            p.x = p.x * ripple + s * .41 * cos(3.6 * s - turn)
            p.y = p.y * ripple + s * .325 * sin(4.2 * s - turn)
            p.z += .062 * (1 - s) * sin(a * 2 - turn * 1.4 + 4 * s)
            break
          }
          case 'water': {
            const wave = sin(2.7 * t + p.x * 7 + p.z * 5)
            p.y += wave * (kind === 'tide' ? .17 : .016)
            c.multiplyScalar(.91 + .105 * wave)
            break
          }
        }
        position.setXYZ(i, p.x, p.y, p.z)
        normal.setXYZ(i, n.x, n.y, n.z)
        if (painted) color.setXYZ(i, c.x, c.y, c.z)
      }
      position.needsUpdate = normal.needsUpdate = true
      if (painted) color.needsUpdate = true
    })
  })
  return steps
}
