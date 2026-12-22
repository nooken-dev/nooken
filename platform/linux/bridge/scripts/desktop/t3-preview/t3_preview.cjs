// Entry point for one managed Electron main process. The pinned T3 builds
// identify which guest is controlled by an agent, a viewer or a recording.
const { createHash } = require('node:crypto')
const { patchCredentialStorage } = require('./t3_keyring.cjs')
const {
  existsSync,
  lstatSync,
  readFileSync,
  realpathSync,
  renameSync,
  unlinkSync,
  writeFileSync,
} = require('node:fs')
const { registerHooks } = require('node:module')
const { createConnection } = require('node:net')
const { dirname, join } = require('node:path')
const { pathToFileURL } = require('node:url')

const desktopDigests = new Set([
  '12eb8ce6df0523c6e8942125fd28314250e3f56ec8e26eb71b19957f61e59abc',
  'd2ecc8c7edd6ebb4a052667c0d0ecd9083e3bcd9483f3e0b00ffeaad3a3fd8fe',
])
const socketPath = process.env.PUFFIN_T3_PREVIEW_SOCKET
const pointers = new WeakMap()

// Only T3's agent pointer channel reaches here. Keep the latest viewport
// point for each guest. Never listen to page or desktop mouse coordinates.
function pointer(tab, phase, x, y) {
  if ((phase === 'move' || phase === 'click') && Number.isFinite(x) && Number.isFinite(y)) {
    pointers.set(tab, { phase, x, y, time: performance.now() })
  }
}

// T3 draws its cursor above the webview. Reproduce the tip and click pulse
// on the outgoing copy only, using the same CSS coordinate and zoom mapping.
const arrow = [
  '##',
  '#.##',
  '#...#',
  '#....##',
  '#......#',
  '#.......##',
  '#.........#',
  '#..........##',
  '#............#',
  '#.............##',
  '#...............#',
  '#.........#######',
  '#.....#...#',
  '#....###...#',
  '#...#  #...#',
  '#..#    #...#',
  '#.#     #...#',
  '##       #...#',
  '         #..##',
  '          ##',
]
function drawPointer(data, width, height, event, scale) {
  const x = Math.round(event.x * scale)
  const y = Math.round(event.y * scale)
  if (!(x >= 0 && x < width && y >= 0 && y < height)) return
  const age = performance.now() - event.time
  const pixel = (dx, dy, b, g, r, opacity) => {
    const u = x + dx
    const v = y + dy
    if (u < 0 || u >= width || v < 0 || v >= height) return
    const offset = 4 * (v * width + u)
    data[offset] += (b - data[offset]) * opacity
    data[offset + 1] += (g - data[offset + 1]) * opacity
    data[offset + 2] += (r - data[offset + 2]) * opacity
    data[offset + 3] += (255 - data[offset + 3]) * opacity
  }
  if (event.phase === 'click' && age < 700) {
    const fade = 1 - age / 700
    const radius = 26 - 18 * fade
    const bound = Math.ceil(radius + 3)
    for (let j = -bound; j <= bound; j++) {
      for (let i = -bound; i <= bound; i++) {
        const edge = Math.abs(Math.hypot(i, j) - radius)
        if (edge < 2.5) pixel(i, j, 61, 34, 17, Math.min(1, 2.5 - edge) * fade)
        if (edge < 1.6) pixel(i, j, 225, 255, 80, Math.min(1, 1.6 - edge) * fade)
      }
    }
  }
  const opacity = age < 700 ? 1 : 0.35
  for (let j = 0; j < arrow.length; j++) {
    for (let i = 0; i < arrow[j].length; i++) {
      if (arrow[j][i] === '#') pixel(i, j, 61, 34, 17, opacity)
      if (arrow[j][i] === '.') pixel(i, j, 255, 255, 255, opacity)
    }
  }
}

// Start only on recent agent input. T3 keeps agentUsed through a long wait
// (e.g. video) on that same document until turn end or release. A viewer
// taking over resets agentLedAt to -Infinity even before the turn ends.
function current(tabs, agentTurns, agentLedPage, active) {
  let selected
  for (const tab of tabs.values()) {
    const { threadId } = tab.key
    if (!tab.agentUsed || !agentTurns.has(threadId)) continue
    const guest = tab.debuggee.webContents
    const at = tab.agentLedAt
    if (!Number.isFinite(at) || guest.isDestroyed() || guest.getType() !== 'webview') continue
    const same = active?.tab === tab && active.guest === guest && active.navigation === tab.navigation
    if (!same && !agentLedPage(guest)) continue
    if (!selected || at > selected.at) selected = { guest, threadId, at, tab, navigation: tab.navigation }
  }
  return selected
}

