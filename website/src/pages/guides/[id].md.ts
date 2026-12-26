import type { APIRoute } from 'astro'
import { guideIds, type GuideId } from '../../lib/guides'
import { guideMarkdown } from '../../lib/markdown'

export const getStaticPaths = () => guideIds.map(id => ({ params: { id } }))
export const GET: APIRoute = ({ params }) => new Response(guideMarkdown(params.id as GuideId), {
  headers: { 'Content-Type': 'text/markdown; charset=utf-8' },
})
