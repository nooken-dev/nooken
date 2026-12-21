import { cpSync, existsSync, lstatSync, mkdirSync, realpathSync, rmSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = realpathSync(fileURLToPath(new URL('../', import.meta.url)))
const source = process.env.PUFFIN_PLUGIN_SOURCE || join(root, 'plugins')
const project = join(root, 'game')
const known = ['christmas', 'hermes', 'office', 'moon', 'snapmaker', 'tailscale']

function generatedFolder(path) {
    const entry = lstatSync(path, { throwIfNoEntry: false })
    if (entry && (!entry.isDirectory() || realpathSync(path) !== path)) {
        throw Error('Unexpected directory in the generated Godot project: ' + path)
    }
    return path
}

export function stageExtras(selection, qa) {
    const selected = selection === 'none' ? []
        : selection === 'all' ? known.filter(name => existsSync(join(source, name, 'manifest.json')))
        : selection.split(',')
    for (const name of selected) {
        if (!known.includes(name)) throw Error('Unknown external plugin: ' + name)
        if (!existsSync(join(source, name, 'godot', 'plugin.gd')) ||
            !existsSync(join(source, name, 'manifest.json'))) {
            throw Error('Missing external plugin ' + name + ' under ' + source)
        }
    }
    generatedFolder(project)
    const plugins = generatedFolder(join(project, 'plugins'))
    const external = generatedFolder(join(plugins, 'external'))
    const tests = generatedFolder(join(project, 'qa'))
    const targets = ['phone', ...known].map(name => [name, generatedFolder(join(external, name))])
    mkdirSync(external, { recursive: true })
    for (const [name, target] of targets) {
        rmSync(target, { recursive: true, force: true })
        if (name !== 'phone' && !selected.includes(name)) continue
        const pluginSource = name === 'phone' ? join(root, 'plugins', name) : join(source, name)
        cpSync(join(pluginSource, 'godot'), target, { recursive: true, preserveTimestamps: true })
        cpSync(join(pluginSource, 'manifest.json'), join(target, 'manifest.json'))
    }
    rmSync(tests, { recursive: true, force: true })
    if (qa) cpSync(join(root, 'tests', 'game'), tests, { recursive: true, preserveTimestamps: true })
    return selected
}
