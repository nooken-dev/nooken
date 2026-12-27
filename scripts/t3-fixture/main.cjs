// Runs only inside a fresh copy of the official Windows Electron binary.
const { app, BrowserWindow, Menu, ipcMain, screen, session } = require('electron')
const fs = require('node:fs')
const path = require('node:path')
const { setTimeout: delay } = require('node:timers/promises')

const token = process.env.NOOKEN_QA_T3_TOKEN
const titlebar = process.env.NOOKEN_QA_TITLEBAR === '1'
const root = path.resolve(__dirname, '../../..')
const channel = path.join(root, 'channel')
const title = 'Nooked QA ' + token
if (
  !/^[a-f0-9-]{36}$/.test(token) ||
  process.execPath !== process.env.NOOKEN_QA_T3_EXE ||
  process.env.NOOKEN_QA_T3_DIR !== channel ||
  process.execPath !== path.join(root, 'runtime', 'electron.exe')
) {
  process.exit(2)
}

for (const [key, folder] of Object.entries({
  appData: 'roaming',
  userData: 'user',
  sessionData: 'session',
  logs: 'logs',
  crashDumps: 'crashes',
  temp: 'tmp',
}))
  app.setPath(key, path.join(root, folder))
app.setName('Nooked QA')
app.on('window-all-closed', () => {}) // Preserve the final state until the driver exits.

const stateFile = path.join(channel, 'state.json')
const requestFile = path.join(channel, 'request.json')
const nextFile = path.join(channel, 'state.tmp')
const lease = path.join(channel, 'lease')
const alive = (w) => !!w && !w.isDestroyed()
const handle = (w) => (alive(w) ? Number(w.getNativeWindowHandle().readBigUInt64LE()) : 0)
let main, secondary, modal, placement
let timer,
  busy = false,
  dirty = true,
  ready = false,
  stopping = false
let id = 0,
  error = '',
  clicks = 0,
  shortcuts = 0,
  moveAttempts = 0
let documentState = { text: '', client: { width: 0, height: 0 } }
const changed = () => {
  dirty = true
}
function publish(data) {
  fs.writeFileSync(nextFile, JSON.stringify(data))
  fs.renameSync(nextFile, stateFile)
}
function snapshot() {
  const live = alive(main)
  return {
    ready,
    id,
    ok: !error,
    error,
    pid: process.pid,
    hwnd: handle(main),
    title: live ? main.getTitle() : title,
    bounds: live ? main.getBounds() : null,
    visible: live && main.isVisible(),
    minimized: live && main.isMinimized(),
    maximized: live && main.isMaximized(),
    focused: live && main.isFocused(),
    enabled: live && main.isEnabled(),
    closed: !live,
    modal: alive(modal) && modal.isVisible(),
    modalHwnd: handle(modal),
    secondary: alive(secondary) && secondary.isVisible(),
    secondaryHwnd: handle(secondary),
    secondaryTitle: alive(secondary) ? secondary.getTitle() : '',
    clicks,
    shortcuts,
    moveAttempts,
    titlebar,
    ...documentState,
  }
}
function count(which) {
  if (!alive(main)) return
  if (which === 'click') clicks++
  else shortcuts++
  main.webContents.send('totals', clicks, shortcuts)
  changed()
}
function create(role) {
  const primary = role === 'main'
  const dialog = role === 'modal'
  const windowTitle = title + (primary ? '' : dialog ? ' Dialog' : ' Two')
  const win = new BrowserWindow({
    ...placement,
    ...(primary ? {} : { width: 480, height: 320, x: placement.x + 40, y: placement.y + 42 }),
    // Native modal windows ignore showInactive(). Use a real owned
    // window and disable its parent explicitly, keeping OS focus alone.
    ...(dialog ? { parent: main } : {}),
    ...(primary && titlebar
      ? {
          titleBarStyle: 'hidden',
          titleBarOverlay: { height: 40, color: '#15484a', symbolColor: '#f2ffec' },
        }
      : {}),
    show: false,
    skipTaskbar: true,
    autoHideMenuBar: true,
    title: windowTitle,
    backgroundColor: '#fffdf5',
    webPreferences: {
      preload: path.join(__dirname, 'preload.cjs'),
      sandbox: true,
      contextIsolation: true,
      nodeIntegration: false,
      devTools: false,
      spellcheck: false,
      partition: 'isolated-fixture',
    },
  })
  if (dialog) {
    win.once('closed', () => {
      if (alive(main)) main.setEnabled(true)
    })
  }
  win.on('page-title-updated', (event) => event.preventDefault())
  for (const name of [
    'move',
    'resize',
    'focus',
    'blur',
    'show',
    'hide',
    'minimize',
    'restore',
    'maximize',
    'unmaximize',
    'closed',
  ])
    win.on(name, changed)
  const view = win.webContents
  view.setWindowOpenHandler(() => ({ action: 'deny' }))
  view.on('will-navigate', (event) => event.preventDefault())
  if (primary) {
    // Local accelerator only. Never register a global shortcut.
    view.on('before-input-event', (event, key) => {
      if (key.type === 'keyDown' && key.control && !key.shift && !key.alt && key.key.toLowerCase() === 'b') {
        event.preventDefault()
        count('shortcut')
      }
    })
  }
  return win
}
async function present(win, role) {
  await win.loadFile(path.join(__dirname, 'desk.html'), { query: { role } })
  if (role === 'main' && titlebar && alive(win)) {
    // Static local setup only. The native overlay owns the top-right caption
    // controls. The left action and the drag strip belong to the document.
    await win.webContents.executeJavaScript(`(() => {
      document.body.classList.add('custom-title')
      const count = document.getElementById('titleCount')
      document.getElementById('titleButton').addEventListener('click', () => {
        count.textContent = String(Number(count.textContent) + 1)
      })
    })()`)
  }
  if (alive(win)) win.showInactive()
  changed()
}
async function auxiliary(role, open) {
  let win = role === 'modal' ? modal : secondary
  if (!open) {
    if (alive(win)) win.destroy()
  } else if (!alive(win)) {
    win = create(role)
    if (role === 'modal') modal = win
    else secondary = win
    try {
      await present(win, role)
      if (role === 'modal' && alive(win) && alive(main)) main.setEnabled(false)
    } catch (error) {
      if (alive(win)) win.destroy()
      throw error
    }
  }
}
ipcMain.on('fixture-changed', (e) => {
  if (alive(main) && e.sender === main.webContents) changed()
})
ipcMain.on('fixture-action', (e, op) => {
  if (!alive(main) || e.sender !== main.webContents) return
  if (op === 'click') count('click')
  else if (op === 'modal' || op === 'secondary') auxiliary(op, true).catch(() => {})
})

