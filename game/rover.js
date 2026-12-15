import * as T from 'three'
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js'
import {
  V,
  dye,
  model,
  shadow,
  weathered,
  glow,
  night,
  time,
  material,
  Batch,
  pick,
  random,
} from './palette.js'
import { abs, cos, sin, PI, mills, ground, benches, surface, clamp } from './land.js'
import ranger from '../models/rover.glb'
import mill from '../models/mill.glb'
import lodge from '../models/lodge.glb'
import wheel from '../models/wheel.glb'

const loader = new GLTFLoader()
async function load(data) {
  const { scene } = await loader.parseAsync(Uint8Array.from(atob(data), (c) => c.charCodeAt(0)).buffer, '')
  scene.traverse((o) => {
    if (!o.isMesh) return
    o.castShadow = o.receiveShadow = true
    weathered(o.material, 0.36)
    if (o.name === 'Glow') {
      o.material = new T.MeshBasicMaterial({ color: 0xffc467, vertexColors: true })
    }
  })
  return scene
}

export async function village(scene) {
  const [millModel, lodgeModel, rotor] = await Promise.all([mill, lodge, wheel].map(load)),
    lamps = []
  let waterwheel
  const fences = new Batch()
  for (const m of mills) {
    const house = (m.model === 'mill' ? millModel : lodgeModel).clone()
    house.position.set(m.x, m.y, m.z)
    house.rotation.y = m.angle
    house.scale.setScalar(m.size)
    scene.add(house)
    if (m === mills[0]) {
      waterwheel = rotor
      rotor.position.set(3.61, 1.241, 2.246)
      house.add(rotor)
    }
    for (const x of [-2.04, 1.99]) {
      lamps.push(glow(house, x, 2.035, 2.79, 1.85, 0xffac32, 0.44))
    }
    for (const [x, y] of [
      [-1.266, 1.62],
      [0.84, 1.71],
      [0, 3.71],
    ])
      lamps.push(glow(house, x, y, 2.396, 2.18, 0xff902a, 0.18))
    shadow(house, 0, 0, 0, 9, 7, 0.76)
    if (m.x < -10 || m.x > 12) continue
    const light = new T.PointLight(0xff801b, 4, 6)
    light.position.set(1.35, 1.92, 3.07)
    house.add(light)
  }
  for (const s of [-1, 1])
    for (let j = 0; j < 6; j++) {
      const x = s * (2.57 + 0.57 * j),
        z = 3.25 + j * 0.31,
        y = ground(x, z)
      fences.box(x, y + 0.35, z, 0.127, 0.91, 0.134, 0x77442d, [0.06, 0.16, -0.1 * s], true)
      fences.box(x - 0.038 * s, y + 0.803, z, 0.151, 0.078, 0.151, 0xbc7645, [0.06, 0.16, -0.1 * s])
      if (j !== 5)
        for (let i of [0.34, 0.657]) {
          const x2 = x + s * 0.57,
            z2 = z + 0.31
          fences.stick(V(x, y + i, z), V(x2, ground(x2, z2) + i, z2), 0.066, 0x9e6138)
        }
    }
  fences.finish(scene)
  for (const b of benches) {
    const pivot = new T.Group()
    pivot.position.set(b.x, b.y, b.z)
    pivot.rotation.y = b.angle
    scene.add(pivot)
    const wood = new Batch()
    for (const s of [-1, 1]) {
      for (const k of [-1, 1]) {
        wood.box(1.397 * s, 0.392, 0.446 * k, 0.175, 0.859, 0.184, 0x643921, [0, 0, 0.05 * s], true)
        wood.box(1.409 * s, 0.085, 0.446 * k, 0.198, 0.133, 0.201, 0x824425, null, true)
        wood.stick(V(1.402 * s, 0.38, 0.446 * k), V(0.94 * s, 0.786, 0.446 * k), 0.071, 0x995629)
      }
      wood.box(0, 0.704, s * 0.46, 3.157, 0.149, 0.118, 0x744129, null, true)
      wood.box(s * 1.4, 0.35, 0, 0.141, 0.17, 1.14, 0x8c4d25, null, true)
    }
    for (let i = 0; i < 6; i++)
      wood.box(
        0,
        0.841,
        (i - 2.5) * 0.211,
        3.46,
        0.136,
        0.21,
        pick([0xb3743d, 0xb97641, 0x9e5d31, 0xb47245]),
        null,
        true
      )
    wood.finish(pivot, weathered(new T.MeshStandardMaterial({ vertexColors: true }), 0.67))
    shadow(pivot, 0, 0, 0, 5, 2.6)
  }
  return (t) => {
    waterwheel.rotation.z = t * 0.27
    for (let i = 0; i < lamps.length; i++)
      lamps[i].material.opacity = (0.27 + 0.5 * night.value) * (0.92 + 0.07 * sin(5.36 * t + i))
  }
}

