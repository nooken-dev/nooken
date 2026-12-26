// The gym runs as a QA scene, with no connection to the active island.
import { spawnSync } from 'node:child_process'
import { existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { stageExtras } from './stage-extras.mjs'

const root = realpathSync(fileURLToPath(new URL('../', import.meta.url)))
const project = join(root, 'game')
const godot = process.env.GAMEOS_GODOT || (process.env.LOCALAPPDATA &&
    join(process.env.LOCALAPPDATA, 'GameOSTools', 'Godot_v4.8-stable_win64_console.exe'))
if (!godot || !existsSync(godot) || !existsSync(join(project, 'bin', 'gameos_bridge.dll'))) {
    throw Error('Prepare the Windows development build with scripts/launch/windows/Setup.cmd --dev first.')
}

const output = join(root, 'target', 'godot', 'gym')
mkdirSync(output, { recursive: true })
const session = mkdtempSync(join(output, 'session-'))
const appdata = join(session, 'appdata')
mkdirSync(appdata)
const env = {
    ...process.env, APPDATA: appdata,
    PUFFIN_QA_PROFILES: session.replaceAll('\\', '/'),
    PUFFIN_GYM_OUT: output.replaceAll('\\', '/'),
}
console.log('Gym captures', output)
stageExtras(process.env.PUFFIN_EXTERNAL_PLUGINS || 'all', true)
function run(name, args) {
    const result = spawnSync(godot, [
        '--path', project, '--audio-driver', 'Dummy', '--log-file', join(session, name + '.log'), ...args,
    ], { cwd: root, env, stdio: 'inherit', windowsHide: true })
    if (result.error) throw result.error
    if (result.status !== 0) process.exit(result.status ?? 1)
}
run('import', ['--headless', '--import'])
const args = process.argv.slice(2)
run('gym', [
    '--resolution', '1440x900', '--script', 'res://qa/gym.gd',
    ...(args.includes('--gym-check') ? ['--position', '4300,200', '--quit-after', '1800'] : []),
    '--', ...args,
])
if (args.includes('--gym-check')) {
    const log = readFileSync(join(session, 'gym.log'), 'utf8')
    if (!/Gym .* checks, 0 failures/.test(log) || /^(?:(?:SCRIPT|SHADER) )?ERROR:/m.test(log)) {
        throw Error('The gym check did not finish cleanly. See ' + join(session, 'gym.log'))
    }
}
