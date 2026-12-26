import * as THREE from 'three'

const { clamp, smoothstep } = THREE.MathUtils

// Local coordinates and landmark IDs from Hermes's expression.gdshader.
function cheek(x, y) {
  y += .009
  return .3455 - x*x*(.82 + 8.2*x*x) - y*y*(1.03 + 11*y*y) - 8*x*x*y*y
}

function muzzle(x, y) {
  y += .157
  return .3194 + (.438 - 1.294*y)*y - .89*x*x
}

function globe(x, y) {
  return .0037 + .0238 * Math.max(0, 1 - (x/.070)**2 - ((y-.003)/.083)**2)
}

function enamel(lens) {
  const name = lens ? 'Hermes eyes' : 'Hermes enamel'
  const material = new THREE.MeshStandardMaterial({ name, vertexColors: true, roughness: .68 })
  material.customProgramCacheKey = () => name
  material.onBeforeCompile = shader => {
    // Keep the landmark byte out of opacity, even when inspecting a faded layer.
    shader.fragmentShader = shader.fragmentShader.replace('#include <color_fragment>', 'diffuseColor.rgb *= vColor.rgb;')
    if (!lens) return
    shader.uniforms.lens = { value: lens }
    const varying = 'flat varying float optical;\nvarying vec3 cornea;\n'
    shader.vertexShader = varying + `
      uniform vec3 lens;
      attribute float isLens;
    ` + shader.vertexShader.replace('#include <begin_vertex>', `
      #include <begin_vertex>
      optical = isLens;
      cornea = (modelViewMatrix * vec4(lens, 1.)).xyz;
    `)
    shader.fragmentShader = varying + shader.fragmentShader.replace('#include <lights_physical_fragment>', `
      if (optical > .5) {
        vec3 view = isOrthographic ? vec3(0., 0., 1.) : normalize(vViewPosition);
        vec3 p = -vViewPosition - cornea;
        vec3 t = p - view * dot(p, view);
        vec3 dome = normalize(t + view * sqrt(max(0., .103 * .103 - dot(t, t))));
        vec3 ray = reflect(-view, dome);
        normal = normalize(mix(normal, dome, .67));
        nonPerturbedNormal = normal;
        float sky = length(ray - mat3(viewMatrix) * normalize(vec3(-.52, .62, .87)));
        float bounce = length(ray - mat3(viewMatrix) * normalize(vec3(.12, -.65, .88)));
        float width = clamp(fwidth(sky) * .55, .014, .47);
        float spot = 1. - smoothstep(.271 - width, .271 + width, sky);
        float gleam = 1. - smoothstep(.131 - width, .131 + width, bounce);
        diffuseColor.rgb = mix(diffuseColor.rgb, vec3(1., .94, .82), max(spot, .96 * gleam));
        roughnessFactor = .31;
      }
      #include <lights_physical_fragment>
      if (optical > .5) {
        material.specularColor = vec3(.16 * .31 * .31);
        material.specularColorBlended = material.specularColor;
      }
    `)
  }
  return material
}

function landmarks(mesh, material) {
  mesh.material = material
  const geometry = mesh.geometry
  const { position, normal, color } = geometry.attributes
  const base = new Float32Array(position.count * 3)
  const part = new Uint8Array(position.count)
  for (let i = 0; i < position.count; i++) {
    base[i*3] = position.getX(i)
    base[i*3 + 1] = position.getY(i)
    base[i*3 + 2] = position.getZ(i)
    part[i] = Math.round(255 * color.getW(i))
  }
  const live = new THREE.BufferAttribute(base.slice(), 3).setUsage(THREE.DynamicDrawUsage)
  geometry.setAttribute('position', live)
  const n = new THREE.Vector3()
  function setNormal(i, x, y) {
    n.set(x, y, 1).normalize()
    normal.setXYZ(i, n.x, n.y, n.z)
  }
  function commit() {
    live.needsUpdate = normal.needsUpdate = true
    geometry.boundingBox = geometry.boundingSphere = null
  }
  return { base, live, part, setNormal, commit }
}

