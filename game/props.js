import * as T from 'three'
import { box, model, material, canvasTexture, shadow, glow, weathered, dye, V } from './palette.js'
import { holder, heights, scenePoint } from './space.js'
import { PI, cos, sin } from './land.js'
const metal = material(0xd5973c, 0.43, 0.38),
  iron = material(0x454041, 0.52),
  dark = material(0x392128)
const oak = weathered(material(0x93502b), 0.82),
  light = weathered(material(0xc37b3e), 0.85),
  trim = material(0x64331b),
  page = material(0xf4d89e)
const ring = (root, y, r, w, mat) => {
  const m = model(new T.TorusGeometry(r, w, 7, 30), mat, root, 0, y, 0)
  m.rotation.x = PI / 2
  return m
}
const cylinder = (root, y, r, s, h, mat) => model(new T.CylinderGeometry(r, s, h, 32), mat, root, 0, y, 0)
function chest(base) {
  const lid = new T.Group()
  base.add(lid)
  // A stepped velvet insert supports each row at the saved local coordinates.
  for (let i = 0; i < 3; i++) {
    box(base, 0, 0.389 + i * 0.052 - 0.034, 0.13 - i * 0.137, 1.085, 0.068, 0.141, material(0x31504b), 0.007)
  }
  lid.position.set(0, 0.438, -0.345)
  box(base, 0, 0.046, 0, 1.25, 0.09, 0.7, trim)
  for (const s of [-1, 1]) {
    box(base, s * 0.574, 0.233, 0, 0.079, 0.413, 0.663, oak)
    for (let i = 0; i < 3; i++)
      box(base, 0, 0.113 + i * 0.123, s * 0.319, 1.228, 0.119, 0.076, i === 1 ? light : oak)
    for (const a of [-1, 1]) {
      box(base, a * 0.465, 0.228, s * 0.366, 0.082, 0.428, 0.04, iron)
      for (const h of [0.085, 0.363]) box(base, a * 0.464, h, s * 0.39, 0.042, 0.04, 0.013, metal, 0.006)
    }
    box(lid, s * 0.466, 0.13, 0.346, 0.078, 0.046, 0.718, iron)
    box(lid, s * 0.466, 0.062, 0.699, 0.078, 0.167, 0.038, iron)
  }
  box(lid, 0, 0.044, 0.347, 1.272, 0.158, 0.709, oak, 0.047)
  for (const x of [-0.48, 0.48]) box(lid, x, -0.04, 0.347, 0.045, 0.022, 0.59, trim)
  box(lid, 0, -0.039, 0.351, 0.171, 0.027, 0.171, metal).rotation.y = 0.785
  box(lid, 0, -0.056, 0.351, 0.109, 0.021, 0.109, trim).rotation.y = 0.785
  box(lid, 0, 0.129, 0.337, 1.197, 0.069, 0.586, light, 0.034)
  box(base, 0, 0.329, 0.385, 0.168, 0.16, 0.056, metal, 0.016)
  box(lid, 0, -0.01, 0.747, 0.083, 0.23, 0.046, metal)
  box(base, 0, 0.312, 0.42, 0.035, 0.062, 0.01, dark)
  shadow(base, 0, 0, 0, 2, 1.14)
  return lid
}
function tub(root, barrel) {
  const r = barrel ? 0.435 : 0.49,
    h = barrel ? 1.01 : 0.55
  const inside = material(0x532e1e)
  inside.side = T.DoubleSide
  model(new T.CylinderGeometry(r * 0.96, r * 0.77, h, 32, 1, true), inside, root, 0, h / 2, 0)
  cylinder(root, 0.052, r * 0.88, r * 0.77, 0.071, trim)
  for (let i = 0; i < 3; i++)
    box(root, 0, (barrel ? 1.03 : 0.58) - 0.295 + i * 0.052, 0.13 - i * 0.137, 0.694, 0.068, 0.14, trim, 0.01)
  if (barrel) {
    for (let i = 0; i < 20; i++) {
      const a = (i * PI) / 10
      box(root, r * cos(a), 0.5, r * sin(a), 0.138, 0.997, 0.055, i % 3 ? oak : light).rotation.y = PI / 2 - a
    }
    for (const y of [0.093, 0.23, 0.823, 0.965]) ring(root, y, r + 0.025, 0.036, iron)
  } else {
    for (let i = 0; i < 12; i++)
      ring(root, 0.067 + i * 0.043, r * (0.82 + 0.016 * i), 0.029, i % 2 ? light : oak)
    for (let i = 0; i < 14; i++) {
      const a = (i * PI) / 7
      const m = box(root, r * 0.925 * cos(a), 0.305, r * 0.925 * sin(a), 0.029, 0.512, 0.043, light)
      m.rotation.set(0, PI / 2 - a, 0)
      m.rotateX(0.173)
    }
    const curve = model(new T.TorusGeometry(0.495, 0.032, 9, 44, PI), trim, root, 0, 0.548, 0)
    curve.position.z = -0.09
  }
  const lid = new T.Group()
  root.add(lid)
  lid.position.set(0, h, -r)
  if (barrel) {
    cylinder(lid, 0.01, r, r, 0.055, oak).position.z = r
    box(lid, 0, 0.068, r, 0.715, 0.061, 0.092, trim)
  }
  shadow(root, 0, 0, 0, 1.58, 1.48)
  return lid
}
function face(parent, w, h, y, z, tex) {
  const plane = model(new T.PlaneGeometry(w, h), new T.MeshBasicMaterial({ map: tex }), parent, 0, y, z)
  plane.castShadow = false
  return plane
}
function fileProp(base, o) {
  const photo = o.blob?.type.startsWith('image/') && !o.blob.type.includes('svg')
  const col = [0x98462a, 0x147373, 0x573973, 0x2a5186, 0xb47021, 0x8d3035]
  const c =
    o.name === 'Welcome.txt'
      ? 0x1e8377
      : o.name === 'Field notes.md'
        ? 0xb6442a
        : col[[...o.name].reduce((n, x) => n + x.charCodeAt(0), 0) % col.length]
  const cloth = weathered(material(c), 0.58)
  if (photo) {
    box(base, 0, 0.258, 0, 0.62, 0.497, 0.067, oak)
    box(base, 0, 0.254, 0.038, 0.588, 0.456, 0.012, page)
    const url = URL.createObjectURL(o.blob)
    const texture = new T.TextureLoader().load(
      url,
      () => URL.revokeObjectURL(url),
      null,
      () => URL.revokeObjectURL(url)
    )
    texture.colorSpace = T.SRGBColorSpace
    face(base, 0.535, 0.402, 0.259, 0.047, texture)
    box(base, 0, 0.03, 0, 0.29, 0.06, 0.241, trim)
  } else {
    box(base, 0, 0.265, 0, 0.35, 0.487, 0.105, page)
    for (const z of [-0.067, 0.067]) box(base, 0, 0.266, z, 0.393, 0.528, 0.035, cloth, 0.012)
    box(base, -0.186, 0.266, 0, 0.055, 0.524, 0.165, cloth, 0.017)
    for (const y of [0.068, 0.125, 0.409, 0.475]) box(base, -0.19, y, 0, 0.061, 0.015, 0.17, metal, 0.004)
    const tex = canvasTexture(384, 512, (ctx) => {
      ctx.lineWidth = 5
      ctx.strokeStyle = '#f8d985'
      ctx.strokeRect(22, 19, 340, 474)
      ctx.lineWidth = 2
      ctx.strokeRect(32, 29, 320, 454)
      ctx.save()
      ctx.translate(192, 171)
      ctx.rotate(0.785)
      ctx.lineWidth = 6
      ctx.strokeRect(-54, -54, 108, 108)
      ctx.fillStyle = '#fad281'
      ctx.fillRect(-22, -22, 44, 44)
      ctx.restore()
      ctx.fillStyle = '#fff0be'
      ctx.textAlign = 'center'
      ctx.font = 'bold 47px Georgia'
      ctx.fillText(o.name.split('.').slice(0, -1).join('.') || o.name, 192, 321, 302)
      ctx.font = 'bold 25px Georgia'
      ctx.fillText((o.name.split('.').at(-1) || '').toUpperCase(), 192, 401, 244)
    })
    const front = face(base, 0.341, 0.496, 0.263, 0.086, tex)
    front.material.transparent = true
    front.material.depthWrite = false
  }
  shadow(base, 0, 0, 0, 0.758, 0.389, 0.85)
}
function lantern(base) {
  cylinder(base, 0.085, 0.216, 0.244, 0.136, trim)
  cylinder(base, 0.161, 0.204, 0.239, 0.054, metal)
  cylinder(base, 0.24, 0.077, 0.125, 0.132, metal)
  const orb = model(
    new T.SphereGeometry(0.227, 32, 20),
    new T.MeshPhysicalMaterial({
      color: 0x138894,
      roughness: 0.23,
      metalness: 0.27,
      emissive: 0x075b59,
      clearcoat: 1,
    }),
    base,
    0,
    0.502,
    0
  )
  for (const y of [0.39, 0.51, 0.63])
    ring(base, y, 0.23 * Math.sqrt(1 - ((y - 0.51) / 0.23) ** 2), 0.006, metal)
  for (let i = 0; i < 4; i++)
    model(new T.TorusGeometry(0.232, 0.006, 6, 38), metal, base, 0, 0.502, 0).rotation.y = i * 0.785
  model(new T.TorusGeometry(0.29, 0.016, 8, 41), metal, base, 0, 0.502, 0)
  model(new T.OctahedronGeometry(0.052), metal, base, 0, 0.831, 0)
  glow(base, 0, 0.499, 0.18, 0.68, 0x34ffdc, 0.42)
  shadow(base, 0, 0, 0, 0.89, 0.84)
  return orb
}

