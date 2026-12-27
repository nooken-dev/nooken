import { MathUtils, MeshBasicMaterial, MeshStandardMaterial, Vector2, Vector3 } from 'three'
import { dressFabric } from './residents.mjs'

// These share the game's atlas layout and tangent-space normal map.
const textures = ['albedo.jpg', 'normal.jpg', 'expression.png', 'eyes.png']
  .map(name => 'game/world/people/kitt_' + name)

const unit = value => MathUtils.clamp(value, 0, 1)

// The public controls use courier.gd's look() and mouth() units. Set every
// channel on every seek so a released override cannot leak into another take.
function expression(head, eyes, aim, eyeLids, lids, lips, {
  closed = [0, 0], arch = 0, gaze = [0, 0], brows = [0, 0],
  laugh = 0, ooh = 0, focus = 0, worry = 0, jaw = 0
}) {
  const keys = head.morphTargetDictionary
  const values = head.morphTargetInfluences
  const curve = unit(arch)
  lids.set(unit(closed[0]), unit(closed[1]), curve)
  for (const [i, side] of ['L', 'R'].entries()) {
    const t = lids.getComponent(i)
    const shut = Math.max(0, 2 * t - 1)
    values[keys['LidSweep' + side]] = 1 - Math.abs(2 * t - 1)
    values[keys['Blink' + side]] = shut * (1 - curve)
    values[keys['SmileLid' + side]] = shut * curve
    values[keys['Lift' + side]] = unit(brows[i])
    eyeLids[i].set(t, curve)
    const lid = MathUtils.smoothstep(t, .993, 1)
    eyes[i].morphTargetInfluences[0] = lid * (1 - curve)
    eyes[i].morphTargetInfluences[1] = lid * curve
  }
  const open = 1 - MathUtils.smoothstep(Math.min(lids.x, lids.y), .58, 1)
  const scale = open * .6 / Math.max(.6, Math.hypot(gaze[0], gaze[1]))
  aim.set(-.043 * gaze[0] * scale, .086 * gaze[1] * scale)
  values[keys.AimXPos] = Math.max(0, gaze[0] * scale)
  values[keys.AimXNeg] = Math.max(0, -gaze[0] * scale)
  values[keys.AimZPos] = Math.max(0, gaze[1] * scale)
  values[keys.AimZNeg] = Math.max(0, -gaze[1] * scale)
  const weight = 1 / Math.max(1, laugh + ooh + focus + worry)
  values[keys.Laugh] = weight * laugh
  values[keys.Ooh] = weight * ooh
  values[keys.Focus] = weight * focus
  values[keys.Worry] = weight * worry
  values[keys.JawOpen] = unit(jaw)
  lips.set(unit(jaw), weight * ooh)
}

