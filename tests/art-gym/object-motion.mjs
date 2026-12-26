import { MathUtils, Vector3 } from 'three'
import { articulation } from './object-joints.mjs'

const { sin, cos, PI } = Math
const { smoothstep } = MathUtils
const tau = PI * 2
const up = new Vector3(0, 1, 0)

function balloons(root) {
  const cable = new Vector3()
  const triples = []
  root.traverse(item => {
    if (item.name !== 'HeliumEnvelope') return
    const side = item.userData.side
    const tether = root.children.find(part => part.name === 'TwistedCord' && part.userData.side === side)
    triples.push({ item, tether, side })
  })
  return t => {
    for (const { item, tether, side } of triples) {
      const sway = sin(t * 2.27 + (side + 1) * 1.95)
      item.position.set([-.52,.01,.52][side + 1], [.99,1.39,.98][side + 1] + .031 * sway, [.04,-.08,.055][side + 1])
      item.rotation.z = -.12 * side + .032 * sway
      cable.set(0, -.413, 0).applyQuaternion(item.quaternion).add(item.position)
      cable.y -= .025
      tether.position.copy(cable).multiplyScalar(.5).y += .025
      tether.scale.y = cable.length()
      tether.quaternion.setFromUnitVectors(up, cable.normalize())
    }
  }
}

function workshop(kind, part, rest) {
  if (kind === 'printer') {
    const carriage = part('Carriage')
    const rails = part('Rails')
    const dock = part('Dock0')
    const offset = dock.position.clone().sub(carriage.position)
    carriage.add(dock)
    dock.position.set(0, 0, 0)
    const tube = part('Tube0').geometry
    const { position, uv } = tube.attributes
    const home = position.clone()
    return t => {
      const dx = .18 * sin(t * 3.2)
      const dz = .15 * sin(t * 1.6)
      carriage.position.x = rest.Carriage.x + dx
      carriage.position.z = rest.Carriage.z + dz
      rails.position.z = rest.Rails.z + dz
      part('Bed').position.y = .31 - .12 * cos(t)
      for (let i = 0; i < home.count; i++) {
        const weight = 1 - smoothstep(uv.getX(i) % 1, .125, .875)
        position.setXYZ(i, home.getX(i) + (dx - offset.x) * weight, home.getY(i),
          home.getZ(i) + (dz - offset.z) * weight)
      }
      position.needsUpdate = true
    }
  }
  return seconds => {
    const t = seconds / (kind === 'nas' ? 1.04 : 1.38) % 1
    const spin = tau * smoothstep(t, .083, .827)
    if (kind === 'nas') {
      part('Fan').rotation.z = -3 * spin
      part('Needle').rotation.z = sin(t * PI) * (-.72 + .387 * sin(21 * t))
    } else {
      const feed = smoothstep(t, .09, .498) - smoothstep(t, .666, .963)
      const travel = kind === 'sorter' ? .129 : .193
      const extension = kind === 'sorter' ? .123 : .066
      part('Input').position.y = rest.Input.y - .126 * feed
      part('Input').position.z = rest.Input.z + .016 * feed
      part('Paper').position.z = rest.Paper.z - travel * smoothstep(t, 0, .185)
        + (travel + extension) * smoothstep(t, .238, .769) - extension * smoothstep(t, .884, 1)
      if (kind === 'sorter') {
        part('Lever').rotation.x = .994 * feed
        part('Wheel').rotation.x = -spin
      } else part('Roller').rotation.x = spin
    }
  }
}

