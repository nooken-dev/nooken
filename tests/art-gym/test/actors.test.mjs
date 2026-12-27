import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { gunzipSync } from 'node:zlib'
import { Matrix4, Quaternion, Vector3 } from 'three'
import { cast, clips } from '../actors-clips.mjs'

const asset = id => new URL(
  id === 'hermes' ? '../../../plugins/hermes/godot/character/hermes_tripo.glb'
    : '../../../game/world/people/agents/' + id + '.glb',
  import.meta.url
)
const armJoint = /^(Arm|Forearm|Hand|ShoulderBlend|ElbowBlend|WristBlend)[LR]$/

function readModel(id) {
  const glb = readFileSync(asset(id))
  const end = 20 + glb.readUInt32LE(12)
  const model = JSON.parse(glb.toString('utf8', 20, end))
  function read(slot, type, width) {
    const accessor = model.accessors[slot]
    const view = model.bufferViews[accessor.bufferView]
    const offset = glb.byteOffset + end + 8 + (view.byteOffset ?? 0) + (accessor.byteOffset ?? 0)
    return new type(glb.buffer, offset, accessor.count * width)
  }
  return { model, read }
}

for (const { id } of cast.filter(actor => actor.id !== 'player')) {
  test(id + ' keeps the waist independent of the arms and localizes the lids', () => {
    const { model, read } = readModel(id)
    const { attributes, targets } = model.meshes[0].primitives[0]
    const waistAttrs = id === 'rabbit' ? model.meshes[0].primitives[2].attributes : attributes
    assert.ok(Number.isInteger(attributes.TEXCOORD_1), 'each eye needs a fitted material patch')
    const points = read(attributes.POSITION, Float32Array, 3)
    const waistPoints = read(waistAttrs.POSITION, Float32Array, 3)
    const joints = read(waistAttrs.JOINTS_0, Uint16Array, 4)
    const weights = read(waistAttrs.WEIGHTS_0, Float32Array, 4)
    const names = model.skins[0].joints.map(j => model.nodes[j].name)
    let waist = 0
    for (let i = 0; i < waistPoints.length / 3; i++) {
      const [x, y, z] = waistPoints.subarray(i * 3, i * 3 + 3)
      if (Math.abs(x) >= .25 || y <= .35 || y >= .435 || z <= .09) continue
      waist++
      for (let j = i * 4; j < i * 4 + 4; j++) {
        if (armJoint.test(names[joints[j]])) {
          assert.equal(weights[j], 0, 'waist follows an arm')
        }
      }
    }
    assert.ok(waist > 50, 'sampled the front of the waist')
    for (const [i, target] of targets.slice(0, 2).entries()) {
      const blink = read(target.POSITION, Float32Array, 3)
      const normals = read(target.NORMAL, Float32Array, 3)
      let moved = 0
      for (let p = 0; p < blink.length; p += 3) {
        assert.ok(blink[p] === 0 && blink[p + 1] === 0, 'blink squeezes the face')
        if (!blink[p + 2]) continue
        moved++
        assert.ok(Math.abs(blink[p + 2]) < .030 && points[p + 2] > 0, 'lid stretches the scan')
        assert.equal(points[p] > 0, i === 1, 'eyelid reaches the opposite eye')
      }
      assert.ok(moved > 30 && normals.some(value => Math.abs(value) > .02), 'the lid replaces the molded eye relief')
    }
  })
}

function readMotion() {
  const raw = gunzipSync(readFileSync(new URL('../tracks/actors.bin', import.meta.url)))
  const start = raw.readUInt32LE(0) + 4
  const tracks = JSON.parse(raw.toString('utf8', 4, start))
  const channels = new Int16Array(raw.buffer, raw.byteOffset + start)
  for (let offset = 0; offset < channels.length;) {
    const size = channels[offset++]
    for (let i = 1; i < size; i++) channels[offset + i] += channels[offset + i - 1]
    offset += size
  }
  return { tracks, channels }
}

function skinMatrices({ tracks, channels }, id, names, inverse, clip, frame) {
  const { nodes, rows } = tracks[id]
  function transform(name) {
    const start = 31 + 11 * nodes.indexOf(name)
    const values = rows[clip].slice(start, start + 10).map(offset =>
      channels[offset + 1 + (channels[offset] === 1 ? 0 : frame)] / 16384)
    return new Matrix4().compose(new Vector3().fromArray(values),
      new Quaternion().fromArray(values, 3).normalize(), new Vector3().fromArray(values, 7))
  }
  const world = transform('Model')
  return names.map((name, i) => world.clone().multiply(transform('Agent/' + name))
    .multiply(new Matrix4().fromArray(inverse, 16 * i)))
}

