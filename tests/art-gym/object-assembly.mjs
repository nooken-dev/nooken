import { Box3, Group, Sphere, Vector3 } from 'three'

// Workshop coordinates in library GLBs are an artist's exploded view. Mount
// only the named meshes and use the same local hinge origins as the kits.
function library(scene, root) {
  return (name, at = [0, 0, 0], parent = root) => {
    const source = scene.getObjectByName(name)
    if (!source?.isMesh) throw Error('Missing Blender assembly ' + name)
    const part = source.clone(false)
    part.position.set(...at)
    part.rotation.set(0, 0, 0)
    part.scale.setScalar(1)
    parent.add(part)
    return part
  }
}

function lunar(kind, put) {
  if (kind === 'helmet') {
    put('helmet_shell')
    put('helmet_visor')
  } else if (kind.startsWith('moon_') || kind === 'relay_pad' || kind === 'rocket') {
    put(kind + '_Craft')
    if (kind === 'moon_habitat') put('moon_habitat_Hatch', [-.62, 1.22, 2.10])
    if (kind === 'rocket') put('rocket_Hatch', [-.50, 1.84, 1.08])
    if (kind === 'moon_greenhouse') put('moon_greenhouse_Glass')
    if (kind === 'moon_dish') put('moon_dish_Receiver')
    if (kind === 'moon_rover') {
      for (const z of [-1, 0, 1]) {
        put('rover_left', [-.9, .354, z])
        put('rover_right', [.9, .354, z])
      }
    }
  } else {
    put(kind)
    if (kind === 'cabin_window') put('cabin_lens', [0, 1.64, .181]).rotation.x = Math.PI / 2
  }
}

async function office(kind, put, root, io) {
  if (kind === 'office_teleport') {
    put('Frame')
    put('Leaf', [-.65, 0, 0])
    return
  }
  if (kind.startsWith('curtain') || kind.startsWith('window')) {
    const width = kind.match(/\d+/)[0]
    if (kind.startsWith('window')) {
      put(kind)
      put('glass' + width)
      const curtains = await io.model('game/plugins/host/location/waterfront/meshes/curtains.glb')
      put = library(curtains.scene, root)
    }
    for (const side of [-1, 1]) {
      const cloth = put('Curtain' + width, [side * width / 2, 0, -.004 * side])
      cloth.scale.x = -side
    }
    return
  }
  put(kind)
  if (kind === 'office_elevator') {
    put('Left', [-.375, 0, 0])
    put('Right', [.375, 0, 0])
    put('First')
    put('Second')
  }
  if (kind === 'office_divider') put('Glass')
  if (kind === 'deck') put('FloorFinish')
}

function tools(kind, put) {
  if (kind === 'lens') {
    put('Lens')
    put('Glass')
  } else if (kind === 'folder') {
    put('Folder')
    put('Sheet', [.005, .028, .017])
  } else if (kind === 'terminal') {
    put('Terminal')
    const lid = put('Lid', [0, .015, .091])
    put('Cursor', [.098, .059, -.033], lid)
  } else {
    for (const side of kind === 'review' ? [0] : [-1, 1]) {
      const base = put('ButtonBase', [side * .317, 0, 0])
      const key = put(['Approve', 'Review', 'Decline'][side + 1], [0, 0, .078], base)
      put('KeyFace', [0, 0, .092], key)
    }
  }
}