export async function traveller(scene) {
  const avatar = await load(ranger)
  const pivot = new T.Group()
  pivot.add(avatar)
  scene.add(pivot)
  const shade = shadow(pivot, 0, 0, 0, 1.46, 1.26, 0.92)
  shade.rotation.x = -PI / 2 + 0.222
  const part = (name) => avatar.getObjectByName(name)
  const scarfG = new T.PlaneGeometry(1, 1, 31, 4)
  const scarfMat = weathered(material(0x11b9a2), 0.43)
  scarfMat.side = T.DoubleSide
  const scarf = model(scarfG, scarfMat, avatar)
  scarf.frustumCulled = false
  const pos = scarfG.attributes.position
  let phase = 0
  function animate(t, dt, w) {
    if (w > 0) phase += dt * (w > 1 ? 12 : 8.3)
    const swing = sin(phase) * w,
      hop = Math.abs(cos(phase)) * w * 0.061
    const breath = 0.011 * sin(t * 2.36)
    for (const s of [-1, 1]) {
      const key = s === -1 ? 'L' : 'R'
      const thigh = part('Thigh' + key),
        shin = part('Shin' + key),
        arm = part('Sleeve' + key),
        hand = part('Glove' + key)
      thigh.rotation.x = s * swing * 0.68
      shin.rotation.x = thigh.rotation.x - maxKnee(s, phase, w)
      shin.position.y = 0.484 - 0.206 * cos(thigh.rotation.x)
      shin.position.z = -0.206 * sin(thigh.rotation.x)
      arm.rotation.x = -s * swing * 0.65 - 0.076 + breath
      hand.rotation.x = arm.rotation.x + 0.07 + 0.24 * w
      hand.position.x = s * (0.337 - 0.023 * w)
      hand.position.y = 0.826 - 0.245 * cos(arm.rotation.x)
      hand.position.z = -0.245 * sin(arm.rotation.x)
      arm.rotation.z = s * (0.152 + 0.05 * w)
    }
    avatar.position.y = hop + breath * 0.42 - 0.023
    part('Head').rotation.y = 0.105 * sin(t * 0.79) + swing * 0.085
    part('Head').rotation.z = 0.027 * cos(t * 1.264)
    part('Pack').rotation.x = 0.053 * sin(phase * 2) * w + 0.012 * sin(t * 3.8)
    part('Body').rotation.z = swing * 0.052
    part('Pack').rotation.z = swing * 0.057
    for (let i = 0; i < pos.count; i++) {
      const u = (i % 32) / 31,
        v = Math.floor(i / 32) / 4 - 0.5
      const angle = u * 6 - t * 3.55
      const edge = u === 1 ? abs(v) * 0.14 : 0
      pos.setXYZ(
        i,
        -0.227 - 0.644 * u - 0.078 * u * sin(angle) - edge,
        0.93 + v * 0.141 - 0.107 * u + 0.103 * u * sin(angle) + 0.088 * u * w,
        0.18 + (0.245 + 0.133 * w) * u + u * 0.144 * cos(angle) + v * 0.068
      )
    }
    pos.needsUpdate = true
    scarfG.computeVertexNormals()
  }
  return { pivot, animate }
}
function maxKnee(s, t, w) {
  return Math.max(0, cos(t) * s) * 0.9 * w
}

export function lamplight(scene, player) {
  const lamps = []
  const bronze = material(0x6e3e1f, 0.39),
    brass = material(0xc48232, 0.55)
  for (const b of benches) {
    const root = new T.Group()
    root.position.set(b.x, b.y + 0.91, b.z)
    root.rotation.y = b.angle
    scene.add(root)
    const lamp = new T.Group()
    root.add(lamp)
    lamp.position.set(Math.sign(b.x) * 1.561, 0, 0.061)
    for (const [a, r, y, h, mat] of [
      [0.131, 0.155, 0.041, 0.072, bronze],
      [0.132, 0.139, 0.104, 0.067, brass],
      [0.052, 0.185, 0.509, 0.132, bronze],
      [0.039, 0.059, 0.589, 0.055, brass],
    ]) {
      model(new T.CylinderGeometry(a, r, h, 8), mat, lamp, 0, y, 0)
    }
    for (let i = 0; i < 6; i++) {
      const a = (i * PI) / 3
      model(
        new T.CylinderGeometry(0.012, 0.012, 0.35, 7),
        bronze,
        lamp,
        0.124 * cos(a),
        0.294,
        0.124 * sin(a)
      )
    }
    const glass = new T.MeshBasicMaterial({ color: 0xffde81 })
    model(new T.CylinderGeometry(0.114, 0.106, 0.326, 6), glass, lamp, 0, 0.296, 0)
    model(new T.TorusGeometry(0.074, 0.013, 6, 18), bronze, lamp, 0, 0.66, 0)
    const light = new T.PointLight(0xff962d, 1.1, 4.7, 1.6)
    lamp.add(light)
    light.position.set(-Math.sign(b.x) * 0.479, 0.868, 1.296)
    lamps.push({ light, glare: glow(lamp, 0, 0.29, 0.111, 1.26, 0xffbb3b) })
  }
  const warm = new T.PointLight(0xffc477, 0.42, 3.4)
  player.pivot.add(warm)
  warm.position.set(-0.74, 1.77, 0.77)
  return (t) => {
    for (const { light, glare } of lamps) {
      const pulse = 0.934 + 0.038 * cos(t * 11) + 0.025 * sin(t * 7)
      light.intensity = (0.36 + night.value * 3.27) * pulse
      glare.material.opacity = (0.324 + night.value * 0.48) * pulse
    }
    warm.intensity = 0.56 + 0.92 * night.value
  }
}
