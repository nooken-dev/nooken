// Windows. Only launch a fresh process and profile. Browser control is confined
// to inherited pipes, with no listener, desktop input or persistent connection.
import assert from 'node:assert/strict'
import { spawn } from 'node:child_process'
import { randomUUID } from 'node:crypto'
import { lstat, mkdir, readFile, writeFile, realpath, rm, rename } from 'node:fs/promises'
import path from 'node:path'
import { createInterface } from 'node:readline'
import { setTimeout as delay } from 'node:timers/promises'
import { fileURLToPath, pathToFileURL } from 'node:url'

const repo = fileURLToPath(new URL('../../', import.meta.url))
const resources = path.join(repo, 'scripts', 't3-fixture')
const output = path.join(repo, 'target', 'browser-fixture')
const bins = { edge: 'Microsoft/Edge/Application/msedge.exe', chrome: 'Google/Chrome/Application/chrome.exe' }
async function executable(kind) {
  if (process.platform !== 'win32' || !Object.hasOwn(bins, kind))
    throw Error('Choose edge or chrome on Windows.')
  for (const base of [process.env.ProgramFiles, process.env['ProgramFiles(x86)']]) {
    if (!base) continue
    const file = path.join(base, bins[kind])
    if ((await lstat(file).catch(() => null))?.isFile()) return file
  }
  throw Error('No Program Files installation for ' + kind)
}
function privateEnvironment(root) {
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
const alive = (child) => child?.pid && child.exitCode === null && !child.signalCode
async function waitFor(fn, label, limit = 5500) {
  const end = Date.now() + limit
  do {
    const value = await fn()
    if (value) return value
    await delay(40)
  } while (Date.now() < end)
  throw Error('Timed out waiting for ' + label)
}
async function stopChild(child) {
  if (!alive(child)) return
  const done = new Promise((resolve) => child.once('exit', resolve))
  await Promise.race([done, delay(2200, undefined, { ref: false })])
  if (alive(child)) {
    child.kill()
    await done
  }
}

// Chromium's private NUL-terminated JSON pipe. There is no debugging TCP port.
function connect(child) {
  let pending = new Map(),
    seq = 0,
    buffer = '',
    closed = false
  const [input, output] = child.stdio.slice(3)
  function end() {
    closed = true
    for (const r of pending.values()) r.reject(Error('The test browser pipe closed.'))
    pending.clear()
  }
  child.on('error', end)
  child.on('exit', end)
  input.on('error', end)
  output.on('error', end)
  output.on('end', end)
  output.setEncoding('utf8')
  output.on('data', (chunk) => {
    const messages = (buffer + chunk).split('\0')
    buffer = messages.pop()
    for (const part of messages) {
      if (!part) continue
      const response = JSON.parse(part)
      const item = pending.get(response.id)
      if (!item) continue
      pending.delete(response.id)
      if (response.error) item.reject(Error(item.method + ' failed (' + response.error.code + ')'))
      else item.resolve(response.result)
    }
  })
  return (method, params = {}, sessionId = undefined) =>
    new Promise((resolve, reject) => {
      if (closed || !alive(child)) return reject(Error('The disposable browser has exited.'))
      const id = ++seq
      const timer = setTimeout(() => {
        pending.delete(id)
        reject(Error(method + ' timed out'))
      }, 4500)
      pending.set(id, {
        method,
        resolve: (r) => {
          clearTimeout(timer)
          resolve(r)
        },
        reject: (e) => {
          clearTimeout(timer)
          reject(e)
        },
      })
      input.write(JSON.stringify({ id, method, params, sessionId }) + '\0')
    })
}

function probe(root, env) {
  const ps = path.join(process.env.SystemRoot, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe')
  const child = spawn(
    ps,
    ['-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'RemoteSigned', '-File', path.join(resources, 'browser-window.ps1')],
    {
      cwd: root,
      windowsHide: true,
      env,
      stdio: ['pipe', 'pipe', 'pipe'],
    }
  )
  const lines = createInterface({ input: child.stdout })
  const received = []
  let failed = false
  child.on('error', () => {
    failed = true
  })
  child.stdin.on('error', () => {
    failed = true
  })
  lines.on('line', (line) => received.push(line))
  child.stderr.on('data', () => {
    failed = true
  })
  async function receive() {
    return waitFor(() => {
      if (failed || !alive(child)) throw Error('Unable to inspect the new browser HWND.')
      return received.shift()
    }, 'new browser window probe')
  }
  return {
    async ready() {
      if ((await receive()) !== 'ready') throw Error('Unexpected native probe response.')
    },
    async sample() {
      child.stdin.write('ping\n')
      return JSON.parse(await receive())
    },
    async stop() {
      child.stdin.end()
      await stopChild(child)
    },
  }
}
function flags(profile, width, height) {
  return [
    '--user-data-dir=' + profile,
    '--no-startup-window',
    '--remote-debugging-pipe',
    '--window-position=10800,224',
    '--window-size=' + width + ',' + height,
    '--no-first-run',
    '--no-default-browser-check',
    '--disable-first-run-ui',
    '--disable-sync',
    '--disable-extensions',
    '--disable-default-apps',
    '--disable-background-mode',
    '--disable-background-networking',
    '--disable-component-update',
    '--no-pings',
    '--disable-domain-reliability',
    '--metrics-recording-only',
    '--disable-breakpad',
    '--noerrdialogs',
    '--disable-features=MediaRouter,OptimizationHints,AutofillServerCommunication,Translate,msEdgeSidebarV2',
    '--host-resolver-rules=MAP * ~NOTFOUND',
    '--proxy-server=http://127.0.0.1:1',
    '--proxy-bypass-list=<-loopback>',
  ]
}

export async function withBrowserFixture(run, { browser = 'chrome', compact = false } = {}) {
  const exe = await executable(browser)
  await mkdir(output, { recursive: true })
  if (
    (await realpath(output)) !==
    path.join(await realpath(repo), 'target', 'browser-fixture')
  )
    throw Error('Unexpected browser fixture root.')
  const root = path.join(output, randomUUID())
  await mkdir(root)
  const token = randomUUID()
  const title = 'Nooked QA ' + token
  const testFile = path.join(root, 'desk.html')
  const url = pathToFileURL(testFile).href
  const channel = path.join(root, 'channel')
  const environment = privateEnvironment(root)
  let child,
    cdp,
    native,
    driver,
    verified = false
  try {
    for (const part of [
      'profile',
      'channel',
      'tmp',
      'home',
      'home/AppData',
      'home/AppData/Local',
      'home/AppData/Roaming',
    ])
      await mkdir(path.join(root, part))
    const source = await readFile(path.join(resources, 'browser.html'), 'utf8')
    await writeFile(testFile, source.replace('@@TOKEN@@', token))
    const width = compact ? 800 : 1100,
      height = compact ? 560 : 720
    child = spawn(exe, flags(path.join(root, 'profile'), width, height), {
      cwd: root,
      env: environment,
      windowsHide: true,
      stdio: ['ignore', 'ignore', 'ignore', 'pipe', 'pipe'],
    })
    cdp = connect(child)
    const { processInfo } = await cdp('SystemInfo.getProcessInfo')
    if (!processInfo.some((proc) => proc.type === 'browser' && proc.id === child.pid))
      throw Error('Refusing an unexpected process.')
    if (!(await lstat(path.join(root, 'profile', 'Default')).catch(() => null))?.isDirectory())
      throw Error('Unexpected browser profile.')
    verified = true
    const env = Object.freeze({
      NOOKEN_QA_T3_PID: String(child.pid),
      NOOKEN_QA_T3_EXE: exe,
      NOOKEN_QA_T3_DIR: channel,
      NOOKEN_QA_T3_TOKEN: token,
      NOOKEN_QA_APP: browser,
    })
    native = probe(root, {
      ...environment,
      ...env,
      PSExecutionPolicyPreference: process.env.PSExecutionPolicyPreference,
    })
    await native.ready()
    const { targetId } = await cdp('Target.createTarget', {
      url,
      newWindow: true,
      background: true,
      left: 10800,
      top: 224,
      width,
      height,
    })
    const { sessionId } = await cdp('Target.attachToTarget', { targetId, flatten: true })
    const call = (method, params) => cdp(method, params, sessionId)
    await call('Network.enable')
    await call('Network.setBlockedURLs', { urls: ['http://*', 'https://*', 'ws://*', 'wss://*'] })
    await call('Network.emulateNetworkConditions', {
      offline: true,
      latency: 0,
      downloadThroughput: 0,
      uploadThroughput: 0,
    })
    await waitFor(async () => {
      const { targetInfo: t } = await cdp('Target.getTargetInfo', { targetId })
      return t.type === 'page' && t.url === url && t.title === title
    }, 'isolated QA document')
    const window = await waitFor(async () => {
      const s = await native.sample()
      return s.hwnd ? s : null
    }, 'the fixture HWND')
    driver = await makeDriver({ channel, token, title, url, call, native, child, cdp, window })
    return await run({ env, ...driver.api })
  } finally {
    if (driver) await driver.stop()
    if (native) await native.stop()
    if (verified && alive(child)) await cdp('Browser.close').catch(() => {})
    await stopChild(child)
    const real = await realpath(root)
    if (path.dirname(real) !== (await realpath(output)) || path.basename(real) !== path.basename(root))
      throw Error('Unsafe output directory.')
    await rm(real, { recursive: true, force: true, maxRetries: 8, retryDelay: 225 })
  }
}

async function makeDriver({ channel, token, title, url, call, native, child, cdp, window }) {
  const stateFile = path.join(channel, 'state.json')
  const request = path.join(channel, 'request.json')
  const next = path.join(channel, 'state.tmp')
  const source = JSON.stringify(url)
  const expectedTitle = JSON.stringify(title)
  const inspect = `(()=>{
        if(location.href!==${source}||document.title!==${expectedTitle})return null
        const el=id=>document.getElementById(id)
        const center=id=>{
            const rect=el(id).getBoundingClientRect()
            return {x:Math.round(rect.left+rect.width/2),y:Math.round(rect.top+rect.height/2)}
        }
        return {
            text:el('draft').value,
            clicks:Number(el('clicks').textContent),
            shortcuts:Number(el('shortcuts').textContent),
            client:{width:innerWidth,height:innerHeight},pixelRatio:devicePixelRatio,
            domFocused:document.hasFocus(),visibility:document.visibilityState,offline:!navigator.onLine,
            clickPoint:center('counter'),draftPoint:center('draft'),
            draftFocused:document.activeElement===el('draft'),focusedElement:document.activeElement?.id??''
        }
    })()`
  async function documentState() {
    const { result } = await call('Runtime.evaluate', { expression: inspect, returnByValue: true })
    if (!result.value) throw Error('Unexpected page in the fixture browser.')
    return result.value
  }
  let current = {}
  async function publish(data) {
    await writeFile(next, JSON.stringify(data))
    for (let n = 0; ; n++) {
      try {
        await rename(next, stateFile)
        break
      } catch (e) {
        if (n === 6 || !['EBUSY', 'EPERM', 'EACCES'].includes(e.code)) throw e
        await delay(20)
      }
    }
    current = data
  }
  async function action({ op, text }) {
    if (op === 'close') {
      if (alive(child)) await cdp('Browser.close').catch(() => {})
      await waitFor(() => !alive(child), 'fixture close', 3500)
    }
    if (!alive(child)) {
      if (!['close', 'ping'].includes(op)) throw Error('The browser fixture is closed.')
      return {
        ...current,
        closed: true,
        hwnd: 0,
        bounds: null,
        active: false,
        focused: false,
        domFocused: false,
        draftFocused: false,
        focusedElement: '',
        visible: false,
        enabled: false,
        minimized: false,
        maximized: false,
      }
    }
    const page = await documentState()
    if (op === 'type' || op === 'shortcut') {
      const { result } = await call('Runtime.evaluate', {
        expression: `location.href===${source} && document.title===${expectedTitle} && (document.getElementById('draft').focus(), document.activeElement.id==='draft')`,
        returnByValue: true,
      })
      if (!result.value) throw Error('Draft focus failed.')
      if (op === 'type') {
        if (typeof text !== 'string' || text.length > 4096) throw Error('Expected a short test string.')
        await call('Input.insertText', { text })
      } else {
        for (const type of ['keyDown', 'keyUp']) {
          await call('Input.dispatchKeyEvent', {
            type,
            code: 'KeyB',
            key: 'b',
            windowsVirtualKeyCode: 66,
            modifiers: 2,
          })
        }
      }
    } else if (op === 'click') {
      for (const type of ['mousePressed', 'mouseReleased']) {
        await call('Input.dispatchMouseEvent', { ...page.clickPoint, type, button: 'left', clickCount: 1 })
      }
    } else if (op !== 'ping') throw Error('Unsupported browser fixture command.')
    const dom = op === 'ping' ? page : await documentState()
    const geometry = await native.sample()
    if (
      geometry.hwnd !== window.hwnd ||
      !(geometry.title === title || geometry.title.startsWith(title + ' - '))
    )
      throw Error('The native fixture identity changed.')
    return {
      ...geometry,
      focused: geometry.active,
      nativeTitle: geometry.title,
      title,
      ...dom,
      pid: child.pid,
      closed: false,
      ready: true,
    }
  }
  await publish({ ...(await action({ op: 'ping' })), ok: true, error: '', id: 0 })
  let stopping = false,
    active = null,
    number = 1_000_000
  async function tick() {
    const file = await lstat(request).catch(() => null)
    if (!file?.isFile() || file.size > 32768) return
    const req = await readFile(request, 'utf8')
      .then(JSON.parse)
      .catch(() => null)
    if (req?.token !== token || !Number.isSafeInteger(req.id) || req.id < 1 || req.id === current.id) return
    let reply
    try {
      reply = { ...(await action(req)), id: req.id, ok: true, error: '' }
    } catch (e) {
      reply = { ...current, id: req.id, ok: false, error: e.message }
    }
    await publish(reply)
  }
  let failed
  const timer = setInterval(() => {
    if (stopping || active || failed) return
    active = tick()
      .catch((e) => {
        failed = e
      })
      .finally(() => {
        active = null
      })
  }, 55)
  async function command(op, params = {}) {
    const id = ++number
    await writeFile(request, JSON.stringify({ ...params, token, id, op }))
    const answer = await waitFor(
      () => {
        if (failed) throw failed
        return current.id === id && current
      },
      'browser fixture acknowledgement',
      6500
    )
    if (!answer.ok) throw Error(answer.error)
    return answer
  }
  return {
    api: { initial: current, command, state: async () => JSON.parse(await readFile(stateFile, 'utf8')) },
    async stop() {
      stopping = true
      clearInterval(timer)
      if (active) await active
    },
  }
}
async function verify({ env, initial, command, state }) {
  assert.equal(initial.pid, Number(env.NOOKEN_QA_T3_PID))
  assert.equal(initial.title, 'Nooked QA ' + env.NOOKEN_QA_T3_TOKEN)
  assert.ok(initial.hwnd > 0 && initial.visible && !initial.minimized && !initial.maximized)
  assert.ok(initial.bounds.x >= 10800 && initial.client.width > 300 && initial.client.height > 240)
  assert.ok(initial.offline && !initial.focused)
  assert.equal(initial.text, '')
  for (const point of [initial.draftPoint, initial.clickPoint]) {
    assert.ok(Number.isInteger(point.x) && point.x > 0 && point.x < initial.client.width)
    assert.ok(Number.isInteger(point.y) && point.y > 0 && point.y < initial.client.height)
  }
  assert.ok(initial.clickPoint.y > initial.draftPoint.y)
  const request = path.join(env.NOOKEN_QA_T3_DIR, 'request.json')
  await writeFile(request, JSON.stringify({ id: 1, op: 'close', token: randomUUID() }))
  await delay(160)
  assert.equal((await state()).id, 0)
  await writeFile(
    request,
    JSON.stringify({ id: 2, op: 'type', text: 'Tide pool', token: env.NOOKEN_QA_T3_TOKEN })
  )
  await waitFor(async () => (await state()).id === 2, 'the file protocol')
  const note = 'Tide pool · 北岸'
  const typed = await command('type', { text: ' · 北岸' })
  assert.equal(typed.text, note)
  assert.equal(typed.draftFocused, true)
  assert.equal(typed.focusedElement, 'draft')
  assert.equal((await command('shortcut')).shortcuts, 1)
  const clicked = await command('click')
  assert.equal(clicked.clicks, 1)
  assert.equal(clicked.focusedElement, 'counter')
  assert.equal(clicked.draftFocused, false)
  const final = await command('ping')
  assert.equal(final.hwnd, initial.hwnd)
  assert.deepEqual(final.bounds, initial.bounds)
  assert.equal(final.text, note)
  assert.equal(final.shortcuts, 1)
  assert.equal(final.clicks, 1)
  assert.ok(!final.focused && final.visible)
  assert.ok((await command('close')).closed)
}
if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const requested = process.argv
    .slice(2)
    .map((s) => s.replace(/^--/, ''))
    .filter((s) => Object.hasOwn(bins, s))
  const browsers = requested.length ? requested : ['chrome', 'edge']
  for (const browser of browsers) {
    await withBrowserFixture(verify, { browser, compact: process.argv.includes('--compact') })
    console.log(
      'PASS  ' + browser + ' · Private profile, HWND, offline DOM, draft, shortcut, click and cleanup.'
    )
  }
}
