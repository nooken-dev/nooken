// The starter island from the game, rebuilt in the browser from the game's own models.
// Layout follows game/runtime/seed.gd, the coast follows game/world/scenery/bay.gd and
// colours follow the game's paint shaders and game/game.toml lighting.
import * as THREE from 'three'
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js'
import { MeshoptDecoder } from 'three/addons/libs/meshopt_decoder.module.js'

type V3 = [number, number, number]
export interface Shot { pos: V3; target: V3; night: number }
export interface Island {
  ready: Promise<void>
  set(shot: Shot): void
  look(x: number, y: number): void
  resize(): void
  dispose(): void
  onHover(cb: (label: string | null, x: number, y: number) => void): void
}

const lin = (hex: string) => new THREE.Color(hex)
const mixC = (a: THREE.Color, b: THREE.Color, t: number) => a.clone().lerp(b, t)
// Night runs 0 (day) → .5 (sunset) → 1 (night).
const phase = (night: number, day: string, sunset: string, dark: string) =>
  night < .5 ? mixC(lin(day), lin(sunset), night * 2) : mixC(lin(sunset), lin(dark), night * 2 - 1)

// Building palettes from game/world/scenery/pieces.gd: tiles, plaster, joinery, petals, fruit.
const PALETTES = [
  ['248E8C', 'FFE9BD', '409285', 'FFFFFF', 'FFFFFF'],
  ['D66738', 'FFEBCA', '488C82', 'FF8264', 'FF915E'],
  ['476EAD', 'FFF4DC', 'B7613F', 'FFBC45', 'EAFF89'],
  ['619249', 'FFE9C4', '8B5D43', 'F3AAE4', 'FAC74F'],
]
// Furniture dyes from game/features/objects/kit.gd (Harbour and Apricot themes).
const DYES = [
  'ffffff b97440 e7a667 7b4536 fff1d7 45bbae 226b70 f78153 ffd661 fff6e0 342d40 50b9a0 f9dfae ffbd56 ef8251 fff2d3 55baad fd8051 634437 382c40 382c40',
  'ffffff bb6747 f1a778 873f3b fff3e5 f38a73 a84d56 6ec6b8 f4c45c ffe9d5 523344 e98c78 ffe4bb ffc467 7cb0a6 ffd2ba fb9980 6cccc7 6f4646 492d3b 492d3b',
]

function scenery(style: number, evening: { value: number }) {
  const p = PALETTES[style % PALETTES.length]
  const m = new THREE.MeshStandardMaterial({ vertexColors: true, roughness: .8, metalness: 0 })
  m.onBeforeCompile = s => {
    Object.assign(s.uniforms, {
      tiles: { value: lin('#' + p[0]) }, plaster: { value: lin('#' + p[1]) }, joinery: { value: lin('#' + p[2]) },
      petals: { value: lin('#' + p[3]) }, fruit: { value: lin('#' + p[4]) }, evening,
    })
    s.vertexShader = 'attribute vec2 pig;\nvarying float vPig;\n' + s.vertexShader.replace('#include <begin_vertex>', '#include <begin_vertex>\nvPig = floor(pig.x * 32. + .5);')
    s.fragmentShader = 'uniform vec3 tiles, plaster, joinery, petals, fruit;\nuniform float evening;\nvarying float vPig;\n' + s.fragmentShader
      .replace('#include <color_fragment>', `#include <color_fragment>
        int pg = int(vPig);
        if (pg == 4) diffuseColor.rgb *= tiles;
        else if (pg == 6 || pg == 16) diffuseColor.rgb *= joinery;
        else if (pg == 5) diffuseColor.rgb *= plaster;
        else if (pg == 13) diffuseColor.rgb *= fruit;
        else if (pg == 14) diffuseColor.rgb *= petals;
        else if (pg == 8) diffuseColor.rgb *= vec3(.76, .93, 1.);`)
      .replace('#include <emissivemap_fragment>', `#include <emissivemap_fragment>
        if (pg == 8) totalEmissiveRadiance += mix(diffuseColor.rgb * .22, vec3(1.26, .52, .092), evening);
        if (pg == 9 || pg == 19) totalEmissiveRadiance += vec3(1., .53, .115) * (.22 + evening * 1.69);
        totalEmissiveRadiance += diffuseColor.rgb * .05 * (1. - .85 * evening);`)
  }
  return m
}

