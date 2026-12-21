import type { APIRoute } from 'astro'
import { archive, sampleIds, type Sample } from '../../lib/samples'

export const getStaticPaths = () => sampleIds.map(id => ({ params: { id } }))

export const GET: APIRoute = ({ params }) => new Response(new Uint8Array(archive(params.id as Sample)), {
  headers: { 'Content-Type': 'application/zip' },
})
