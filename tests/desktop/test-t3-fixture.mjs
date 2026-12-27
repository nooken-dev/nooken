// node tests/desktop/test-t3-fixture.mjs [--compact] [--titlebar]
// await withFixture(async ({env, command, state}) => { ... }, {compact: true, titlebar: true});
// Spawn the QA process with {env: {...process.env, ...env}} and await it.
// This runner never locates or interacts with a user's installed applications.
import assert from 'node:assert/strict'
import { spawn, execFile } from 'node:child_process'
import { createHash, randomUUID } from 'node:crypto'
import { createReadStream } from 'node:fs'
import { copyFile, lstat, mkdir, readdir, readFile, realpath, rename, rm, writeFile } from 'node:fs/promises'
import path from 'node:path'
import { setTimeout as delay } from 'node:timers/promises'
import { fileURLToPath } from 'node:url'
import { promisify } from 'node:util'

const repo = fileURLToPath(new URL('../../', import.meta.url))
const resources = path.join(repo, 'scripts', 't3-fixture')
const workspace = path.join(repo, 'target', 't3-fixture')
const archiveName = 'electron-v45.3.2-win32-x64.zip'
const archiveHash = 'cd1ab0d49c2f76838c0c9ff75afefb4d9d85ca59036691932bf35be8eceba98b'

async function archive() {
  const supplied = process.env.NOOKEN_QA_ELECTRON_ZIP
  const candidates = []
  if (supplied) candidates.push(path.resolve(supplied))
  else {
    const cache = path.join(process.env.LOCALAPPDATA, 'electron', 'Cache')
    const entries = await readdir(cache, { withFileTypes: true }).catch(() => [])
    for (const dir of entries) if (dir.isDirectory()) candidates.push(path.join(cache, dir.name, archiveName))
  }
  for (const file of candidates) {
    if (!(await lstat(file).catch(() => null))?.isFile()) continue
    const hash = createHash('sha256')
    for await (const block of createReadStream(file)) hash.update(block)
    if (hash.digest('hex') === archiveHash) return file
  }
  throw Error('Set NOOKEN_QA_ELECTRON_ZIP to a verified local copy of ' + archiveName + '.')
}

async function prepare(root, zip) {
  const runtime = path.join(root, 'runtime')
  const app = path.join(runtime, 'resources', 'app')
  for (const part of [
    'runtime',
    'channel',
    'home',
    'roaming',
    'local',
    'tmp',
    'logs',
    'crashes',
    'session',
    'user',
  ]) {
    await mkdir(path.join(root, part))
  }
  await promisify(execFile)(
    path.join(process.env.SystemRoot, 'System32', 'tar.exe'),
    ['-xf', zip, '-C', runtime],
    { windowsHide: true }
  )
  await mkdir(app)
  for (const file of ['main.cjs', 'preload.cjs', 'desk.html']) {
    await copyFile(path.join(resources, file), path.join(app, file))
  }
  await writeFile(
    path.join(app, 'package.json'),
    JSON.stringify({ name: 'nooked-qa-window', version: '1.0.0', main: 'main.cjs' })
  )
  return path.join(runtime, 'electron.exe')
}

function environment(root, settings) {
  // Give the disposable application a private profile and no inherited secrets.
  const env = {}
  for (const key of [
    'SystemRoot',
    'SystemDrive',
    'windir',
    'ComSpec',
    'NUMBER_OF_PROCESSORS',
    'OS',
    'PROCESSOR_ARCHITECTURE',
    'ProgramData',
    'ProgramFiles',
    'ProgramFiles(x86)',
  ]) {
    if (process.env[key]) env[key] = process.env[key]
  }
  return {
    ...env,
    ...settings,
    PATH: path.join(env.SystemRoot, 'System32') + ';' + env.SystemRoot,
    APPDATA: path.join(root, 'roaming'),
    LOCALAPPDATA: path.join(root, 'local'),
    USERPROFILE: path.join(root, 'home'),
    HOME: path.join(root, 'home'),
    TEMP: path.join(root, 'tmp'),
    TMP: path.join(root, 'tmp'),
  }
}