function glaze(style: number) {
  const dyes = DYES[style % DYES.length].split(' ').map(h => lin('#' + h))
  const m = new THREE.MeshStandardMaterial({ vertexColors: true, roughness: .62, metalness: 0 })
  m.onBeforeCompile = s => {
    s.uniforms.dyes = { value: dyes }
    s.vertexShader = 'attribute vec2 pig;\nuniform vec3 dyes[21];\nvarying vec3 vDye;\n' + s.vertexShader.replace('#include <begin_vertex>', '#include <begin_vertex>\nvDye = dyes[int(clamp(floor(pig.x), 0., 20.))];')
    s.fragmentShader = 'varying vec3 vDye;\n' + s.fragmentShader.replace('#include <color_fragment>', '#include <color_fragment>\ndiffuseColor.rgb *= vDye;')
  }
  return m
}

// ---------- Coast: the same superellipse, ripples and beach as bay.gd ----------
const AXES = new THREE.Vector2(22.65, 18.85)
const TIDE = -.83
const LAND_Y = [0, 0, 0, -.016, -.064, -.136, -.236, -.281, -.312, -.411, -.592, TIDE, TIDE - .43, TIDE - 1.22]
const LAND_SAND = [0, 0, 0, .05, .08, .25, .46, .73, 1, 1, 1, 1, 1, 1]
const SLICES = 288
function coast(a: number) {
  const v = new THREE.Vector2(Math.cos(a), Math.sin(a))
  const r = 1 / Math.pow(Math.pow(Math.abs(v.x), 8) + Math.pow(Math.abs(v.y), 8), .125)
  const e = v.clone().multiply(AXES).multiplyScalar(r)
  const ripple = .52 * Math.sin(a * 7) + .49 * Math.sin(a * 4 + .2) + .21 * Math.sin(a * 13)
  e.add(e.clone().normalize().multiplyScalar(ripple))
  if (e.y > 0) {
    const t = Math.min(1, Math.max(0, (Math.abs(e.x) - 1.68) / (4.65 - 1.68)))
    const w = 1 - t * t * (3 - 2 * t)
    e.multiplyScalar(THREE.MathUtils.lerp(1, 18.62 / Math.max(.001, e.y), w))
  }
  return e
}
const beach = (a: number) => {
  const sand = 2.61 + .53 * Math.sin(a * 3) + .36 * Math.cos(a * 8 + .33)
  let d = Math.abs(((a - Math.PI * .5 + Math.PI) % (Math.PI * 2) + Math.PI * 2) % (Math.PI * 2) - Math.PI)
  const t = Math.min(1, Math.max(0, (d - .083) / (.294 - .083)))
  return THREE.MathUtils.lerp(sand, 3.15, 1 - t * t * (3 - 2 * t))
}
function ring(ocean: boolean) {
  const pos: number[] = [], uv: number[] = [], idx: number[] = []
  let count = 0
  for (let i = 0; i < SLICES; i++) {
    const a = Math.PI * 2 * i / SLICES
    const edge = coast(a), out = edge.clone().normalize(), radius = edge.length(), sand = beach(a)
    const rings: [number, number, number][] = ocean
      ? [-.64, 0, .46, 1, 2, 3.5, 5.3, 7.7, 11, 15, 21, 30, 44, 68, 120, 240].map(d => [sand + d, TIDE, 1])
      : [-radius, -.86, -.32, -.214, -.094, .026, .184, .286, .402, sand * .45, sand * .78, sand, sand + .71, sand + 1.3].map((o, n) => [o, LAND_Y[n], LAND_SAND[n]])
    count = rings.length
    rings.forEach(([o, y, s], j) => {
      const p = out.clone().multiplyScalar(radius + o)
      // Game XZ maps to three XZ; the game's +Y in 2D is world +Z.
      pos.push(p.x, y, p.y); uv.push(o - sand, s)
      if (j + 1 < count) {
        const p0 = i * count + j, q = ((i + 1) % SLICES) * count + j
        idx.push(p0, q + 1, p0 + 1)
        if (ocean || j !== 0) idx.push(p0, q, q + 1)
      }
    })
  }
  const g = new THREE.BufferGeometry()
  g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3))
  g.setAttribute('uv', new THREE.Float32BufferAttribute(uv, 2))
  g.setIndex(idx)
  g.computeVertexNormals()
  return g
}

