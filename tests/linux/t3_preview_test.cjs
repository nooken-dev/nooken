// Run with node --test tests/linux/t3_preview_test.cjs. No profiles, pages or providers.
const assert = require('node:assert/strict')
const { execFileSync } = require('node:child_process')
const { EventEmitter, once } = require('node:events')
const { mkdtempSync, rmSync, writeFileSync } = require('node:fs')
const { createServer } = require('node:net')
const { tmpdir } = require('node:os')
const { join } = require('node:path')
const { test } = require('node:test')
const { setTimeout: delay } = require('node:timers/promises')
const helper = join(__dirname, '../../platform/linux/bridge/scripts/desktop/t3-preview/t3_preview')

function tab(threadId, at, type = 'webview') {
  return {
    key: { threadId },
    agentUsed: true,
    agentLedAt: at,
    capturing: new Set(),
    navigation: 0,
    debuggee: {
      webContents: {
        ipc: new EventEmitter(),
        isDestroyed: () => false,
        getType: () => type,
        isLoadingMainFrame: () => false,
      },
    },
  }
}

function image(width, height) {
  return {
    isEmpty: () => false,
    getSize: () => ({ width, height }),
    resize: (size) => image(size.width, size.height),
    toBitmap: () => Buffer.alloc(width * height * 4, Buffer.from([7, 20, 92, 255])),
  }
}

test('only the most recently driven preview guest of an active turn is eligible', () => {
  const { current } = require(helper + '.cjs')
  const manual = { ...tab('qa', 9), agentUsed: false }
  const older = tab('qa', 1)
  const newest = tab('qa', 3)
  const tabs = [manual, tab('qa', 10, 'window'), tab('qa', 11, 'browserView'), tab('idle', 12), newest, older]
  const turns = new Set(['qa'])
  assert.equal(current(tabs, turns, () => true).guest, newest.debuggee.webContents)
  assert.equal(current(tabs, turns, () => false), undefined)
  turns.clear()
  assert.equal(current(tabs, turns, () => true), undefined)
})

test('a long wait retains only that controlled document and stops on viewer takeover', () => {
  const { current } = require(helper + '.cjs')
  const player = tab('qa', 42)
  const turns = new Set(['qa'])
  const recent = current([player], turns, () => true)
  const afterFiveSeconds = () => current([player], turns, () => false, recent)
  assert.equal(afterFiveSeconds().tab, player)
  player.agentLedAt = -Infinity
  assert.equal(afterFiveSeconds(), undefined)
  player.agentLedAt = 43
  player.navigation++
  assert.equal(afterFiveSeconds(), undefined)
})

test('only reported pointer positions get stamped on the outgoing copy, scaled by viewport zoom', () => {
  const { frame } = require(helper + '.cjs')
  const source = image(1600, 800)
  const event = { phase: 'move', x: 120, y: 80, time: performance.now() }
  const raw = frame(source, 'qa')
  const move = frame(source, 'qa', event, 1.5)
  const click = frame(source, 'qa', { ...event, phase: 'click' }, 1.5)
  const pixel = (data, x, y) => [...data.subarray(14 + 4 * (800 * y + x), 18 + 4 * (800 * y + x))]
  assert.deepEqual(pixel(raw, 90, 60), [7, 20, 92, 255])
  assert.deepEqual(pixel(move, 90, 60), [61, 34, 17, 255])
  assert.deepEqual(pixel(move, 91, 61), [255, 255, 255, 255])
  assert.notDeepEqual(pixel(click, 82, 60), pixel(move, 82, 60))
  assert.deepEqual(frame(source, 'qa', { ...event, x: -1 }, 1.5), raw)
  assert.deepEqual(frame(source, 'qa'), raw)
})

test('frames keep aspect ratio, identity and raw BGRA pixels inside the wire limits', () => {
  const { frame } = require(helper + '.cjs')
  const sizes = [
    [1920, 1080, 800, 450],
    [480, 960, 256, 512],
    [4, 3, 4, 3],
  ]
  for (const [w, h, width, height] of sizes) {
    const data = frame(image(w, h), 'qa')
    assert.deepEqual([0, 4, 8].map((i) => data.readUInt32LE(i)), [width, height, 2])
    assert.equal(data.subarray(12, 14).toString(), 'qa')
    assert.deepEqual([...data.subarray(14, 18)], [7, 20, 92, 255])
    assert.equal(data.length, 14 + width * height * 4)
  }
  assert.equal(frame(image(4, 3), 'a'.repeat(129)), undefined)
  assert.equal(frame({ isEmpty: () => true }, 'qa'), undefined)
})

