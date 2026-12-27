// Windows x64. Launch a stock Qt window with its own interpreter, layout,
// profile, and local-only file channel. No WeChat installation is used.
import assert from 'node:assert/strict'
import { spawn, execFile } from 'node:child_process'
import { randomUUID } from 'node:crypto'
import { mkdir, readFile, writeFile, rm, copyFile, realpath } from 'node:fs/promises'
import path from 'node:path'
import { setTimeout as delay } from 'node:timers/promises'
import { fileURLToPath } from 'node:url'
import { promisify } from 'node:util'

const repo = fileURLToPath(new URL('../../', import.meta.url))
const resources = path.join(repo, 'scripts', 't3-fixture')
const output = path.join(repo, 'target', 'qt-fixture')
const execute = promisify(execFile)
function isolated(root) {
  const env = {}
  for (const name of [
    'SystemRoot',
    'windir',
    'SystemDrive',
    'ComSpec',
    'OS',
    'PATHEXT',
    'ProgramFiles',
    'ProgramFiles(x86)',
    'ProgramData',
    'NUMBER_OF_PROCESSORS',
    'PROCESSOR_ARCHITECTURE',
  ]) {
    if (process.env[name]) env[name] = process.env[name]
  }
  return {
    ...env,
    PATH: path.join(env.SystemRoot, 'System32') + ';' + env.SystemRoot,
    USERPROFILE: path.join(root, 'home'),
    HOME: path.join(root, 'home'),
    HOMEDRIVE: path.parse(root).root.slice(0, -1),
    HOMEPATH: path.join(root, 'home').slice(2),
    APPDATA: path.join(root, 'home', 'AppData', 'Roaming'),
    LOCALAPPDATA: path.join(root, 'home', 'AppData', 'Local'),
    TEMP: path.join(root, 'tmp'),
    TMP: path.join(root, 'tmp'),
  }
}

async function runtime(root, env) {
  // A Windows venv launcher may hand off to a different process. Copy the
  // stock interpreter itself so the child and the window have one exact PID.
  const uv = (
    await execute(path.join(process.env.SystemRoot, 'System32', 'where.exe'), ['uv.exe'], {
      windowsHide: true,
    })
  ).stdout
    .trim()
    .split(/\r?\n/)[0]
  const python = (
    await execute(uv, ['--offline', '--no-config', 'python', 'find', '--managed-python', '3.13'], {
      windowsHide: true,
    })
  ).stdout.trim()
  const base = path.dirname(python)
  const folder = path.join(root, 'runtime')
  const packages = path.join(root, 'packages')
  const dependencies = [
    'pip',
    'install',
    '--no-config',
    '--no-python-downloads',
    '--python',
    python,
    '--cache-dir',
    path.join(output, 'uv-cache'),
    '--default-index',
    'https://pypi.org/simple',
    '--keyring-provider',
    'disabled',
    '--target',
    packages,
    '--only-binary',
    ':all:',
    '--link-mode',
    'copy',
    '--require-hashes',
    '-r',
    path.join(resources, 'qt-requirements.txt'),
  ]
  const options = { cwd: root, env, windowsHide: true, timeout: 1200000 }
  try {
    await execute(uv, [...dependencies, '--offline'], options)
  } catch (e) {
    if (process.env.NOOKEN_QA_QT_OFFLINE === '1') throw e
    // First run only. Never use pip or uv's global package environment.
    await execute(uv, dependencies, options)
  }
  for (const file of [
    'pythonw.exe',
    'python313.dll',
    'python3.dll',
    'vcruntime140.dll',
    'vcruntime140_1.dll',
  ]) {
    await copyFile(path.join(base, file), path.join(folder, file))
  }
  // Load the standard library and these exact wheels, never user site packages.
  await writeFile(
    path.join(folder, 'python313._pth'),
    [path.join(base, 'Lib'), path.join(base, 'DLLs'), packages, folder, ''].join('\n')
  )
  await copyFile(path.join(resources, 'desk-qt.py'), path.join(folder, 'desk-qt.py'))
  return path.join(folder, 'pythonw.exe')
}

