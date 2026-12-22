import type { APIContext, APIRoute } from 'astro'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'

const images = new Map(['printer-camera', 'printer-portrait'].map(id =>
  [id, resolve('../docs/ui-preview/assets', `${id}.webp`)] as const,
))

export const getStaticPaths = () => Array.from(images.keys(), id => ({ params: { id } }))

export const GET = (({ params }: Pick<APIContext, 'params'>) => {
  const image = images.get(params.id ?? '')
  if (!image) return new Response(null, { status: 404 })
  return new Response(new Uint8Array(readFileSync(image)), {
    headers: { 'Content-Type': 'image/webp' },
  })
}) satisfies APIRoute
