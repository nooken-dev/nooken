// Run with node --test tests/linux/t3_selection_test.cjs. All routes are local fixtures.
const assert = require('node:assert/strict')
const { EventEmitter } = require('node:events')
const fs = require('node:fs')
const { tmpdir } = require('node:os')
const { join } = require('node:path')
const { test } = require('node:test')
const { setTimeout: delay } = require('node:timers/promises')
const { runInNewContext } = require('node:vm')
const { selection } = require('../../platform/linux/bridge/scripts/desktop/t3-preview/t3_preview.cjs')

async function until(predicate) {
  for (let i = 0; i < 100; i++) {
    if (predicate()) return
    await delay(20)
  }
  assert.fail('Timed out waiting for selection feedback')
}

function fixture(t) {
  const dir = fs.mkdtempSync(join(tmpdir(), 't3-route-'))
  const request = join(dir, 'select')
  const report = join(dir, 'selected')
  const contents = new EventEmitter()
  const navigated = []
  const router = {
    state: { status: 'idle', matches: [{ routeId: '/_chat/draft/$draftId' }] },
    navigate({ to, params }) {
      navigated.push([to, params.environmentId, params.threadId])
      router.state.status = 'pending'
    },
  }
  const document = {
    visibilityState: 'visible',
    rendered: false,
    querySelector: () => ({
      closest: () => document.sidePane,
      checkVisibility: () => document.rendered,
    }),
  }
  const window = {
    __TSR_ROUTER__: router,
    desktopBridge: { getHostEnvironmentId: async () => 'local' },
  }
  const location = { protocol: 't3code:', host: 'app' }
  contents.isLoadingMainFrame = () => false
  contents.getURL = () => 't3code://app/'
  contents.executeJavaScript = (code) => runInNewContext(code, { window, location, document })
  selection(contents, dir)
  t.after(() => {
    contents.emit('destroyed')
    fs.rmSync(dir, { recursive: true, force: true })
  })
  return {
    contents,
    document,
    navigated,
    report,
    request,
    selected: () => fs.existsSync(report) && fs.readFileSync(report, 'utf8'),
    show(threadId, environmentId = 'local') {
      router.state.status = 'idle'
      router.state.matches = [
        {
          routeId: '/_chat/$environmentId/$threadId',
          status: 'success',
          params: { environmentId, threadId },
        },
      ]
      contents.emit('did-navigate-in-page')
    },
  }
}

test('only a visible local conversation is reported after a worker click or manual navigation', async (t) => {
  const { show, document, navigated, selected, report, request } = fixture(t)
  await until(() => selected() === '')
  fs.writeFileSync(request, 'qa-child')
  await until(() => navigated.length === 1)
  assert.deepEqual(navigated, [['/$environmentId/$threadId', 'local', 'qa-child']])
  assert.equal(selected(), '')
  show('qa-child')
  await delay(210)
  assert.equal(selected(), '')
  document.sidePane = true
  document.rendered = true
  await delay(210)
  assert.equal(selected(), '')
  document.sidePane = false
  await until(() => selected() === 'qa-child')
  const first = fs.statSync(report).mtimeMs
  await until(() => fs.statSync(report).mtimeMs > first)
  show('qa-peer')
  assert.equal(selected(), '')
  await until(() => selected() === 'qa-peer')
  document.visibilityState = 'hidden'
  await until(() => selected() === '')
  document.visibilityState = 'visible'
  show('qa-peer', 'remote')
  await delay(210)
  assert.equal(selected(), '')
  assert.equal(navigated.length, 1)
})

test('invalid, expired and non-app selection requests cannot navigate the renderer', async (t) => {
  const { contents, request, navigated, selected } = fixture(t)
  for (const id of ['../other', 'qa\nchild', 'x'.repeat(129)]) {
    fs.writeFileSync(request, id)
    await until(() => !fs.existsSync(request))
  }
  const expired = request + '.tmp'
  fs.writeFileSync(expired, 'qa-old')
  fs.utimesSync(expired, 1, 1)
  fs.renameSync(expired, request)
  await until(() => !fs.existsSync(request))
  contents.getURL = () => 'about:blank'
  fs.writeFileSync(request, 'qa-child')
  await until(() => !fs.existsSync(request))
  assert.equal(selected(), '')
  assert.deepEqual(navigated, [])
})
