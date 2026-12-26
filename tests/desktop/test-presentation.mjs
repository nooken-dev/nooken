// The capture test uses a non-activating window and one disposable app.
// The separate keyboard test runs only on the isolated QA desktop.
import { spawn } from 'node:child_process'
import assert from 'node:assert/strict'
import { setTimeout as delay } from 'node:timers/promises'
import { fileURLToPath } from 'node:url'
import { withFixture } from './test-t3-fixture.mjs'
import { withQtFixture } from './test-qt-fixture.mjs'
import { withBrowserFixture } from './test-browser-fixture.mjs'

const browser = process.argv.includes('--edge') ? 'edge' : process.argv.includes('--chrome') ? 'chrome' : ''
const qt = process.argv.includes('--wechat')
const keys = process.argv.includes('--keys')
const interrupt = process.argv.includes('--interrupt')
const run = browser ? withBrowserFixture : qt ? withQtFixture : withFixture
if (keys) {
  assert.match(process.env.CHILD_LAB_NAME ?? '', /^NookenLab[a-f0-9]{32}$/)
  assert.ok(process.env.NOOKEN_QA_TEST_EXE, 'Start the isolated Rust focus launcher')
}
await run(async ({ env, initial, command }) => {
  const args = keys
    ? ['t3::presentation_test::keyboard']
    : ['test', '--offline', '--locked', '--manifest-path', 'platform/bridge/Cargo.toml', '--lib',
       't3::presentation_test::paint', '--']
  const child = spawn(keys ? process.env.NOOKEN_QA_TEST_EXE : 'cargo', [...args, '--ignored', '--exact', '--nocapture'], {
    cwd: fileURLToPath(new URL('../../', import.meta.url)),
    env: {
      ...process.env, ...env,
      ...(process.argv.includes('--offscreen') ? { NOOKEN_QA_OFFSCREEN: '1' } : {}),
      ...(interrupt ? { NOOKEN_QA_PARENT_EXIT: '1' } : {})
    },
    windowsHide: true, stdio: ['ignore','pipe','inherit']
  })
  let output = ''
  child.stdout.setEncoding('utf8')
  child.stdout.on('data', chunk => { output += chunk; process.stdout.write(chunk) })
  const result = await new Promise((resolve, reject) => {
    child.on('error', reject)
    child.on('close', resolve)
  })
  assert.equal(result, 0)
  assert.match(output, interrupt ? /Verified viewport before simulated exit/ : /test result: ok. 1 passed/)
  if (keys) assert.equal(output.match(/Focused app stage=true child=true/g)?.length, 2)
  let last = await command('ping')
  const end = Date.now() + 4600
  while (Date.now() < end && (!last.visible || JSON.stringify(last.bounds) !== JSON.stringify(initial.bounds))) {
    await delay(60)
    last = await command('ping')
  }
  assert.deepEqual(last.bounds, initial.bounds)
  assert.equal(last.hwnd, initial.hwnd, 'The original window survived')
  assert.ok(last.visible && !last.minimized && !last.maximized)
  console.log('After presentation, verified the original window and geometry.')
}, { browser, titlebar: process.argv.includes('--titlebar') })
