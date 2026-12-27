import {
  ACESFilmicToneMapping, Box3, CanvasTexture,
  DirectionalLight, DoubleSide, HemisphereLight, MathUtils,
  Mesh, MeshBasicMaterial, MeshNormalMaterial, MeshStandardMaterial, OrthographicCamera,
  PCFShadowMap, PerspectiveCamera, PlaneGeometry, RepeatWrapping, Scene, ShadowMaterial,
  SRGBColorSpace, Vector3, WebGLRenderer
} from 'three'
import { release } from './resources.mjs'
import { inspector, weightedBones } from './skin.mjs'

export const surfaces = { lit: 'Paint', clay: 'Clay', wire: 'Edges', normals: 'Normals', uv: 'UV grid', silhouette: 'Silhouette' }
export const lamps = {
  Window: [0xfff1dd, 0xf1f6ff, 2.15, 1.95, 1.7, 45],
  Overcast: [0xf8fbff, 0xbcdcff, 1.3, 2.55, 1, 56],
  Sunset: [0xffbb79, 0xafc8ff, 2.8, 1.68, 2.35, 27],
  Raking: [0xfff7ea, 0xe9f4ff, 3.2, .78, .7, 17]
}
const { degToRad: rad, radToDeg: deg } = MathUtils
const axis = new Vector3()

function canvasMap(draw) {
  const image = document.createElement('canvas')
  image.width = image.height = 256
  draw(image.getContext('2d'))
  return new CanvasTexture(image)
}

function checker() {
  const map = canvasMap(ctx => {
    for (let y = 0; y < 8; y++) for (let x = 0; x < 8; x++) {
      ctx.fillStyle = (x + y) % 2 ? '#516a6b' : '#e6e8dc'
      ctx.fillRect(x * 32, y * 32, 32, 32)
    }
    ctx.fillStyle = '#ff8954'
    ctx.fillRect(0, 0, 256, 4)
    ctx.fillStyle = '#2bcbaa'
    ctx.fillRect(0, 0, 4, 256)
  })
  map.wrapS = map.wrapT = RepeatWrapping
  map.repeat.set(2, 2)
  map.colorSpace = SRGBColorSpace
  map.flipY = false
  return map
}

function contact() {
  const map = canvasMap(ctx => {
    const fade = ctx.createRadialGradient(128, 128, 0, 128, 128, 128)
    fade.addColorStop(0, 'rgba(61,35,22,.25)')
    fade.addColorStop(.55, 'rgba(61,35,22,.09)')
    fade.addColorStop(1, 'rgba(61,35,22,0)')
    ctx.fillStyle = fade
    ctx.fillRect(0, 0, 256, 256)
  })
  map.colorSpace = SRGBColorSpace
  return new Mesh(new PlaneGeometry(1, 1), new MeshBasicMaterial({ map, transparent: true, depthWrite: false }))
}

function lighting(scene, small) {
  const sky = new HemisphereLight(0xfffcf3, 0xffdcc0, 1.9)
  const sun = new DirectionalLight(0xffebcb, 2)
  const edge = new DirectionalLight(0xffeacc, 1.6)
  const fill = new DirectionalLight(0xe0f0ff, .6)
  scene.add(sky, sun, edge, fill, sun.target, edge.target, fill.target)
  if (!small) {
    sun.castShadow = true
    sun.shadow.mapSize.setScalar(2048)
    sun.shadow.radius = 5
    sun.shadow.bias = -.00028
  }
  return { sky, sun, edge, fill }
}

function meshes(group, callback) {
  group.traverseVisible(node => {
    if (node.isMesh && node.geometry.attributes.position && node.material?.visible !== false) callback(node)
  })
}

export function bounds(root) {
  root.updateMatrixWorld(true)
  const box = new Box3()
  meshes(root, node => {
    const geometry = node.isInstancedMesh || node.isSkinnedMesh ? node : node.geometry
    if (!geometry.boundingBox || node.isSkinnedMesh) geometry.computeBoundingBox()
    if (geometry.boundingBox) box.union(geometry.boundingBox.clone().applyMatrix4(node.matrixWorld))
  })
  return box
}

function area(geometry) {
  const { uv, position } = geometry.attributes
  if (!uv) return false
  const ids = geometry.index
  const count = ids ? ids.count : position.count
  for (let i = 0; i < count - 2; i += 3) {
    const a = ids ? ids.getX(i) : i
    const b = ids ? ids.getX(i + 1) : i + 1
    const c = ids ? ids.getX(i + 2) : i + 2
    if (Math.abs((uv.getX(b) - uv.getX(a)) * (uv.getY(c) - uv.getY(a)) -
        (uv.getY(b) - uv.getY(a)) * (uv.getX(c) - uv.getX(a))) > 1e-12) return true
  }
  return false
}

