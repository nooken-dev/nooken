import { spawnSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'

const root = fileURLToPath(new URL('../', import.meta.url))
const options = new Set(process.argv.slice(2))
if ([...options].some(option => !['--check', '--fix', '--offline'].includes(option)) ||
    (options.has('--check') && options.has('--fix'))) {
    throw new Error('Usage: node scripts/format-bridge.mjs [--check | --fix] [--offline]')
}

const result = spawnSync('cargo', [
    'run', '--locked', '--manifest-path', 'scripts/rust-checks/Cargo.toml',
    ...(options.has('--offline') ? ['--offline'] : []),
    '--', options.has('--fix') ? '--fix' : '--check',
], { cwd: root, stdio: 'inherit', windowsHide: true })
if (result.error) throw result.error
process.exitCode = result.status ?? 1
