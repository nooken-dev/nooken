import { Color, Euler, MathUtils, Matrix4, Vector3 } from 'three'
import wardrobe from '../../game/world/people/agent_wardrobe.gd'

const palette = wardrobe.split('const PALETTES := [')[1].split('const ACCENTS')[0]
const colors = [...palette.matchAll(/\["([a-f0-9]{6})"/g)].map(match => '#' + match[1])
const morphs = ['BlinkL', 'BlinkR', 'Smile', 'Jaw']
const children = {
  Body: ['Head', 'Tail', 'ArmL', 'ArmR'], Head: ['EarL', 'EarR', 'Beak'],
  ArmL: ['ForearmL'], ForearmL: ['HandL'], ArmR: ['ForearmR'], ForearmR: ['HandR'],
  ThighL: ['CalfL'], CalfL: ['FootL'], ThighR: ['CalfR'], CalfR: ['FootR']
}

function chain(name) {
  return [name, ...(children[name] ?? []).flatMap(chain)]
}

export function agentSurface(root, style) {
  const mesh = root.getObjectByProperty('isSkinnedMesh', true)
  if (!mesh || morphs.some(name => !Object.hasOwn(mesh.morphTargetDictionary ?? {}, name))) {
    throw Error('Agent surface is missing its crew skin or facial morphs')
  }
  mesh.name = 'Textured skin'
  mesh.frustumCulled = false
  const material = mesh.material
  material.roughness = .74
  material.vertexColors = style > 0
  if (style > 0) {
    const coat = { value: new Color(colors[style - 1]) }
    material.customProgramCacheKey = () => 'agent coat dye'
    material.onBeforeCompile = shader => {
      shader.uniforms.coat = coat
      shader.fragmentShader = 'uniform vec3 coat;\n' + shader.fragmentShader.replace(
        '#include <color_fragment>', `
        float value = dot(diffuseColor.rgb, vec3(.2126, .7152, .0722));
        diffuseColor.rgb = mix(diffuseColor.rgb, coat * (.47 + .83 * sqrt(value)), vColor.r);
      `)
    }
  }

  const shape = name => mesh.morphTargetDictionary[name]
  function apply({ closed, laugh, jaw }) {
    for (const [i, value] of [...closed, laugh, jaw].entries()) {
      mesh.morphTargetInfluences[shape(morphs[i])] = MathUtils.clamp(value, 0, 1)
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
      const weight = Math.abs(delta.getY(i))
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

  function rotate(name, degrees, joint) {
    const parent = mesh.skeleton.getBoneByName(name).parent
    const pivot = parent.worldToLocal(joint.getWorldPosition(new Vector3()))
    const rotation = new Matrix4().makeRotationFromEuler(new Euler(...degrees.map(MathUtils.degToRad)))
    const transform = new Matrix4().makeTranslation(pivot).multiply(rotation).multiply(
      new Matrix4().makeTranslation(pivot.clone().negate()))
    const affected = new Set(chain(name))
    for (const id of affected) {
      const bone = mesh.skeleton.getBoneByName(id)
      if (!bone) continue
      bone.updateMatrix()
      bone.matrix.premultiply(transform).decompose(bone.position, bone.quaternion, bone.scale)
    }
    const world = parent.matrixWorld.clone().multiply(transform).multiply(parent.matrixWorld.clone().invert())
    return { affected, world }
  }

  return { root, mesh, apply, focus, rotate, texture: material.map }
}
