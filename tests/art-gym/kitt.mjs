import { MathUtils, MeshBasicMaterial, MeshStandardMaterial, Vector2 } from 'three'
import { dressFabric } from './residents.mjs'

const wear = new Set(['Head', 'Locks', 'LocksFree', 'HatPost', 'FootL', 'FootR'])
const stowed = new Set(['HatBow', 'HatSprout', 'HatStraw', 'Daisy'])

// Mirror courier.gdshader on Three's lit surface so skinning, morph normals,
// shadows and the stage lighting still follow the renderer. Kitt always wears
// palette zero, where every courier dye multiplier is one.
const channels = `
  flat varying int finish;
  varying vec2 portraitUV;
  varying vec3 cornea;
`

const paint = `
  vec3 base = vColor.rgb;
  float spec = .16;
  if (finish == 1) {
    base = texture2D(portrait, portraitUV).rgb;
  } else if (finish == 2 || finish == 3) {
    float closed = finish == 2 ? lids.x : lids.y;
    vec3 view = isOrthographic ? vec3(0., 0., 1.) : normalize(vViewPosition);
    normal = normalize(cornea);
    nonPerturbedNormal = normal;
    vec3 bounce = reflect(-view, normal);
    vec3 world = transpose(mat3(viewMatrix)) * bounce;
    float sky = smoothstep(.16, .88, world.y);
    float rim = 1. - clamp(dot(view, normal), 0., 1.);
    float spot = length(bounce - normalize(vec3(-.42, .60, .83)));
    float edge = clamp(.7 * fwidth(spot), .025, .25);
    float glint = 1. - smoothstep(.185 - edge, .185 + edge, spot);
    float iris = 1. - smoothstep(.194, .257, length((portraitUV - .5) * vec2(1., .91)));
    base *= 1. - .17 * smoothstep(.55, .95, closed);
    vec3 reflection = vec3(.041, .042, .045) * sky + vec3(.037, .063, .084) * rim * rim;
    reflection += vec3(.98, .96, .94) * glint * (.22 + .78 * iris);
    totalEmissiveRadiance += reflection * (1. - smoothstep(.89, 1., closed));
    spec = .27;
    roughnessFactor = .34;
  }
  diffuseColor.rgb = base;
  totalEmissiveRadiance += base * .06;
`

function courierMaterial(portrait, lids) {
  const material = new MeshStandardMaterial({ name: 'Courier', vertexColors: true, roughness: .86 })
  material.defines.USE_UV1 = ''
  material.onBeforeCompile = shader => {
    shader.uniforms.portrait = { value: portrait }
    shader.uniforms.lids = { value: lids }
    shader.vertexShader = channels + shader.vertexShader.replace('#include <uv_vertex>', `
      #include <uv_vertex>
      finish = int((1. - uv1.y) * 16.);
      portraitUV = uv;
      cornea = normalMatrix * vec3((uv - .5) * vec2(2.38, -2.13), 1.);
    `)
    shader.fragmentShader = channels + `
      uniform sampler2D portrait;
      uniform vec2 lids;
    ` + shader.fragmentShader
      .replace('#include <color_fragment>', '')
      .replace('#include <lights_physical_fragment>', paint + `
        #include <lights_physical_fragment>
        material.specularColor = vec3(.16 * spec * spec);
        material.specularColorBlended = material.specularColor;
      `)
  }
  return material
}

const unit = value => MathUtils.clamp(value, 0, 1)

// The public controls use courier.gd's look() and mouth() units. Set every
// channel on every seek so a released override cannot leak into another take.
function expression(head, lids, {
  closed = [0, 0], arch = 0, gaze = [0, 0], brows = [0, 0],
  laugh = 0, ooh = 0, focus = 0, worry = 0, jaw = 0
}) {
  const keys = head.morphTargetDictionary
  const values = head.morphTargetInfluences
  lids.set(unit(closed[0]), unit(closed[1]))
  const curve = unit(arch)
  for (const [i, side] of ['L', 'R'].entries()) {
    const t = lids.getComponent(i)
    const shut = Math.max(0, 2 * t - 1)
    values[keys['LidSweep' + side]] = 1 - Math.abs(2 * t - 1)
    values[keys['Blink' + side]] = shut * (1 - curve)
    values[keys['SmileLid' + side]] = shut * curve
    values[keys['Lift' + side]] = unit(brows[i])
  }
  const open = 1 - MathUtils.smoothstep(Math.min(lids.x, lids.y), .58, 1)
  const scale = open * .6 / Math.max(.6, Math.hypot(gaze[0], gaze[1]))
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
}

export async function setupKitt({ player, portal, io }) {
  const portrait = await io.image('game/world/people/courier_face.png')
  portrait.anisotropy = 4
  const lids = new Vector2()
  const material = courierMaterial(portrait, lids)
  const hidden = new MeshBasicMaterial({ visible: false })
  const suit = portal.getObjectByName('Courier')
  const parts = {}
  let phone
  player.traverse(mesh => {
    if (!mesh.isMesh) return
    parts[mesh.name] = mesh
    if (wear.has(mesh.name)) mesh.material = material
    else if (stowed.has(mesh.name)) mesh.visible = false
    else if (mesh.name === 'Phone') phone = dressFabric(mesh)
    else {
      // Collision parents still carry the visible head and shoes.
      mesh.layers.disableAll()
      mesh.material = hidden
    }
  })
  suit.material = material

  function apply(pose) {
    const { hair = 'Cap', grip = [.12, .12] } = pose
    // LocksFree is only the tuft that replaces the cap.
    parts.HatPost.visible = hair === 'Cap'
    parts.Locks.visible = hair === 'Cap' || hair === 'Hair'
    parts.LocksFree.visible = hair === 'Hair'
    expression(parts.Head, lids, pose)
    suit.morphTargetInfluences[suit.morphTargetDictionary.GripL] = unit(grip[0])
    suit.morphTargetInfluences[suit.morphTargetDictionary.GripR] = unit(grip[1])
  }

  apply({})
  return {
    apply,
    dispose() {
      portrait.dispose()
      material.dispose()
      hidden.dispose()
      phone?.dispose()
    }
  }
}
