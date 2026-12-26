import { checkFaces, cross, dot, sub } from './depth.mjs'

// fabric.gdshader receives normalized color bytes and a lip mask in UV2.
function motion(point, color, u, eye, owl) {
  const [x, y, z] = point
  const [r, g, b, a] = color
  const dx = (r - 128) * 0.0005, dy = (g - 128) * 0.0008, dz = (b - 128) * 0.0005
  const alpha = a / 255
  const lips = Math.max(0, Math.min(1, (64 * u - Math.floor(64 * u) - 0.5) / 0.375))
  if (!dx && !dy && !dz && !(eye ? alpha : lips)) return
  if (eye) return ([shut, arch]) => {
    const rise = (-0.014 + 0.045 * arch) * (owl ? 1.31 : 1)
    return [x + dx * shut, y + (dy + alpha * rise) * shut, z + dz * shut]
  }
  // A sign change inside abs(X) would invalidate the polynomial bound.
  if (lips && x * (x + dx) < 0) throw Error('unsupported lip motion across the centerline')
  return ([jaw, lift, pressure]) => {
    const t = jaw + (lift - jaw) * alpha
    const px = x + dx * t, purse = pressure * lips
    return [px * (1 - 0.51 * purse), y + dy * t - 0.35 * Math.abs(px) * purse, z + dz * t]
  }
}

// Each edge is affine in each control separately. Its cross product is
// quadratic per control. Convert endpoint and midpoint values to Bernstein
// coefficients, whose convex hull bounds the entire motion, including folds
// between those samples. Apply the same conversion along each control axis.
function coefficients(vertices, box, pose = []) {
  if (pose.length === box.length) {
    const [a, b, c] = vertices.map(v => v.move ? v.move(pose) : v.point)
    return [cross(sub(b, a), sub(c, a))]
  }
  const [lo, hi] = box[pose.length]
  const [a, mid, b] = [lo, (lo + hi) / 2, hi].map(t => coefficients(vertices, box, [...pose, t]))
  const middle = mid.map((v, i) => v.map((value, k) => 2 * value - (a[i][k] + b[i][k]) / 2))
  return [...a, ...middle, ...b]
}

// actor.gd _muzzle. Pressure above the thinking limit must be fright.
// Either fright supplies the lift, or a smile at least as large as the
// inverse smoothstep of its lower bound opens the jaw.
function constrain([jaw, lift, pressure]) {
  const eps = 1e-10
  if (pressure[0] > 0.63 + eps) {
    lift[0] = Math.max(lift[0], pressure[0] - eps)
    jaw[0] = Math.max(jaw[0], 0.89 * pressure[0] - eps)
  }
  const smile = 0.76 * (0.5 - Math.sin(Math.asin(1 - 2 * lift[0]) / 3))
  const t = Math.max(0, (smile - 0.17) / 0.8)
  jaw[0] = Math.max(jaw[0], Math.min(0.89 * lift[0], 0.68 * t * t * (3 - 2 * t)) - eps)
  pressure[1] = Math.min(pressure[1], Math.max(0.63, Math.min(lift[1], jaw[1] / 0.89)) + eps)
}

function outward(vertices, box, depth = 0) {
  if (box.length === 3) constrain(box)
  if (box.some(([a, b]) => a > b)) return true
  if (coefficients(vertices, box).every(n => vertices.every(v => dot(v.normal, n) > 2e-11))) return true
  if (depth === 15) return false
  const spans = box.map(([a, b]) => b - a)
  const axis = spans.indexOf(Math.max(...spans))
  const [lo, hi] = box[axis], mid = (lo + hi) / 2
  return [[lo, mid], [mid, hi]].every(range => {
    const child = box.map(pair => pair.slice())
    child[axis] = range
    return outward(vertices, child, depth + 1)
  })
}

export function checkResident({ doc, read }, kind) {
  const names = ['Head', 'EyeL', 'EyeR', 'LashL', 'LashR', 'BrowL', 'BrowR',
    ...(kind === 'puffin' ? ['Beak'] : ['Smile', 'Joy'])]
  const head = doc.nodes.find(n => n.name === 'Head')
  const faces = []
  let total = 0
  for (const name of names) {
    const id = doc.nodes.findIndex(n => n.name === name)
    const node = doc.nodes[id]
    if (!node || node !== head && !head.children?.includes(id)) throw Error(`${name} missing from Head`)
    if (node.matrix || node.rotation || node.scale) throw Error(`${name} requires a translation-only bind pose`)
    const offset = node === head ? [0, 0, 0] : node.translation ?? [0, 0, 0]
    const eye = /^(Eye|Lash)/.test(name)
    const deforms = eye || ['Head', 'Joy', 'Smile'].includes(name)
    let moving = 0
    for (const [part, p] of doc.meshes[node.mesh].primitives.entries()) {
      const label = `${name} primitive ${part}`
      const channel = (key, type, component = 5126) => {
        const index = p.attributes[key]
        const a = index === undefined ? null : read(index, key)
        if (a?.type !== type || a.componentType !== component || component === 5121 && !a.normalized) {
          throw Error(`${label} invalid ${key}`)
        }
        return a
      }
      const pos = channel('POSITION', 'VEC3')
      const normals = channel('NORMAL', 'VEC3')
      const color = deforms && channel('COLOR_0', 'VEC4', 5121)
      const uv = deforms && channel('TEXCOORD_1', 'VEC2')
      const vertices = Array.from({ length: pos.count }, (_, i) => {
        const point = pos.row(i)
        const move = deforms && motion(point, color.row(i), uv.row(i)[0], eye, kind === 'owl')
        return { point, move, normal: normals.row(i), rest: point.map((x, k) => x + offset[k]) }
      })
      const indices = p.indices === undefined ? null : read(p.indices, 'indices')
      for (let i = 0; i < (indices?.count ?? pos.count); i += 3) {
        const tri = [i, i + 1, i + 2].map(j => vertices[indices ? indices.row(j) : j])
        faces.push({ node: name, part: `${name}[${part}]`, triangle: i / 3, points: tri.map(v => v.rest) })
        if (!tri.some(v => v.move)) continue
        const box = eye ? [[0, 1], [0, 1]] : [[0, 1], [0, 1], [0, 1]]
        if (!outward(tri, box)) throw Error(`${label} triangle ${i / 3} cannot certify outward orientation`)
        moving++
      }
    }
    if (deforms && !moving) throw Error(`${name} lacks expression travel`)
    total += moving
  }
  checkFaces(faces, kind, { crossNodes: true })
  return total
}
