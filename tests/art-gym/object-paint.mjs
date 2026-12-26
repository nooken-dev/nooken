import {
  Color, DataTexture, DoubleSide, Float32BufferAttribute, LinearMipmapLinearFilter,
  MathUtils, MeshStandardMaterial, NearestFilter, SRGBColorSpace
} from 'three'

const cabinetry = [0, 1, 1, 1, 2, 2, 3, 3, 5, 6, 7, 13, 11, 4, 10, 12, 0, 0, 0, 0, 0, 5, 9, 11, 12, 0, 0]
const archive = [0, 1, 1, 1, 2, 2, 3, 3, 5, 6, 7, 13, 0, 4, 10, 0, 0, 0, 0, 0, 0, 0, 0, 1, 5, 13, 5]
const gardenDye = { 4: 0, 6: 1, 16: 0, 5: 5, 14: 2, 26: 3, 27: 3, 28: 4, 31: 3 }
const regionDye = { 4: 0, 5: 1, 6: 2, 13: 4, 14: 3, 16: 2 }
const gardenLeaves = [[1,1,1], [.84,.96,1.16], [1.18,1.05,.87], [.81,.93,.94], [.96,.89,1.24], [1.29,1.04,.77]]
const islandLeaves = [[1,1,1], [.87,.97,1.22], [1.16,1.02,.84], [.83,.96,.91], [1.04,.94,1.16], [1.21,1.02,.78]]
const watches = ['17b49f','ff7957','9580e7','435974']
const wildlife = {
  ant: ['ac4232','783649','e4612e'], cricket: ['16aa75','1e9096','a56533'],
  hoverfly: ['ffb321','37d3c1','ff7840'], ladybird: ['ed2735','ff8e12','ee3869']
}
const dyes = {
  TetherClip: 'ffda68', TwistedCord: 'fffdf4', TwistTie: 'fffdf4',
  RubberGrip: '392e37', LampCase: '126456', LanternTrim: 'ffda68', GlassLens: 'ffe595',
  Webbing: '392e37', Buckle: 'ffda68', HarnessPack: '126456',
  Cinder: 'ff4014', SweatDrop: '55dcff', GlassTap: 'daf8ff',
  Shaft: '392e37', Ribs: '392e37', Grip: 'ff9034',
  Wings: 'a5f1ef', Leaves: '9fe65b', Bell: '208660', Sleeve: '208660', Mitten: 'ffda70',
  Filaments: '208660', Pollen: 'ffae26', BloomFace: 'ffda70', BloomEye: '103654',
  BloomRuff: 'fff9d4', Catchlight: 'fff9d4', Blush: 'ff7385', BloomMouth: '103654', Slipper: 'ffae26',
  SeaGlass: '28c9c7', SeaGlassGold: 'ffae26', SeaGlassEnamel: '103654', SeaGlassTrim: '28c9c7',
  Seal: 'ffda70', Cork: 'bf6639', CorkBand: 'ffae26'
}
const tints = {
  basalt: 'a8aabe', ember: 'ffb32e', dust_clump: 'ddd8df', visor_fit: '8cdde4',
  exhaust: 'f3ebc0', conduit: '9afaff', firmament: '17203a', tread: '706c84', cabin_lens: '17203a',
  tide: '64bcce', spring: '9ddce6', meadow: '8fc461', waterline: 'cafaff'
}
const glass = { Glass: .19, SeaGlass: .32, Wings: .73, helmet_visor: .23, moon_greenhouse_Glass: .23,
  snow_globe_glass: .23, glass4: .27, glass6: .27, glass12: .27 }
const rgb = hex => new Color('#' + hex)
const white = new Color(1, 1, 1)
const skyline = [
  'd1d5d5','f5cfa7','447583','da7954','dcf0e8','faac70','6696bf','70c1b1',
  'cbd2d3','51636c','546f7c','679944','fb6236','fa5438','6eb6c7','91adb7',
  '397cb6','a36d54','ffd391','679873','2d998d','eb6730','feebbb'
].map(rgb)

function officePaint(dyes, style) {
  const base = dyes.slice(0, 15).concat('abc4cb','70ebcf','ffdf83','298763','85c465','7bc3da')
  const trim = rgb(['537b71','986354','687a92','846d90','5e8193','9a724e'][style])
  return base.map((hex, i) => {
    const c = rgb(hex)
    const luminance = c.r * .2126 + c.g * .7152 + c.b * .0722
    c.multiplyScalar(2.94 - 1.94 * MathUtils.smoothstep(luminance, .019, .233))
    if (i === 6 || i === 10) c.lerp(trim.clone().multiplyScalar(i === 6 ? 1 : .72),
      .82 * (1 - MathUtils.smoothstep(luminance, .035, .15)))
    return c
  })
}

