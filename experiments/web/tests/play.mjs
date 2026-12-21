import { chromium } from 'playwright-core'
import { fileURLToPath } from 'node:url'
import path from 'node:path'
import { mkdir } from 'node:fs/promises'
import assert from 'node:assert/strict'
const dest = path.resolve(fileURLToPath(new URL('../../../target', import.meta.url)), process.argv[2] || 'web')
await mkdir(dest, { recursive: true })
const chrome = await chromium.launch({
  channel: process.env.BROWSER || 'chrome',
  headless: true,
  args: ['--enable-gpu', '--ignore-gpu-blocklist', '--enable-unsafe-swiftshader'],
})
try {
  const page = await chrome.newPage({ viewport: { width: 1536, height: 960 }, deviceScaleFactor: 1 })
  const errors = []
  page.on('pageerror', (e) => {
    errors.push(e.message)
    console.error(e)
  })
  page.on('console', (msg) => {
    if (msg.type() === 'error') console.error(msg.text().slice(0, 700))
  })
  page.setDefaultTimeout(6500)
  const url = process.env.GAME_URL || new URL('../GameOS.html', import.meta.url).href
  const wait = (ms) => page.waitForTimeout(ms)
  const shot = async (name) => {
    await wait(740)
    await page.screenshot({ path: path.join(dest, name + '.png') })
  }
  const press = (key) => page.keyboard.press(key)
  const items = () =>
    page.evaluate(
      () =>
        new Promise((resolve, reject) => {
          const db = indexedDB.open('gameos-mossfall', 1)
          db.onsuccess = () => {
            const read = db.result.transaction('props').objectStore('props').getAll()
            read.onsuccess = async () => {
              const data = await Promise.all(
                read.result.map(async (o) => ({ ...o, blob: await o.blob?.text() }))
              )
              db.result.close()
              resolve(data)
            }
            read.onerror = () => reject(read.error)
          }
        })
    )
  async function point(name, offset = 63) {
    const label = page.locator('.tag').filter({ hasText: name }).first()
    const r = await label.boundingBox()
    return [r.x + r.width / 2, r.y + r.height + offset]
  }
  async function drag(a, b) {
    await page.mouse.move(...a)
    await page.mouse.down()
    await page.mouse.move(...b, { steps: 15 })
    await page.mouse.up()
    await wait(360)
  }
  const ready = async () => {
    await page.waitForSelector('#loading', { state: 'detached', timeout: 18000 })
    await wait(260)
  }
  await page.goto(url)
  await ready()
  console.log(
    'Renderer',
    await page.evaluate(() => {
      const ctx = document.querySelector('canvas').getContext('webgl2')
      return ctx.getParameter(ctx.getExtension('WEBGL_debug_renderer_info').UNMASKED_RENDERER_WEBGL)
    })
  )
  await shot('world')
  const fps = await page.evaluate(async () => {
    const start = performance.now()
    for (let i = 0; i < 36; i++) await new Promise(requestAnimationFrame)
    return Math.round(36000 / (performance.now() - start))
  })
  console.log('36-frame sample', fps, 'fps')
  await press('h')
  await shot('overlook')
  await press('t')
  await wait(1100)
  await shot('dusk')
  await press('t')
  await press('h')
  await press('f')
  await wait(560)
  await shot('table')
  const welcome = await point('Welcome.txt'),
    caseXY = await point('Letters', 121)
  console.log('Drag', welcome, caseXY)
  const start = await items(),
    book = start.find((o) => o.name === 'Welcome.txt')
  const field = await point('Field notes.md')
  await page.keyboard.down('Shift')
  await page.mouse.click(...welcome)
  await page.mouse.click(...field)
  await page.keyboard.up('Shift')
  await press('Control+g')
  await wait(280)
  const group = (await items()).filter((o) => o.group)
  assert.equal(group.length, 2)
  assert.equal(group[0].group, group[1].group)
  await page.keyboard.down('Shift')
  await page.mouse.click(...welcome)
  await page.keyboard.up('Shift')
  await press('Control+g')
  await wait(275)
  assert.equal((await items()).filter((o) => o.group).length, 0)
  await drag(welcome, caseXY)
  const moved = (await items()).find((o) => o.id === book.id)
  console.log('Stored', moved.name, 'in', moved.inside)
  assert.equal(moved.inside, start.find((o) => o.name === 'Letters').id)
  await page.reload()
  await ready()
  await press('f')
  await wait(1300)
  const chest = await point('Letters', 118)
  await page.mouse.click(...chest)
  await page.mouse.move(101, 318)
  await wait(430)
  await shot('inside')
  await page.mouse.click(...(await point('Welcome.txt', 90)))
  await page.waitForSelector('#reader[open]')
  assert.equal(await page.locator('#paper textarea').inputValue(), book.blob)
  console.log('Text bytes verified after reload')
  await press('Escape')
  await press('Escape')
  await wait(860)
  await press('b')
  await page.locator('#address').fill('https://example.org/')
  await press('Enter')
  await page.waitForSelector('#frame:not([hidden])')
  assert.equal(await page.locator('#frame').getAttribute('src'), 'https://example.org/')
  if (process.env.LIVE_WEB)
    await page
      .frameLocator('#frame')
      .locator('body')
      .getByText(/Example Domain|This domain/)
      .first()
      .waitFor()
  console.log('Web URL', await page.locator('#frame').getAttribute('src'))
  await wait(750)
  await shot('web')
  await page.locator('#pin').click()
  await page.mouse.move(927, 624)
  await page.mouse.click(927, 624)
  await wait(500)
  assert.ok((await items()).some((o) => o.url === 'https://example.org/'))
  await page.locator('#upload').setInputFiles({
    name: 'My real file.txt',
    mimeType: 'text/plain',
    buffer: Buffer.from('arbitrary text, 123 ✓'),
  })
  await page.mouse.move(494, 558)
  await page.mouse.click(494, 558)
  await wait(380)
  const imported = (await items()).find((o) => o.name === 'My real file.txt')
  assert.equal(imported?.blob, 'arbitrary text, 123 ✓')
  async function locate(name) {
    await press('Control+f')
    await page.locator('#query').fill(name)
    await press('Enter')
    await wait(1100)
    assert.match(await page.locator('#title').textContent(), new RegExp(name))
  }
  await locate('My real file')
  await press('e')
  await page.locator('#reader[open]').waitFor()
  assert.equal(await page.locator('#paper textarea').inputValue(), imported.blob)
  await page.locator('#paper textarea').fill('Edited in the valley')
  await page.locator('#save').click()
  await wait(310)
  assert.equal((await items()).find((o) => o.id === imported.id)?.blob, 'Edited in the valley')
  await press('Home')
  await wait(800)
  const incoming = await page.evaluateHandle(() => {
    const data = new DataTransfer()
    data.items.add(new File(['Drag and drop copy'], 'Walk.txt', { type: 'text/plain' }))
    return data
  })
  await page.dispatchEvent('#world', 'drop', { dataTransfer: incoming, clientX: 694, clientY: 794 })
  await wait(490)
  assert.equal((await items()).find((o) => o.name === 'Walk.txt')?.blob, 'Drag and drop copy')
  await locate('Welcome.txt')
  await press('e')
  await page.locator('#reader[open]').waitFor()
  assert.equal(await page.locator('#paper textarea').inputValue(), book.blob)
  await press('Escape')
  await press('Home')
  await wait(780)
  await page.keyboard.down('w')
  await wait(1141)
  await page.keyboard.up('w')
  await page.mouse.move(672, 476)
  await page.mouse.down({ button: 'right' })
  await page.mouse.move(573, 502, { steps: 7 })
  await page.mouse.up({ button: 'right' })
  await shot('walk')
  console.log('Verified grouping, drag/drop, reload, search, editing, web pin, file import and movement.')
  assert.deepEqual(errors, [])
} finally {
  await chrome.close()
}