export class Studio {
  constructor(canvas, small = false) {
    this.canvas = canvas
    this.small = small
    this.renderer = new WebGLRenderer({ canvas, alpha: true, antialias: true, preserveDrawingBuffer: true })
    this.renderer.outputColorSpace = SRGBColorSpace
    this.renderer.toneMapping = ACESFilmicToneMapping
    this.renderer.shadowMap.enabled = !small
    this.renderer.shadowMap.type = PCFShadowMap
    this.scene = new Scene()
    this.lights = lighting(this.scene, small)
    this.floor = new Mesh(new PlaneGeometry(1, 1), new ShadowMaterial({ opacity: .17, depthWrite: false }))
    this.floor.rotation.x = -Math.PI / 2
    this.floor.receiveShadow = true
    this.contact = contact()
    this.contact.rotation.x = -Math.PI / 2
    this.scene.add(this.floor, this.contact)
    this.perspective = new PerspectiveCamera()
    this.parallel = new OrthographicCamera()
    this.home = new Vector3()
    this.pan = new Vector3()
    this.skin = inspector()
    this.materials = {
      clay: new MeshStandardMaterial({ color: 0xe6ccad, roughness: .82, side: DoubleSide }),
      normals: new MeshNormalMaterial({ side: DoubleSide }),
      albedo: new MeshBasicMaterial({ side: DoubleSide, toneMapped: false }),
      uv: new MeshBasicMaterial({ map: checker(), side: DoubleSide, toneMapped: false }),
      flat: new MeshBasicMaterial({ color: 0x96948b, side: DoubleSide, toneMapped: false }),
      wire: new MeshBasicMaterial({ color: 0x274b43, wireframe: true, toneMapped: false }),
      silhouette: new MeshBasicMaterial({ color: 0x1c2f2b, side: DoubleSide, toneMapped: false })
    }
    this.reset()
  }

  reset() {
    this.lamp = 'Window'
    this.azimuth = -36
    this.gain = 1
    this.mode = 'lit'
    this.solo = ''
    this.frame()
  }

  frame(focus = 'body', angle = [-15, 6]) {
    this.focus = focus
    this.yaw = angle[0]
    this.elevation = angle[1]
    this.mm = 65
    this.zoom = 1
    this.ortho = false
    this.pan.setScalar(0)
    this.follow = true
  }

  mount(subject, prop) {
    this.skin.clear()
    const suit = !prop && subject.root.getObjectByName('Courier')
    this.hasCage = !!suit?.isSkinnedMesh
    this.bones = !prop && (this.hasCage || subject.agent) ? weightedBones(subject.root) : []
    this.skin.joint.value = this.bones[0]?.index ?? 0
    if (!(this.mode in surfaces)) this.mode = 'lit'
    if (subject !== this.subject) {
      release(this.subject)
      this.subject = subject
      this.scene.add(subject.root)
    }
    this.prop = prop
    this.solo = ''
    this.materials.albedo.map = subject.agent?.texture ?? null
    this.materials.albedo.needsUpdate = true
    this.parts = new Map()
    this.mapped = new Map()
    subject.root.traverse(node => {
      if (!node.isMesh || !node.layers.mask) return
      const name = node.name || node.parent?.name || 'Mesh'
      let label = name
      let i = 1
      while (this.parts.has(label)) label = name + ' · ' + ++i
      this.parts.set(label, node)
      if (!this.small) {
        this.mapped.set(node, area(node.geometry))
        node.castShadow = !node.material.transparent || node.material.opacity >= .9
        node.receiveShadow = true
      }
    })
    this.box = bounds(subject.root)
    if (this.box.isEmpty()) throw Error('No visible geometry')
    this.extent = this.box.getSize(new Vector3())
    this.box.getCenter(this.home)
    this.radius = Math.max(this.extent.length() * .5, .001)
    const y = this.box.min.y - this.radius * .001
    this.floor.position.set(this.home.x, y, this.home.z)
    this.contact.position.copy(this.floor.position)
    this.floor.scale.setScalar(this.radius * 12)
    this.contact.scale.set(Math.max(this.extent.x, this.radius * .6) * 1.68,
      Math.max(this.extent.z, this.radius * .6) * 1.76, 1)
    this.light()
  }

  light() {
    if (!this.subject) return
    const [key, ambient, strength, bounce, rim, elevation] = lamps[this.lamp]
    const { sky, sun, edge, fill } = this.lights
    sky.color.set(ambient)
    sky.intensity = bounce
    sun.color.set(key)
    sun.intensity = strength
    edge.intensity = rim
    const aim = (light, yaw, angle) => {
      light.target.position.copy(this.home)
      light.position.setFromSphericalCoords(this.radius * 5, rad(90 - angle), rad(yaw)).add(this.home)
    }
    aim(sun, this.azimuth, elevation)
    aim(edge, this.azimuth + 177, 30)
    aim(fill, this.azimuth + 100, 14)
    const span = this.radius * 1.65
    const camera = sun.shadow.camera
    Object.assign(camera, { top: span, bottom: -span, left: -span, right: span, near: this.radius, far: this.radius * 10 })
    camera.updateProjectionMatrix()
    sun.shadow.normalBias = .0025 * this.radius
    this.renderer.toneMappingExposure = this.gain
  }

