import { existsSync, copyFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { spawnSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { svg } from './print.mjs'
import { print } from './paper.mjs'
import { covers } from './covers.mjs'

const here = fileURLToPath(new URL('.', import.meta.url))
const scratch = join(here, '.proof')
const dest = join(here, '../../plugins/phone/godot/art')
const command =
  process.env.GODOT ??
  (process.platform === 'win32'
    ? join(process.env.LOCALAPPDATA, 'GameOSTools', 'Godot_v4.8-stable_win64_console.exe')
    : 'godot')
const args = process.argv.slice(2)
const only = args.filter((s) => !s.startsWith('--'))
const keys = only.length ? only : Object.keys(covers)
if (!keys.length || keys.some((key) => !Object.hasOwn(covers, key))) throw new Error('Unknown cover')
if (args.includes('--publish') && keys.length !== 13) throw new Error('Publish the whole set together.')

mkdirSync(scratch, { recursive: true })
writeFileSync(
  join(scratch, 'project.godot'),
  'config_version=5\n[application]\nconfig/name="Cove Radio Print Proofs"\n'
)
copyFileSync(join(here, 'raster.gd'), join(scratch, 'raster.gd'))
const asset = (key, ext) => join(scratch, key + '.' + ext)
function raster(mode) {
  const result = spawnSync(
    command,
    [
      '--headless',
      '--quiet',
      '--single-threaded-scene',
      '--path',
      scratch,
      '--log-file',
      join(scratch, 'proof.log'),
      '--script',
      'res://raster.gd',
      '--',
      mode,
      ...keys,
    ],
    {
      cwd: scratch,
      windowsHide: true,
      timeout: 90000,
      stdio: 'inherit',
      env: { ...process.env, APPDATA: scratch, LOCALAPPDATA: scratch },
    }
  )
  if (result.error) throw result.error
  if (result.status !== 0) process.exit(result.status ?? 1)
}
for (const key of keys) writeFileSync(asset(key, 'svg'), svg(key, covers[key]))
raster('draw')
const checks = new Set()
for (const key of keys) {
  const rgb = print(key, readFileSync(asset(key, 'hi')))
  const hash = createHash('sha256').update(rgb).digest('hex')
  if (checks.has(hash)) throw new Error('Duplicate image ' + key)
  checks.add(hash)
  writeFileSync(asset(key, 'rgb'), rgb)
}
raster('verify')
for (const key of keys) {
  if (!existsSync(asset(key, 'png'))) throw new Error('Missing proof ' + key)
}
if (args.includes('--publish')) {
  mkdirSync(dest, { recursive: true })
  for (const key of keys) copyFileSync(asset(key, 'png'), join(dest, key + '.png'))
}
if (args.includes('--check')) {
  for (const key of keys) {
    if (!readFileSync(asset(key, 'png')).equals(readFileSync(join(dest, key + '.png'))))
      throw new Error('Outdated cover ' + key)
  }
}
console.log(keys.length + ' covers verified. Proof order: ' + keys.join(', '))
