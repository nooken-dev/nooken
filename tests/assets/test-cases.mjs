import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import test from 'node:test'
import { fileURLToPath } from 'node:url'
import { checkGlb } from './glb.mjs'

// The two source triangles have independent vertices, as on a UV or paint seam.
const face = [[0, 0, 0], [2, 0, 0], [0, 2, 0]]
const inset = [[0.2, 0.1, 0], [1.3, 0.3, 0], [0.7, 2, 0]]
const shift = (points, z) => points.map(([x, y]) => [x, y, z])

function glb(points, { tags, edit, weight, normals, indices } = {}) {
  const json = {
    asset: { version: '2.0' }, scenes: [{ nodes: [0] }], nodes: [{ mesh: 0 }],
    meshes: [{ primitives: [{ attributes: { POSITION: 0 } }] }],
    buffers: [], bufferViews: [], accessors: []
  }
  const parts = []
  function view(buffer) {
    const byteOffset = parts.reduce((sum, part) => sum + part.length, 0)
    json.bufferViews.push({ buffer: 0, byteOffset, byteLength: buffer.length })
    parts.push(buffer)
    return parts.length - 1
  }
  function add(data, type) {
    const bufferView = view(Buffer.from(new Float32Array(data.flat()).buffer))
    json.accessors.push({ bufferView, count: data.length, componentType: 5126, type })
  }
  add(points, 'VEC3')
  for (const bound of ['min', 'max']) {
    json.accessors[0][bound] = [0, 1, 2].map(i => Math[bound](...points.map(p => p[i])))
  }
  if (tags) {
    json.meshes[0].primitives[0].attributes.TEXCOORD_0 = 1
    add(tags.flatMap(([tag, phase]) => Array(3).fill([tag / 32, phase])), 'VEC2')
  }
  if (normals) {
    json.meshes[0].primitives[0].attributes.NORMAL = json.accessors.length
    add(normals, 'VEC3')
  }
  if (indices) {
    const bufferView = view(Buffer.from(Uint32Array.from(indices).buffer))
    json.meshes[0].primitives[0].indices = json.accessors.length
    json.accessors.push({ bufferView, count: indices.length, componentType: 5125, type: 'SCALAR' })
  }
  if (weight !== undefined) {
    const indices = view(Buffer.from([3, 4, 5, 0]))
    const values = view(Buffer.from(Float32Array.of(0, 0, 1, 0, 0, 1, 0, 0, 1).buffer))
    json.meshes[0].weights = [weight]
    json.meshes[0].primitives[0].targets = [{ POSITION: json.accessors.length }]
    json.accessors.push({ count: 6, componentType: 5126, type: 'VEC3', sparse: {
      count: 3, indices: { bufferView: indices, componentType: 5121 }, values: { bufferView: values }
    } })
  }
  const bin = Buffer.concat(parts)
  json.buffers.push({ byteLength: bin.length })
  if (edit) edit(json, bin)
  const text = Buffer.from(JSON.stringify(json))
  const metadata = Buffer.concat([text, Buffer.alloc((4 - text.length % 4) % 4, 32)])
  const word = n => Buffer.from(Uint32Array.of(n).buffer)
  return Buffer.concat([
    Buffer.from('glTF'), word(2), word(28 + metadata.length + bin.length),
    word(metadata.length), Buffer.from('JSON'), metadata, word(bin.length), Buffer.from('BIN\0'), bin
  ])
}

test('rejects stale POSITION bounds, non-finite coordinates and out-of-range triangles', () => {
  assert.throws(() => checkGlb(glb(face, { edit: d => { d.accessors[0].max[1] = 1 } })), /bounds/)
  assert.throws(() => checkGlb(glb(face, { edit: d => { d.accessors[0].min[1] = null } })), /bounds/)
  assert.throws(() => checkGlb(glb(face, { edit: (_, bin) => bin.writeFloatLE(NaN, 4) })), /finite/)
  assert.throws(() => checkGlb(glb(face, { edit: (d, bin) => {
    d.meshes[0].primitives[0].indices = 1
    d.accessors.push({ bufferView: 0, componentType: 5121, type: 'SCALAR', count: 3 })
    bin.set([0, 1, 3])
  } })), /index/)
})

test('rejects collapsed poles and repeated faces after cyclic vertex reordering', () => {
  assert.throws(() => checkGlb(glb([[0, 0, 0], [0, 0, 0], [1, 0, 0]])), /collapsed/)
  assert.throws(() => checkGlb(glb([...face, face[2], face[0], face[1]])), /duplicate/)
})

