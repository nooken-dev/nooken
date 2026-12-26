import type { APIRoute } from 'astro'
import { pageRoutes } from '../lib/page-routes'
import { href, siteOrigin } from '../lib/site'

export function getStaticPaths() {
  const origin = siteOrigin()
  return origin ? [{ params: { name: 'sitemap' }, props: { origin } }] : []
}

export const GET: APIRoute = ({ props }) => {
  const pages = pageRoutes().map(({ locale, route }) => '<url><loc>' +
    new URL(href(locale, route), props.origin).href.replaceAll('&', '&amp;') + '</loc></url>')
  return new Response('<?xml version="1.0" encoding="UTF-8"?>\n' +
    '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n' + pages.join('\n') + '\n</urlset>', {
    headers: { 'Content-Type': 'application/xml; charset=utf-8' },
  })
}
