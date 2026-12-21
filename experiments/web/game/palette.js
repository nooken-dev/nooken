import * as T from 'three'
import { RoundedBoxGeometry } from 'three/addons/geometries/RoundedBoxGeometry.js'
import { clamp, cos, sin, noise, dice } from './land.js'
export const V = (x = 0, y = 0, z = 0) => new T.Vector3(x, y, z)
export const dye = (c) => new T.Color(c)
export const time = { value: 0 },
  night = { value: 0 }
export const random = dice(7431)
export const pick = (arr) => arr[Math.floor(random(0, arr.length))]
export function canvasTexture(w, h, draw) {
  const el = document.createElement('canvas')
  el.width = w
  el.height = h
  draw(el.getContext('2d'), w, h)
  const texture = new T.CanvasTexture(el)
  texture.colorSpace = T.SRGBColorSpace
  texture.anisotropy = 4
  return texture
}
export const dot = canvasTexture(128, 128, (ctx) => {
  const g = ctx.createRadialGradient(64, 64, 0, 64, 64, 64)
  for (const [k, a] of [
    [0, 1],
    [0.2, 0.76],
    [0.42, 0.37],
    [0.72, 0.085],
    [1, 0],
  ])
    g.addColorStop(k, 'rgba(255,255,255,' + a + ')')
  ctx.fillStyle = g
  ctx.fillRect(0, 0, 128, 128)
})
export function glow(parent, x, y, z, scale, color = 0xffa035, opacity = 0.54) {
  const s = new T.Sprite(
    new T.SpriteMaterial({
      map: dot,
      color,
      opacity,
      transparent: true,
      depthWrite: false,
      blending: T.AdditiveBlending,
    })
  )
  s.scale.set(scale, scale, 1)
  s.position.set(x, y, z)
  parent.add(s)
  return s
}
export function shadow(parent, x, y, z, w, d, opacity = 0.54) {
  const s = new T.Mesh(
    new T.PlaneGeometry(w, d),
    new T.MeshBasicMaterial({
      color: 0x221329,
      map: dot,
      transparent: true,
      opacity,
      depthWrite: false,
      polygonOffset: true,
      polygonOffsetUnits: -2,
    })
  )
  s.rotation.x = -Math.PI / 2
  s.position.set(x, y + 0.012, z)
  parent.add(s)
  return s
}
// A tiling height/grain texture used by the ground, rock, timber and river shaders.
function grainMap() {
  const n = 512,
    data = new Uint8Array(n * n * 4)
  const prng = dice(421)
  for (let i = 0; i < n * n; i++) {
    let x = i % n,
      z = Math.floor(i / n)
    function tile(k) {
      const u = x / n,
        v = z / n
      return (
        (1 - u) * ((1 - v) * noise(u * k, v * k) + v * noise(u * k, (v - 1) * k)) +
        u * ((1 - v) * noise((u - 1) * k, v * k) + v * noise((u - 1) * k, (v - 1) * k))
      )
    }
    let a = tile(9) * 0.45 + tile(27) * 0.26 + tile(70) * 0.18 + tile(178) * 0.11,
      b = tile(83) * 0.55 + tile(173) * 0.25 + prng(-0.2, 0.2)
    data.set([clamp(128 + 159 * a, 0, 255), clamp(128 + 163 * b, 0, 255), prng(0, 255), 255], i * 4)
  }
  const texture = new T.DataTexture(data, n, n)
  texture.wrapS = texture.wrapT = T.RepeatWrapping
  texture.generateMipmaps = true
  texture.minFilter = T.LinearMipMapLinearFilter
  texture.magFilter = T.LinearFilter
  texture.needsUpdate = true
  return texture
}
export const grain = grainMap()
export function weathered(mat, grade = 0.42) {
  mat.customProgramCacheKey = () => 'grain' + grade
  mat.onBeforeCompile = (s) => {
    s.uniforms.fibre = { value: grain }
    s.vertexShader =
      'varying vec3 vStone;\n' +
      s.vertexShader.replace(
        '#include <project_vertex>',
        `
      vStone = (modelMatrix*vec4(transformed,1.)).xyz;
      #include <project_vertex>`
      )
    s.fragmentShader =
      'varying vec3 vStone; uniform sampler2D fibre;\n' +
      s.fragmentShader.replace(
        '#include <color_fragment>',
        `
      #include <color_fragment>
      vec2 st = vStone.xz + vec2(.39,1.07)*vStone.y;
      vec3 n = texture2D(fibre,st*.201).rgb - vec3(.5);
      float n2 = texture2D(fibre,st*.059).r-.5;
      diffuseColor.rgb *= 1.0+ ${grade.toFixed(2)}*(n.r*.81+n.g*.58+n.b*.34+n2*.63);`
      )
  }
  return mat
}
export function model(g, m, parent, x = 0, y = 0, z = 0) {
  const obj = new T.Mesh(g, m)
  obj.position.set(x, y, z)
  obj.castShadow = obj.receiveShadow = true
  parent.add(obj)
  return obj
}
export function material(color, metalness = 0, roughness = 0.71) {
  return new T.MeshStandardMaterial({ color, roughness, metalness })
}
export function box(parent, x, y, z, w, h, d, mat, r = 0.015) {
  return model(
    r > 0 ? new RoundedBoxGeometry(w, h, d, 1, Math.min(w / 3, h / 3, d / 3, r)) : new T.BoxGeometry(w, h, d),
    mat,
    parent,
    x,
    y,
    z
  )
}
// One indexed buffer per landscape layer. The batches share a palette and shader.
const up = V(0, 1, 0)
const cube = new T.BoxGeometry()
const roundCube = new RoundedBoxGeometry(1, 1, 1, 1, 0.119)
const cylinder = new T.CylinderGeometry(0.82, 1, 1, 8)
export class Batch {
  constructor() {
    this.positions = []
    this.colors = []
    this.indices = []
    this.normals = []
  }
  add(geometry, x, y, z, sx, sy, sz, color, rotation = null, tint = 0) {
    const pos = geometry.attributes.position,
      normal = geometry.attributes.normal
    const q = rotation?.isQuaternion
      ? rotation
      : new T.Quaternion().setFromEuler(new T.Euler(...(rotation || [0, 0, 0])))
    const p = V(),
      n = V(),
      base = this.positions.length / 3,
      c = dye(color)
    for (let i = 0; i < pos.count; i++) {
      p.fromBufferAttribute(pos, i)
      const f = 1 + p.y * tint
      p.set(p.x * sx, p.y * sy, p.z * sz).applyQuaternion(q)
      this.positions.push(p.x + x, p.y + y, p.z + z)
      n.fromBufferAttribute(normal, i)
        .set(n.x / sx, n.y / sy, n.z / sz)
        .normalize()
        .applyQuaternion(q)
      this.normals.push(n.x, n.y, n.z)
      this.colors.push(c.r * f, c.g * f, c.b * f)
    }
    if (geometry.index) for (const i of geometry.index.array) this.indices.push(i + base)
    else for (let i = 0; i < pos.count; i++) this.indices.push(i + base)
  }
  box(x, y, z, w, h, d, c, r, round = false) {
    this.add(round ? roundCube : cube, x, y, z, w, h, d, c, r, 0.16)
  }
  stick(a, b, r, c) {
    const v = b.clone().sub(a),
      p = a.clone().add(b).multiplyScalar(0.5)
    this.add(
      cylinder,
      p.x,
      p.y,
      p.z,
      r,
      v.length(),
      r,
      c,
      new T.Quaternion().setFromUnitVectors(up, v.normalize()),
      0.25
    )
  }
  geometry() {
    const g = new T.BufferGeometry()
    for (const [name, attr] of [
      ['position', this.positions],
      ['color', this.colors],
      ['normal', this.normals],
    ]) {
      g.setAttribute(name, new T.Float32BufferAttribute(attr, 3))
    }
    g.setIndex(this.indices)
    this.positions = this.colors = this.normals = this.indices = null
    return g
  }
  finish(parent, mat = weathered(new T.MeshLambertMaterial({ vertexColors: true }))) {
    return model(this.geometry(), mat, parent)
  }
}
export function fieldMaterial(bend = 0.12) {
  const mat = new T.MeshLambertMaterial({ vertexColors: true, side: T.DoubleSide })
  mat.customProgramCacheKey = () => 'sway' + bend
  mat.onBeforeCompile = (s) => {
    s.uniforms.seconds = time
    s.vertexShader =
      'uniform float seconds;\n' +
      s.vertexShader.replace(
        '#include <begin_vertex>',
        `
      #include <begin_vertex>
      float breeze = sin(position.x*1.1 + position.z*.65 + seconds*1.7) * .68 +
         sin(position.z*1.82-position.x*.42+seconds*2.5)*.32;
      transformed.xz += vec2(1.,.33) * ${bend.toFixed(3)} * breeze * uv.y;`
      )
    s.fragmentShader = s.fragmentShader.replace(
      '#include <normal_fragment_begin>',
      `
      #include <normal_fragment_begin>
      normal *= faceDirection;`
    )
  }
  return mat
}