function palette(item, style, data) {
  const { kind, group, path } = item
  if (group === 'Moon') return data.moon[style].map(rgb)
  if (group.startsWith('Office')) return officePaint(data.furniture[style], style)
  if (group === 'Garden') return data.garden[style].map(rgb)
  if (group === 'Christmas') return data.christmas[style].map(rgb)
  if (kind === 'wall_cinema') return data.cinema[style].map(rgb)
  if (kind === 'sanderling') return data.feathers[style].map(rgb)
  if (kind === 'fritillary') return data.wings[style].map(rgb)
  if (wildlife[kind]) return [rgb(wildlife[kind][style])]
  if (path.endsWith('/agent_wardrobe.glb')) return data.wardrobe[style].map(rgb)
  if (path.includes('/scenery/') || group === 'Regions') return data.scenery[style].map(rgb)
  return data.furniture[style % 6].map(rgb)
}

// Four texels per square keep authored stitch boundaries intact in the mip chain.
function printMap(design, flag, trim) {
  const size = flag ? 104 : 96
  const pixels = new Uint8Array(size * size * 4)
  const colors = design.colors.match(/.{6}/g).map(hex => parseInt(hex, 16))
  for (let i = 0; i < size * size; i++) {
    const x = i % size
    const y = Math.floor(i / size)
    const edge = Math.min(x, y, size - x - 1, size - y - 1)
    const stitch = (Math.floor(y / 4) - Number(flag)) * 24 + Math.floor(x / 4) - Number(flag)
    const color = flag && edge < 4 ? (edge === 1 && (x + y) % 4 ? 0xffe4bf : parseInt(trim, 16))
      : colors[parseInt(design.pixels[stitch], 16)]
    pixels.set([color >> 16, color >> 8, color, 255], i * 4)
  }
  const map = new DataTexture(pixels, size, size)
  map.colorSpace = SRGBColorSpace
  map.magFilter = NearestFilter
  map.minFilter = LinearMipmapLinearFilter
  map.generateMipmaps = true
  map.needsUpdate = true
  return map
}

