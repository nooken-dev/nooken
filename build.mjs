import { build } from 'esbuild'
import { readFile, writeFile } from 'node:fs/promises'
const { outputFiles } = await build({
  entryPoints: ['game/main.js'],
  bundle: true,
  format: 'iife',
  write: false,
  target: 'es2022',
  minify: true,
  legalComments: 'inline',
  loader: { '.glb': 'base64', '.png': 'dataurl' },
})
const template = await readFile('game/shell.html', 'utf8')
const style = await readFile('game/style.css', 'utf8')
await writeFile(
  'GameOS.html',
  template
    .replace('/*style*/', () => style)
    .replace('/*game*/', () => outputFiles[0].text.replace(/<\/script/gi, '<\\/script'))
)
console.log('Built GameOS.html')
