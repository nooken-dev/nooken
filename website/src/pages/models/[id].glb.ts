import type { APIContext, APIRoute } from 'astro'
import { resolve } from 'node:path'
import { NodeIO } from '@gltf-transform/core'
import { EXTMeshoptCompression, KHRMeshQuantization } from '@gltf-transform/extensions'
import { dedup, prune, quantize, reorder } from '@gltf-transform/functions'
import { MeshoptEncoder } from 'meshoptimizer'

// The island on the home page is built from the game's own models, read straight
// from the repository so the site always shows what the game ships, then compressed
// with meshopt (about seven times smaller). The browser decodes them in island/scene.ts.
export const models = {
  house: 'game/world/scenery/house.glb',
  shop: 'game/world/scenery/shop.glb',
  pier: 'game/world/scenery/pier.glb',
  headland: 'game/world/scenery/headland.glb',
  islet: 'game/world/scenery/islet.glb',
  pear_tree: 'game/world/scenery/pear_tree.glb',
  fir: 'game/world/scenery/fir.glb',
  bush: 'game/world/scenery/bush.glb',
  flowers: 'game/world/scenery/flowers.glb',
  lamp: 'game/world/scenery/lamp.glb',
  mailbox: 'game/world/scenery/mailbox.glb',
  sloop: 'game/world/scenery/sloop.glb',
  dinghy: 'game/world/scenery/dinghy.glb',
  cloud: 'game/world/scenery/cloud.glb',
  gull: 'game/world/scenery/gull.glb',
  cherry_tree: 'game/features/garden/cherry_tree.glb',
  parasol: 'game/features/garden/parasol.glb',
  windmill: 'game/features/garden/windmill.glb',
  desk: 'game/features/objects/meshes/desk.glb',
  computer: 'game/features/objects/meshes/computer.glb',
  chair: 'game/features/objects/meshes/chair.glb',
  lamp_desk: 'game/features/objects/meshes/lamp_desk.glb',
  radio: 'game/features/objects/meshes/radio.glb',
  plant: 'game/features/objects/meshes/plant.glb',
  rug: 'game/features/objects/meshes/rug.glb',
  player: 'game/world/people/player.glb',
  otter: 'game/world/people/otter.glb',
  puffin: 'game/world/people/puffin.glb',
} as const

export const getStaticPaths = () => Object.keys(models).map(id => ({ params: { id } }))

const packed = new Map<string, Promise<Uint8Array>>()
async function pack(path: string) {
  await MeshoptEncoder.ready
  const io = new NodeIO()
    .registerExtensions([EXTMeshoptCompression, KHRMeshQuantization])
    .registerDependencies({ 'meshopt.encoder': MeshoptEncoder })
  const doc = await io.read(resolve('..', path))
  // Texture coordinates carry paint ids (see island/scene.ts), not texture positions,
  // so they are kept and left at full precision.
  await doc.transform(dedup(), prune({ keepAttributes: true }), reorder({ encoder: MeshoptEncoder }), quantize({ pattern: /^(?!TEXCOORD)/ }))
  doc.createExtension(EXTMeshoptCompression).setRequired(true)
    .setEncoderOptions({ method: EXTMeshoptCompression.EncoderMethod.QUANTIZE })
  return io.writeBinary(doc)
}

export const GET = (async ({ params }: Pick<APIContext, 'params'>) => {
  const path = models[params.id as keyof typeof models]
  if (!path) return new Response(null, { status: 404 })
  if (!packed.has(path)) packed.set(path, pack(path))
  return new Response(new Uint8Array(await packed.get(path)!), {
    headers: { 'Content-Type': 'model/gltf-binary' },
  })
}) satisfies APIRoute