const linux = { skip: process.platform !== 'linux', timeout: 5000 }
async function fixture(t) {
  const dir = mkdtempSync(join(tmpdir(), 'puffin-preview-'))
  const socket = join(dir, 'sock')
  const server = createServer().listen(socket)
  t.after(() => {
    server.close()
    rmSync(dir, { recursive: true, force: true })
  })
  await once(server, 'listening')
  return { dir, socket, server }
}

test('a genuine hover survives cold frames, then local input or switching tabs revokes the feed', linux, async (t) => {
  const { observe, pointer } = require(helper + '.cjs')
  const { server, socket } = await fixture(t)
  const target = tab('qa', 1)
  const manual = { ...tab('qa', 2), agentUsed: false }
  const guest = target.debuggee.webContents
  const leases = []
  let manualShown = false
  let attempts = 0
  guest.isFocused = () => true
  guest.getZoomFactor = () => 1
  guest.capturePage = async () => {
    if (++attempts < 3) throw new Error('Waiting for paint')
    return image(32, 24)
  }
  pointer(target, 'move', 2, 1)
  const connected = once(server, 'connection')
  observe(
    [target, manual],
    new Set(['qa']),
    () => true,
    (key) => key === manual.key && manualShown,
    (tab) => leases.push(tab.capturing.size),
    socket
  )
  const [client] = await connected
  t.after(() => client.destroy())
  const frameSize = 14 + 32 * 24 * 4
  const read = async (bytes) => {
    let data
    while (!(data = client.read(bytes))) await once(client, 'readable')
    return data
  }
  const packet = await read(frameSize)
  const tip = 14 + (32 + 2) * 4
  assert.notDeepEqual([...packet.subarray(tip, tip + 4)], [7, 20, 92, 255])
  guest.ipc.emit('preview:human-input')
  assert.deepEqual(await read(8), Buffer.alloc(8))
  await delay(160)
  assert.equal(attempts, 3)
  target.agentLedAt = performance.now()
  const resumed = await read(frameSize)
  assert.deepEqual([...resumed.subarray(tip, tip + 4)], [7, 20, 92, 255])
  manualShown = true
  assert.deepEqual(await read(8), Buffer.alloc(8))
  assert.deepEqual(leases, [1, 0, 1, 0])
  assert.equal(guest.ipc.listenerCount('preview:human-input'), 0)
})

test('launch, reload and release stay local to the active guest', linux, async (t) => {
  const { dir, socket, server } = await fixture(t)
  const custom = join(dir, 'custom')
  writeFileSync(custom, '#!/bin/bash\nprintf "%s" "${PUFFIN_T3_PREVIEW_SOCKET:-none} $1"\n', { mode: 0o700 })
  const fallback = execFileSync('/bin/bash', [helper + '.sh', custom, 'qa arg'], {
    env: { ...process.env, PUFFIN_T3_PREVIEW_SOCKET: socket },
  })
  assert.equal(fallback.toString(), 'none qa arg')

  const target = tab('qa', 1)
  const existing = {}
  target.capturing.add(existing)
  const turns = new Set(['qa'])
  const seen = []
  const captures = []
  target.debuggee.webContents.capturePage = async () => {
    if (!captures.length) {
      captures.push(null)
      return image(4, 3)
    }
    return new Promise((resolve) => captures.push(resolve))
  }
  const waitForCapture = async (count) => {
    for (let i = 0; i < 150 && captures.length < count; i++) await delay(10)
    assert.equal(captures.length, count)
  }
  const { observe } = require(helper + '.cjs')
  const connected = once(server, 'connection')
  observe([target], turns, () => true, () => false, (tab) => seen.push(tab.capturing.size), socket)
  const [client] = await connected
  t.after(() => client.destroy())
  const packets = []
  client.on('data', (data) => packets.push(data))
  await waitForCapture(2)
  // Reload can strand the old request. The new document must still draw.
  target.capturing.clear()
  target.capturing.add(existing)
  target.navigation++
  await waitForCapture(3)
  captures[1](image(4, 3))
  await delay(20)
  turns.clear()
  await once(client, 'data')
  captures[2](image(4, 3))
  await delay(30)
  const wire = Buffer.concat(packets)
  assert.equal(wire.length, 14 + 4 * 3 * 4 + 8)
  assert.deepEqual(wire.subarray(-8), Buffer.alloc(8))
  assert.deepEqual(seen, [2, 2, 1])
  assert.deepEqual(target.capturing, new Set([existing]))
})
