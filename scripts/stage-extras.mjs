import { cpSync, existsSync, lstatSync, mkdirSync, readFileSync, realpathSync, rmSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = realpathSync(fileURLToPath(new URL('../', import.meta.url)))
const source = process.env.NOOKEN_PLUGIN_SOURCE || join(root, 'plugins')
const project = join(root, 'game')
const known = ['christmas', 'office', 'moon', 'snapmaker', 'tailscale']
const buildApi = 1

function versionParts(value, gameVersion = false) {
    if (typeof value !== 'string') return null
    const beta = value.endsWith("-beta")
    if (beta && !gameVersion) return null
    const core = beta ? value.slice(0, -5) : value
    const match = /^(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})$/.exec(core)
    return match?.[0] === core ? [...match.slice(1).map(Number), Number(!beta)] : null
}

function checkCompatibility(name) {
    const path = join(source, name, 'manifest.json')
    const manifest = JSON.parse(readFileSync(path, 'utf8'))
    if (manifest?.id !== 'nooken.' + name || manifest?.build_api !== buildApi || !versionParts(manifest.version)) {
        throw Error(path + ' must declare its plugin ID, build_api ' + buildApi + ', and version')
    }
    const minimum = versionParts(manifest.min_game_version, true)
    if (!minimum) throw Error(path + ' must declare min_game_version as a version such as 1.1.0')
    const version = /^config\/version="([^"]+)"$/m.exec(readFileSync(join(project, 'project.godot'), 'utf8'))?.[1]
    const current = versionParts(version, true)
    if (!current) throw Error('project.godot must declare a valid Nooken version')
    for (let index = 0; index < current.length; index += 1) {
        if (current[index] > minimum[index]) return
        if (current[index] < minimum[index]) {
            throw Error(path + ' requires Nooken ' + manifest.min_game_version + ' or later. This game is ' + version)
        }
    }
}

function generatedFolder(path) {
    const entry = lstatSync(path, { throwIfNoEntry: false })
    if (entry && (!entry.isDirectory() || realpathSync(path) !== path)) {
        throw Error('Unexpected directory in the generated Godot project: ' + path)
    }
    return path
}

export function stageExtras(selection, qa) {
    const selected = selection === 'none' ? []
        : selection === 'all' ? known.filter(name => existsSync(join(source, name, 'manifest.json')) || existsSync(join(source, name, name + '.zip')))
        : selection.split(',')
    for (const name of selected) {
        if (!known.includes(name)) throw Error('Unknown external plugin: ' + name)
        if (existsSync(join(source, name, name + '.zip'))) continue
        if (!existsSync(join(source, name, 'godot', 'plugin.gd')) ||
            !existsSync(join(source, name, 'manifest.json'))) {
            throw Error('Missing external plugin ' + name + ' under ' + source)
        }
        checkCompatibility(name)
    }
    generatedFolder(project)
    const plugins = generatedFolder(join(project, 'plugins'))
    const external = generatedFolder(join(plugins, 'external'))
    const tests = generatedFolder(join(project, 'qa'))
    const targets = ['phone', ...known].map(name => [name, generatedFolder(join(external, name))])
    mkdirSync(external, { recursive: true })
    for (const [name, target] of targets) {
        rmSync(target, { recursive: true, force: true })
        if (!selected.includes(name)) continue
        const pluginSource = join(source, name)
        const archive = join(pluginSource, name + '.zip')
        if (existsSync(archive)) {
            mkdirSync(target, { recursive: true })
            cpSync(archive, join(target, 'package.zip'))
            continue
        }
        cpSync(join(pluginSource, 'godot'), target, { recursive: true, preserveTimestamps: true })
        cpSync(join(pluginSource, 'manifest.json'), join(target, 'manifest.json'))
    }
    rmSync(tests, { recursive: true, force: true })
    if (qa) cpSync(join(root, 'tests', 'game'), tests, { recursive: true, preserveTimestamps: true })
    return selected
}