export async function setupKitt({ player, portal, io }) {
  const maps = await Promise.all(textures.map((path, i) => io.image(path, i !== 1)))
  const [map, normalMap, performance, iris] = maps
  map.anisotropy = 4
  const material = new MeshStandardMaterial({
    // Kitt has no tangent attribute. Match GLTFLoader's V sign when
    // Three derives the tangent frame from the flipped glTF coordinates.
    name: 'Courier', map, normalMap, normalScale: new Vector2(1, -1), roughness: .77,
    emissiveMap: map, emissive: 0xffffff, emissiveIntensity: .07
  })
  // Keep the extra projection on Head so the skin and shoes need only UV0.
  const lids = new Vector3()
  const lips = new Vector2()
  const head = material.clone()
  head.defines = { ...head.defines, USE_UV1: '' }
  head.onBeforeCompile = shader => {
    Object.assign(shader.uniforms, {
      expressionMap: { value: performance }, lids: { value: lids }, lips: { value: lips }
    })
    shader.vertexShader = 'varying vec2 portraitUV;\n' + shader.vertexShader
      .replace('#include <uv_vertex>', '#include <uv_vertex>\nportraitUV = uv1;')
    shader.fragmentShader = `
      varying vec2 portraitUV;
      uniform sampler2D expressionMap;
      uniform vec3 lids;
      uniform vec2 lips;
    ` + shader.fragmentShader.replace('#include <map_fragment>', `
      #include <map_fragment>
      bool mouth = portraitUV.y > .64;
      float amount = mouth ? max(lips.x, lips.y) : (portraitUV.x < .5 ? lids.x : lids.y);
      float row = mouth ? float(lips.y > lips.x) : float(lids.z * max(0., 2. * amount - 1.) > .2);
      float pose = clamp(amount, 0., 1.) * 9.;
      vec2 tile = vec2(.1, .5);
      vec2 uv = (portraitUV + vec2(floor(pose), row)) * tile;
      vec2 dx = dFdx(portraitUV) * tile;
      vec2 dy = dFdy(portraitUV) * tile;
      vec4 a = textureGrad(expressionMap, uv, dx, dy);
      vec4 b = textureGrad(expressionMap, uv + vec2(.1, 0.), dx, dy);
      vec4 feature = mix(a, b, fract(pose));
      diffuseColor.rgb = mix(diffuseColor.rgb, feature.rgb, feature.a);
    `).replace('#include <emissivemap_fragment>', 'totalEmissiveRadiance *= diffuseColor.rgb;')
  }
  const aim = new Vector2()
  const eyeLids = [new Vector2(), new Vector2()]
  const eyeTemplate = new MeshStandardMaterial({
    name: 'Eye', map: iris, roughness: .47, emissiveMap: iris,
    emissive: 0xffffff, emissiveIntensity: .07
  })
  const eye = eyeLids.map(blink => {
    const material = eyeTemplate.clone()
    material.onBeforeCompile = shader => {
      shader.uniforms.irisAim = { value: aim }
      shader.uniforms.eyeBlink = { value: blink }
      shader.fragmentShader = 'uniform vec2 irisAim;\nuniform vec2 eyeBlink;\n' + shader.fragmentShader.replace('#include <map_fragment>', `
      vec2 cell = vec2(fract(vMapUv.x * 2.0), vMapUv.y);
      float edge = (cell.x - .5) / .44;
      float arc = max(0.0, 1.0 - edge * edge);
      float shut = .5 + mix(.081, -.074, eyeBlink.y) * arc;
      float top = mix(0.0, shut, eyeBlink.x);
      float bottom = mix(1.0, shut, eyeBlink.x * eyeBlink.x);
      if (cell.y < top || cell.y > bottom || eyeBlink.x >= .993) discard;
      float travel = 1.0 - smoothstep(.16, .37, length(cell - vec2(.5)));
      diffuseColor *= texture2D(map, vMapUv + travel * irisAim);
      `).replace('#include <emissivemap_fragment>', 'totalEmissiveRadiance *= diffuseColor.rgb;')
    }
    return material
  })
  eyeTemplate.dispose()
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
    if (mesh.name === 'KittFace') mesh.material = head
    else if (mesh.name.startsWith('KittEye')) mesh.material = eye[mesh.name.endsWith('L') ? 0 : 1]
    else mesh.material = material
  })

  const eyes = [parts.KittEyeL, parts.KittEyeR]
  function apply(pose) {
    const { hair = 'Cap', grip = [.12, .12] } = pose
    parts.KittCap.visible = parts.KittStrap.visible = parts.KittVisor.visible = hair === 'Cap'
    parts.KittCurls.visible = parts.KittScalp.visible = hair === 'Cap' || hair === 'Hair'
    expression(parts.KittFace, eyes, aim, eyeLids, lids, lips, pose)
    parts.KittArmL.morphTargetInfluences[0] = unit(grip[0])
    parts.KittArmR.morphTargetInfluences[0] = unit(grip[1])
  }

  apply({})
  return {
    apply,
    dispose() {
      for (const texture of maps) texture.dispose()
      material.dispose()
      head.dispose()
      for (const material of eye) material.dispose()
      hidden.dispose()
      phone?.dispose()
    }
  }
}
