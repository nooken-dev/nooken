import { pluginIds } from './catalog'
import { guideIds } from './guides'
import { locales, pathFor } from './site'

const routes = [
  '', 'guides', 'marketplace', 'play', 'privacy', 'terms',
  ...guideIds.map(id => 'guides/' + id),
  ...pluginIds.map(id => 'marketplace/' + id),
]

export function pageRoutes() {
  return locales.flatMap(locale => routes.map(route => ({ locale, route, path: pathFor(locale, route) })))
}
