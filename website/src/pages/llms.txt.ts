import { llmsIndex } from '../lib/markdown'

export const GET = () => new Response(llmsIndex(import.meta.env.PUBLIC_SITE_URL ?? '', import.meta.env.BASE_URL), {
  headers: { 'Content-Type': 'text/plain; charset=utf-8' },
})
