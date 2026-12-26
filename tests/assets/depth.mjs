// glTF uses metres. Allow a few float32 steps at the scale of the island props.
const gap = 2e-6
const parallel = Math.cos(0.12 * Math.PI / 180)
const axes = [0, 1, 2]
const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
const cross = (a, b) => [
  a[1] * b[2] - a[2] * b[1],
  a[2] * b[0] - a[0] * b[2],
  a[0] * b[1] - a[1] * b[0]
]
const step = (a, v, t) => axes.map(k => a[k] + v[k] * t)
const label = f => `primitive ${f.part} triangle ${f.triangle}`
export { sub, dot, cross }

// Smoothed normals can be tangent to a face. A flat morph basis has no
// reliable orientation and is checked for collapse in its rest pose later.
export function checkCorners(face, ids, normals, mesh) {
  const [a, b, c] = face.points
  const n = cross(sub(b, a), sub(c, a))
  const length = Math.sqrt(dot(n, n))
  if (length < 2e-11) return
  for (const corner of axes) {
    const k = 3 * ids[corner]
    const projection = n[0] * normals[k] + n[1] * normals[k + 1] + n[2] * normals[k + 2]
    if (projection < -0.001 * length) throw Error(`${mesh} inward normal at ${label(face)} corner ${corner}`)
  }
}

// A whole part can be inside out even when its normals agree with every
// face. Join UV seams by position, then follow edges, never lone vertices.
function checkShells(faces, mesh) {
  if (faces.length < 4) return
  const vertices = new Map()
  const edges = new Map()
  const stride = 3 * faces.length
  function weld(point) {
    const key = point.map(x => Math.round(x * 1e6)).join(',')
    if (!vertices.has(key)) vertices.set(key, vertices.size)
    return vertices.get(key)
  }
  const links = faces.map((face, i) => {
    const ids = face.points.map(weld)
    return axes.map(k => {
      const a = ids[k], b = ids[(k + 1) % 3]
      const key = Math.min(a, b) * stride + Math.max(a, b)
      if (!edges.has(key)) edges.set(key, [-1, -1])
      const pair = edges.get(key)
      const side = a < b ? 0 : 1
      // Each edge must have exactly one face in each direction.
      pair[side] = pair[side] === -1 ? i : -2
      return pair
    })
  })
  const seen = new Uint8Array(faces.length)
  for (let start = 0; start < faces.length; start++) {
    if (seen[start]) continue
    const pending = [start]
    const origin = faces[start].points[0]
    let closed = true, volume = 0
    while (pending.length) {
      const i = pending.pop()
      if (seen[i]) continue
      seen[i] = 1
      const [a, b, c] = faces[i].points
      volume += dot(sub(a, origin), cross(sub(b, a), sub(c, a))) / 6
      for (const [left, right] of links[i]) {
        if (left < 0 || right < 0) closed = false
        else pending.push(left === i ? right : left)
      }
    }
    if (closed && volume < -1e-13) throw Error(`${mesh} inverted shell at ${label(faces[start])}`)
  }
}

// Bound the candidate search even on the large single-material island meshes.
function tree(faces) {
  const min = [Infinity, Infinity, Infinity]
  const max = [-Infinity, -Infinity, -Infinity]
  const lo = min.slice(), hi = max.slice()
  for (const f of faces) {
    for (const k of axes) {
      min[k] = Math.min(min[k], f.min[k])
      max[k] = Math.max(max[k], f.max[k])
      const center = (f.min[k] + f.max[k]) / 2
      lo[k] = Math.min(lo[k], center)
      hi[k] = Math.max(hi[k], center)
    }
  }
  if (faces.length <= 12) return { min, max, faces }
  const extent = sub(hi, lo)
  const axis = extent.indexOf(Math.max(...extent))
  const midpoint = lo[axis] + hi[axis]
  const left = [], right = []
  for (const face of faces) {
    const half = face.min[axis] + face.max[axis] < midpoint ? left : right
    half.push(face)
  }
  if (left.length && right.length) return { min, max, left: tree(left), right: tree(right) }
  return { min, max, faces }
}

function touches(a, b) {
  for (const k of axes) {
    if (a.min[k] > b.max[k] + gap || a.max[k] + gap < b.min[k]) return false
  }
  return true
}

function visit(a, node, inspect) {
  if (!touches(a, node)) return
  if (node.faces) {
    for (const b of node.faces) {
      if (b.id > a.id && touches(a, b) && dot(a.normal, b.normal) >= parallel) inspect(a, b)
    }
  } else {
    visit(a, node.left, inspect)
    visit(a, node.right, inspect)
  }
}