function eye(mesh, side) {
  const lens = new THREE.Vector3()
  const material = enamel(lens)
  const { base, live, part, setNormal, commit } = landmarks(mesh, material)
  mesh.geometry.setAttribute('isLens', new THREE.BufferAttribute(part.map(p => p === 2 || p === 3), 1))
  const cx = .129 * side
  return function move(shut, dx, dy, arch) {
    const retreat = smoothstep(shut, .68, .97)
    const tension = arch * (arch > 0 ? .032 : .009)
    lens.set(.016 * side + dx, .017 + dy, 0)
    lens.z = cheek(cx + lens.x, lens.y - .039) - .316 + .018 - .034*retreat - .103
    for (let i = 0; i < part.length; i++) {
      const id = part[i]
      let x = base[3*i], y = base[3*i + 1], z = base[3*i + 2]
      const start = cheek(x + cx, y - .039)
      if (id <= 3) {
        if (id !== 1) {
          x += dx
          y += dy
        }
        z -= .034*retreat + .003
      } else if (id !== 255) {
        const upper = id < 100
        const margin = id <= 5 ? 1 : (id - (upper ? 20 : 100)) / 64
        const u = clamp(x / .071, -1, 1)
        const arc = Math.sqrt(1 - u*u)
        const open = (upper ? .069 : -.069)*arc + .002 + .004*u*u
        const travel = id === 5
          ? THREE.MathUtils.lerp(-.066 + .85*tension, -.042 + .35*tension, smoothstep(Math.abs(x), .036, .070))
          : .006 + (-.015 + tension)*arc - open
        const depth = globe(x, y)
        y += shut * margin * travel
        z += (globe(x, y) + .007 + .006*shut) * (1 - .86*retreat) - depth
        if (id > 5) {
          const a = x + cx, b = y - .03, curve = margin * (1.24 - retreat)
          setNormal(i, a*(1.73 + a*a*30) + x*curve, b*(1.95 + b*b*30) + y*curve)
        }
      }
      live.setXYZ(i, x, y, z + cheek(x + cx, y - .039) - start)
    }
    commit()
  }
}

function face(mesh, material) {
  const { base, live, part, setNormal, commit } = landmarks(mesh, material)
  const active = []
  for (let i = 0; i < part.length; i++) if (part[i] !== 255) active.push(i)
  return function move(jaw, smile, purse, bias, brows, angles) {
    for (const i of active) {
      const id = part[i]
      let x = base[3*i], y = base[3*i + 1], z = base[3*i + 2]
      if (id === 6) {
        const hinge = jaw * smoothstep(-y, .14, .28)
        y -= .014*hinge
        z += .007*hinge
      } else if (id === 7 || id === 11) {
        const start = cheek(x, y)
        const side = x < 0 ? 0 : 1
        y += id === 11 ? .008*smile
          : clamp(.023*brows[side], -.009, .016) + angles[side]*(x - .129*Math.sign(x))
        z += cheek(x, y) - start
      } else {
        const offset = id === 9 || id === 10 ? -.157 : 0
        const start = muzzle(x, y + offset)
        const u = x / .047
        y = -.157 + (y + offset + .162)*(.212 + .788*jaw) +
          (.005 + .004*smile - .007*purse)*u*u + .004*bias*u
        x *= .855 + .145*smile - .23*purse
        z += muzzle(x, y) - start
        if (id === 12) setNormal(i, 0, -.438 + 2.588*(y + .157))
        y -= offset
        if (id === 9) {
          z -= .025 * (1 - smoothstep(jaw, .2, .46))
          y -= .003 * jaw
        }
        if (id === 10) z -= .023 * (1 - smoothstep(jaw, .06, .37))
      }
      live.setXYZ(i, x, y, z)
    }
    commit()
  }
}

export function setupMessenger(messenger) {
  const material = enamel()
  const part = name => messenger.getObjectByName(name)
  const skin = face(part('Head'), material)
  const mouth = face(part('Smile'), material)
  // Hermes names the eyes from the wearer's perspective, opposite the otter.
  const meshes = [part('EyeR'), part('EyeL')]
  const eyes = [eye(meshes[0], -1), eye(meshes[1], 1)]
  const materials = [material, ...meshes.map(mesh => mesh.material)]
  return {
    apply({ closed = [0, 0], gaze = [0, 0], arch = 0, brows = [0, 0], browAngles = [0, 0],
      wave = 0, joy = 0, thinking = 0, sleepy = 0, speech = 0, remote = 0, age = 0,
      hermesJaw, hermesLaugh, hermesOoh, jaw, laugh = 0, ooh = 0 }) {
      for (let i = 0; i < 2; i++) {
        const aperture = 1 - closed[i]
        const shut = clamp((1 - Math.max(.052, aperture) - .04*wave) / (.948 - .04*wave), 0, 1)
        const x = clamp(.008 * gaze[0] * aperture, -.007, .007)
        const y = clamp(.006 * gaze[1] * aperture - .004 * remote, -.006, .006)
        eyes[i](shut, x, y, arch)
      }
      const beat = Math.sin(age * 18.3 + .73 * Math.sin(age * 5.2))
      const syllable = speech * smoothstep(Math.sin(4.3 * age), -.67, .31) * (.53 + .35*beat)
      // Recorded tracks carry the host's mouth alongside Hermes's speech.
      // Only an explicit slider override should replace the messenger's pose.
      const smile = clamp(hermesLaugh ?? (hermesJaw == null ? laugh : wave + joy + .23*speech), 0, 1)
      const purse = clamp(hermesOoh ?? (hermesJaw == null ? ooh : thinking + .57*sleepy + .4*syllable), 0, 1)
      const opening = hermesJaw ?? Math.max(syllable, jaw ?? Math.max(.94*joy, .52*wave))
      const bias = .87*thinking + .24*wave
      skin(opening, smile, purse, bias, brows, browAngles)
      mouth(opening, smile, purse, bias, brows, browAngles)
    },
    dispose() { for (const material of materials) material.dispose() },
  }
}
