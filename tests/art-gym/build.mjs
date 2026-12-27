// Build one self-contained debug document. Nothing is emitted in the game
// tree, the public site or a plugin. No checkout-wide file server is needed.
import { readFileSync, readdirSync, statSync, mkdirSync, writeFileSync } from 'node:fs'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { deflateRawSync } from 'node:zlib'
import { build } from 'esbuild'
import { unzipSync } from 'three/addons/libs/fflate.module.js'
import { prepareObjects } from './objects-build.mjs'

const here = dirname(fileURLToPath(import.meta.url))
const root = resolve(here, '../..')
const destination = join(root, 'target/art-gym')
const read = path => readFileSync(join(here, path), 'utf8')
const source = path => readFileSync(join(root, path))
const ids = {}
const chunks = []

function add(path, bytes = source(path)) {
  const id = chunks.length
  const packed = deflateRawSync(bytes, { level: 4 })
  ids[path] = { id, length: bytes.byteLength }
  chunks.push(`<script type="application/octet-stream" id="art-${id}">${packed.toString('base64')}</script>`)
}

function collect(folder) {
  for (const file of readdirSync(join(root, folder), { withFileTypes: true })) {
    const path = folder + '/' + file.name
    if (file.isDirectory() && !file.name.startsWith('.') && !['node_modules', 'target', 'qa', 'bin'].includes(file.name)
         && path !== 'game/plugins/external') collect(path)
    if (file.isFile() && file.name.endsWith('.glb')) add(path)
  }
}

collect('game')
collect('plugins')
add('tests/game/fixtures/messenger_art/messenger.glb')
const marker = 'game/assets/art/samples/addons/harbor-notes.zip'
const archive = unzipSync(source(marker), { filter: item => item.name.endsWith('marker.glb') })
const entry = Object.keys(archive).find(name => name.split('/').pop() === 'marker.glb')
if (!entry) throw Error('Harbor Notes is missing its marker')
add(marker + '#marker.glb', archive[entry])
for (const name of ['beacon', 'blossom', 'cove', 'harvest', 'regatta', 'stillwater']) add('game/features/cinema/' + name + '.png')
add('game/features/board/cork.png')
add('game/assets/art/nooken-coast.png')
for (const name of readdirSync(join(root, 'game/world/people'))) {
  if (/^kitt_.*\.(jpg|png)$/.test(name)) add('game/world/people/' + name)
}
add('tests/art-gym/tracks/actors.bin')

const ink = source('game/ui/ink.gd').toString().split('const STROKES := {')[1].split('}')[0]
const icons = Object.fromEntries([...ink.matchAll(/"([a-z0-9_]+)":\s*"([^"]+)"/g)].map(m => [m[1], m[2]]))
const data = { ids, icons, objects: prepareObjects(root) }
const js = await build({
  absWorkingDir: here, entryPoints: ['app.mjs'], bundle: true, write: false,
  format: 'iife', target: 'es2022', minify: true, legalComments: 'inline',
  loader: { '.gd': 'text', '.gdshader': 'text', '.gdshaderinc': 'text' },
})
const font = source('game/assets/art/fonts/Nunito.ttf').toString('base64')
const css = read('style.css').replace('Nunito.ttf', 'data:font/ttf;base64,' + font)
const notices = [read('node_modules/three/LICENSE'), source('game/assets/art/fonts/Nunito-OFL.txt').toString()]
const html = read('page.html')
  .replace('</head>', () => '<!--\n' + notices.join('\n').replaceAll('--', '—') + '\n-->\n</head>')
  .replace('<!-- styles -->', () => '<style>' + css + '</style>')
  .replace('<!-- resources -->', () => chunks.join('\n') +
    '<script type="application/json" id="manifest">' + JSON.stringify(data).replaceAll('<', '\\u003c') + '</script>')
  .replace('<!-- program -->', () => '<script>' + js.outputFiles[0].text.replace(/<\/script/gi, '<\\/script') + '</script>')
mkdirSync(destination, { recursive: true })
const output = join(destination, 'index.html')
writeFileSync(output, html)
console.log('Offline art gym · ' + Object.keys(ids).filter(p => p.endsWith('.glb')).length +
  ' GLBs · ' + (statSync(output).size / 1048576).toFixed(1) + ' MiB')
console.log(output)
