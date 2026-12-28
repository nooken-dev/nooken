// Bundle the same studio swatches and stitch charts used to paint the GLBs.
// Read only the expected literal columns, never evaluate scripts from a package.
import { readFileSync } from 'node:fs'
import { join } from 'node:path'

export function prepareObjects(root) {
  const read = path => readFileSync(join(root, path + '.gd'), 'utf8')
  const rows = (file, key, columns, count = 6) => {
    const source = read(file).split('const ' + key + ' ')[1]?.split(/\r?\n\]/)[0] ?? ''
    const swatches = source.match(/\b[a-f0-9]{6}\b/gi) ?? []
    if (swatches.length !== columns * count) throw Error('Expected ' + count + ' ' + key + ' palettes in ' + file)
    return Array.from({ length: count }, (_, i) => swatches.slice(i * columns, (i + 1) * columns))
  }

  const charts = read('game/features/patterns/motifs')
  const pigments = new Map([...charts.matchAll(/"(\w+)":\s*"([a-f0-9]{96})"/gi)].map(([, key, rgb]) => [key, rgb]))
  const motifs = [...charts.matchAll(/"palette":\s*PALETTES\["(\w+)"\],\s*"pixels":\s*\(([^)]+)\)/g)]
    .map(([, key, grid]) => ({ colors: pigments.get(key), pixels: grid.match(/[a-f0-9]{24}/gi).join('') }))
  if (motifs.length !== 10 || motifs.some(m => !m.colors || m.pixels.length !== 576))
    throw Error('Expected ten 24 × 24 print samples')

  const moon = 'plugins/plugins/moon/godot/kit'
  const trim = read(moon).match(/const FITTINGS := "([^"]+)"/)[1].split(' ')
  return {
    motifs,
    moon: rows(moon, 'LIVERY', 4).map(row => row.concat(trim)),
    furniture: rows('game/features/objects/kit', 'DYES', 21),
    cinema: rows('game/features/cinema/kit', 'COLORS', 8),
    garden: rows('game/features/garden/garden', 'PALETTES', 6),
    scenery: rows('game/world/scenery/pieces', 'PALETTES', 5),
    wardrobe: rows('game/world/people/agent_wardrobe', 'PALETTES', 4, 8),
    feathers: rows('game/world/ecology/sanderling', 'FEATHERS', 3, 4),
    wings: rows('game/world/ecology/ecology', 'WING_COLORS', 2),
    christmas: rows('plugins/plugins/christmas/godot/kit', 'FINISHES', 2)
  }
}