const alive = (p) => p?.pid && p.exitCode === null && !p.signalCode
export async function withQtFixture(run, { compact = false } = {}) {
  if (process.platform !== 'win32' || process.arch !== 'x64') throw Error('Qt fixture requires Windows x64.')
  await mkdir(output, { recursive: true })
  if (
    (await realpath(output)) !== path.join(await realpath(repo), 'target', 'qt-fixture')
  )
    throw Error('Unexpected Qt fixture path.')
  const root = path.join(output, randomUUID())
  await mkdir(root)
  const channel = path.join(root, 'channel')
  const token = randomUUID()
  const state = async () => JSON.parse(await readFile(path.join(channel, 'state.json'), 'utf8'))
  let child,
    exited,
    lease,
    serial = 1_000_000,
    ready = false
  async function until(test, timeout = 5500) {
    const deadline = Date.now() + timeout
    do {
      const s = await state().catch(() => null)
      if (s?.fatal) throw Error('Disposable Qt app failed: ' + s.fatal)
      if (s && test(s)) return s
      if (!alive(child))
        throw Error('The isolated Qt process exited before its reply. Code ' + child?.exitCode)
      await delay(36)
    } while (Date.now() < deadline)
    throw Error('No reply from the isolated Qt window.')
  }
  async function command(op, params = {}) {
    const id = ++serial
    // Python's open file blocks replacement on Windows. Use the game's serial
    // protocol. The reader ignores partial JSON and replies to each ID once.
    await writeFile(path.join(channel, 'request.json'), JSON.stringify({ ...params, token, id, op }))
    const reply = await until((s) => s.id === id)
    if (!reply.ok) throw Error('Qt fixture rejected ' + op + ': ' + reply.error)
    return reply
  }
  try {
    for (const dir of [
      'home',
      'home/AppData',
      'home/AppData/Local',
      'home/AppData/Roaming',
      'tmp',
      'runtime',
      'channel',
    ])
      await mkdir(path.join(root, dir))
    const privateEnv = isolated(root)
    const exe = await runtime(root, privateEnv)
    const env = {
      NOOKEN_QA_APP: 'wechat',
      NOOKEN_QA_T3_TOKEN: token,
      NOOKEN_QA_T3_DIR: channel,
      NOOKEN_QA_T3_EXE: exe,
    }
    const beat = () => writeFile(path.join(channel, 'lease'), 'active').catch(() => {})
    await beat()
    lease = setInterval(beat, 5000)
    lease.unref()
    child = spawn(exe, ['-I', '-B', '-S', path.join(root, 'runtime', 'desk-qt.py')], {
      cwd: root,
      windowsHide: true,
      stdio: 'ignore',
      env: { ...privateEnv, ...env, NOOKEN_QA_COMPACT: compact ? '1' : '0', QT_QPA_PLATFORM: 'windows' },
    })
    exited = new Promise((resolve) => {
      child.once('exit', resolve)
      child.once('error', resolve)
    })
    env.NOOKEN_QA_T3_PID = String(child.pid)
    const initial = await until(
      (s) => s.ready && s.pid === child.pid && s.hwnd > 0 && s.title === 'Nooked QA ' + token,
      20000
    )
    ready = true
    return await run({ env: Object.freeze(env), initial, command, state })
  } finally {
    clearInterval(lease)
    if (alive(child)) {
      if (ready) await command('quit').catch(() => {})
      await Promise.race([exited, delay(2600, undefined, { ref: false })])
      if (alive(child)) {
        child.kill()
        await exited
      }
    }
    const real = await realpath(root)
    if (path.dirname(real) !== (await realpath(output)) || path.basename(real) !== path.basename(root))
      throw Error('Unexpected disposable Qt directory.')
    await rm(real, { recursive: true, force: true, maxRetries: 6, retryDelay: 200 })
  }
}

async function verify({ env, initial, command, state }) {
  assert.equal(initial.pid, Number(env.NOOKEN_QA_T3_PID))
  assert.equal(initial.title, 'Nooked QA ' + env.NOOKEN_QA_T3_TOKEN)
  assert.ok(initial.visible && !initial.focused && !initial.closed && initial.resizable && initial.topLevel)
  assert.ok(initial.className.startsWith('Qt') && initial.bounds.x >= 10800)
  for (const p of [initial.draftPoint, initial.clickPoint]) {
    assert.ok(p.x > 0 && p.y > 0 && p.x < initial.client.width && p.y < initial.client.height)
  }
  await writeFile(
    path.join(env.NOOKEN_QA_T3_DIR, 'request.json'),
    JSON.stringify({ id: 1, token: randomUUID(), op: 'close' })
  )
  await delay(180)
  assert.equal((await state()).id, 0)
  // Match the integration child's direct file writes with low command IDs.
  const request = path.join(env.NOOKEN_QA_T3_DIR, 'request.json')
  const note = 'Tide pool · 北岸'
  const msg = { id: 2, token: env.NOOKEN_QA_T3_TOKEN, op: 'type', text: note }
  await writeFile(request, JSON.stringify(msg))
  let typed = await state()
  for (let i = 0; i < 70 && typed.id !== 2; i++) {
    await delay(42)
    typed = await state()
  }
  assert.ok(typed.id === 2 && typed.ok)
  assert.equal(typed.text, note)
  assert.ok(typed.draftFocused)
  await writeFile(request, JSON.stringify(msg))
  await delay(180)
  assert.equal((await state()).text, note)
  await assert.rejects(command('type', { text: 'x'.repeat(4097) }), /short string/)
  assert.equal((await command('shortcut')).shortcuts, 1)
  const clicked = await command('click')
  assert.equal(clicked.clicks, 1)
  assert.equal(clicked.focusedElement, 'counter')
  const after = await command('ping')
  assert.equal(after.hwnd, initial.hwnd)
  assert.deepEqual(after.bounds, initial.bounds)
  assert.equal(after.text, note)
  assert.ok(!after.focused && after.visible && after.clicks === 1 && after.shortcuts === 1)
  const closed = await command('close')
  assert.ok(closed.closed && !closed.visible && closed.hwnd === 0)
  assert.equal((await command('ping')).text, note)
  return initial.className
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const windowClass = await withQtFixture(verify, { compact: process.argv.includes('--compact') })
  console.log(
    'PASS  ' + windowClass + ' · Private process, window geometry, draft, Ctrl+B, button, close and cleanup.'
  )
}
