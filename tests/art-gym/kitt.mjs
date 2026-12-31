import { MathUtils, MeshBasicMaterial, Vector2, Vector3 } from 'three'
import { dressFabric } from './residents.mjs'

const unit = x => MathUtils.clamp(x, 0, 1)
const smooth = (a, b, x) => MathUtils.smoothstep(x, a, b)

// Same joint-space corrections as Courier.sleeves. Model rotation in the
// inspector must not change the apparent elevation of either arm.
function sleeves(parts) {
  const rig = parts.Courier.skeleton
  const inverse = parts.Courier.parent.matrixWorld.clone().invert()
  for (const [i, suffix] of ['L', 'R'].entries()) {
    const bone = rig.getBoneByName('Red_Upper_arm_' + suffix)
    const d = new Vector3(0, 1, 0).transformDirection(inverse.clone().multiply(bone.matrixWorld))
    const x = Math.abs(d.x), z = Math.abs(d.z)
    const lateral = smooth(-.56, -.01, d.y) * smooth(.54, .925, x) * (1 - smooth(.12, .39, z))
    const forward = smooth(-.54, -.015, d.y) * smooth(.59, .745, x) * (1 - smooth(.53, .74, z)) * smooth(.14, .24, z)
    const lift = Math.max(lateral, forward)
    parts.Limbs.morphTargetInfluences[i] = lift
    parts.Courier.morphTargetInfluences[i] = lift
    parts.Courier.morphTargetInfluences[i + 2] = lift * smooth(0, .31, d.y) * smooth(.19, .33, z)
  }
}

function expression(head, { closed = [0, 0], arch = 0, gaze = [0, 0], brows = [0, 0],
  laugh = 0, ooh = 0, focus = 0, worry = 0, jaw = 0 }) {
  const set = (name, x) => { head.morphTargetInfluences[head.morphTargetDictionary[name]] = unit(x) }
  const mouth = Math.max(1, laugh + ooh + focus + worry)
  for (const [i, side] of ['L', 'R'].entries()) {
    const t = unit(closed[i])
    set('Blink.' + side, t * (1 - unit(arch)))
    set('SmileEyes.' + side, t * unit(arch))
    set('BrowUp.' + side, brows[i])
    set('Smile.' + side, laugh / mouth)
    set('CheekRaise.' + side, .38 * laugh / mouth)
    set('Frown.' + side, worry / mouth)
    set('LidTight.' + side, focus / mouth * (1 - t))
  }
  const aim = new Vector2(...gaze).clampLength(0, .6).multiplyScalar(1 - smooth(.58, 1, Math.min(...closed)))
  set('LookLeft', -aim.x)
  set('LookRight', aim.x)
  set('LookUp', aim.y)
  set('LookDown', -aim.y)
  set('Pucker', ooh / mouth)
  set('JawOpen', jaw)
}

export async function setupKitt({ player, portal, io }) {
  const hidden = new MeshBasicMaterial({ visible: false })
  let phone
  player.traverse(mesh => {
    if (!mesh.isMesh) return
    if (mesh.name === 'Phone') phone = dressFabric(mesh)
    else {
      mesh.layers.disableAll()
      mesh.material = hidden
    }
  })
  const parts = {}
  portal.traverse(mesh => {
    if (!mesh.isSkinnedMesh) return
    parts[mesh.name] = mesh
    mesh.frustumCulled = false
  })
  const head = parts.KittFace
  const ids = new Uint8Array(await io.bytes('tests/art-gym/tracks/red-cap-regions.bin'))
  const all = head.geometry.index
  if (ids.length * 3 !== all.count) throw Error('Head region count does not match the new mesh')
  // Preserve all face morphs by changing only the triangle list.
  const variants = { Cap: all }
  let current = 'Cap'
  const fingers = []
  for (const [i, side] of ['R', 'L'].entries()) {
    for (const digit of ['Thumb', 'Index', 'Middle', 'Pinky']) {
      for (const j of [1, 2]) {
        const bone = head.skeleton.getBoneByName('Red_' + digit + '_' + j + '_' + side)
        const axis = new Vector3(0, 0, 1).transformDirection(head.skeleton.boneInverses[head.skeleton.bones.indexOf(bone)])
        fingers.push({ bone, axis, bind: bone.quaternion.clone(), i, angle: (i ? -1 : 1) * (digit === 'Thumb' ? .09 : .42) })
      }
    }
  }
  function apply(pose) {
    const { hair = 'Cap', grip = [.12, .12] } = pose
    if (current !== hair) {
      if (!variants[hair]) {
        const bits = hair === 'Hair' ? 1 : 3
        const filtered = all.clone()
        filtered.array = all.array.filter((_, i) => !(ids[Math.floor(i / 3)] & bits))
        filtered.count = filtered.array.length
        variants[hair] = filtered
      }
      head.geometry.setIndex(variants[hair])
      current = hair
    }
    for (const f of fingers) {
      f.bone.quaternion.copy(f.bind)
      f.bone.rotateOnAxis(f.axis, f.angle * unit(grip[f.i]))
    }
    portal.updateWorldMatrix(true, true)
    sleeves(parts)
    expression(head, pose)
    const [locks, tips, sweep] = pose.curls || [0, 0, 0]
    for (const [up, down, value] of [['LocksUp', 'LocksDown', locks], ['TipsUp', 'TipsDown', tips], ['LocksRight', 'LocksLeft', sweep]]) {
      head.morphTargetInfluences[head.morphTargetDictionary[up]] = unit(value)
      head.morphTargetInfluences[head.morphTargetDictionary[down]] = unit(-value)
    }
  }
  return { apply, dispose() { hidden.dispose(); phone?.dispose() } }
}
