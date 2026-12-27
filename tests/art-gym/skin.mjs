import { DoubleSide, Float32BufferAttribute, MeshBasicMaterial } from 'three'

// Barycentric coordinates approach zero at a triangle's edges. Keep the
// coordinate opposite a tessellation diagonal at one to hide only that edge.
export function cageEdges(diagonal, count) {
  if (diagonal?.length * 3 !== count) throw Error('Cage does not match the geometry')
  const result = new Float32Array(count * 3)
  for (let i = 0; i < diagonal.length; i++) {
    const hide = Number(diagonal[i]) - 1
    for (let j = 0; j < 3; j++) {
      const start = i * 9 + j * 3
      result[start + j] = 1
      if (hide >= 0) result[start + hide] = 1
    }
  }
  return result
}

export function weightedBones(root) {
  const counts = new Map()
  root.traverse(mesh => {
    if (!mesh.isSkinnedMesh || !mesh.layers.mask) return
    const { skinIndex, skinWeight } = mesh.geometry.attributes
    for (let i = 0; i < skinIndex.array.length; i++) {
      if (skinWeight.array[i] === 0) continue
      const index = skinIndex.array[i]
      const name = mesh.skeleton.bones[index].name
      if (!counts.has(index)) counts.set(index, { index, name, count: 0 })
      counts.get(index).count++
    }
  })
  return [...counts.values()].sort((a, b) => a.index - b.index)
}

function surface(channels, vertex, fragment, uniforms = {}, attributes = '') {
  const material = new MeshBasicMaterial({ side: DoubleSide, toneMapped: false })
  material.customProgramCacheKey = () => channels
  material.onBeforeCompile = shader => {
    Object.assign(shader.uniforms, uniforms)
    shader.vertexShader = attributes + channels + shader.vertexShader.replace('#include <begin_vertex>',
      '#include <begin_vertex>\n' + vertex)
    shader.fragmentShader = channels + shader.fragmentShader.replace('#include <color_fragment>', fragment)
  }
  return material
}

export function inspector() {
  const joint = { value: 0 }
  const weights = surface('uniform float joint; varying float influence;\n', `
    influence = dot(skinWeight, vec4(equal(skinIndex, vec4(joint))));
  `, `
    vec3 cool = mix(vec3(.018, .032, .09), vec3(.02, .58, .59), smoothstep(.0, .5, influence));
    vec3 warm = mix(vec3(.02, .58, .59), vec3(1., .74, .025), smoothstep(.5, .8, influence));
    diffuseColor.rgb = mix(influence < .5 ? cool : warm, vec3(.98, .095, .024), smoothstep(.8, 1., influence));
  `, { joint })
  const cage = surface('varying vec3 edges;\n', 'edges = cageEdge;', `
    vec3 d = edges / max(fwidth(edges), vec3(.00001));
    float edge = smoothstep(.22, 1.14, min(min(d.x, d.y), d.z));
    diffuseColor.rgb = mix(vec3(.012, .061, .071), vec3(.76, .90, .83), edge);
  `, {}, 'attribute vec3 cageEdge;\n')
  const cache = new Map()
  function geometry(source) {
    if (!cache.has(source)) {
      const expanded = source.toNonIndexed()
      const edges = cageEdges(source.userData.diagonal, source.index.count)
      expanded.setAttribute('cageEdge', new Float32BufferAttribute(edges, 3))
      cache.set(source, expanded)
    }
    return cache.get(source)
  }
  function clear() {
    for (const mesh of cache.values()) mesh.dispose()
    cache.clear()
  }
  return { weights, cage, joint, geometry, clear }
}