export function makeProps(scene) {
  const nodes = new Map()
  function add(o) {
    const obj = new T.Group()
    scene.add(obj)
    let lid, orb
    if (o.kind === 'case') lid = chest(obj)
    else if (holder(o)) lid = tub(obj, o.kind === 'barrel')
    else if (o.kind === 'link') orb = lantern(obj)
    else fileProp(obj, o)
    obj.traverse((m) => {
      m.userData.objectId = o.id
    })
    const ringMesh = ring(
      obj,
      0.019,
      holder(o) ? 0.696 : 0.355,
      0.013,
      new T.MeshBasicMaterial({ color: 0xffd47b })
    )
    ringMesh.castShadow = ringMesh.receiveShadow = false
    ringMesh.visible = false
    const node = { obj, orb, lid, ringMesh, ref: o }
    nodes.set(o.id, node)
    return node
  }
  function discard(node) {
    scene.remove(node.obj)
    node.obj.traverse((m) => {
      if (m.isMesh) m.geometry.dispose()
      const mat = m.material
      if (!mat || [oak, light, iron, metal, trim, page, dark].includes(mat)) return
      if (mat.map && m.isMesh && !mat.polygonOffset) mat.map.dispose()
      mat.dispose()
    })
  }
  function sync(items, opened, selection, hover, carrying, dt) {
    for (const [id, node] of nodes)
      if (!items.some((o) => o.id === id)) {
        discard(node)
        nodes.delete(id)
      }
    for (const o of items) {
      let node = nodes.get(o.id)
      if (node && node.ref.name !== o.name) {
        discard(node)
        nodes.delete(o.id)
        node = null
      }
      const { obj, lid, orb, ringMesh } = node || add(o)
      obj.visible = !o.inside || o.inside === opened
      if (!obj.visible) continue
      const p = scenePoint(o, items)
      const inHand = carrying.includes(o.id)
      obj.position.set(p.x, p.y + (inHand ? 0.154 : 0), p.z)
      obj.rotation.y = p.yaw
      const inBox = items.find((i) => i.id === o.inside)?.kind === 'case'
      const photo = o.blob?.type.startsWith('image/')
      const storedScale = o.kind === 'link' || photo ? (inBox ? 0.36 : 0.26) : inBox ? 0.47 : 0.355
      obj.scale.setScalar(o.inside ? storedScale : 1)
      if (lid) lid.rotation.x += ((o.id === opened ? -1.978 : 0) - lid.rotation.x) * (1 - Math.exp(-dt * 11))
      if (orb) orb.rotation.y += dt * 0.45
      ringMesh.visible = hover === o.id || selection.has(o.id) || inHand
    }
  }
  return { nodes, sync }
}