// Footpath tiles from seed.gd: one metre squares.
function pathTiles() {
  const cells: [number, number, number][] = []
  for (let z = -12; z < 5; z++) for (const x of [-1, 0]) cells.push([x, z, 0])
  for (let x = -5; x < -1; x++) { cells.push([x, 3, 0]); cells.push([x, 4, 0]) }
  for (let x = 1; x < 9; x++) { cells.push([x, -2, 0]); cells.push([x, -1, 0]) }
  for (const x of [6, 7]) cells.push([x, -3, 0])
  for (let x = -12; x < -5; x++) cells.push([x, -7, 2])
  for (let z = -7; z < -1; z++) cells.push([-10, z, 2])
  const size = 32, data = new Uint8Array(size * size * 4)
  for (const [x, z, s] of cells) {
    const i = ((z + 16) * size + (x + 16)) * 4
    data[i] = 255; data[i + 1] = s ? 255 : 0; data[i + 3] = 255
  }
  const t = new THREE.DataTexture(data, size, size)
  t.magFilter = THREE.LinearFilter; t.minFilter = THREE.LinearFilter; t.needsUpdate = true
  return t
}

function meadow(evening: { value: number }) {
  const m = new THREE.MeshStandardMaterial({ roughness: .95 })
  const paths = pathTiles()
  m.onBeforeCompile = s => {
    Object.assign(s.uniforms, { paths: { value: paths }, evening })
    s.vertexShader = 'varying vec2 vLand;\nvarying vec3 vWorld;\n' + s.vertexShader.replace('#include <begin_vertex>', '#include <begin_vertex>\nvLand = uv;\nvWorld = (modelMatrix * vec4(position, 1.)).xyz;')
    s.fragmentShader = `uniform sampler2D paths;\nuniform float evening;\nvarying vec2 vLand;\nvarying vec3 vWorld;
      float h2(vec2 p){ vec3 q = fract(p.xyx*vec3(.1031,.1030,.0973)); q += dot(q,q.yzx+33.33); return fract((q.x+q.y)*q.z); }
      float n2(vec2 p){ vec2 i=floor(p), f=fract(p); f=f*f*(3.-2.*f); return mix(mix(h2(i),h2(i+vec2(1,0)),f.x),mix(h2(i+vec2(0,1)),h2(i+1.),f.x),f.y); }
      ` + s.fragmentShader.replace('#include <color_fragment>', `#include <color_fragment>
        float moss = n2(vWorld.xz*.35) * .7 + n2(vWorld.xz*1.7) * .3;
        vec3 green = mix(vec3(.108,.314,.077), vec3(.251,.464,.074), smoothstep(.15,.85,moss));
        green += (h2(floor(vWorld.xz*9.))-.48)*vec3(.03,.04,.01);
        float wet = smoothstep(.3, 1.3, vLand.x + 1.2);
        vec3 sand = mix(vec3(.76,.559,.281), vec3(.56,.367,.153), wet);
        vec3 c = mix(green, sand, smoothstep(.0, 1., vLand.y));
        vec4 tile = texture2D(paths, (vWorld.xz + 16.) / 32.);
        float edge = n2(vWorld.xz * 4.) * .35;
        float onPath = smoothstep(.35 + edge * .4, .75, tile.r) * (1. - vLand.y);
        vec3 path = mix(vec3(.72,.56,.36), vec3(.66,.66,.62), tile.g) * (.92 + .1 * n2(vWorld.xz * 6.));
        diffuseColor.rgb = mix(c, path, onPath);`)
  }
  return m
}

function water(evening: { value: number }, time: { value: number }) {
  const m = new THREE.MeshStandardMaterial({ roughness: .18, metalness: .05, transparent: true })
  m.onBeforeCompile = s => {
    Object.assign(s.uniforms, { evening, time })
    s.vertexShader = 'uniform float time;\nvarying vec2 vShore;\nvarying vec3 vWorld;\n' + s.vertexShader.replace('#include <begin_vertex>', `#include <begin_vertex>
      vShore = uv; vWorld = (modelMatrix * vec4(position, 1.)).xyz;
      transformed.y += sin(vWorld.x * .35 + time * .9) * .05 * smoothstep(1., 6., uv.x) + cos(vWorld.z * .3 + time * .7) * .05 * smoothstep(1., 6., uv.x);`)
    s.fragmentShader = 'uniform float evening, time;\nvarying vec2 vShore;\nvarying vec3 vWorld;\n' + s.fragmentShader
      .replace('#include <color_fragment>', `#include <color_fragment>
        float d = vShore.x;
        vec3 shallow = vec3(.179,.628,.496), lagoon = vec3(.033,.464,.449), open = vec3(.013,.264,.401);
        vec3 c = mix(shallow, lagoon, smoothstep(0., 3.5, d));
        c = mix(c, open, smoothstep(4., 22., d));
        float ripple = sin(d * 5. - time * 1.6 + sin(vWorld.x * .7) * 1.4);
        float foam = (1. - smoothstep(.0, .55 + .2 * ripple, d)) + smoothstep(.92, 1., ripple) * (1. - smoothstep(.3, 1.6, d)) * .7;
        c = mix(c, vec3(.85,.971,.876), clamp(foam, 0., 1.));
        float swell = sin(vWorld.x * .21 + vWorld.z * .13 + time * .6) * sin(vWorld.z * .17 - time * .45);
        c *= .96 + .06 * swell;
        diffuseColor.rgb = c;
        diffuseColor.a = mix(.72, 1., smoothstep(-.4, 1.2, d));`)
  }
  return m
}