  resize(width, height, ratio = 1) {
    this.width = Math.max(1, width)
    this.height = Math.max(1, height)
    this.renderer.setPixelRatio(ratio)
    this.renderer.setSize(this.width, this.height, false)
  }

  translate(dx, dy) {
    const scale = this.span / this.height
    this.pan.addScaledVector(axis.setFromMatrixColumn(this.camera.matrix, 0), -scale * dx)
    this.pan.addScaledVector(axis.setFromMatrixColumn(this.camera.matrix, 1), scale * dy)
  }

  project(point) {
    const p = point.clone().project(this.camera)
    return [(p.x + 1) * this.width * .5, (1 - p.y) * this.height * .5]
  }

  cameraPose() {
    const ratio = this.width / this.height
    const camera = this.camera = this.ortho ? this.parallel : this.perspective
    const direction = new Vector3().setFromSphericalCoords(1, rad(90 - this.elevation), rad(this.yaw))
    const point = this.home.clone()
    const height = Math.max(this.extent.y, .001)
    let span = 2.23 * this.radius
    this.widthFactor = 1
    const solo = this.parts.get(this.solo)
    if (solo) {
      const box = new Box3().setFromObject(solo)
      box.getCenter(point)
      span = Math.max(.01, box.getSize(new Vector3()).length() * 1.16)
    } else if (!this.prop) {
      if (this.follow || !this.locked) this.locked = this.subject.focus(this.focus).clone()
      point.copy(this.locked)
      const scale = { head: .69, face: .57, eyes: .235, mouth: .18, hand_l: .28, hand_r: .28, feet: .42 }
      if (this.focus === 'body') {
        this.widthFactor = 1.34
        span = height * 1.17
      } else {
        span = height * scale[this.focus]
      }
    }
    this.span = span / (this.zoom * Math.min(1, ratio * this.widthFactor))
    point.add(this.pan)
    const distance = Math.max(this.span * this.mm / 24, this.ortho ? this.radius * 2.5 : 0)
    camera.near = Math.max(.0001, Math.min(.015 * distance, .007 * this.radius))
    camera.far = distance + this.radius * 7
    if (this.ortho) {
      camera.top = this.span / 2
      camera.bottom = -camera.top
      camera.right = camera.top * ratio
      camera.left = -camera.right
    } else {
      camera.fov = deg(2 * Math.atan(12 / this.mm))
      camera.aspect = ratio
    }
    camera.position.copy(direction).multiplyScalar(distance).add(point)
    camera.lookAt(point)
    camera.updateProjectionMatrix()
    camera.updateMatrixWorld()
    this.floor.visible = this.contact.visible = !this.small && this.elevation > 0 && !solo &&
      (this.mode === 'lit' || this.mode === 'clay') && (this.prop || this.focus === 'body')
  }

  inspect() {
    const numbers = { meshes: 0, surfaces: 0, vertices: 0, triangles: 0, uv: 0 }
    const names = []
    const visible = new Set()
    meshes(this.subject.root, n => visible.add(n))
    for (const [name, node] of this.parts) {
      if (!visible.has(node)) continue
      names.push(name)
      if (this.solo && this.solo !== name) continue
      const count = node.isInstancedMesh ? node.count : 1
      const geometry = node.geometry
      numbers.meshes++
      numbers.surfaces += Math.max(1, geometry.groups.length)
      numbers.vertices += count * geometry.attributes.position.count
      numbers.triangles += Math.floor(count * (geometry.index?.count ?? geometry.attributes.position.count) / 3)
      if (this.mapped.get(node)) numbers.uv++
    }
    return { names, numbers }
  }

  draw() {
    if (!this.subject) return
    this.subject.root.updateMatrixWorld(true)
    this.cameraPose()
    const originals = []
    try {
      if (this.solo || this.mode !== 'lit') {
        for (const [name, node] of this.parts) {
          originals.push([node, node.material, node.layers.mask, node.geometry])
          if (this.solo && name !== this.solo) node.layers.disableAll()
          else if (this.mode === 'weights') {
            node.material = node.isSkinnedMesh ? this.skin.weights : this.materials.flat
          } else if (this.mode === 'cage' && node.material.name === 'Courier') {
            node.geometry = this.skin.geometry(node.geometry)
            node.material = this.skin.cage
          } else if (this.mode === 'cage') node.layers.disableAll()
          else if (this.mode === 'albedo') {
            node.material = node === this.subject.agent?.mesh ? this.materials.albedo : this.materials.flat
          } else if (this.mode !== 'lit') {
            const material = this.mode === 'uv' && !this.mapped.get(node) ? 'flat' : this.mode
            node.material = this.materials[material]
          }
        }
      }
      this.renderer.render(this.scene, this.camera)
    } finally {
      for (const [node, material, mask, geometry] of originals) {
        node.geometry = geometry
        node.material = material
        node.layers.mask = mask
      }
    }
  }
}
