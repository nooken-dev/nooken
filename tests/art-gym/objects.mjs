import { AnimationMixer, LoopRepeat } from 'three'
import { setupMessenger } from './residents-hermes.mjs'
import { assemble } from './object-assembly.mjs'
import { paint } from './object-paint.mjs'
import { decorate } from './object-art.mjs'
import { animate } from './object-motion.mjs'
import { finishes, shaderClock } from './object-finishes.mjs'
export { objects } from './object-catalog.mjs'

function robot(gltf) {
  const root = gltf.scene
  const idle = gltf.animations.find(clip => clip.name === 'idle')
  const mixer = new AnimationMixer(root)
  mixer.clipAction(idle).setLoop(LoopRepeat, Infinity).play()
  return {
    root,
    sample(seconds) {
      mixer.setTime(seconds % idle.duration)
      root.updateMatrixWorld(true)
    },
    dispose() {
      mixer.stopAllAction()
      mixer.uncacheRoot(root)
    }
  }
}

export async function loadObject(item, style, io) {
  if (item.kind === 'kitt_portal') {
    const { loadCourier } = await import('./actors.mjs')
    return loadCourier(io)
  }
  style = ((Math.trunc(style || 0) % item.styles) + item.styles) % item.styles
  const gltf = await io.model(item.path)
  if (item.kind === 'harbor-robot') return robot(gltf)
  const root = await assemble(item, style, gltf.scene, io)
  if (item.kind === 'messenger') {
    root.getObjectByName('Slate').removeFromParent()
    const face = setupMessenger(root)
    face.apply({ closed: [0, 0], gaze: [0, 0], arch: 0, brows: [0, 0], laugh: 0, ooh: 0 })
  } else if (item.kind !== 'harbor-notes') {
    paint(item, style, root, io.data.objects)
    await finishes(item, style, root, io)
    await decorate(item, style, root, io)
  }
  const pose = animate(item, root)
  const time = shaderClock(root)
  const sample = seconds => {
    pose(seconds)
    time(seconds)
  }
  sample(0)
  return { root, sample }
}