test('detects a tiny tip edge even when its triangle has ample area', () => {
  const tip = width => glb([[0, 0, 0], [width, 0, 0], [0, 0.04, 0]])
  assert.throws(() => checkGlb(tip(0.000009)), /10 micrometres.*triangle 0/)
  assert.equal(checkGlb(tip(0.000011)), 1)
})

test('distinguishes indexed cuts, reversed joins, branches and loose vertices', () => {
  const points = [...face, [0, 0, 1], [0, 0, -1]]
  const model = (indices, count = 4) => glb(points.slice(0, count), { indices })
  assert.equal(checkGlb(model([0, 1, 2, 1, 0, 3])), 2)
  assert.throws(() => checkGlb(model([0, 1, 2, 0, 1, 3])), /inconsistent winding/)
  assert.throws(() => checkGlb(model([0, 1, 2, 1, 0, 3, 0, 1, 4], 5)), /branching edge/)
  assert.throws(() => checkGlb(model([0, 1, 2])), /unused vertex 3/)
})

test('compares different primitives in one mesh across the bounds tree', () => {
  const faces = Array.from({ length: 18 }, (_, i) => shift(face, i))
  const model = glb(faces.flat(), { edit: d => {
    d.meshes[0].primitives.push({ attributes: { POSITION: 0 } })
  } })
  assert.throws(() => checkGlb(model), /duplicate.*primitive 0.*primitive 1/)
})

test('catches exposed overlapping faces on horizontal and inclined planes', () => {
  const pair = [...face, ...inset]
  assert.throws(() => checkGlb(glb(pair)), /overlap/)
  assert.throws(() => checkGlb(glb([...face, ...shift(inset, 0.000001)])), /overlap/)
  assert.throws(() => checkGlb(glb(pair.map(([x, y]) => [x, 0, -y]))), /overlap/)
  assert.throws(() => checkGlb(glb(pair.map(([x, y]) => [x, y, x + y]))), /overlap/)
})

test('a narrow shelf above the contact still leaves an oblique sightline', () => {
  const shelf = [[-1, -1, 1], [4, -1, 1], [-1, 4, 1]]
  assert.throws(() => checkGlb(glb([...face, ...inset, ...shelf])), /overlap/)
})

test('detects an exposed corner even when the center is covered', () => {
  const cover = [[-5, -5, 0.001], [0.9, -5, 0.001], [0.9, 10, 0.001]]
  assert.throws(() => checkGlb(glb([...face, ...inset, ...cover])), /overlap/)
})

test('allows shared edges, opposite sides, separated layers and covered joins', () => {
  assert.equal(checkGlb(glb([...face, face[1], [2, 2, 0], face[2]])), 2)
  assert.equal(checkGlb(glb(face.concat([...face].reverse()))), 2)
  assert.equal(checkGlb(glb([...face, ...shift(inset, 0.001)])), 2)
  const cover = [[-50, -50, 1], [150, -50, 1], [-50, 150, 1]]
  assert.equal(checkGlb(glb([...face, ...inset, ...cover])), 3)
})

test('checks the facial geometry in its default sparse morph pose', () => {
  assert.equal(checkGlb(glb([...face, ...face], { weight: 1 })), 2)
  assert.throws(() => checkGlb(glb([...face, ...shift(face, -1)], { weight: 1 })), /duplicate/)
})

test('detects broken normal data and truncated vertex views', () => {
  assert.throws(() => checkGlb(glb(face, { edit: d => {
    d.meshes[0].primitives[0].attributes.NORMAL = 0
  } })), /normal/)
  assert.throws(() => checkGlb(glb(face, { edit: d => { d.bufferViews[0].byteLength = 12 } })), /buffer/)
})

test('detects one inward corner while allowing tangent shading normals', () => {
  const z = [0, 0, 1]
  const model = n => glb(face, { normals: [z, z, n] })
  assert.throws(() => checkGlb(model([0, 0, -1])), /inward normal.*triangle 0.*corner 2/)
  assert.equal(checkGlb(model([1, 0, -0.0005])), 1)
  assert.throws(() => checkGlb(model([1, 0, -0.002])), /inward normal/)
})