// Commands are serial. Godot may also write {token,id,op,...} directly to
// request.json and await matching id in state.json. Use positive unique IDs.
// The driver uses high IDs, leaving the normal 1..N range to integration tests.
export async function withFixture(run, { compact = false, titlebar = false } = {}) {
  if (process.platform !== 'win32' || process.arch !== 'x64')
    throw Error('This fixture requires Windows x64.')
  const zip = await archive()
  await mkdir(workspace, { recursive: true })
  const expected = path.join(await realpath(repo), 'target', 't3-fixture')
  if ((await realpath(workspace)).toLowerCase() !== expected.toLowerCase())
    throw Error('Unexpected fixture directory.')
  const root = path.join(workspace, randomUUID())
  await mkdir(root)
  const channel = path.join(root, 'channel')
  const token = randomUUID()
  let child,
    lease,
    exit,
    id = 1_000_000,
    started = false
  let failure = ''
  const read = async () => JSON.parse(await readFile(path.join(channel, 'state.json'), 'utf8'))
  async function waitFor(test, timeout = 6500) {
    const until = Date.now() + timeout
    do {
      const snapshot = await read().catch(() => null)
      if (snapshot?.fatal) throw Error('Fixture failed to initialize: ' + snapshot.fatal)
      if (snapshot && test(snapshot)) return snapshot
      if (failure || child.exitCode !== null || child.signalCode)
        throw Error(failure || 'Fixture stopped before acknowledging the request.')
      await delay(35)
    } while (Date.now() < until)
    throw Error('The disposable Electron fixture did not reply in time.')
  }
  async function command(op, params = {}) {
    const serial = ++id
    const temp = path.join(channel, 'driver.tmp')
    await writeFile(temp, JSON.stringify({ ...params, token, id: serial, op }))
    await rename(temp, path.join(channel, 'request.json'))
    const result = await waitFor((s) => s.id === serial)
    if (!result.ok) throw Error('Fixture rejected ' + op + ' (' + result.error + ')')
    return result
  }
  try {
    const exe = await prepare(root, zip)
    const env = {
      NOOKEN_QA_T3_TOKEN: token,
      NOOKEN_QA_T3_EXE: exe,
      NOOKEN_QA_T3_DIR: channel,
      NOOKEN_QA_TITLEBAR: titlebar ? '1' : '0',
    }
    const heartbeat = () => writeFile(path.join(channel, 'lease'), 'active').catch(() => {})
    await heartbeat()
    lease = setInterval(heartbeat, 5000)
    lease.unref()
    child = spawn(
      exe,
      [
        '--user-data-dir=' + path.join(root, 'user'),
        '--disable-background-networking',
        '--no-first-run',
        '--disable-sync',
      ],
      {
        env: environment(root, { ...env, NOOKEN_QA_COMPACT: compact ? '1' : '0' }),
        cwd: root,
        windowsHide: true,
        stdio: 'ignore',
      }
    )
    exit = new Promise((resolve) => {
      child.once('error', (e) => {
        failure = 'Electron launch failed (' + e.code + ')'
        resolve()
      })
      child.once('exit', resolve)
    })
    env.NOOKEN_QA_T3_PID = String(child.pid)
    const initial = await waitFor(
      (s) => s.ready && s.pid === child.pid && s.hwnd > 0 && s.title === 'Nooked QA ' + token,
      25000
    )
    started = true
    return await run({ env: Object.freeze(env), command, state: read, initial })
  } finally {
    clearInterval(lease)
    if (child?.pid && child.exitCode === null && !child.signalCode) {
      if (started) await command('quit').catch(() => {})
      await Promise.race([exit, delay(3500, undefined, { ref: false })])
      if (child.exitCode === null && !child.signalCode) {
        child.kill() // Only the exact child started above.
        await exit
      }
    }
    // Restrict removal to this run's validated, newly created child path.
    const real = await realpath(root)
    if (path.dirname(real) !== (await realpath(workspace)) || path.basename(real) !== path.basename(root)) {
      throw Error('Refusing to remove an unexpected fixture path.')
    }
    await rm(real, { recursive: true, force: true, maxRetries: 6, retryDelay: 230 })
  }
}

