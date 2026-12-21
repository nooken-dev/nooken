import { build } from 'esbuild'
import { readFile, writeFile } from 'node:fs/promises'
import { fileURLToPath } from 'node:url'

const root = new URL('.', import.meta.url)
const { outputFiles } = await build({
  absWorkingDir: fileURLToPath(root),
  entryPoints: ['game/main.js'],
  bundle: true,
  format: 'iife',
  write: false,
  target: 'es2022',
  minify: true,
  legalComments: 'inline',
  loader: { '.glb': 'base64', '.png': 'dataurl' },
})
const template = await readFile(new URL('game/shell.html', root), 'utf8')
const style = await readFile(new URL('game/style.css', root), 'utf8')
await writeFile(
  new URL('GameOS.html', root),
  template
    .replace('/*style*/', () => style)
    .replace('/*game*/', () => outputFiles[0].text.replace(/<\/script/gi, '<\\/script'))
)
console.log('Built GameOS.html')
