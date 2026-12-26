import * as THREE from 'three'
import palettes from '../../game/world/people/palettes.gd'
import actor from '../../game/world/people/actor.gd'
import { setupMessenger } from './residents-hermes.mjs'

// Read the literal dye tables from the checkout so the gym tracks wardrobe edits.
function table(source, name) {
  const text = source.split('const ' + name + ' ')[1].split(/\r?\nconst /)[0]
  return JSON.parse(text.slice(text.indexOf('=') + 1)
    .replace(/\b(\d+)\s*:/g, '"$1":').replace(/,\s*([}\]])/g, '$1'))
}

const swatches = table(palettes, 'SWATCHES')
const coats = table(palettes, 'COATS')
const uniformSlots = table(actor, '_UNIFORM_SLOTS')
const uniforms = table(actor, '_UNIFORMS')

function palette(kind, style) {
  const index = THREE.MathUtils.euclideanModulo(style, swatches.length)
  const row = [...swatches[index]]
  if (kind === 'otter' && index) {
    uniformSlots.forEach((slot, i) => { row[slot] = uniforms[index][i] })
  } else {
    Object.assign(row, coats[kind])
  }
  return row.map(hex => new THREE.Color('#' + hex))
}

// Mirrors fabric.gdshader. The GLB colour stream holds travel and control
// weights. Keep it untouched for the inspector, including its fourth channel.
function paint(geometry, row) {
  const fabric = geometry.getAttribute('uv1')
  const dye = new Float32Array(fabric.count * 3)
  const finish = new Uint8Array(fabric.count * 4)
  for (let i = 0; i < fabric.count; i++) {
    const slot = Math.floor(64 * fabric.getX(i))
    const shade = 1.5 * fabric.getY(i)
    const color = row[slot]
    dye[3 * i] = color.r * shade
    dye[3 * i + 1] = color.g * shade
    dye[3 * i + 2] = color.b * shade
    finish[4 * i] = slot >= 16 && slot <= 18
    finish[4 * i + 1] = slot === 21
    finish[4 * i + 2] = slot <= 10 || (slot >= 19 && slot <= 20) || (slot >= 22 && slot <= 24) ||
      (slot >= 35 && slot <= 49) || (slot >= 52 && slot <= 53)
    finish[4 * i + 3] = slot === 58
  }
  geometry.setAttribute('fabricDye', new THREE.BufferAttribute(dye, 3))
  geometry.setAttribute('fabricFinish', new THREE.BufferAttribute(finish, 4))
}

function fabricMaterial(lid = { value: -1 }) {
  const material = new THREE.MeshStandardMaterial({ name: 'Resident fabric' })
  material.customProgramCacheKey = () => 'landside-fabric'
  material.onBeforeCompile = shader => {
    shader.uniforms.lidClosure = lid
    const varyings = 'varying vec3 dye, objectPoint;\nvarying vec4 finish;\n'
    shader.vertexShader = varyings + `
      attribute vec3 fabricDye;
      attribute vec4 fabricFinish;
    ` + shader.vertexShader.replace('#include <begin_vertex>', `
      #include <begin_vertex>
      dye = fabricDye;
      finish = fabricFinish;
      objectPoint = transformed;
    `)
    shader.fragmentShader = varyings + `
      uniform float lidClosure;
      float grain(vec3 p) {
        p = fract(p * vec3(.1031, .1030, .0973));
        p += dot(p, p.yxz + 33.33);
        return fract((p.x + p.y) * p.z);
      }
    ` + shader.fragmentShader.replace('#include <lights_physical_fragment>', `
      vec3 thread = objectPoint * 215.;
      float resolved = 1. - smoothstep(.35, 1., length(fwidth(thread)));
      float fleck = (grain(floor(thread)) - .5) * .105 * resolved * finish.z;
      vec3 view = isOrthographic ? vec3(0., 0., 1.) : normalize(vViewPosition);
      float edge = max(0., 1. - dot(normal, view));
      diffuseColor.rgb = dye * (1. + fleck) + vec3(.026, .018, .014) * edge * edge * finish.z;
      metalnessFactor = .42 * finish.y;
      roughnessFactor = .71 + .105 * finish.z - .4 * finish.x - .36 * finish.y;
      float spec = .21 + .21 * finish.y + .16 * finish.x;
      totalEmissiveRadiance = dye * (.028 + .32 * finish.w);
      if (lidClosure >= 0.) {
        roughnessFactor = .24 + .32 * lidClosure;
        spec = .94 * (1. - lidClosure);
      }
      #include <lights_physical_fragment>
      material.specularColor = vec3(.16 * spec * spec);
      material.specularColorBlended = mix(material.specularColor, diffuseColor.rgb, metalnessFactor);
    `).replace('#include <lights_fragment_maps>', `
      #include <lights_fragment_maps>
      if (lidClosure >= 0.) radiance = mix(radiance, dye * .28, .91);
    `)
  }
  return material
}

export function dressFabric(mesh, kind = 'player', style = 0) {
  paint(mesh.geometry, palette(kind, style))
  mesh.material = fabricMaterial()
  return mesh.material
}

