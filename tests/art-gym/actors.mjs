import * as THREE from 'three'
import { gunzipSync } from 'three/addons/libs/fflate.module.js'
import { setupKitt } from './kitt.mjs'
import { setupResident } from './residents.mjs'
import { cast, clips } from './actors-clips.mjs'
import { fieldKit, limbs, messengerRig } from './actors-rig.mjs'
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
  const take = THREE.AnimationClip.findByName(animations, 'travel')
  mixer.clipAction(take).play()
  player.getObjectByName('Phone').visible = false
  function sample(seconds) {
    mixer.setTime(seconds)
    player.updateMatrixWorld(true)
  }
  const hip = portal.getObjectByName('Red_Hips'), head = portal.getObjectByName('Red_Head')
  // Aim just above the pelvis in body space. This follows both halves of
  // the trip without zooming into the tiny silhouette inside the vortex.
  function track(point) {
    hip.getWorldPosition(point)
    const face = head.getWorldPosition(new THREE.Vector3())
    const spread = Math.abs(point.x - face.x)
    point.lerp(face, .62)
    return 2.08 + .84 * spread
  }
  sample(0)
  return { root: player, sample, track, duration: take.duration, dispose() { mixer.uncacheRoot(portal); paint.dispose() } }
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
  let base, paint, rig, station
  if (id === 'player') {
    const k = await kitt(io, style)
    base = k.player
    paint = k.paint
    rig = k.portal.getObjectByName('Courier').skeleton
    // The glTF scene and the cap bone both normalize to Red_Cap.
    // Resolve original joint names on the skeleton before scene lookups.
    for (const bone of rig.bones) {
      const name = bone.userData.name || bone.name
      if (name.startsWith('Red_')) extras[name] = bone
    }
    const item = objects.find(subject => subject.kind === 'wristwatch')
    const watch = (await loadObject(item, 0, io)).root.getObjectByName('Wristwatch')
    watch.name = 'NookenWatch'
    watch.visible = false
    base.add(watch)
    if (take.station) {
      // Keep the monitor out of the sightline when orbiting the hands.
      station = new THREE.Group()
      const [seat, keys] = take.station
      const [chair, keyboard, desk] = await Promise.all(['chair', 'keyboard', 'desk'].map(async kind =>
        (await loadObject(objects.find(item => item.kind === kind), 0, io)).root))
      chair.position.fromArray(seat)
      keyboard.position.fromArray(keys)
      desk.position.set(0, seat[1], keys[2] + .28)
      keyboard.rotation.y = desk.rotation.y = Math.PI
      station.add(chair, keyboard, desk)
      root.add(station)
    }
  } else {
    const [animal, equipment, hermes, donor] = await Promise.all([
      model(io, id === 'hermes' ? 'otter' : id), model(io, 'field_kit'),
      id === 'hermes' && io.model('tests/game/fixtures/messenger_art/messenger.glb'),
      id === 'auk' && model(io, 'otter')
    ])
    base = animal.scene
    if (donor) {
      base.getObjectByName('Head').add(donor.scene.getObjectByName('Pencil'))
      base.getObjectByName('Root').add(donor.scene.getObjectByName('Notebook'))
    }
    const messenger = hermes?.scene || null
    paint = await setupResident({ resident: base, messenger, kind: id, style, io })
    if (messenger) Object.assign(extras, messengerRig(base, messenger))
    Object.assign(extras, fieldKit(equipment.scene, root))
  }
  root.add(base)
  const part = name => base.getObjectByName(name)
  const nodes = take.nodes.map(name => name === 'Model' ? base : extras[name] || part(name))
  const v = new Float32Array(take.rows.idle.length)
  let pose
  function sample(clip, frame, options = {}) {
    if (!Object.hasOwn(times, clip)) clip = 'idle'
    const row = take.rows[clip]
    const at = THREE.MathUtils.clamp(Math.floor(frame || 0), 0, times[clip] - 1)
    for (let i = 0; i < row.length; i++) {
      const p = row[i]
      v[i] = values[p + 1 + (values[p] === 1 ? 0 : at)] / (i === 22 ? 2048 : i === 5 || i === 6 ? 8192 : 16384)
    }
    for (let i = 0; i < nodes.length; ++i) {
      const p = 31 + i * 11
      const node = nodes[i]
      node.position.fromArray(v, p)
      node.quaternion.fromArray(v, p + 3).normalize()
      node.scale.fromArray(v, p + 7)
      node.visible = !!v[p + 10]
    }
    if (station) {
      station.visible = clip === 'work'
      station.position.y = -take.station[0][1]
      if (station.visible) base.position.y += station.position.y
    }
    pose = poseAt(v)
    if (id === 'player') {
      pose.curls = v.slice(-6, -3)
      pose.gasp = v.at(-3)
      pose.knit = v.slice(-2)
    }
    const current = { ...pose, ...options }
    if (options.jaw !== undefined) current.hermesJaw = options.jaw
    if (options.laugh !== undefined) current.hermesLaugh = options.laugh
    if (options.ooh !== undefined) current.hermesOoh = options.ooh
    paint.apply(current)
    root.updateWorldMatrix(true, true)
  }

  function joints() {
    const world = name => part(name).getWorldPosition(new THREE.Vector3())
    if (rig) {
      const bones = rig.bones.filter(b => b.name.startsWith('Red_'))
      const points = Object.fromEntries(bones.map(b => [b.name, b.getWorldPosition(new THREE.Vector3())]))
      points.chains = bones.filter(b => b.parent.isBone).map(b => [b.parent.name, b.name])
      return points
    }
    const points = { Body: world('Body'), Neck: world('Head'), Head: focus('head') }
    for (const name of limbs) points[name] = world(name)
    points.TargetL = base.localToWorld(new THREE.Vector3().fromArray(v, 25))
    points.TargetR = base.localToWorld(new THREE.Vector3().fromArray(v, 28))
    return points
  }

  function focus(key) {
    if (rig && /^(hand|foot)_/.test(key)) {
      const side = key.endsWith('_l') ? 'R' : 'L'
      const bone = 'Red_' + (key.startsWith('hand') ? 'Hand_' : 'Foot_') + side
      return rig.getBoneByName(bone).getWorldPosition(new THREE.Vector3())
    }
    const head = extras.HermesHead || part('Head')
    const point = new THREE.Vector3()
    if (key === 'head') return head.localToWorld(point.set(0, extras.HermesHead ? .035 : rig ? .263 : .32, 0))
    if (key === 'face') return focus('eyes').lerp(focus('mouth'), .36)
    if (key === 'eyes') {
      if (rig) return head.localToWorld(point.set(0,.143,.195))
      return head.getObjectByName('EyeL').getWorldPosition(point)
        .lerp(head.getObjectByName('EyeR').getWorldPosition(new THREE.Vector3()), .5)
    }
    if (key === 'mouth') {
      if (rig) return head.localToWorld(point.set(0,.045,.205))
      const lips = head.getObjectByName('Smile') || head.getObjectByName('Beak')
      if (!lips.geometry.boundingBox) lips.geometry.computeBoundingBox()
      return lips.localToWorld(lips.geometry.boundingBox.getCenter(point))
    }
    if (key === 'hands') return focus('hand_l').lerp(focus('hand_r'), .5)
    if (key === 'feet') return focus('foot_l').lerp(focus('foot_r'), .5)
    if (key === 'foot_l' || key === 'foot_r') return part(key === 'foot_l' ? 'FootL' : 'FootR').getWorldPosition(point)
    if (key === 'hand_l' || key === 'hand_r') return part(key === 'hand_l' ? 'HandL' : 'HandR').localToWorld(point.set(0,-.042,.006))
    return base.localToWorld(point.set(0, rig ? .705 : extras.HermesHead ? .765 : id === 'rabbit' ? .985 : .86, 0))
  }

  sample('idle', 0)
  return { root, sample, focus, joints, pose: () => pose, dispose: () => paint.dispose() }
}