// Clip B to the three edge planes of A. Shared vertices and abutting edges
// have zero area. Check separation at every corner of the common polygon.
function overlap(a, b) {
  let poly = b.points
  for (const i of axes) {
    const origin = a.points[i]
    const inward = cross(a.normal, sub(a.points[(i + 1) % 3], origin))
    const next = []
    let p = poly.at(-1)
    let start = dot(inward, sub(p, origin))
    for (const q of poly) {
      const end = dot(inward, sub(q, origin))
      if ((start < 0) !== (end < 0)) next.push(step(p, sub(q, p), start / (start - end)))
      if (end >= 0) next.push(q)
      p = q
      start = end
    }
    if (next.length < 3) return
    poly = next
  }
  if (poly.some(p => Math.abs(dot(a.normal, sub(p, a.points[0]))) > gap)) return
  let area = 0
  for (let i = 2; i < poly.length; i++) {
    area += dot(a.normal, cross(sub(poly[i - 1], poly[0]), sub(poly[i], poly[0]))) / 2
  }
  if (area < 1e-7) return // less than 0.1 square millimetres
  const center = axes.map(k => poly.reduce((sum, p) => sum + p[k], 0) / poly.length)
  const samples = [center, ...poly.map(p => step(center, sub(p, center), 0.78))]
  return { area, samples }
}

function blocks(face, origin, direction) {
  const den = dot(face.normal, direction)
  if (Math.abs(den) < 1e-9) return false
  const t = dot(face.normal, sub(face.points[0], origin)) / den
  if (t <= gap * 2) return false
  const hit = step(origin, direction, t)
  for (const i of axes) {
    const p = face.points[i]
    const edge = sub(face.points[(i + 1) % 3], p)
    if (dot(face.normal, cross(edge, sub(hit, p))) < -1e-12) return false
  }
  return true
}

// A frontal view misses contacts underneath a lip or between adjacent shelves.
const views = [7, 31, 52].flatMap(degrees => {
  const pitch = degrees * Math.PI / 180
  return Array.from({ length: 12 }, (_, i) => {
    const yaw = i * Math.PI / 6
    return [Math.sin(yaw) * Math.cos(pitch), Math.sin(pitch), Math.cos(yaw) * Math.cos(pitch)]
  })
})

function blocked(node, origin, direction, a, b) {
  let near = 0, far = Infinity
  for (const k of axes) {
    if (direction[k] === 0) {
      if (origin[k] < node.min[k] || origin[k] > node.max[k]) return false
      continue
    }
    const u = (node.min[k] - origin[k]) / direction[k]
    const v = (node.max[k] - origin[k]) / direction[k]
    near = Math.max(near, Math.min(u, v))
    far = Math.min(far, Math.max(u, v))
    if (near > far) return false
  }
  if (node.faces) return node.faces.some(f => f !== a && f !== b && blocks(f, origin, direction))
  return blocked(node.left, origin, direction, a, b) || blocked(node.right, origin, direction, a, b)
}

function checkSurface(faces, mesh, crossNodes) {
  if (faces.length < 2) return
  const index = tree(faces)
  function inspect(a, b) {
    if (crossNodes && a.node === b.node) return
    if (axes.every(k => a.min[k] === b.min[k] && a.max[k] === b.max[k]) &&
        a.points.every(p => b.points.some(q => axes.every(k => p[k] === q[k])))) {
      throw Error(`${mesh} duplicate faces at ${label(a)} and ${label(b)}`)
    }
    // Require a clear oblique sightline from above the horizon. Covered
    // joins and the undersides of adjacent terrain skirts can share a plane.
    const patch = overlap(a, b)
    if (!patch || !views.some(d => dot(a.normal, d) > 0.05 &&
      patch.samples.some(p => !blocked(index, p, d, a, b)))) return
    const mm2 = (patch.area * 1e6).toFixed(2)
    throw Error(`${mesh} exposed overlap of ${mm2} mm² at ${label(a)} and ${label(b)}`)
  }
  for (const face of faces) visit(face, index, inspect)
}

export function checkFaces(faces, mesh, { crossNodes = false } = {}) {
  const groups = new Map()
  for (const [id, face] of faces.entries()) {
    const [a, b, c] = face.points
    const ab = sub(b, a), ac = sub(c, a), bc = sub(c, b)
    const normal = cross(ab, ac)
    const length = Math.sqrt(dot(normal, normal))
    if (length < 2e-11) throw Error(`${mesh} collapsed ${label(face)}`)
    // A ring of almost coincident vertices can pass the area test if the
    // third point is on a distant rim. Check only actual triangle edges.
    if (Math.min(dot(ab, ab), dot(ac, ac), dot(bc, bc)) <= 1e-10) {
      throw Error(`${mesh} edge at or below 10 micrometres in ${label(face)}`)
    }
    face.id = id
    face.normal = normal.map(k => k / length)
    face.min = axes.map(k => Math.min(a[k], b[k], c[k]))
    face.max = axes.map(k => Math.max(a[k], b[k], c[k]))
    if (!groups.has(face.motion)) groups.set(face.motion, [])
    groups.get(face.motion).push(face)
  }
  for (const group of groups.values()) {
    checkSurface(group, mesh, crossNodes)
    // Separately moving parts never form one closed shell.
    if (!crossNodes) checkShells(group, mesh)
  }
}