// Only fixed local expressions are evaluated. Input is inserted as plain text,
// never interpolated into script or sent through system input or the clipboard.
async function observe() {
  if (alive(main) && !main.isMinimized()) {
    documentState = await main.webContents.executeJavaScript(
      `(()=>{
          const point = id => {const r=document.getElementById(id).getBoundingClientRect(); return {x:Math.round(r.left+r.width/2),y:Math.round(r.top+r.height/2)}}
          const titleHeight=document.getElementById('titlebar').offsetHeight
          return {text:document.getElementById("draft").value,client:{width:innerWidth,height:innerHeight},scale:devicePixelRatio,
            titleHeight, titlePoint:titleHeight ? point("titleButton") : null,
            dragPoint:titleHeight ? point("dragRegion") : null, titleClicks:Number(document.getElementById("titleCount").textContent),
            pixelRatio:devicePixelRatio, clickPoint:point("click"),draftPoint:point("draft"),draftFocused:document.activeElement.id==="draft",
            focusedElement:document.activeElement.id}
       })()`
    )
  }
}
async function input(req) {
  const view = main.webContents
  if (alive(modal)) return 'Dialog is open'
  const onBar = req.op === 'titleClick'
  if (onBar && !titlebar) return 'Title bar is disabled'
  const mouse = onBar || req.op === 'click'
  if (mouse) await observe()
  const total = () => (onBar ? documentState.titleClicks : mouse ? clicks : shortcuts)
  const before = total()
  if (mouse) {
    const pos = onBar ? documentState.titlePoint : documentState.clickPoint
    view.sendInputEvent({ type: 'mouseMove', ...pos })
    for (const type of ['mouseDown', 'mouseUp'])
      view.sendInputEvent({ type, button: 'left', clickCount: 1, ...pos })
  } else {
    await view.executeJavaScript('document.getElementById("draft").focus()')
    if (req.op === 'type') {
      if (typeof req.text !== 'string' || req.text.length > 4096) return 'Expected a short text value'
      await view.insertText(req.text)
    } else {
      for (const type of ['keyDown', 'keyUp'])
        view.sendInputEvent({ type, keyCode: 'B', modifiers: ['control'] })
    }
  }
  if (req.op === 'type') return
  // A renderer can be busy during docking. Wait for the real handler to
  // acknowledge this input, with no retries that could double the action.
  for (let n = 0; n < 50; n++) {
    if (onBar) await observe()
    if (total() > before) return
    await delay(20)
  }
  return 'The fixture did not receive its input'
}
async function perform(req) {
  if (req.op === 'quit') {
    stopping = true
    return
  }
  if (req.op === 'ping') return
  if (!alive(main)) return 'Closed'
  switch (req.op) {
    case 'move': {
      const target = main.getBounds()
      for (const key of ['x', 'y', 'width', 'height']) {
        if (!Object.hasOwn(req, key)) continue
        const value = req[key]
        if (
          !Number.isInteger(value) ||
          (['x', 'y'].includes(key) ? Math.abs(value) > 32000 : value < 100 || value > 8192)
        )
          return 'Invalid bounds'
        target[key] = value
      }
      // A host may immediately refit its child. Acknowledge the request and
      // report the observed bounds independently of the requested rectangle.
      main.setBounds(target, false)
      moveAttempts++
      break
    }
    case 'type':
    case 'click':
    case 'titleClick':
    case 'shortcut':
      return input(req)
    case 'secondary':
    case 'modal':
      if (typeof req.open !== 'boolean') return 'Expected open flag'
      await auxiliary(req.op, req.open)
      break
    case 'minimize':
      main.minimize()
      break
    case 'maximize':
      main.maximize()
      break
    case 'restore':
      if (main.isMinimized()) main.restore()
      if (main.isMaximized()) main.unmaximize()
      break
    case 'focus':
      main.focus()
      main.webContents.focus()
      break
    case 'close':
      if (alive(modal)) modal.destroy()
      main.close()
      break
    default:
      return 'Unsupported fixture command'
  }
  await delay(90)
}
function request() {
  // Ignore partial writes, stale acknowledgements and other runs' requests.
  const file = fs.lstatSync(requestFile, { throwIfNoEntry: false })
  if (!file?.isFile() || file.size > 32768) return
  try {
    const req = JSON.parse(fs.readFileSync(requestFile, 'utf8'))
    if (req.token === token && Number.isSafeInteger(req.id) && req.id > 0 && req.id !== id) return req
  } catch {}
}
async function tick() {
  if (busy) return
  busy = true
  try {
    if (!stopping) {
      const msg = request()
      if (msg) {
        try {
          error = (await perform(msg)) || ''
        } catch {
          error = 'Unable to execute fixture command'
        }
        id = msg.id
        changed()
      }
    }
    if (dirty) {
      dirty = false
      await observe()
      publish(snapshot())
    }
    if (stopping) {
      clearInterval(timer)
      setTimeout(() => app.quit(), 50)
    }
  } catch {
    changed()
  } finally {
    busy = false
  }
}

async function start() {
  Menu.setApplicationMenu(null)
  const isolated = session.fromPartition('isolated-fixture')
  isolated.setPermissionRequestHandler((_wc, _permission, reply) => reply(false))
  isolated.setPermissionCheckHandler(() => false)
  isolated.webRequest.onBeforeRequest((req, reply) => reply({ cancel: !req.url.startsWith('file:') }))
  // Choose an off-display start without examining any other application.
  const edge = Math.max(...screen.getAllDisplays().map((d) => d.bounds.x + d.bounds.width))
  const small = process.env.NOOKEN_QA_COMPACT === '1'
  placement = { x: Math.max(edge + 768, 6400), y: 230, width: small ? 744 : 1092, height: small ? 480 : 684 }
  main = create('main')
  await present(main, 'main')
  ready = true
  // A crashed owner cannot leave a fixture running indefinitely.
  setInterval(() => {
    const stamp = fs.statSync(lease, { throwIfNoEntry: false })
    if (!stamp || Date.now() - stamp.mtimeMs > 90000) app.quit()
  }, 5000).unref()
  timer = setInterval(tick, 65)
  await tick()
}
app
  .whenReady()
  .then(start)
  .catch((e) => {
    publish({ fatal: e.code || e.name })
    app.quit()
  })
