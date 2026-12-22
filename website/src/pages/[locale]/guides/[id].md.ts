import type { APIRoute } from 'astro'
import { guideIds, type GuideId } from '../../../lib/guides'
import { guideMarkdown } from '../../../lib/markdown'
import { locales, type Locale } from '../../../lib/site'

export const getStaticPaths = () => locales.filter(locale => locale !== 'en')
  .flatMap(locale => guideIds.map(id => ({ params: { locale, id } })))
export const GET: APIRoute = ({ params }) => new Response(guideMarkdown(params.id as GuideId, params.locale as Locale), {
  headers: { 'Content-Type': 'text/markdown; charset=utf-8' },
})
