import { siteOrigin } from '../lib/site'
import { llmsIndex } from '../lib/markdown'

export const GET = () => new Response(llmsIndex(siteOrigin() ?? '', import.meta.env.BASE_URL), {
  headers: { 'Content-Type': 'text/plain; charset=utf-8' },
})
