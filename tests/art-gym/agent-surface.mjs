import { Color, Euler, MathUtils, Matrix4, Quaternion, Vector2, Vector3 } from 'three'
import wardrobe from '../../game/world/people/agent_wardrobe.gd'
import lidShader from '../../game/world/people/agent_lid.gdshaderinc'

const palette = wardrobe.split('const PALETTES := [')[1].split('const ACCENTS')[0]
const colors = [...palette.matchAll(/\["([a-f0-9]{6})"/g)].map(match => '#' + match[1])
const morphs = ['BlinkL', 'BlinkR', 'Smile', 'Jaw']
const children = {
  Body: ['Head', 'Tail', 'ArmL', 'ArmR'], Head: ['EarL', 'EarR', 'Beak'],
  ArmL: ['ForearmL'], ForearmL: ['HandL'], ArmR: ['ForearmR'], ForearmR: ['HandR'],
  ThighL: ['CalfL'], CalfL: ['FootL'], ThighR: ['CalfR'], CalfR: ['FootR']
}
const blends = {
  ShoulderBlend: ['Body', 'Arm'], ElbowBlend: ['Arm', 'Forearm'], WristBlend: ['Forearm', 'Hand']
}

function chain(name) {
  return [name, ...(children[name] ?? []).flatMap(chain)]
}

export function agentSurface(root, style) {
  const meshes = []
  root.traverse(node => { if (node.isSkinnedMesh) meshes.push(node) })
  const mesh = meshes[0]
  if (!mesh || morphs.some(name => !Object.hasOwn(mesh.morphTargetDictionary ?? {}, name))) {
    throw Error('Agent surface is missing its crew skin or facial morphs')
  }
  const lids = { value: new Vector2() }
  const coat = { value: new Color(colors[style - 1] ?? '#ffffff') }
  const coatEnabled = { value: Number(style > 0) }
  for (const part of meshes) {
    const material = part.material
    part.name = meshes.length === 1 ? 'Textured skin' : material.name
    part.frustumCulled = false
    material.roughness = .74
    material.vertexColors = true
    material.defines = { ...material.defines, USE_UV1: '' }
    material.customProgramCacheKey = () => 'agent artwork'
    material.onBeforeCompile = shader => {
      Object.assign(shader.uniforms, { lids, coat, coatEnabled })
      shader.vertexShader = 'varying vec2 eyeUv;\n' + shader.vertexShader.replace(
        '#include <uv_vertex>', '#include <uv_vertex>\n eyeUv = uv1;')
      shader.fragmentShader = `
        uniform vec2 lids;
        uniform vec3 coat;
        uniform float coatEnabled;
        varying vec2 eyeUv;
        ${lidShader}
      ` + shader.fragmentShader.replace('#include <color_fragment>', `
        float value = dot(diffuseColor.rgb, vec3(.2126, .7152, .0722));
        diffuseColor.rgb = agent_lid(diffuseColor.rgb, eyeUv, vColor.rgb, lids);
        diffuseColor.rgb = mix(diffuseColor.rgb, coat * (.47 + .83 * sqrt(value)), vColor.a * coatEnabled);
      `)
    }
  }

  const shape = name => mesh.morphTargetDictionary[name]
  function apply({ closed, laugh, jaw }) {
    lids.value.set(...closed).clampScalar(0, 1)
    for (const part of meshes) {
      for (const [i, value] of [...closed, laugh, jaw].entries()) {
        part.morphTargetInfluences[shape(morphs[i])] = MathUtils.clamp(value, 0, 1)
      }
    }
  }

  // Pick around the center of each modeled feature, then follow its actual
  // deformed vertices as the head turns or the facial sliders move.
  const feature = name => {
    const points = mesh.geometry.attributes.position
    const delta = mesh.geometry.morphAttributes.position[shape(name)]
    const center = new Vector3()
    const point = new Vector3()
    let amount = 0
    for (let i = 0; i < points.count; i++) {
      const weight = point.fromBufferAttribute(delta, i).length()
      center.addScaledVector(point.fromBufferAttribute(points, i), weight)
      amount += weight
    }
    center.divideScalar(amount)
    let distance = Infinity
    let nearest = 0
    for (let i = 0; i < points.count; i++) {
      const next = center.distanceToSquared(point.fromBufferAttribute(points, i))
      if (next < distance) { distance = next; nearest = i }
    }
    return nearest
  }
  const eyes = [feature('BlinkL'), feature('BlinkR')]
  const mouth = feature('Jaw')
  function focus(key) {
    const point = index => mesh.localToWorld(mesh.getVertexPosition(index, new Vector3()))
    return key === 'eyes' ? point(eyes[0]).lerp(point(eyes[1]), .5) : point(mouth)
  }

  function joint(name) {
    return /^(Arm|Forearm|Hand)[LR]$/.test(name) ? mesh.skeleton.getBoneByName(name) : null
  }

  function rotate(name, degrees, marker) {
    const parent = mesh.skeleton.getBoneByName(name).parent
    const pivot = parent.worldToLocal((joint(name) ?? marker).getWorldPosition(new Vector3()))
    const rotation = new Quaternion().setFromEuler(new Euler(...degrees.map(MathUtils.degToRad)))
    const around = turn => new Matrix4().makeTranslation(pivot)
      .multiply(new Matrix4().makeRotationFromQuaternion(turn))
      .multiply(new Matrix4().makeTranslation(pivot.clone().negate()))
    const transform = around(rotation)
    const halfway = around(new Quaternion().slerp(rotation, .5))
    const affected = new Set(chain(name))
    for (const bone of mesh.skeleton.bones) {
      const pair = blends[bone.name.slice(0, -1)]
      const amount = pair
        ? pair.filter(base => affected.has(base === 'Body' ? base : base + bone.name.at(-1))).length
        : Number(affected.has(bone.name)) * 2
      if (!amount) continue
      bone.updateMatrix()
      bone.matrix.premultiply(amount === 2 ? transform : halfway).decompose(bone.position, bone.quaternion, bone.scale)
    }
    const world = parent.matrixWorld.clone().multiply(transform).multiply(parent.matrixWorld.clone().invert())
    return { affected, world }
  }

  const atlases = meshes.map(part => ({ name: part.name, texture: part.material.map }))
  return { root, mesh, apply, focus, joint, rotate, atlases }
}
