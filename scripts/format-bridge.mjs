import { spawnSync } from 'node:child_process'
import { existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = fileURLToPath(new URL('../', import.meta.url))
const rustfmtConfig = join(root, 'platform/bridge/rustfmt.toml')
const bclippyRevision = '3850f81b222fe0a9ba833f1b8e996bd40e058678'
const toolRoot = join(root, 'target/bridge-format', process.platform, bclippyRevision)
const executable = join(toolRoot, 'bin', process.platform === 'win32' ? 'cargo-bclippy.exe' : 'cargo-bclippy')
const options = new Set(process.argv.slice(2))
if ([...options].some(option => !['--check', '--fix', '--offline'].includes(option)) ||
    (options.has('--check') && options.has('--fix'))) {
    throw new Error('Usage: node scripts/format-bridge.mjs [--check | --fix] [--offline]')
}

function run(command, commandArguments, input) {
    const result = spawnSync(command, commandArguments, { cwd: root, encoding: 'utf8', input, windowsHide: true })
    if (result.error) throw result.error
    if (result.status !== 0) throw new Error(`${command} failed\n${result.stdout}${result.stderr}`)
    return result.stdout
}

function rustFiles(directory) {
    return readdirSync(join(root, directory), { withFileTypes: true }).flatMap(entry => {
        const path = join(directory, entry.name)
        if (entry.isDirectory()) return rustFiles(path)
        return entry.isFile() && entry.name.endsWith('.rs') ? [path] : []
    })
}

if (!existsSync(executable)) {
    console.log(`Installing bclippy ${bclippyRevision.slice(0, 7)} for bridge formatting`)
    run('cargo', ['install', '--git', 'https://github.com/milewski/bclippy', '--rev', bclippyRevision,
        '--locked', '--root', toolRoot, ...(options.has('--offline') ? ['--offline'] : [])])
}

const files = [
    'platform/bridge/build.rs',
    ...rustFiles('platform/bridge/src'),
    ...rustFiles('platform/linux/bridge/src'),
    'platform/macos/claude.rs',
    'platform/macos/desktop.rs',
].sort()

// Check the combined output because rustfmt removes some of the padding bclippy adds.
const temporary = mkdtempSync(join(tmpdir(), 'puffin-bridge-format-'))
try {
    for (const path of files) {
        const source = readFileSync(join(root, path), 'utf8')
        const destination = join(temporary, path)
        mkdirSync(dirname(destination), { recursive: true })
        try {
            const formatted = run('rustfmt', ['--edition', '2024', '--config-path', rustfmtConfig, '--emit', 'stdout'], source)
            writeFileSync(destination, formatted)
        } catch (error) {
            throw new Error(`Could not format ${path}`, { cause: error })
        }
    }
    run(executable, ['--fix', temporary])

    const changed = []
    for (const path of files) {
        const formatted = readFileSync(join(temporary, path))
        if (formatted.equals(readFileSync(join(root, path)))) continue
        changed.push(path)
        if (options.has('--fix')) writeFileSync(join(root, path), formatted)
    }

    if (changed.length > 0 && !options.has('--fix')) {
        console.error(`Run node scripts/format-bridge.mjs --fix to format:\n${changed.join('\n')}`)
        process.exitCode = 1
    } else {
        console.log(`${files.length} bridge Rust files checked${options.has('--fix') ? `, ${changed.length} updated` : ''}.`)
    }
} finally {
    rmSync(temporary, { recursive: true, force: true })
}