function frame(image, threadId, event, zoom = 1) {
  if (image.isEmpty()) return
  const id = Buffer.from(threadId)
  if (id.length < 1 || id.length > 128) return
  const size = image.getSize()
  const scale = Math.min(1, 800 / size.width, 512 / size.height)
  const width = Math.max(1, Math.round(size.width * scale))
  const height = Math.max(1, Math.round(size.height * scale))
  if (scale < 1) image = image.resize({ width, height, quality: 'good' })
  const bgra = image.toBitmap()
  if (bgra.length !== 4 * width * height) return
  const header = Buffer.alloc(12)
  header.writeUInt32LE(width)
  header.writeUInt32LE(height, 4)
  header.writeUInt32LE(id.length, 8)
  const packet = Buffer.concat([header, id, bgra])
  if (event) drawPointer(packet.subarray(12 + id.length), width, height, event, zoom * scale)
  return packet
}

function observe(tabs, agentTurns, agentLedPage, isShown, syncPainting, path = socketPath) {
  const socket = createConnection(path)
  let active
  const select = () => current(tabs, agentTurns, agentLedPage, active)
  // T3 parks hidden guests completely offscreen. Use the same transient
  // painting lease as its screenshots and leave every other capture intact.
  const lease = {}
  let painting
  const paint = (tab) => {
    // T3 clears this set on every new document, including same-tab reloads.
    if (tab === painting && (!tab || tab.capturing.has(lease))) return
    if (painting?.capturing.delete(lease)) syncPainting(painting)
    painting = tab
    if (tab) {
      tab.capturing.add(lease)
      syncPainting(tab)
    }
  }
  let sent = false
  let pending
  let latest = -Infinity
  const clear = () => {
    if (sent && !socket.destroyed) socket.write(Buffer.alloc(8))
    sent = false
  }
  const release = () => {
    if (active) {
      pointers.delete(active.tab)
      if (!active.guest.isDestroyed()) active.guest.ipc.off('preview:human-input', human)
    }
    active = undefined
    pending = undefined
    paint()
    clear()
  }
  const revoke = () => {
    latest = performance.now()
    release()
  }
  // T3 reports trusted input in its guest. Only listen for the occurrence,
  // never the payload. Native focus distinguishes a local takeover from
  // agent input sent to a background page with emulated focus.
  const human = () => {
    if (active?.guest.isFocused()) revoke()
  }
  const timer = setInterval(async () => {
    try {
      const target = select()
      if (!target || target.at < latest) return release()
      latest = target.at
      const { guest, threadId, tab } = target
      target.shown = isShown(tab.key)
      if (!target.shown) {
        if (active?.tab === tab && active.shown) return revoke()
        for (const peer of tabs.values()) {
          if (peer !== tab && peer.key.threadId === threadId && isShown(peer.key)) return revoke()
        }
      }
      if (active?.tab !== tab || active.guest !== guest) {
        release()
        guest.ipc.on('preview:human-input', human)
      }
      active = target
      paint(target.shown ? undefined : tab)
      if (pending?.guest === guest && pending.navigation === target.navigation) return
      if (socket.writableLength || guest.isLoadingMainFrame()) return
      pending = target
      try {
        // A parked guest may need a few compositor frames to start drawing.
        // A missed frame must not withdraw its lease or lose an early click.
        const image = await guest
          .capturePage(undefined, { stayHidden: true, stayAwake: false })
          .catch(() => undefined)
        if (!image || image.isEmpty()) return
        if (pending !== target || socket.destroyed) return
        const now = select()
        if (now?.tab !== tab || now.guest !== guest || now.threadId !== threadId) return
        if (now.navigation !== target.navigation || now.at < latest) return
        if (target.shown && !isShown(tab.key)) return revoke()
        const event = pointers.get(tab)
        const packet = frame(image, threadId, event, event ? guest.getZoomFactor() : 1)
        if (packet) {
          socket.write(packet)
          sent = true
        }
      } finally {
        if (pending === target) pending = undefined
      }
    } catch {
      release()
    }
  }, 125)
  timer.unref()
  socket.on('error', () => socket.destroy())
  socket.once('close', () => {
    clearInterval(timer)
    release()
  })
}

// Runs only in T3's packaged main renderer. Use its own local environment
// and router, including for children and threads outside the visible sidebar.
// A successful route alone can be an unloaded or missing conversation.
async function chat(target, environmentId) {
  if (location.protocol !== 't3code:' || location.host !== 'app') return null
  const router = window.__TSR_ROUTER__
  if (!router || router.state.status !== 'idle') return null
  environmentId ||= await window.desktopBridge?.getHostEnvironmentId()
  const route = router.state.matches.at(-1)
  if (!environmentId || !route || route.routeId === '/welcome') return null
  const local =
    route.routeId === '/_chat/$environmentId/$threadId' &&
    route.params.environmentId === environmentId &&
    route.status === 'success'
  if (target && (!local || route.params.threadId !== target)) {
    await router.navigate({ to: '/$environmentId/$threadId', params: { environmentId, threadId: target } })
    return [environmentId, '']
  }
  // Side chats have their own canvas. Only the primary routed column has a
  // direct header. A maximized terminal or preview can hide that column.
  const canvas =
    local &&
    document.querySelector(
      'main [data-chat-column-maximized-away="false"]:has(> [data-chat-header]) [data-chat-canvas]'
    )
  const visible =
    canvas &&
    !canvas.closest('[data-side-chat-pane]') &&
    document.visibilityState === 'visible' &&
    canvas.checkVisibility({ opacityProperty: true, visibilityProperty: true })
  return [environmentId, visible ? route.params.threadId : '']
}