const accessories = {
  lantern: ['RubberGrip', 'LampCase', 'LanternTrim', 'GlassLens'],
  harness: ['Webbing', 'Buckle', 'HarnessPack'],
  cinder: ['Cinder'], sweat_drop: ['SweatDrop'], glass_tap: ['GlassTap'],
  umbrella: ['Shaft', 'Grip'], fairy: ['Bell', 'Leaves', 'Wings'],
  bottle: ['SeaGlass', 'SeaGlassTrim', 'SeaGlassGold', 'SeaGlassEnamel'],
  balloons: ['TetherClip']
}
function attention(kind, put, root) {
  for (const name of accessories[kind]) put(name)
  if (kind === 'bottle') {
    const cork = put('Cork', [0, .266, 0])
    put('CorkBand', undefined, cork)
    put('Seal', undefined, cork)
  } else if (kind === 'umbrella') {
    put('Canopy', [0, 1.24, 0])
    put('Ribs', [0, 1.24, 0])
  } else if (kind === 'balloons') {
    for (const side of [-1, 0, 1]) {
      const balloon = put('HeliumEnvelope')
      balloon.userData.side = side
      put('TwistTie', undefined, balloon)
      put('TwistedCord').userData.side = side
    }
  } else if (kind === 'fairy') {
    const face = put('BloomFace', [0, .045, 0])
    for (const key of ['BloomRuff', 'Blush', 'Filaments', 'Pollen']) put(key, undefined, face)
    put('BloomMouth', [0, -.034, .129], face)
    for (const side of [-1, 1]) {
      const eye = put('BloomEye', [side * .052, .009, .125], face)
      put('Catchlight', undefined, eye)
      const arm = put('Sleeve', [side * .074, -.078, .057], root)
      put('Mitten', undefined, arm)
      put('Slipper', [side * .042, -.20, .006])
    }
  }
}

async function pattern(item, style, root, scene, io) {
  const panelOnly = item.path.endsWith('/panels.glb')
  if (!panelOnly) {
    root.add(scene)
    scene = (await io.model('game/features/patterns/panels.glb')).scene
  }
  const fabric = library(scene, root)(item.kind)
  fabric.userData.print = ({ crest_rug: 1, garden_flag: 0, studio_sign: 3 }[item.kind]
    + (panelOnly ? style : 0)) % 10
  if (item.kind === 'garden_flag') fabric.position.set(0, 1.383, .024)
  if (item.kind === 'studio_sign') {
    fabric.position.set(0, .876, .067)
    fabric.rotation.x = -.116
    fabric.translateZ(.061)
  }
  if (item.kind === 'crest_rug') fabric.position.y = .039
}

export async function assemble(item, style, scene, io) {
  const { kind, group, path } = item
  const root = new Group()
  root.name = item.label
  const put = library(scene, root)
  if (group === 'Moon') lunar(kind, put)
  else if (group.startsWith('Office') && kind !== 'waterfront') await office(kind, put, root, io)
  else if (group === 'Patterns') await pattern(item, style, root, scene, io)
  else if (path.endsWith('/agent_wardrobe.glb')) put(item.label)
  else if (group === 'Field kit') tools(kind, put)
  else if (group === 'Attention') attention(kind, put, root)
  else if (path.endsWith('/gust.glb')) put(kind === 'throat' ? 'Throat' : 'Leaf')
  else if (kind === 'keypad') {
    put('Craft')
    for (let n = 0; n < 9; n++) {
      const button = put('Switch')
      button.rotation.x = .15
      button.position.set((n % 3 - 1) * .116, .041, (Math.floor(n / 3) - 1) * .104 + .009)
      button.position.applyEuler(button.rotation).y += .082
      button.userData.cell = n
    }
  } else if (kind === 'smoke') {
    for (let i = 0; i < 6; i++) put('Craft').userData.puff = i
  } else {
    root.add(scene)
    if (kind === 'new_year_stars') {
      // The rest mesh stores all sparks inside the launcher. Reserve room for
      // each full volley even when the viewer is framed on its first sample.
      const geometry = scene.getObjectByProperty('isMesh', true).geometry
      geometry.boundingBox = new Box3(new Vector3(-2.1, 0, -1.36), new Vector3(2.1, 5.81, 1.36))
      geometry.boundingSphere = geometry.boundingBox.getBoundingSphere(new Sphere())
    }
    if (kind === 'snow_globe') {
      const glass = await io.model('plugins/plugins/christmas/godot/meshes/snow_globe_glass.glb')
      glass.scene.position.y = .308
      root.add(glass.scene)
    }
    if (kind === 'parcel') scene.scale.set(.46, .36, .32)
    if (kind === 'foundation') scene.scale.set(3.85, .38, 3.28)
    if (kind === 'enamel') {
      const link = (await io.model('game/features/objects/meshes/link.glb')).scene
      root.add(link)
      scene.name = 'Glaze'
      scene.position.y = .313
      scene.rotation.z = -.321
    }
  }
  return root
}