test('the waving elbows retain their surface orientation at close range', () => {
  const motion = readMotion()
  for (const { id } of cast.filter(actor => actor.id !== 'player')) {
    const { model, read } = readModel(id)
    const { attributes, indices } = model.meshes[0].primitives[0]
    const skin = model.skins[0]
    const names = skin.joints.map(j => model.nodes[j].name)
    const inverse = skin.inverseBindMatrices === undefined
      ? names.flatMap(() => new Matrix4().toArray())
      : read(skin.inverseBindMatrices, Float32Array, 16)
    const points = read(attributes.POSITION, Float32Array, 3)
    const normals = read(attributes.NORMAL, Float32Array, 3)
    const joints = read(attributes.JOINTS_0, Uint16Array, 4)
    const weights = read(attributes.WEIGHTS_0, Float32Array, 4)
    const faces = read(indices, model.accessors[indices].componentType === 5125 ? Uint32Array : Uint16Array, 1)
    const vertex = (values, i) => new Vector3().fromArray(values, i * 3)
    const arm = Array.from({ length: points.length / 3 }, (_, i) => {
      let amount = 0
      for (let j = i * 4; j < i * 4 + 4; j++) {
        if (armJoint.test(names[joints[j]])) amount += weights[j]
      }
      return amount
    })
    const cross = ([a, b, c]) => b.clone().sub(a).cross(c.clone().sub(a))
    const mean = ([a, b, c]) => a.clone().add(b).add(c).divideScalar(3)
    const sleeve = []
    for (let i = 0; i < faces.length; i += 3) {
      const face = faces.subarray(i, i + 3)
      if (face.some(j => points[j * 3] < .16) || face.reduce((sum, j) => sum + arm[j], 0) < .75) continue
      const area = cross(Array.from(face, j => vertex(points, j)))
      if (area.length() > .000018 && area.dot(mean(Array.from(face, j => vertex(normals, j)))) > .60 * area.length()) {
        sleeve.push(face)
      }
    }
    assert.ok(sleeve.length > 500, id + ' has enough sleeve triangles to measure')
    for (const frame of [26, 44, 56, 71, 82]) {
      const pose = skinMatrices(motion, id, names, inverse, 'wave', frame)
      function deform(i, values, direction) {
        const result = new Vector3()
        for (let j = i * 4; j < i * 4 + 4; j++) {
          if (!weights[j]) continue
          const point = vertex(values, i)
          if (direction) point.transformDirection(pose[joints[j]])
          else point.applyMatrix4(pose[joints[j]])
          result.addScaledVector(point, weights[j])
        }
        return result
      }
      const folded = sleeve.filter(face => cross(Array.from(face, i => deform(i, points, false)))
        .dot(mean(Array.from(face, i => deform(i, normals, true)))) < 0).length
      assert.ok(folded / sleeve.length < .02, `${id} frame ${frame}: ${folded} sleeve triangles fold inward`)
    }
  }
})

test('Rabbit uses separately textured clothing, with one rigid skin joint per shoe', () => {
  const { model, read } = readModel('rabbit')
  const parts = model.meshes[0].primitives
  assert.deepEqual(parts.map(part => model.materials[part.material].name),
    ['Rabbit body', 'Sweater', 'Trousers', 'Shoes'])
  assert.equal(new Set(parts.map(part => model.materials[part.material].pbrMetallicRoughness.baseColorTexture.index)).size, 4)
  for (const { attributes } of parts) {
    assert.ok(read(attributes.TEXCOORD_0, Float32Array, 2).length > 100)
  }
  const { attributes } = parts[3]
  const points = read(attributes.POSITION, Float32Array, 3)
  const joints = read(attributes.JOINTS_0, Uint16Array, 4)
  const weights = read(attributes.WEIGHTS_0, Float32Array, 4)
  const names = model.skins[0].joints.map(j => model.nodes[j].name)
  for (let i = 0; i < points.length / 3; i++) {
    assert.equal(weights[4 * i], 1)
    assert.equal(names[joints[4 * i]], points[i * 3] < 0 ? 'FootL' : 'FootR')
  }
  const knit = parts[1].attributes
  const knitPoints = read(knit.POSITION, Float32Array, 3)
  const knitJoints = read(knit.JOINTS_0, Uint16Array, 4)
  const knitWeights = read(knit.WEIGHTS_0, Float32Array, 4)
  for (let i = 0; i < knitPoints.length / 3; i++) {
    if (knitPoints[3 * i + 1] > .605) continue
    assert.equal(names[knitJoints[4 * i]], 'Body')
    assert.equal(knitWeights[4 * i], 1)
  }
})

