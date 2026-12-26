import {
  CanvasTexture, Mesh, MeshBasicMaterial, PlaneGeometry, SRGBColorSpace
} from 'three'

// These are the same image apertures as the screen and conference furniture
// kits. No working desktop, installed plugin or user photograph is needed.
const displays = {
  tv: [-.151,.797,.333,1.384,.7785,'beacon'],
  computer: [-.127,.574,.080,.675,.421875,'beacon'],
  printer: [.234,.744,.437,.157,.097,'regatta'],
  frame: [0,.459,.123,.689,.540,'regatta'],
  wall_frame: [0,.520,.040,1.13,.850,'stillwater'],
  photo: [0,.316,.038,.405,.357,'launch-island'],
  hub: [-.124,.222,.249,.392,.2205,'harvest'],
  meeting_tv: [0,1.352,.106,2.208,1.242,'cove'],
  handout: [.007,.025,0,.304,.228,'regatta'],
  wall_cinema: [0,.574,.040,1.568,.882],
  plotter: [.204,.351,.170,.235,.1322,'harvest'],
  sorter: [.184,.37,.1345,.267,.129,'stillwater'],
  nas: [.128,.476,.318,.274,.113,'cove']
}
const cinema = ['cove', 'regatta', 'beacon', 'blossom', 'stillwater', 'harvest']

function surface(parent, name, map, x, y, z, width, height) {
  const plane = new Mesh(new PlaneGeometry(width, height), new MeshBasicMaterial({ map, toneMapped: false }))
  plane.name = name
  plane.position.set(x, y, z)
  parent.add(plane)
  return plane
}

function artwork(draw) {
  const canvas = document.createElement('canvas')
  canvas.width = canvas.height = 512
  const ctx = canvas.getContext('2d')
  ctx.textAlign = 'center'
  ctx.textBaseline = 'middle'
  draw(ctx)
  const map = new CanvasTexture(canvas)
  map.colorSpace = SRGBColorSpace
  return map
}

function calendar(ctx) {
  const today = new Date()
  const title = today.toLocaleString('en', { month: 'long', year: 'numeric' }).toUpperCase()
  const weekday = today.toLocaleString('en', { weekday: 'long' }).toUpperCase()
  ctx.font = '800 41px Nunito, sans-serif'
  ctx.fillStyle = '#863e27'
  ctx.fillText(title, 256, 70, 465)
  ctx.font = '900 224px Nunito, sans-serif'
  ctx.fillStyle = '#ce4434'
  ctx.fillText(String(today.getDate()).padStart(2, '0'), 256, 260)
  ctx.font = '800 41px Nunito, sans-serif'
  ctx.fillStyle = '#2e6062'
  ctx.fillText(weekday, 256, 447)
}

function keySymbol(ctx, name) {
  ctx.lineWidth = 34
  ctx.lineJoin = ctx.lineCap = 'round'
  ctx.strokeStyle = name === 'Review' ? '#705336' : '#fff9e7'
  ctx.beginPath()
  if (name === 'Approve') {
    ctx.moveTo(102, 266)
    ctx.lineTo(212, 367)
    ctx.lineTo(410, 153)
  } else if (name === 'Decline') {
    ctx.moveTo(142, 142)
    ctx.lineTo(370, 370)
    ctx.moveTo(142, 370)
    ctx.lineTo(370, 142)
  } else {
    ctx.rect(143, 98, 226, 316)
    ctx.moveTo(210, 219)
    ctx.lineTo(304, 219)
    ctx.moveTo(210, 301)
    ctx.lineTo(304, 301)
  }
  ctx.stroke()
}

export async function decorate(item, style, root, io) {
  const { kind } = item
  if (displays[kind]) {
    const [x, y, z, w, h, image = cinema[style]] = displays[kind]
    const file = image === 'launch-island' ? 'game/assets/art/' : 'game/features/cinema/'
    const map = await io.image(file + image + '.png')
    map.flipY = true
    map.needsUpdate = true
    const plane = surface(root, 'Screen', map, x, y, z, w, h)
    if (kind === 'handout') plane.rotation.x = -Math.PI / 2
  }
  if (typeof document === 'undefined') return
  if (kind === 'calendar') {
    const paper = surface(root, 'Date', artwork(calendar), 0, .31, .047, .58, .52)
    paper.material.alphaTest = .5
  }
  if (kind === 'control' || kind === 'review') {
    for (const name of ['Approve', 'Review', 'Decline']) {
      const key = root.getObjectByName(name)
      if (!key) continue
      const glyph = surface(key, 'Symbol', artwork(c => keySymbol(c, name)), 0, 0, .096, .223, .223)
      glyph.material.alphaTest = .5
    }
  }
}
