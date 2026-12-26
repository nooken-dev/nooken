import { readFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { openGlb } from './glb.mjs'
import { checkResident } from './residents.mjs'

const root = process.argv[2] ? resolve(process.argv[2]) : fileURLToPath(new URL('../../', import.meta.url))
for (const kind of ['axolotl', 'fox', 'otter', 'owl', 'puffin', 'rabbit', 'red_panda']) {
  try {
    const path = join(root, 'game/world/people', kind + '.glb')
    const count = checkResident(openGlb(readFileSync(path)), kind)
    console.log(`${kind} passed, ${count} moving triangles`)
  } catch (error) {
    console.error(kind, error.message)
    process.exitCode = 1
  }
}
