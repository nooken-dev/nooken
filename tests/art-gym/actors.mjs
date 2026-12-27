import * as THREE from 'three'
import { gunzipSync } from 'three/addons/libs/fflate.module.js'
import { setupKitt } from './kitt.mjs'
import { setupResident } from './residents.mjs'
import { agentSurface } from './agent-surface.mjs'
import { cast, clips } from './actors-clips.mjs'
import { fieldKit, limbs } from './actors-rig.mjs'
import { loadObject, objects } from './objects.mjs'

export { cast, clips }
const people = 'game/world/people/'
const model = (io, name) => io.model(people + name + '.glb')
const libraries = new WeakMap()

async function tracks(io) {
  const bytes = gunzipSync(new Uint8Array(await io.bytes('tests/art-gym/tracks/actors.bin')))
  const length = new DataView(bytes.buffer, bytes.byteOffset).getUint32(0, true)
  const index = JSON.parse(new TextDecoder().decode(bytes.subarray(4, 4 + length)))
  const values = new Int16Array(bytes.buffer, bytes.byteOffset + 4 + length)
  for (let i = 0; i < values.length;) {
    const count = values[i++]
    for (let j = 1; j < count; ++j) values[i + j] += values[i + j - 1]
    i += count
  }
  return { index, values }
}

function channels(io) {
  if (!libraries.has(io)) libraries.set(io, tracks(io))
  return libraries.get(io)
}

function poseAt(v) {
  return {
    closed: [v[0], v[1]], arch: v[2], gaze: [v[3], v[4]], brows: [v[5], v[6]],
    jaw: v[7], laugh: v[8], ooh: v[9], focus: v[10], worry: v[11], grip: [v[12], v[13]],
    browAngles: [v[14],v[15]], wave: v[16], joy: v[17], thinking: v[18],
    sleepy: v[19], phone: v[20], remote: v[21], age: v[22], speech: v[23], hermesJaw: v[24], hair: 'Cap'
  }
}

async function kitt(io, style) {
  const [base, suit] = await Promise.all([model(io, 'player'), model(io, 'kitt_portal')])
  const player = base.scene, portal = suit.scene
  const paint = await setupKitt({ player, portal, io, style })
  player.add(portal)
  return { player, portal, paint, animations: suit.animations }
}

export async function loadCourier(io) {
  const { player, portal, paint, animations } = await kitt(io, 0)
  const mixer = new THREE.AnimationMixer(portal)
  const take = THREE.AnimationClip.findByName(animations, 'GoThere')
  mixer.clipAction(take).play()
  player.getObjectByName('Phone').visible = false
  function sample(seconds) {
    mixer.setTime(seconds)
    player.updateMatrixWorld(true)
  }
  sample(0)
  return { root: player, sample, duration: take.duration, dispose() { mixer.uncacheRoot(portal); paint.dispose() } }
}

