import { checkCorners, checkFaces } from './depth.mjs'

const widths = { SCALAR: 1, VEC2: 2, VEC3: 3, VEC4: 4 }
const formats = {
  5120: Int8Array, 5121: Uint8Array, 5122: Int16Array,
  5123: Uint16Array, 5125: Uint32Array, 5126: Float32Array
}

function requireField(ok, message) {
  if (!ok) throw Error(message)
}

// Nooken ships binary glTF 2.0 meshes with one embedded buffer. Read the
// source attributes directly so Godot cannot repair a bad export for the test.
export function openGlb(data) {
  requireField(data.length >= 28 && data.toString('ascii', 0, 4) === 'glTF' &&
    data.readUInt32LE(4) === 2 && data.readUInt32LE(8) === data.length, 'invalid GLB header')
  const end = 20 + data.readUInt32LE(12)
  requireField(end % 4 === 0 && end + 8 <= data.length && data.toString('ascii', 16, 20) === 'JSON' &&
    data.toString('ascii', end + 4, end + 8) === 'BIN\0' &&
    data.readUInt32LE(end) === data.length - end - 8, 'invalid GLB chunks')
  const doc = JSON.parse(data.toString('utf8', 20, end))
  const bin = data.subarray(end + 8)
  const size = doc.buffers?.[0]?.byteLength
  requireField(doc.asset?.version === '2.0' && doc.meshes?.length && doc.buffers?.length === 1 &&
    !doc.buffers[0].uri && Number.isInteger(size) && size <= bin.length && size >= bin.length - 3,
    'invalid mesh or buffer metadata')

  function unpack(source, Type, width, count) {
    const view = doc.bufferViews[source.bufferView]
    requireField(Number.isInteger(source.bufferView) && view?.buffer === 0, 'invalid buffer view')
    const bytes = Type.BYTES_PER_ELEMENT
    const stride = view.byteStride ?? width * bytes
    const offset = source.byteOffset ?? 0
    const base = view.byteOffset ?? 0
    const length = stride * (count - 1) + width * bytes
    requireField([base, offset, view.byteLength, stride].every(n => Number.isInteger(n) && n >= 0) &&
      stride >= width * bytes && stride % bytes === 0 && (base + offset) % bytes === 0 &&
      offset + length <= view.byteLength && base + view.byteLength <= size, 'accessor outside buffer view')
    const values = new Type(bin.buffer, bin.byteOffset + base + offset, length / bytes)
    if (stride === width * bytes) return values
    const packed = new Type(count * width)
    for (let i = 0; i < count; i++) {
      const start = i * (stride / bytes)
      packed.set(values.subarray(start, start + width), i * width)
    }
    return packed
  }

  function read(index, name) {
    const a = doc.accessors[index]
    const Type = formats[a?.componentType]
    const width = widths[a?.type]
    requireField(Number.isInteger(index) && Number.isInteger(width) && Number.isInteger(a.componentType) &&
      Type && Number.isInteger(a.count) && a.count > 0, `invalid ${name} accessor ${index}`)
    let values = a.bufferView === undefined ? new Type(a.count * width) : unpack(a, Type, width, a.count)
    if (a.sparse) {
      if (a.bufferView !== undefined) values = values.slice()
      const { indices, count } = a.sparse
      requireField(Number.isInteger(count) && count > 0 && count <= a.count &&
        [5121, 5123, 5125].includes(indices.componentType), 'invalid sparse accessor')
      const ids = unpack(indices, formats[indices.componentType], 1, count)
      const patches = unpack(a.sparse.values, Type, width, count)
      for (let i = 0; i < count; i++) {
        requireField(ids[i] < a.count && (!i || ids[i - 1] < ids[i]), 'invalid sparse index')
        values.set(patches.subarray(i * width, (i + 1) * width), ids[i] * width)
      }
    }
    const min = Array(width).fill(Infinity)
    const max = Array(width).fill(-Infinity)
    for (let i = 0; i < a.count; i++) {
      for (let k = 0; k < width; k++) {
        const n = values[i * width + k]
        if (!Number.isFinite(n)) throw Error(`non-finite ${name} at vertex ${i}`)
        min[k] = Math.min(min[k], n)
        max[k] = Math.max(max[k], n)
      }
      if (name === 'NORMAL') {
        const j = i * 3
        const length = values[j] ** 2 + values[j + 1] ** 2 + values[j + 2] ** 2
        if (width !== 3 || Math.abs(length - 1) > 0.01) throw Error(`invalid normal at vertex ${i}`)
      }
    }
    for (const [key, actual] of Object.entries({ min, max })) {
      if (name !== 'POSITION' && !a[key]) continue
      requireField(Array.isArray(a[key]) && a[key].length === width &&
        actual.every((value, i) => Number.isFinite(a[key][i]) &&
          Math.abs(a[key][i] - value) <= 1e-6 * Math.max(1, Math.abs(value))), `stale ${name} ${key} bounds`)
    }
    function row(i) {
      const start = i * width
      if (width === 1) return values[start]
      return Array.from(values.subarray(start, start + width))
    }
    return { ...a, row, max, values }
  }
  return { doc, read }
}