// The editor needs the deformed surface for bounds, picking, normals and
// wireframe too. Apply the same packed offsets to a private position buffer.
function surface(mesh, eye) {
  const g = mesh.geometry
  const { position, color, uv1 } = g.attributes
  const xyz = new Float32Array(position.count * 3)
  const delta = new Float32Array(xyz.length)
  const weight = new Float32Array(position.count)
  const lips = new Float32Array(position.count)
  const active = []
  for (let i = 0; i < position.count; i++) {
    const k = 3 * i
    xyz[k] = position.getX(i)
    xyz[k + 1] = position.getY(i)
    xyz[k + 2] = position.getZ(i)
    delta[k] = (color.getX(i) * 255 - 128) * .0005
    delta[k + 1] = (color.getY(i) * 255 - 128) * .0008
    delta[k + 2] = (color.getZ(i) * 255 - 128) * .0005
    weight[i] = color.getW(i)
    lips[i] = THREE.MathUtils.clamp(((64 * uv1.getX(i)) % 1 - .5) / .375, 0, 1)
    if (eye || lips[i] || delta[k] || delta[k + 1] || delta[k + 2]) active.push(i)
  }
  const live = new THREE.BufferAttribute(xyz.slice(), 3).setUsage(THREE.DynamicDrawUsage)
  g.setAttribute('position', live)
  let oldA, oldB, oldC
  return (a, b, c = 0) => {
    if (oldA === a && oldB === b && oldC === c) return
    oldA = a
    oldB = b
    oldC = c
    for (const i of active) {
      const k = 3 * i
      const amount = eye ? a : a + (b - a) * weight[i]
      const x = xyz[k] + amount * delta[k]
      const y = xyz[k + 1] + amount * delta[k + 1]
      const purse = lips[i] * Math.abs(c)
      live.array[k] = x * (1 - .51 * purse)
      live.array[k + 1] = eye ? y + weight[i] * b : y - .35 * Math.abs(x) * purse
      live.array[k + 2] = xyz[k + 2] + amount * delta[k + 2]
    }
    live.needsUpdate = true
    g.boundingBox = g.boundingSphere = null
  }
}

export async function setupResident({ resident, messenger, style = 0, kind }) {
  const cloth = fabricMaterial()
  const row = palette(messenger ? 'otter' : kind, style)
  resident.traverse(mesh => {
    if (!mesh.isMesh) return
    paint(mesh.geometry, row)
    mesh.material = cloth
  })
  const materials = [cloth]
  if (messenger) {
    const face = setupMessenger(messenger)
    return {
      apply: face.apply,
      dispose() {
        face.dispose()
        cloth.dispose()
      },
    }
  }

  const part = name => resident.getObjectByName(name)
  const eyes = ['L', 'R'].map((suffix, i) => {
    const eye = part('Eye' + suffix)
    const lash = part('Lash' + suffix)
    const brow = part('Brow' + suffix)
    const rest = eye.position.clone()
    const browRest = brow.position.clone()
    const lid = { value: 0 }
    eye.material = fabricMaterial(lid)
    materials.push(eye.material)
    const globe = surface(eye, true)
    const rim = surface(lash, true)
    const side = i ? 1 : -1
    return (shut, arch, gaze, lift, angle) => {
      lid.value = shut
      globe(shut, arch * shut)
      rim(shut, arch * shut)
      eye.position.copy(rest)
      eye.position.x += .008 * gaze[0] * (1 - shut)
      eye.position.y += .006 * gaze[1] * (1 - shut)
      eye.position.z -= .34 * side * (eye.position.x - rest.x)
      lash.position.copy(eye.position)
      brow.position.copy(browRest)
      brow.position.y += lift
      brow.position.z -= .4 * lift
      brow.rotation.z = angle
    }
  })
  const mouth = ['Head', 'Smile', 'Joy'].map(part).filter(Boolean).map(mesh => surface(mesh, false))
  const bill = part('Beak')
  return {
    apply({ closed = [0, 0], arch = 0, gaze = [0, 0], brows = [0, 0], browAngles,
      joy = 0, sleepy = 0, jaw = 0, laugh = 0, ooh = 0, focus = 0, worry = 0, age = 0 }) {
      const curve = Math.abs(arch - joy + sleepy) < .0001
        ? .023 * joy - .022 * sleepy
        : (arch >= 0 ? .023 : .022) * arch
      const arc = (.008 + curve) * (kind === 'owl' ? 1.31 : 1)
      for (let i = 0; i < 2; i++) {
        const angle = browAngles?.[i] ?? ((i ? 1 : -1) * (-.15 * laugh + .116 * worry) - .19 * focus)
        eyes[i](closed[i], arc, gaze, .023 * brows[i], angle)
      }
      for (const move of mouth) move(jaw, laugh, ooh)
      if (bill) bill.rotation.x = .018 + jaw * (.355 + .041 * Math.sin(age * 12.4))
    },
    dispose() { for (const material of materials) material.dispose() },
  }
}