test('compares stored normals with the basis before a default morph opens a flat triangle', () => {
  const line = [[0, 0, 0], [1, 0, 0], [2, 0, 0]]
  const normals = [...face.map(() => [0, 0, 1]), ...line.map(() => [0, 0, -1])]
  const model = glb([...face, ...line], { normals, weight: 1, edit: (d, bin) => {
    bin.writeFloatLE(1, d.bufferViews.at(-1).byteOffset + 7 * 4)
  } })
  assert.equal(checkGlb(model), 2)
})

test('checks each closed shell separately across seams and a shared vertex', () => {
  const [o, x, y] = face
  const z = [0, 0, 2]
  const shell = [[o, y, x], [o, x, z], [o, z, y], [x, y, z]].flat()
  const reversed = [...shell].reverse().map(([a, b, c]) => [2 + a / 10, b / 10, c / 10])
  reversed[0][0] += 2e-7 // Separate UV corners within a micrometre.
  const d = -1 / Math.sqrt(3)
  const normals = [[d, d, d], [1, 0, 0], [0, 1, 0], [0, 0, 1]].flatMap(n => [n, n, n])
  assert.equal(checkGlb(glb(shell)), 4)
  assert.equal(checkGlb(glb(reversed.slice(3))), 3)
  assert.throws(() => checkGlb(glb(reversed, { normals })), /inverted shell/)
  assert.throws(() => checkGlb(glb([...shell, ...reversed])), /inverted shell.*triangle 4/)
})

test('reads interleaved position and normal streams without mixing their bounds', () => {
  const points = face.flatMap(p => [p, [0, 0, 1]])
  const model = glb(points, { edit: d => {
    d.bufferViews[0].byteStride = 24
    d.accessors[0].count = 3
    d.accessors[0].max[2] = 0
    d.accessors.push({ bufferView: 0, componentType: 5126, type: 'VEC3', count: 3, byteOffset: 12 })
    d.meshes[0].primitives[0].attributes.NORMAL = 1
  } })
  assert.equal(checkGlb(model), 1)
})

test('allows distinct particle trajectories only in the shaders that displace them', () => {
  const christmas = 'plugins/plugins/christmas/godot/meshes/snow_globe.glb'
  const glass = 'plugins/plugins/christmas/godot/meshes/snow_globe_glass.glb'
  const cocoa = 'plugins/plugins/christmas/godot/meshes/holiday_cocoa.glb'
  const garden = 'game/features/garden/koi_pond.glb'
  const repeated = (tag, phase) => glb([...face, ...face], { tags: [[tag, 0], [tag, phase]] })
  assert.equal(checkGlb(repeated(10, 0.5), christmas), 2)
  assert.equal(checkGlb(repeated(25, 0.5), garden), 2)
  assert.throws(() => checkGlb(repeated(10, 0.5), glass), /duplicate/)
  assert.throws(() => checkGlb(repeated(9, 1), cocoa), /duplicate/)
  const axle = glb([...face, ...face], { tags: [[26, -1], [26, -2]] })
  assert.throws(() => checkGlb(axle, 'game/features/garden/cherry_tree.glb'), /duplicate/)
  assert.throws(() => checkGlb(repeated(10, 0), christmas), /duplicate/)
  assert.throws(() => checkGlb(repeated(10, 0.5), garden), /duplicate/)
  assert.throws(() => checkGlb(repeated(4, 0.5), christmas), /duplicate/)
})

test('finds optional bundled assets and skips staged external plugin copies', t => {
  const root = mkdtempSync(join(tmpdir(), 'nooken-glb-'))
  t.after(() => rmSync(root, { recursive: true, force: true }))
  const add = (dir, data) => {
    mkdirSync(join(root, dir), { recursive: true })
    writeFileSync(join(root, dir, 'fixture.glb'), data)
  }
  const cli = fileURLToPath(new URL('test-glb.mjs', import.meta.url))
  const run = () => spawnSync(process.execPath, [cli, root], { encoding: 'utf8' })
  for (const dir of ['game/features', 'game/world', 'plugins']) add(dir, glb(face))
  add('game/plugins/external/duplicate', 'invalid')
  assert.equal(run().status, 0)
  mkdirSync(join(root, 'game/plugins/bundled'))
  assert.equal(run().status, 0)
  add('game/plugins/bundled/watch', 'invalid')
  const failure = run()
  assert.equal(failure.status, 1)
  assert.match(failure.stderr, /game\/plugins\/bundled\/watch\/fixture.glb/)
})