// Keep a reference to the original lit materials. The inspection passes can
// swap in their own materials at any point without losing the paused pose.
function mechanism(kind, root) {
  const nodes = new Map()
  const rest = {}
  root.traverse(node => {
    if (!node.isMesh) return
    nodes.set(node.name, node)
    rest[node.name] = node.position.clone()
  })
  const part = key => nodes.get(key)
  if (kind === 'balloons') return balloons(root)
  if (['nas','sorter','plotter','printer'].includes(kind)) return workshop(kind, part, rest)
  const lens = part('GlassLens')?.material
  const screen = part('Screen')?.material
  const glow = part(kind)?.material ?? root.children[0]?.material
  return (t, f) => {
    switch (kind) {
      case 'door': case 'gate':
        for (let i = 0; i < 3; i++) {
          const x = (i + .5) * (.698 / 3) * (1 - f) + .827 * f
          part('Left' + i).position.x = -x
          part('Right' + i).position.x = x
        }
        break
      case 'office_elevator':
        part('Left').position.x = -.375 - .745 * f
        part('Right').position.x = .375 + .745 * f
        part('First').visible = Math.floor(t / 4) % 2 === 0
        part('Second').visible = !part('First').visible
        break
      case 'office_teleport': part('Leaf').rotation.y = 1.68 * f; break
      case 'case': part('Lid').rotation.x = -1.41 * f; break
      case 'fan': part('Rotor').rotation.z = 10.6 * t; break
      case 'disc': part('Record').rotation.y = -3.49 * t; break
      case 'moon_dish': part('moon_dish_Receiver').rotation.y = 1.66 * sin(t * .68); break
      case 'moon_habitat': case 'rocket': part(kind + '_Hatch').rotation.y = -1.96 * f; break
      case 'moon_rover':
        for (const wheel of root.children) {
          if (!wheel.name.startsWith('rover_')) continue
          wheel.rotation.order = 'YXZ'
          wheel.rotation.y = .27 * sin(t) * wheel.position.z
          wheel.rotation.x = t / .402
        }
        break
      case 'keypad':
        for (const key of root.children) {
          if (key.name !== 'Switch') continue
          const beat = (t * 4 - key.userData.cell + 13.5) % 9 - 4.5
          const z = (Math.floor(key.userData.cell / 3) - 1) * .104 + .009
          key.position.y = .082 + (.041 - .012 * smoothstep(1 - Math.abs(beat), 0, 1)) * cos(.15) - z * sin(.15)
        }
        break
      case 'terminal':
        part('Lid').rotation.x = .51 + .55 * f
        part('Cursor').position.x = .098 + .013 * (Math.floor(t * 4) % 5)
        break
      case 'folder':
        part('Sheet').position.set(.005 + .019 * f, .028 + .077 * f, .017)
        part('Sheet').rotation.z = -.041 - .058 * f
        break
      case 'review': case 'control':
        part(kind === 'review' ? 'Review' : 'Approve').position.z = .078 - .053 * smoothstep(f, .66, .98)
        if (kind === 'control') part('Decline').position.z = .078 - .053 * smoothstep(1 - f, .66, .98)
        break
      case 'bottle':
        part('Cork').position.set(.11 * f, .266 + .13 * Math.sqrt(f), 0)
        part('Cork').rotation.z = -.73 * f
        break
      case 'fairy':
        part('BloomFace').rotation.z = .19 * sin(4 * t)
        for (const arm of root.children) if (arm.name === 'Sleeve') arm.rotation.z = Math.sign(arm.position.x) * (.45 + f)
        break
      case 'lantern':
        lens.emissive.setHex('1010100011101110111000101010000000'[Math.floor(t / .17) % 34] === '1' ? 0xffe168 : 0x000000)
        break
      case 'smoke':
        for (const puff of root.children) {
          const age = (t * .38 + puff.userData.puff / 6) % 1
          puff.position.set(.86 * age * age, age * 1.72, .08 * sin(8 * age))
          puff.scale.setScalar((.31 + .39 * age) * sin(PI * age))
        }
        break
      case 'cloud':
        part('cloud').position.y = .23 * sin(t)
        part('cloud').rotation.y = .17 * sin(.69 * t)
        break
      case 'conduit': glow.emissive.setRGB(.13 * f, .58 * f, f); break
      case 'tv': case 'computer': screen.color.setScalar(.82 + .18 * cos(4.7 * t)); break
    }
  }
}

export function animate(item, root) {
  if (!item.motion) return () => {}
  const sample = mechanism(item.kind, root)
  const deformation = articulation(item, root)
  return seconds => {
    const amount = .5 - .5 * cos(seconds * PI / 2)
    sample(seconds, amount)
    for (const update of deformation) update(seconds, amount)
    root.updateMatrixWorld(true)
  }
}
