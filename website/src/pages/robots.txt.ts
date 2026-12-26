import { siteOrigin, url } from '../lib/site'

export function GET() {
  const origin = siteOrigin()
  const robots = 'User-agent: *\nAllow: /\n'
  return new Response(origin ? robots + 'Sitemap: ' + new URL(url('sitemap.xml'), origin).href + '\n' : robots, {
    headers: { 'Content-Type': 'text/plain; charset=utf-8' },
  })
}