async function selfTest({ initial, command, state, env }) {
  assert.equal(initial.pid, Number(env.NOOKEN_QA_T3_PID))
  assert.equal(initial.title, 'Nooked QA ' + env.NOOKEN_QA_T3_TOKEN)
  assert.ok(initial.visible && !initial.focused && !initial.closed)
  assert.ok(initial.client.width > 0 && initial.client.height > 0)
  assert.equal((await state()).hwnd, initial.hwnd)
  assert.equal(initial.titlebar, env.NOOKEN_QA_TITLEBAR === '1')
  assert.equal(initial.titleClicks, 0)
  assert.equal(initial.titleHeight, initial.titlebar ? 52 : 0)
  if (initial.titlebar) {
    for (const p of [initial.titlePoint, initial.dragPoint]) {
      assert.ok(p.x > 0 && p.x < initial.client.width - 145 && p.y > 0 && p.y < 40)
    }
    assert.ok(initial.titlePoint.x < initial.dragPoint.x)
  } else {
    assert.equal(initial.titlePoint, null)
    assert.equal(initial.dragPoint, null)
  }

  // Exercise the same direct file protocol as the integration client.
  const request = path.join(env.NOOKEN_QA_T3_DIR, 'request.json')
  await writeFile(request, JSON.stringify({ token: randomUUID(), id: 1, op: 'close' }))
  await delay(200)
  assert.equal((await state()).id, 0)
  const payload = JSON.stringify({ token: env.NOOKEN_QA_T3_TOKEN, id: 2, op: 'type', text: 'Morning' })
  await writeFile(request, payload.slice(0, -1))
  await delay(150)
  assert.equal((await state()).id, 0)
  await writeFile(request, payload)
  for (let i = 0; i < 100 && (await state()).id !== 2; i++) await delay(35)
  assert.equal((await state()).text, 'Morning')
  const note = 'Morning tide · 波'
  assert.equal((await command('type', { text: ' tide · 波' })).text, note)
  assert.equal((await command('shortcut')).shortcuts, 1)
  assert.equal((await command('click')).clicks, 1)
  if (initial.titlebar) {
    const clicked = await command('titleClick')
    assert.equal(clicked.titleClicks, 1)
    assert.equal(clicked.clicks, 1)
    assert.equal(clicked.focusedElement, 'titleButton')
  } else {
    await assert.rejects(command('titleClick'), /Title bar is disabled/)
  }
  const next = {
    x: initial.bounds.x + 58,
    y: initial.bounds.y + 32,
    width: initial.bounds.width + 60,
    height: initial.bounds.height + 30,
  }
  const moved = await command('move', next)
  assert.equal(moved.moveAttempts, 1)
  assert.deepEqual(moved.bounds, next) // Standalone fixture, no docking host.
  if (initial.titlebar) {
    assert.ok(moved.dragPoint.x > initial.dragPoint.x)
    assert.equal((await command('titleClick')).titleClicks, 2)
  }
  const second = await command('secondary', { open: true })
  assert.ok(second.secondary && second.secondaryHwnd > 0 && second.secondaryHwnd !== initial.hwnd)
  assert.equal(second.secondaryTitle, initial.title + ' Two')
  assert.equal((await command('secondary', { open: false })).secondary, false)
  const modal = await command('modal', { open: true })
  assert.ok(modal.modal && modal.modalHwnd > 0 && modal.modalHwnd !== initial.hwnd && !modal.enabled)
  await assert.rejects(command('type', { text: 'blocked' }), /Dialog is open/)
  const dismissed = await command('modal', { open: false })
  assert.ok(!dismissed.modal && dismissed.enabled)
  const check = await command('ping')
  assert.equal(check.hwnd, initial.hwnd)
  assert.ok(!check.focused)
  assert.equal(check.text, note)
  assert.equal(check.shortcuts, 1)
  assert.equal(check.clicks, 1)
  assert.equal(check.titleClicks, initial.titlebar ? 2 : 0)
  assert.equal(check.moveAttempts, 1)
  assert.ok((await command('close')).closed)
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const titlebar = process.argv.includes('--titlebar')
  await withFixture(selfTest, { compact: process.argv.includes('--compact'), titlebar })
  console.log(
    'PASS  Disposable Electron ' +
      (titlebar ? 'custom toolbar' : 'native window') +
      ', draft, Ctrl+B, click, resize, secondary, modal and clean close.'
  )
}