function selection(contents, directory = dirname(socketPath)) {
  const request = join(directory, 'select')
  const taken = join(directory, 'select.in')
  const selected = join(directory, 'selected')
  const stage = join(directory, 'selected.tmp')
  const valid = (id) => typeof id === 'string' && /^[a-zA-Z0-9_-]{1,128}$/.test(id)
  let busy = false
  let generation = 0
  let pending = ''
  let expires = 0
  let environment = ''
  let last
  let heartbeat = 0
  const publish = (id = '') => {
    if (id === last && (!id || performance.now() < heartbeat)) return
    try {
      writeFileSync(stage, id, { flag: 'wx', mode: 0o600 })
      renameSync(stage, selected)
      last = id
      heartbeat = performance.now() + 900
    } catch {
      // The game can remove this launch directory before Electron exits.
    }
  }
  const invalidate = () => {
    generation++
    publish()
  }
  contents.on('did-navigate-in-page', invalidate)
  contents.on('did-start-loading', invalidate)
  contents.on('render-process-gone', invalidate)
  const timer = setInterval(async () => {
    if (busy) return
    busy = true
    try {
      if (existsSync(request)) {
        invalidate()
        renameSync(request, taken)
        const info = lstatSync(taken)
        const id = info.isFile() && info.size <= 128 ? readFileSync(taken, 'utf8') : ''
        unlinkSync(taken)
        pending = valid(id) ? id : ''
        expires = info.mtimeMs + 8000
      }
      if (Date.now() > expires) pending = ''
      if (contents.isLoadingMainFrame() || !contents.getURL().startsWith('t3code://app/')) return publish()
      const version = generation
      const args = [pending, environment].map((value) => JSON.stringify(value)).join(',')
      const result = await contents.executeJavaScript(`(${chat})(${args})`)
      if (!result || !valid(result[0])) return publish()
      environment = result[0]
      pending = ''
      if (version !== generation || existsSync(request)) return publish()
      publish(valid(result[1]) ? result[1] : '')
    } catch {
      publish()
    } finally {
      busy = false
    }
  }, 150)
  timer.unref()
  contents.once('destroyed', () => {
    clearInterval(timer)
    invalidate()
  })
}

function start() {
  delete process.env.PUFFIN_T3_PREVIEW_SOCKET
  const resources = realpathSync(join(process.resourcesPath, 'original'))
  const archive = join(resources, 'app.asar')
  // Keep desktop entries, backend children and resources on their original paths.
  process.execPath = join(resources, '..', 't3code')
  Object.defineProperty(process, 'resourcesPath', { value: resources })
  require('electron').app.setAppPath(archive)
  const main = pathToFileURL(join(archive, 'apps/desktop/dist-electron/main.cjs')).href
  const hook = registerHooks({
    load(url, context, next) {
      const result = next(url, context)
      if (url !== main) return result
      hook.deregister()
      if (!desktopDigests.has(createHash('sha256').update(result.source).digest('hex'))) return result
      let source = result.source
      try {
        source = patchCredentialStorage(source, join(__dirname, 't3_keyring.cjs'))
      } catch {
        console.error('Puffin Bay could not adapt the pinned T3 credential store')
      }
      if (!socketPath) return { ...result, source }
      const anchor = 'return DesktopBrowserHost.of({'
      const mainWindow = 'yield* previewManager.setMainWindow(window);'
      const signal = 'const { threadId, tabId, phase, x, y } = command.value;'
      const host = 'tabs, agentTurns, agentLedPage, isShown, syncPainting'
      const helper = `require(${JSON.stringify(__filename)})`
      const call = `const puffin = ${helper}; puffin.observe(${host});`
      const relay = 'if (agentTurns.has(threadId)) puffin.pointer(tab, phase, x, y);'
      source = source
        .replace(mainWindow, () => `${mainWindow}${helper}.selection(window.webContents);`)
        .replace(signal, () => signal + relay)
      return { ...result, source: source.replace(anchor, () => call + anchor) }
    },
  })
  require(archive)
}

module.exports = { current, frame, observe, pointer, selection }
if (process.type === 'browser') start()