// ---------- Sky: a gradient dome with stars at night ----------
function sky(evening: { value: number }) {
  return new THREE.ShaderMaterial({
    side: THREE.BackSide, depthWrite: false,
    uniforms: { evening, top: { value: new THREE.Color() }, horizon: { value: new THREE.Color() } },
    vertexShader: 'varying vec3 vDir; void main(){ vDir = normalize(position); gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.); }',
    fragmentShader: `uniform vec3 top, horizon; uniform float evening; varying vec3 vDir;
      float h(vec3 p){ return fract(sin(dot(p, vec3(12.9898,78.233,37.719))) * 43758.5453); }
      void main(){
        float y = clamp(vDir.y, 0., 1.);
        vec3 c = mix(horizon, top, pow(y, .55));
        vec3 cell = floor(vDir * 180.);
        float star = step(.9965, h(cell)) * smoothstep(.05, .35, y) * smoothstep(.55, .95, evening);
        c += star * vec3(1., .95, .85) * (.6 + .4 * h(cell + 1.));
        gl_FragColor = vec4(c, 1.);
        #include <colorspace_fragment>
      }`,
  })
}

// ---------- The starter island: seed.gd ----------
type Place = { id: string; model: string; x: number; z: number; yaw?: number; style?: number; y?: number; label?: string; scale?: number; glaze?: boolean }
const PLACES: Place[] = [
  { id: 'cottage', model: 'house', x: -4.14, z: .32, style: 0, label: 'Shell Cottage' },
  { id: 'bindery', model: 'shop', x: 7.4, z: -5.45, style: 1, label: 'The Bindery' },
  { id: 'harbour_lamp', model: 'lamp', x: -6.65, z: 3.16, label: 'Harbour lamp' },
  { id: 'red_pear', model: 'pear_tree', x: 7.38, z: 2.45, yaw: -.32, style: 1 },
  { id: 'west_pear', model: 'pear_tree', x: -8.28, z: 3.38, yaw: 1.42, style: 0 },
  { id: 'lower_pear', model: 'pear_tree', x: -6.4, z: 8.12, yaw: -.5, style: 1 },
  { id: 'orchard', model: 'cherry_tree', x: 2.8, z: -5.9, yaw: .66, style: 3 },
  { id: 'fir_a', model: 'fir', x: -14.5, z: -9.5, yaw: .3 },
  { id: 'fir_b', model: 'fir', x: -16.4, z: -5.2, yaw: 1.1 },
  { id: 'fir_c', model: 'fir', x: 15.2, z: -9.8, yaw: 2 },
  { id: 'bush_a', model: 'bush', x: -1.9, z: -1.6 },
  { id: 'bush_b', model: 'bush', x: 11.4, z: -1.2, yaw: 1 },
  { id: 'flowers_a', model: 'flowers', x: -2.42, z: 5.43, style: 1 },
  { id: 'flowers_b', model: 'flowers', x: 5.4, z: -3.6, style: 3 },
  { id: 'mailbox', model: 'mailbox', x: -1.8, z: 3.2, yaw: -1.57 },
  { id: 'windmill', model: 'windmill', x: -12.4, z: -10.6, yaw: .5 },
  { id: 'parasol', model: 'parasol', x: -10, z: -8.38, style: 2 },
  { id: 'headland', model: 'headland', x: 2.1, z: -30.3 },
  { id: 'islet_a', model: 'islet', x: -34, z: 6, yaw: 1.2, scale: 1.4 },
  { id: 'islet_b', model: 'islet', x: 31, z: 14, yaw: 2.6, scale: 1.1 },
  { id: 'sloop', model: 'sloop', x: 3.393, z: 27.591, label: 'Sloop' },
  { id: 'dinghy', model: 'dinghy', x: 9.951, z: 32.677, yaw: -.274, scale: .914 },
  { id: 'radio', model: 'radio', x: -5.02, z: 6.42, yaw: -.09, glaze: true, style: 1, label: 'Stereo' },
]
// The shore station: desk, computer, lamp, rug and chair (seed.gd station()).
const DESK = { x: 4.16, z: 1.45, yaw: -.32 }