export async function loadActor(item, style, io) {
  const { id } = item
  const root = new THREE.Group()
  root.name = item.label
  const { index, values } = await channels(io)
  const take = index[id]
  const animations = clips(id)
  const times = Object.fromEntries(animations.map(c => [c.id, c.frames]))
  const extras = {}
  let base, paint, rig, agent
  const parts = new Map()
  const part = name => parts.get(name)
  if (id === 'player') {
    const k = await kitt(io, style)
    base = k.player
    paint = k.paint
    rig = k.portal.getObjectByName('Courier').skeleton
    const item = objects.find(subject => subject.kind === 'wristwatch')
    const watch = (await loadObject(item, 0, io)).root.getObjectByName('Wristwatch')
    watch.name = 'NookenWatch'
    watch.visible = false
    base.add(watch)
  } else {
    const path = id === 'hermes' ? 'plugins/hermes/godot/character/hermes_tripo.glb' : people + 'agents/' + id + '.glb'
    const [animal, equipment, surface, donor] = await Promise.all([
      model(io, id === 'hermes' ? 'otter' : id), model(io, 'field_kit'),
      io.model(path), id === 'puffin' && model(io, 'otter')
    ])
    base = animal.scene
    if (donor) {
      base.getObjectByName('Head').add(donor.scene.getObjectByName('Pencil'))
      base.getObjectByName('Root').add(donor.scene.getObjectByName('Notebook'))
    }
    paint = await setupResident({ resident: base, kind: id === 'hermes' ? 'otter' : id })
    Object.assign(extras, fieldKit(equipment.scene, root))
    agent = agentSurface(surface.scene, style)
  }
  base.traverse(node => {
    if (node.name && !parts.has(node.name)) parts.set(node.name, node)
    if (agent && node.isMesh && !['Notebook', 'Pencil', 'Phone'].includes(node.name)) node.layers.disableAll()
  })
  if (agent) base.add(agent.root)
  root.add(base)
  const nodes = take.nodes.map(name => {
    if (name === 'Model') return base
    if (name.startsWith('Agent/')) return agent.mesh.skeleton.getBoneByName(name.slice(6))
    return extras[name] || part(name)
  })
  const v = new Float32Array(31 + 11 * nodes.length)
  let pose, posed
  function sample(clip, frame, options = {}) {
    if (!Object.hasOwn(times, clip)) clip = 'idle'
    const row = take.rows[clip]
    const at = THREE.MathUtils.clamp(Math.floor(frame || 0), 0, times[clip] - 1)
    for (let i = 0; i < row.length; i++) {
      const p = row[i]
      v[i] = values[p + 1 + (values[p] === 1 ? 0 : at)] / (i === 5 || i === 6 || i === 22 ? 8192 : 16384)
    }
    for (let i = 0; i < nodes.length; ++i) {
      const p = 31 + i * 11
      const node = nodes[i]
      node.position.fromArray(v, p)
      node.quaternion.fromArray(v, p + 3).normalize()
      node.scale.fromArray(v, p + 7)
      node.visible = !!v[p + 10]
    }
    pose = poseAt(v)
    const current = { ...pose, ...options }
    if (agent) agent.apply(current)
    else paint.apply(current)
    root.updateWorldMatrix(true, true)
    posed = null
    if (agent && options.bone && part(options.bone.name)) {
      posed = agent.rotate(options.bone.name, options.bone.degrees, part(options.bone.name))
      root.updateWorldMatrix(true, true)
    }
  }

  function joints() {
    const move = (name, point) => posed?.affected.has(name) ? point.applyMatrix4(posed.world) : point
    const world = name => agent?.joint(name)?.getWorldPosition(new THREE.Vector3())
      ?? move(name, part(name).getWorldPosition(new THREE.Vector3()))
    if (rig) {
      const bones = rig.bones.filter(b => b.name.startsWith('mixamorig_'))
      const points = Object.fromEntries(bones.map(b => [b.name, b.getWorldPosition(new THREE.Vector3())]))
      points.chains = bones.filter(b => b.parent.isBone).map(b => [b.parent.name, b.name])
      return points
    }
    const points = { Body: world('Body'), Neck: world('Head'), Head: focus('head') }
    for (const name of limbs) points[name] = world(name)
    points.chains = [
      ['Head', 'Neck', 'Body'], ['Neck', 'ArmL', 'ForearmL', 'HandL'], ['Neck', 'ArmR', 'ForearmR', 'HandR'],
      ['Body', 'ThighL', 'CalfL', 'FootL'], ['Body', 'ThighR', 'CalfR', 'FootR']
    ]
    for (const name of ['EarL', 'EarR', 'Beak', 'Tail']) {
      if (!part(name)) continue
      const geometry = part(name).geometry
      if (!geometry.boundingBox) geometry.computeBoundingBox()
      points[name] = move(name, part(name).localToWorld(geometry.boundingBox.getCenter(new THREE.Vector3())))
      points.chains.push([name === 'Tail' ? 'Body' : 'Head', name])
    }
    points.TargetL = base.localToWorld(new THREE.Vector3().fromArray(v, 25))
    points.TargetR = base.localToWorld(new THREE.Vector3().fromArray(v, 28))
    return points
  }

  function focus(key) {
    if (rig && /^(hand|foot)_/.test(key)) {
      const side = key.endsWith('_l') ? 'Right' : 'Left'
      const bone = 'mixamorig_' + side + (key.startsWith('hand') ? 'Hand' : 'Foot')
      return rig.getBoneByName(bone).getWorldPosition(new THREE.Vector3())
    }
    const head = part('Head')
    const point = new THREE.Vector3()
    if (key === 'head') return agent ? focus('face').add(point.set(0, .13, -.18)) : head.localToWorld(point.set(0, .263, 0))
    if (key === 'face') return focus('eyes').lerp(focus('mouth'), .36)
    if (key === 'eyes' || key === 'mouth') {
      if (agent) return agent.focus(key)
      return head.localToWorld(key === 'eyes' ? point.set(0,.143,.195) : point.set(0,.045,.205))
    }
    if (key === 'hands') return focus('hand_l').lerp(focus('hand_r'), .5)
    if (key === 'feet') return focus('foot_l').lerp(focus('foot_r'), .5)
    if (key === 'foot_l' || key === 'foot_r') return part(key === 'foot_l' ? 'FootL' : 'FootR').getWorldPosition(point)
    if (key === 'hand_l' || key === 'hand_r') {
      const hand = key === 'hand_l' ? 'HandL' : 'HandR'
      return agent?.joint(hand)?.getWorldPosition(point) ?? part(hand).localToWorld(point.set(0, -.042, .006))
    }
    return base.localToWorld(point.set(0, rig ? .705 : id === 'hermes' ? .765 : id === 'rabbit' ? .985 : .86, 0))
  }

  sample('idle', 0)
  return { root, sample, focus, joints, agent, pose: () => pose, dispose: () => paint.dispose() }
}
