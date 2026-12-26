// Run from any directory with node tests/assets/test-glb.mjs [source-root].
import { existsSync, readFileSync, readdirSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { checkGlb } from './glb.mjs'

const root = process.argv[2] ? resolve(process.argv[2]) : fileURLToPath(new URL('../../', import.meta.url))

function* models(dir) {
  for (const entry of readdirSync(join(root, dir), { withFileTypes: true })) {
    if (entry.name.startsWith('.') || entry.name === 'node_modules') continue
    const path = dir + '/' + entry.name
    if (entry.isDirectory()) yield* models(path)
    else if (entry.name.endsWith('.glb')) yield path
  }
}

let files = 0, triangles = 0, failures = 0
const required = ['game/features', 'game/world', 'plugins']
const optional = ['game/ui', 'game/plugins/bundled']
for (const dir of [...required, ...optional]) {
  if (optional.includes(dir) && !existsSync(join(root, dir))) continue
  const paths = [...models(dir)].sort()
  if (!paths.length && required.includes(dir)) throw Error(`No GLBs under ${dir}`)
  for (const path of paths) {
    files++
    try {
      triangles += checkGlb(readFileSync(join(root, path)), path)
    } catch (error) {
      failures++
      console.error(path, error.message)
    }
  }
}
console.log(`Checked ${files} GLBs, ${failures} failed, ${triangles} triangles in passing models.`)
if (failures) process.exitCode = 1
