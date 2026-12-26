// Native integration checks target only a fresh Electron, Qt or browser fixture.
// The game never shares a profile, focus events, or identity with a live T3.
import { spawn } from 'node:child_process'
import { mkdir } from 'node:fs/promises'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import assert from 'node:assert/strict'
import { withFixture } from './test-t3-fixture.mjs'

const root = fileURLToPath(new URL('../../', import.meta.url))
const godot = process.env.GAMEOS_GODOT || join(process.env.LOCALAPPDATA, 'GameOSTools', 'Godot_v4.8-stable_win64_console.exe')
const compact = process.argv.includes('--compact')
const close = process.argv.includes('--close')
const extended = process.argv.includes('--extended')
const browser = process.argv.includes('--edge') ? 'edge' : process.argv.includes('--chrome') ? 'chrome' : ''
const wechat = process.argv.includes('--wechat')
const fixture = browser ? (await import('./test-browser-fixture.mjs')).withBrowserFixture
    : wechat ? (await import('./test-qt-fixture.mjs')).withQtFixture : withFixture
const kind = browser || (wechat ? 'wechat' : 't3')
const size = compact ? '1000x654' : process.argv.includes('--span') ? '3040x1320'
  : process.argv.includes('--wide') ? '1920x874' : '1600x960'
const output = join(root, 'target/godot')
const options = ['--monitor-edge', '--in-display', '--focus-test', '--extended', '--close']

async function runGame(env, restart) {
  const log = join(output, kind + '-' + size + (restart ? '-again' : '') + '.log')
  const args = [
    '--path', join(root, 'game'), '--position', '4800,165', '--resolution', size,
    '--disable-crash-handler', '--audio-driver', 'Dummy', '--log-file', log,
    '--script', 'res://qa/t3_test.gd', '--', '--t3-fixture', '--expected-size=' + size,
    ...process.argv.filter(arg => options.includes(arg))
  ]
  if (restart) args.push('--again')
  const child = spawn(godot, args, { cwd: root, windowsHide: true, env, stdio: ['ignore', 'pipe', 'pipe'] })
  let outputText = ''
  for (const stream of [child.stdout, child.stderr]) {
    stream.setEncoding('utf8')
    stream.on('data', chunk => {
      outputText += chunk
      process.stdout.write(chunk)
    })
  }
  const stop = setTimeout(() => child.kill(), 80000)
  try {
    const code = await new Promise((resolve, reject) => {
      child.on('error', reject)
      child.on('close', resolve)
    })
    assert.equal(code, 0, 'Native ' + kind + ' integration run')
    assert.match(outputText, /QA checks \d+ issues 0/)
    assert.doesNotMatch(outputText, /^(?:(?:SCRIPT |USER |SHADER )?ERROR:|FAIL\b|WARNING:)/m)
  } finally {
    clearTimeout(stop)
  }
}

await mkdir(output, { recursive: true })
await fixture(async ({ env, initial, command }) => {
  const profiles = join(env.NOOKEN_QA_T3_DIR, 'islands')
  const appdata = join(profiles, 'appdata')
  await mkdir(appdata, { recursive: true })
  const game = { ...process.env, ...env, APPDATA: appdata, NOOKEN_QA_PROFILES: profiles.replaceAll('\\', '/') }
  for (const restart of extended ? [false, true] : [false]) {
    await runGame(game, restart)
    const last = await command('ping')
    if (close) {
      assert.ok(last.closed, 'Closing the source app releases its desk')
    } else {
      assert.equal(last.hwnd, initial.hwnd, 'The source window survived')
      assert.equal(last.text, 'Tide pool · 北岸', 'An unsent draft survived the game')
      assert.deepEqual(last.bounds, initial.bounds, 'Original window placement after quitting the game')
      assert.ok(last.visible && !last.minimized && !last.maximized, 'Normal presentation after exit')
    }
    console.log('Verified the external window after game shutdown.')
  }
}, { compact, browser, titlebar: process.argv.includes('--titlebar') })