// Preserve both UV sets. Tags, hinged sections, baked AO and dye cells have
// different meanings in each family. COLOR_0 is already in linear space.
export function paint(item, style, root, data) {
  const { path, kind, group } = item
  const row = palette(item, style, data)
  const interior = group === 'Interiors' || group === 'Patterns' || kind === 'cabinet'
  const garden = group === 'Garden'
  const scenery = path.includes('/scenery/') || group === 'Regions'
  const equipment = path.endsWith('/agent_wardrobe.glb')
  const glaze = path.includes('/features/') || path.includes('/world/props/') || kind === 'debug_console'
    || path.endsWith('/lunar.glb') || group.startsWith('Office') && kind !== 'waterfront'
  const leaves = new Color(...(garden ? gardenLeaves : islandLeaves)[style % 6])
  const used = new WeakMap()
  root.traverse(mesh => {
    if (!mesh.isMesh) return
    const { name, geometry, userData } = mesh
    const { color, position, uv, uv1 } = geometry.attributes
    const fabric = userData.print != null
    const curtain = name.startsWith('Curtain')
    const diffuse = new Color(1, 1, 1)
    const opacity = glass[name] ?? (kind === 'smoke' ? .32 : 1)
    const props = { vertexColors: true, roughness: .71, metalness: .02 }
    if (opacity < 1) {
      Object.assign(props, { transparent: true, opacity, depthWrite: false, roughness: .2 })
      if (!dyes[name]) diffuse.set('#acf0fa')
    }
    if (fabric || curtain || group === 'Effects' || group === 'Coast' || kind.endsWith('_foam')
      || ['leaf','waterline','firmament','tread','Wings','Canopy','Christmas'].includes(name)) props.side = DoubleSide
    if (fabric) {
      props.map = printMap(data.motifs[userData.print], kind === 'garden_flag', data.furniture[style % 6][5])
      props.roughness = .91
    }
    if (group === 'Attention' && dyes[name]) diffuse.set('#' + dyes[name])
    if (name === 'HeliumEnvelope') diffuse.set(['#55dcff','#ffda68','#ef769c'][userData.side + 1])
    if (name === 'KeyFace') diffuse.set({ Approve: '#23ad79', Review: '#ffc251', Decline: '#e44863' }[mesh.parent.name])
    if (kind === 'pendant' && name === 'Network') diffuse.set(style ? '#ff904b' : '#d1fff6')
    if (kind === 'leaf') diffuse.set(style ? '#ffb146' : '#bbff75')
    if (kind === 'smoke') diffuse.set('#ccd6e0')
    if (kind === 'messenger' && name.startsWith('Eye')) diffuse.set('#342640')
    if (kind.endsWith('_foam')) diffuse.set('#c6f5ff')
    if (tints[kind] || name === 'cabin_lens') diffuse.set('#' + (tints[kind] || tints[name]))
    if (name === 'FloorFinish') diffuse.set(style ? '#c89e77' : '#d4b397')
    if (kind === 'throat' || kind === 'firmament' || kind === 'conduit') props.side = DoubleSide
    mesh.material = new MeshStandardMaterial({ ...props, color: diffuse })
    mesh.material.name = item.label + ' · ' + name
    if (used.has(geometry)) return
    used.set(geometry, true)

    const out = new Float32BufferAttribute(new Float32Array(position.count * 3), 3)
    const grid = kind === 'waterfront' ? new Float32BufferAttribute(new Float32Array(position.count * 2), 2) : null
    const c = new Color()
    for (let i = 0; i < position.count; i++) {
      if (color) c.fromBufferAttribute(color, i)
      else c.copy(white)
      const u = uv?.getX(i) ?? 0
      const tag = Math.round(u * 32)
      if (grid) {
        grid.setXY(i, c.r * Math.round(c.b * 255), c.g * Math.round(color.getW(i) * 255))
        c.copy(skyline[Math.floor(u)] ?? white)
      } else if (fabric) {
        c.lerp(white, color.getW(i))
      } else if (curtain) {
        c.set('#49c1b9').multiplyScalar(.51 + color.getX(i) * .58)
      } else if (equipment) {
        const slot = Math.floor(uv1.getX(i) * 64)
        c.copy(row[slot === 21 ? 3 : slot] ?? white).multiplyScalar(uv1.getY(i) * 1.5)
      } else if (kind === 'visor' || kind === 'wristwatch') {
        const slot = Math.round(uv1.getX(i))
        const tint = kind === 'wristwatch' ? [watches[style],watches[style],'fbf5dc','ffb84e','153442','162c38']
          : ['182a45','1c2f3b','fff3dd','268b82','55dedb','edf1dc']
        c.set('#' + tint[slot]).multiplyScalar(uv1.getY(i))
        if (kind === 'wristwatch' && slot === 1) c.lerp(white, .30)
      } else if (kind === 'wall_cinema') {
        c.multiply(row[tag] ?? white)
      } else if (interior) {
        const dye = row[(kind === 'cabinet' ? archive : cabinetry)[tag]] ?? white
        if (tag > 0 && tag < 8) {
          c.r *= Math.pow(Math.max(.002, dye.r), .764)
          c.g *= Math.pow(Math.max(.002, dye.g), .764)
          c.b *= Math.pow(Math.max(.002, dye.b), .764)
        } else c.multiply(dye)
      } else if (garden || scenery) {
        const slot = (garden ? gardenDye : regionDye)[tag]
        if (slot != null) c.multiply(row[slot])
        if (tag === 12 || tag === 15) c.multiply(leaves)
        if (garden && tag === 23) c.set('#43bcb3')
        if (garden && tag === 24) c.set('#9bdad7')
        if (garden && tag === 30) c.lerp(row[0], .52)
      } else if (group === 'Christmas' && name !== 'snow_globe_glass') {
        if (tag === 1 || tag === 2) c.multiply(row[tag - 1])
      } else if (kind === 'sanderling' && tag >= 1 && tag <= 3) c.multiply(row[tag - 1])
      else if (kind === 'fritillary' && (tag === 8 || tag === 9)) c.multiply(row[tag - 8])
      else if (wildlife[kind] && tag === 1) c.multiply(row[0])
      else if (name === 'Canopy') c.set(Math.floor(u) % 2 ? '#ff9034' : '#ffda68')
      else if (kind === 'throat') c.setHSL(.46 + .17 * (1 - c.r), .83, .38 + .38 * c.g)
      else if (glaze && opacity === 1 && name !== 'FloorFinish') c.multiply(row[Math.min(20, Math.max(0, Math.floor(u)))])
      out.setXYZ(i, c.r, c.g, c.b)
    }
    geometry.setAttribute('color', out)
    if (grid) geometry.setAttribute('gymMask', grid)
  })
}