// Only the particle emitters use these UV tags in garden_vertex.gdshaderinc
// and motion.gdshaderinc. The separate snow globe glass uses ordinary UVs.
const emitters = new Map([
  ['game/features/garden/koi_pond.glb', 25],
  ['game/features/garden/cherry_tree.glb', 26],
  ['plugins/plugins/christmas/godot/meshes/holiday_cocoa.glb', 9],
  ['plugins/plugins/christmas/godot/meshes/snow_globe.glb', 10],
  ['plugins/plugins/christmas/godot/meshes/new_year_stars.glb', 11]
])

function trajectory(tag, uv, ids) {
  if (!tag || !uv) return ''
  const [u, seed] = uv.row(ids[0])
  if (Math.round(u * 32) !== tag || seed < -0.5) return ''
  for (const i of ids.slice(1)) {
    const [x, y] = uv.row(i)
    requireField(Math.round(x * 32) === tag && seed === y, 'inconsistent particle trajectory')
  }
  return tag === 9 ? seed - Math.floor(seed) : seed // Steam repeats at phase 1.
}

// Respect splits at a crease or UV seam. Joining by rounded positions here
// would also join neighbouring roof tiles and displaced particle systems.
function checkIndices(indices, count, mesh, part) {
  const used = new Uint8Array(count)
  const edges = new Map()
  for (let i = 0; i < indices.count; i++) {
    const a = indices.values[i]
    const b = indices.values[i % 3 === 2 ? i - 2 : i + 1]
    used[a] = 1
    const key = Math.min(a, b) * count + Math.max(a, b)
    const prior = edges.get(key)
    const direction = a < b ? 1 : -1
    if (prior === 0 || prior === direction) {
      const problem = prior === 0 ? 'branching edge' : 'inconsistent winding'
      throw Error(`${mesh} ${problem} in primitive ${part} triangle ${Math.floor(i / 3)} at ${a}, ${b}`)
    }
    edges.set(key, prior === undefined ? direction : 0)
  }
  const unused = used.indexOf(0)
  if (unused >= 0) throw Error(`${mesh} unused vertex ${unused} in primitive ${part}`)
}

export function checkGlb(data, path = '') {
  const { doc, read } = openGlb(data)
  const tag = emitters.get(path)
  let total = 0
  for (const [id, mesh] of doc.meshes.entries()) {
    const meshName = mesh.name ?? id
    const faces = []
    for (const [part, p] of mesh.primitives.entries()) {
      requireField((p.mode ?? 4) === 4, 'expected triangle geometry')
      if (p.material !== undefined) {
        requireField(Number.isInteger(p.material) && doc.materials?.[p.material], 'invalid material index')
      }
      const attributes = {}
      for (const [name, index] of Object.entries(p.attributes)) attributes[name] = read(index, name)
      const { POSITION: pos, TEXCOORD_0: uv } = attributes
      requireField(pos?.type === 'VEC3' && pos.componentType === 5126 && (!uv || uv.type === 'VEC2') &&
        Object.values(attributes).every(a => a.count === pos.count), 'invalid vertex attributes')
      const indices = p.indices === undefined ? null : read(p.indices, 'indices')
      if (indices) requireField(indices.type === 'SCALAR' && [5121, 5123, 5125].includes(indices.componentType) &&
        indices.max[0] < pos.count, 'invalid triangle index')
      const count = indices?.count ?? pos.count
      requireField(count % 3 === 0, 'incomplete triangle')
      if (indices) checkIndices(indices, pos.count, meshName, part)
      const vertices = Array.from({ length: pos.count }, (_, i) => pos.row(i))
      for (let i = 0; i < count; i += 3) {
        const ids = [i, i + 1, i + 2].map(j => indices ? indices.row(j) : j)
        const face = { part, triangle: i / 3, points: ids.map(j => vertices[j]), motion: trajectory(tag, uv, ids) }
        if (attributes.NORMAL) checkCorners(face, ids, attributes.NORMAL.values, meshName)
        faces.push(face)
      }
      // Stored normals belong to the basis. Apply the default shape keys
      // to the shared points before checking the actual rest geometry.
      for (const [target, attributes] of (p.targets ?? []).entries()) {
        if (attributes.POSITION === undefined) continue
        const delta = read(attributes.POSITION, 'morph position')
        const weight = mesh.weights?.[target] ?? 0
        requireField(delta.type === 'VEC3' && delta.count === pos.count && Number.isFinite(weight),
          'invalid morph target')
        if (!weight) continue
        for (const [i, point] of vertices.entries()) {
          const offset = delta.row(i)
          for (let k = 0; k < 3; k++) point[k] += weight * offset[k]
        }
      }
    }
    requireField(faces.length > 0, 'empty mesh')
    checkFaces(faces, meshName)
    total += faces.length
  }
  return total
}