const SIZES: Record<string, number> = { player: 1.55, otter: 1.15, puffin: .95 }
const PLAYER_COLORS: Record<string, string> = {
  Head: '#f7c9a2', Body: '#17a692', ArmL: '#17a692', ArmR: '#17a692', ForearmL: '#f7c9a2', ForearmR: '#f7c9a2',
  HandL: '#f7c9a2', HandR: '#f7c9a2', ThighL: '#255157', ThighR: '#255157', CalfL: '#f7c9a2', CalfR: '#f7c9a2',
  FootL: '#ff623e', FootR: '#ff623e', Locks: '#703925', HatPost: '#f94e38',
}

export function createIsland(canvas: HTMLCanvasElement, base: string, screenImage: string): Island {
  const small = matchMedia('(max-width: 760px)').matches
  const renderer = new THREE.WebGLRenderer({ canvas, antialias: !small, powerPreference: 'high-performance' })
  renderer.setPixelRatio(Math.min(devicePixelRatio, small ? 1.5 : 1.75))
  renderer.toneMapping = THREE.ACESFilmicToneMapping
  renderer.toneMappingExposure = 1.05
  renderer.shadowMap.enabled = !small
  renderer.shadowMap.type = THREE.PCFShadowMap

  const scene = new THREE.Scene()
  const camera = new THREE.PerspectiveCamera(34, 1, .1, 900)
  const evening = { value: 0 }
  const time = { value: 0 }

  const dome = new THREE.Mesh(new THREE.SphereGeometry(500, 32, 16), sky(evening))
  scene.add(dome)
  scene.fog = new THREE.Fog(0xd2f5ff, 60, 260)

  const hemi = new THREE.HemisphereLight(0xc9e3ff, 0x4d6b2c, 1.3)
  scene.add(hemi)
  const sun = new THREE.DirectionalLight(0xfff0ce, 2.6)
  sun.castShadow = true
  sun.shadow.mapSize.set(2048, 2048)
  Object.assign(sun.shadow.camera, { left: -28, right: 28, top: 28, bottom: -28, near: 1, far: 120 })
  sun.shadow.bias = -.0004
  sun.shadow.normalBias = .03
  scene.add(sun, sun.target)

  const land = new THREE.Mesh(ring(false), meadow(evening))
  land.receiveShadow = true
  const sea = new THREE.Mesh(ring(true), water(evening, time))
  scene.add(land, sea)

  const lamps: THREE.PointLight[] = []
  const hoverables: THREE.Object3D[] = []
  const actors: Record<string, THREE.Object3D> = {}
  const swayers: THREE.Object3D[] = []
  const gulls: THREE.Object3D[] = []
  const clouds: THREE.Object3D[] = []
  const loader = new GLTFLoader().setMeshoptDecoder(MeshoptDecoder)
  const cache = new Map<string, Promise<THREE.Group>>()
  const load = (id: string) => {
    if (!cache.has(id)) cache.set(id, loader.loadAsync(`${base}models/${id}.glb`).then(g => g.scene))
    return cache.get(id)!.then(s => s.clone(true))
  }
  const prepare = (root: THREE.Object3D, make: () => THREE.Material, shadow = true) => { // taste-skill-ignore: 3D sunlight shadow, not CSS
    root.traverse(o => {
      const mesh = o as THREE.Mesh
      if (!mesh.isMesh) return
      if (mesh.geometry.attributes.uv && !mesh.geometry.attributes.pig) mesh.geometry.setAttribute('pig', mesh.geometry.attributes.uv)
      mesh.material = make()
      mesh.castShadow = shadow
      mesh.receiveShadow = true
    })
  }
  const label = (root: THREE.Object3D, text?: string) => {
    if (!text) return
    root.userData.label = text
    hoverables.push(root)
  }
  const addLamp = (parent: THREE.Object3D, at: V3, strength: number, reach: number) => {
    const light = new THREE.PointLight(0xffa75d, 0, reach * 2.2, 1.6)
    light.position.set(...at)
    light.userData.strength = strength
    parent.add(light)
    lamps.push(light)
  }

  const fit = (root: THREE.Object3D, height: number) => {
    const box = new THREE.Box3().setFromObject(root)
    root.scale.setScalar(height / Math.max(.01, box.max.y - box.min.y))
    const after = new THREE.Box3().setFromObject(root)
    root.position.y -= after.min.y
  }

  const jobs: Promise<unknown>[] = []
  for (const p of PLACES) jobs.push(load(p.model).then(root => {
    const paint = p.glaze ? () => glaze(p.style ?? 0) : () => scenery(p.style ?? 0, evening)
    prepare(root, paint, !['headland', 'islet'].includes(p.model))
    root.position.set(p.x, p.y ?? 0, p.z)
    root.rotation.y = p.yaw ?? 0
    if (p.scale) root.scale.setScalar(p.scale)
    if (p.model === 'house' || p.model === 'shop') addLamp(root, [0, 1.981, 2.571], .62, 2.914)
    if (p.model === 'lamp') addLamp(root, [0, 2.06, 0], 1.38, 4.66)
    if (['pear_tree', 'cherry_tree', 'fir', 'bush'].includes(p.model)) swayers.push(root)
    if (p.model === 'sloop' || p.model === 'dinghy') root.userData.bob = Math.random() * 6
    label(root, p.label)
    scene.add(root)
  }))
  jobs.push(load('pier').then(root => { prepare(root, () => scenery(0, evening)); root.position.y = -.377; scene.add(root) }))

  // The shore station.
  const station = new THREE.Group()
  station.position.set(DESK.x, 0, DESK.z)
  station.rotation.y = DESK.yaw
  scene.add(station)
  const screen = new THREE.Mesh(new THREE.PlaneGeometry(1, 1), new THREE.MeshBasicMaterial({ color: 0xffffff, toneMapped: false }))
  new THREE.TextureLoader().load(screenImage, t => {
    t.colorSpace = THREE.SRGBColorSpace
    ;(screen.material as THREE.MeshBasicMaterial).map = t
    ;(screen.material as THREE.MeshBasicMaterial).needsUpdate = true
  })
  jobs.push(Promise.all(['desk', 'computer', 'lamp_desk', 'rug', 'chair', 'plant'].map(load)).then(([desk, computer, lamp, rug, chair, plant]) => {
    for (const part of [desk, computer, lamp, rug, chair, plant]) prepare(part, () => glaze(0))
    const top = new THREE.Box3().setFromObject(desk).max.y - .02
    computer.position.set(-.2, top, -.19)
    // Measured before the station's own transform applies, so this is desk space.
    const box = new THREE.Box3().setFromObject(computer)
    lamp.position.set(.85, top, -.16); lamp.rotation.y = -.37
    plant.position.set(1.7, 0, -.4); plant.scale.setScalar(.9)
    rug.position.set(-.04, .005, .44)
    chair.position.set(-.14, 0, 1.184); chair.rotation.y = Math.PI + .38
    station.add(desk, computer, lamp, rug, chair, plant)
    // A screen showing real apps, on the front of the computer's display.
    // The display is the left part of the computer; the tower sits on its right.
    const bw = box.max.x - box.min.x, bh = box.max.y - box.min.y
    screen.scale.set(bw * .6, bh * .45, 1)
    screen.position.set(box.min.x + bw * .335, box.min.y + bh * .6, box.max.z - .01)
    screen.userData.label = 'Real Linux apps'
    hoverables.push(screen)
    station.add(screen)
    addLamp(lamp, [0, .45, 0], .5, 2.4)
    label(computer, 'Real Linux apps')
    label(desk, 'Your desk')
  }))

  // People: you at the desk, Pip the otter on the path, a puffin on the pier.
  jobs.push(load('player').then(root => {
    root.traverse(o => {
      const mesh = o as THREE.Mesh
      if (['HatBow', 'HatSprout', 'HatStraw', 'Daisy', 'LocksFree', 'Phone'].includes(o.name)) o.visible = false
      if (!mesh.isMesh) return
      let n: THREE.Object3D | null = o
      while (n && !PLAYER_COLORS[n.name]) n = n.parent
      mesh.material = new THREE.MeshStandardMaterial({ color: PLAYER_COLORS[n?.name ?? 'Body'] ?? '#17a692', roughness: .7 })
      mesh.castShadow = true
    })
    const holder = new THREE.Group()
    holder.add(root); fit(root, SIZES.player)
    holder.position.set(...new THREE.Vector3(1.45, 0, .85).applyAxisAngle(new THREE.Vector3(0, 1, 0), DESK.yaw).add(new THREE.Vector3(DESK.x, 0, DESK.z)).toArray() as V3)
    holder.rotation.y = DESK.yaw - Math.PI / 2 - .35
    label(holder, 'You')
    actors.player = holder
    scene.add(holder)
  }))
  jobs.push(load('otter').then(root => {
    prepare(root, () => new THREE.MeshStandardMaterial({ vertexColors: true, roughness: .75 }))
    const holder = new THREE.Group(); holder.add(root); fit(root, SIZES.otter)
    label(holder, 'Pip, your agent')
    actors.otter = holder
    scene.add(holder)
  }))
  jobs.push(load('puffin').then(root => {
    prepare(root, () => new THREE.MeshStandardMaterial({ vertexColors: true, roughness: .75 }))
    const holder = new THREE.Group(); holder.add(root); fit(root, SIZES.puffin)
    holder.position.set(1.1, -.377 + 1.0, 27.4)
    holder.rotation.y = Math.PI * .85
    label(holder, 'A puffin. Click to say hi')
    actors.puffin = holder
    scene.add(holder)
  }))
  for (let i = 0; i < 6; i++) jobs.push(load('cloud').then(root => {
    prepare(root, () => scenery(0, evening), false)
    root.position.set(-60 + i * 26, 22 + (i % 3) * 4, -50 + (i % 2) * 30)
    root.scale.setScalar(2.2 + (i % 3) * .6)
    clouds.push(root); scene.add(root)
  }))
  for (let i = 0; i < 4; i++) jobs.push(load('gull').then(root => {
    prepare(root, () => scenery(0, evening), false)
    root.userData.orbit = [[2.2, -24.73, 6.34], [5.34, -24.14, 5.31], [-4, 25.46, 4.52], [10.54, 25.02, 4.94]][i]
    root.userData.phase = i * 1.7
    gulls.push(root); scene.add(root)
  }))

  // ---------- Camera, look offsets and hover ----------
  const shot = { pos: new THREE.Vector3(30, 22, 44), target: new THREE.Vector3(0, 0, 0), night: 0 }
  const look = new THREE.Vector2(), lookGoal = new THREE.Vector2()
  let hoverCb: ((label: string | null, x: number, y: number) => void) | null = null
  const ray = new THREE.Raycaster()
  const pointer = new THREE.Vector2(9, 9)
  let pointerPx = [0, 0]
  let hovered: THREE.Object3D | null = null
  const onMove = (e: PointerEvent) => {
    const r = canvas.getBoundingClientRect()
    pointer.set((e.clientX - r.left) / r.width * 2 - 1, -(e.clientY - r.top) / r.height * 2 + 1)
    pointerPx = [e.clientX, e.clientY]
  }
  const hops: { obj: THREE.Object3D; t: number }[] = []
  const onClick = () => {
    if (!hovered) return
    hops.push({ obj: hovered, t: 0 })
  }
  canvas.addEventListener('pointermove', onMove)
  canvas.addEventListener('pointerleave', () => { pointer.set(9, 9); hoverCb?.(null, 0, 0) })
  canvas.addEventListener('click', onClick)

  const resize = () => {
    const { clientWidth: w, clientHeight: h } = canvas
    renderer.setSize(w, h, false)
    camera.aspect = w / h
    camera.fov = w / h < .8 ? 48 : 34
    camera.updateProjectionMatrix()
  }
  resize()

  const applyTime = (n: number) => {
    evening.value = n
    const skyMat = dome.material as THREE.ShaderMaterial
    skyMat.uniforms.horizon.value.copy(phase(n, '#d2f5ff', '#f9c595', '#556eac'))
    skyMat.uniforms.top.value.copy(phase(n, '#5fb8e6', '#8a87c9', '#0c1a3a'))
    ;(scene.fog as THREE.Fog).color.copy(phase(n, '#d2f5ff', '#f9c595', '#38497a'))
    hemi.color.copy(phase(n, '#c9e3ff', '#ffd2a8', '#8089d6'))
    hemi.intensity = THREE.MathUtils.lerp(1.3, .55, n)
    sun.color.copy(phase(n, '#fff0ce', '#ffbb6e', '#b4caff'))
    sun.intensity = n < .5 ? 2.6 - n * 1.2 : THREE.MathUtils.lerp(2, .45, n * 2 - 1)
    // The sun swings low for sunset; at night the same light is the moon.
    const a = n < .5 ? THREE.MathUtils.lerp(.95, .25, n * 2) : THREE.MathUtils.lerp(.25, .8, n * 2 - 1)
    sun.position.set(Math.cos(a) * 40 - 10, Math.sin(a) * 40, 18)
    renderer.toneMappingExposure = THREE.MathUtils.lerp(1.05, 1.18, n)
    const glow = THREE.MathUtils.smoothstep(n, .35, .8)
    for (const l of lamps) l.intensity = l.userData.strength * glow * 9
  }
  applyTime(0)

  let raf = 0, last = performance.now(), running = true, visible = true
  const clock = { t: 0 }
  const io = new IntersectionObserver(([e]) => { visible = e.isIntersecting })
  io.observe(canvas)
  const frame = (now: number) => {
    raf = requestAnimationFrame(frame)
    if (!visible || !running) return
    const dt = Math.min(.05, (now - last) / 1000); last = now
    clock.t += dt; time.value = clock.t
    look.lerp(lookGoal, 1 - Math.pow(.001, dt))

    // Camera from the scroll shot plus a small look-around offset.
    const offset = shot.pos.clone().sub(shot.target)
    const sph = new THREE.Spherical().setFromVector3(offset)
    sph.theta += look.x * .35
    sph.phi = THREE.MathUtils.clamp(sph.phi - look.y * .18, .2, 1.5)
    camera.position.copy(shot.target).add(new THREE.Vector3().setFromSpherical(sph))
    camera.lookAt(shot.target)

    // Life: trees sway, boats bob, gulls circle, clouds drift, Pip walks the path.
    for (const s of swayers) s.rotation.z = Math.sin(clock.t * .8 + s.position.x) * .012
    scene.traverse(o => { if (o.userData.bob !== undefined) { o.position.y = Math.sin(clock.t * 1.1 + o.userData.bob) * .08 - .05; o.rotation.z = Math.sin(clock.t * .9 + o.userData.bob) * .025 } })
    gulls.forEach(g => {
      const [cx, cz, r] = g.userData.orbit, a = clock.t * .35 + g.userData.phase
      g.position.set(cx + Math.cos(a) * r, 6 + Math.sin(a * 2) * .6, cz + Math.sin(a) * r)
      g.rotation.set(0, -a, Math.sin(clock.t * 6 + g.userData.phase) * .25)
    })
    clouds.forEach((c, i) => { c.position.x += dt * (.6 + i * .08); if (c.position.x > 110) c.position.x = -110 })
    if (actors.otter) {
      // Back and forth along the path in front of Shell Cottage.
      const a = clock.t * .22
      const x = -3.1 + Math.sin(a) * 1.6, z = 4.05 + Math.sin(a * 2) * .12
      const prev = actors.otter.position.clone()
      actors.otter.position.set(x, Math.abs(Math.sin(clock.t * 7)) * .05, z)
      const dir = actors.otter.position.clone().sub(prev)
      if (dir.lengthSq() > 1e-6) actors.otter.rotation.y = Math.atan2(dir.x, dir.z)
    }
    if (actors.player) actors.player.children[0].rotation.y = Math.sin(clock.t * .6) * .08
    if (actors.puffin) actors.puffin.children[0].position.y = Math.abs(Math.sin(clock.t * 2.2)) * .04
    for (let i = hops.length - 1; i >= 0; i--) {
      const h = hops[i]; h.t += dt
      const child = h.obj.children[0] ?? h.obj
      const k = Math.min(1, h.t / .7)
      child.position.y = (h.obj === actors.puffin ? 0 : 0) + Math.sin(k * Math.PI) * (h.obj.userData.label?.startsWith('A puffin') || h.obj === actors.otter || h.obj === actors.player ? .6 : .15)
      child.rotation.y = k * Math.PI * 2 * (h.obj === actors.puffin ? 1 : 0)
      if (k >= 1) { child.position.y = 0; child.rotation.y = 0; hops.splice(i, 1) }
    }

    // Hover labels.
    if (hoverCb && pointer.x < 2) {
      ray.setFromCamera(pointer, camera)
      const hit = ray.intersectObjects(hoverables, true)[0]
      let n: THREE.Object3D | null = hit?.object ?? null
      while (n && !n.userData.label) n = n.parent
      if (n !== hovered) { hovered = n; canvas.style.cursor = n ? 'pointer' : '' }
      hoverCb(n?.userData.label ?? null, pointerPx[0], pointerPx[1])
    }
    renderer.render(scene, camera)
  }
  raf = requestAnimationFrame(frame)

  return {
    ready: Promise.all(jobs).then(() => { renderer.compile(scene, camera) }),
    set(next) {
      shot.pos.set(...next.pos); shot.target.set(...next.target)
      if (next.night !== shot.night) { shot.night = next.night; applyTime(next.night) }
    },
    look(x, y) { lookGoal.set(x, y) },
    resize,
    onHover(cb) { hoverCb = cb },
    dispose() { running = false; cancelAnimationFrame(raf); io.disconnect(); renderer.dispose() },
  }
}
