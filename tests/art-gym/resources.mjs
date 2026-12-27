import { LoadingManager, Texture, SRGBColorSpace } from 'three'
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js'
import { inflateSync } from 'three/addons/libs/fflate.module.js'

const data = JSON.parse(document.getElementById('manifest').textContent)
const manager = new LoadingManager()
manager.setURLModifier(url => {
  if (/^(blob:|data:)/.test(url)) return url
  throw Error('The offline gym cannot load an external resource.')
})
const loader = new GLTFLoader(manager)

// Nothing is decoded until the matching subject is visible. Reopening a
// model must give the inspector its own materials, transforms and skin.
async function bytes(path) {
  const info = data.ids[path]
  if (!info) throw Error('Asset missing from this build · ' + path)
  const text = document.getElementById('art-' + info.id).textContent
  const packed = Uint8Array.fromBase64 ? Uint8Array.fromBase64(text) : decode(text)
  const decoded = inflateSync(packed, { out: new Uint8Array(info.length) })
  if (decoded.length !== info.length) throw Error('Incomplete data · ' + path)
  return decoded.buffer
}

function decode(text) {
  const raw = atob(text)
  const value = new Uint8Array(raw.length)
  for (let i = 0; i < raw.length; i++) value[i] = raw.charCodeAt(i)
  return value
}

async function image(path, srgb = true) {
  const src = URL.createObjectURL(new Blob([await bytes(path)], { type: path.endsWith('.jpg') ? 'image/jpeg' : 'image/png' }))
  try {
    const picture = new Image()
    picture.src = src
    await picture.decode()
    const texture = new Texture(picture)
    texture.flipY = false
    if (srgb) texture.colorSpace = SRGBColorSpace
    texture.needsUpdate = true
    return texture
  } finally {
    URL.revokeObjectURL(src)
  }
}

export const io = { data, bytes, image, model: async path => loader.parseAsync(await bytes(path), '') }

export function release(subject) {
  if (!subject) return
  const items = new Set()
  subject.root.traverse(node => {
    if (node.geometry) items.add(node.geometry)
    if (node.skeleton) items.add(node.skeleton)
    for (const mat of [node.material].flat()) {
      if (!mat) continue
      items.add(mat)
      for (const prop of Object.values(mat)) if (prop?.isTexture) items.add(prop)
    }
  })
  subject.root.removeFromParent()
  subject.dispose?.()
  for (const item of items) item.dispose()
}