test('every regenerated actor plants both shoes during the wave and lands on the visible scan', () => {
  const motion = readMotion()
  for (const { id } of cast.filter(actor => actor.id !== 'player')) {
    const { model, read } = readModel(id)
    const surfaces = model.meshes[0].primitives.map(({ attributes }) => ({
      points: read(attributes.POSITION, Float32Array, 3),
      joints: read(attributes.JOINTS_0, Uint16Array, 4),
      weights: read(attributes.WEIGHTS_0, Float32Array, 4)
    }))
    const skin = model.skins[0]
    const names = skin.joints.map(j => model.nodes[j].name)
    const inverse = read(skin.inverseBindMatrices, Float32Array, 16)

    function contact(clip, frame) {
      const matrices = skinMatrices(motion, id, names, inverse, clip, frame)
      const lowest = [Infinity, Infinity]
      for (const { points, joints, weights } of surfaces) {
        for (let i = 0; i < points.length / 3; i++) {
          const [x, y, z] = points.subarray(i * 3, i * 3 + 3)
          if (clip === 'wave' && y > .035) continue
          let height = 0
          for (let j = i * 4; j < i * 4 + 4; j++) {
            const m = matrices[joints[j]].elements
            height += (m[1] * x + m[5] * y + m[9] * z + m[13]) * weights[j]
          }
          const side = Number(x > 0)
          lowest[side] = Math.min(lowest[side], height)
        }
      }
      return lowest
    }

    for (const frame of [0, 24, 48, 64, 88]) {
      assert.ok(contact('wave', frame).every(y => Math.abs(y) < .02), id + ' lifted a shoe')
    }
    const ground = Math.min(...contact('fall', 54))
    assert.ok(ground >= -.004 && ground < .025, id + ' misses the floor when lying down')
  }
})

test('every actor, pose thumbnail and timeline marker resolves to recorded motion', () => {
  const raw = gunzipSync(readFileSync(new URL('../tracks/actors.bin', import.meta.url)))
  const start = raw.readUInt32LE(0) + 4
  const tracks = JSON.parse(raw.toString('utf8', 4, start))
  assert.deepEqual(Object.keys(tracks), cast.map(actor => actor.id))
  const sizes = new Map()
  for (let pos = start; pos < raw.length;) {
    const length = raw.readInt16LE(pos)
    assert.ok(length > 0)
    sizes.set((pos - start) / 2, length)
    pos += (length + 1) * 2
    assert.ok(pos <= raw.length, 'A channel runs beyond its recording')
  }
  for (const { id } of cast) {
    const { nodes, rows } = tracks[id]
    const takes = clips(id)
    if (id !== 'player') {
      const { model } = readModel(id)
      assert.deepEqual(nodes.filter(n => n.startsWith('Agent/')).sort(),
        model.skins[0].joints.map(j => 'Agent/' + model.nodes[j].name).sort())
      assert.deepEqual(model.meshes[0].extras.targetNames, ['BlinkL', 'BlinkR', 'Smile', 'Jaw'])
      for (const activity of ['search', 'read', 'reply', 'tool', 'confirm', 'balloon_attention']) assert.ok(rows[activity])
    }
    assert.deepEqual(Object.keys(rows), takes.map(clip => clip.id))
    for (const required of ['idle', 'blink', 'wave', 'walk', 'run']) {
      assert.ok(rows[required], id + ' is missing ' + required)
    }
    for (const take of takes) {
      const key = id + ' / ' + take.id
      for (const frame of [take.poster, ...Object.keys(take.markers).map(Number)]) {
        assert.ok(Number.isInteger(frame) && frame >= 0 && frame < take.frames, key)
      }
      const offsets = rows[take.id]
      // 31 expression and target components, then a transform and visibility per joint.
      assert.equal(offsets.length, 31 + 11 * nodes.length, key)
      for (const offset of offsets) {
        assert.ok([1, take.frames].includes(sizes.get(offset)), key + ' has an invalid channel')
      }
    }
  }
})
