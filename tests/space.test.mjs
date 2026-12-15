import { test } from 'node:test'
import assert from 'node:assert/strict'
import { initial, relocate, zone, scenePoint, linkGroup, cluster, cleanUrl } from '../game/space.js'
import { supported, surface, traversable, onBridge, ground } from '../game/land.js'

const near = (a, b) => assert.ok(Math.abs(a - b) < 1e-7, a + ' differs from ' + b)
const position = (x, z) => ({ x, z, y: supported(x, z) })
test('the original file is preserved when its copy moves into a chest and back out', async () => {
  const objects = initial(),
    [chest, file] = objects
  const stored = relocate(objects, [file.id], chest, 0, chest)
  const inside = stored[1]
  assert.equal(inside.inside, chest.id)
  assert.equal(zone(inside, stored), chest.name)
  const moved = relocate(stored, [chest.id], position(2, 9), Math.PI * 0.25)
  assert.equal(moved[1], inside)
  const finalPoint = scenePoint(inside, moved)
  near(finalPoint.y, moved[0].y + inside.y)
  near(Math.hypot(finalPoint.x - 2, finalPoint.z - 9), Math.hypot(inside.x, inside.z))
  const outside = relocate(moved, [file.id], position(3, 3))
  assert.equal(outside[1].inside, null)
  assert.equal(await outside[1].blob.text(), await file.blob.text())
  assert.equal(outside[1].z, 3)
  assert.equal(file.inside, undefined)
})
test('a group rotates about its first prop and retains spacing', () => {
  const objects = initial(),
    [, a, b] = objects,
    ids = [a.id, b.id]
  const linked = linkGroup(objects, ids)
  assert.deepEqual(cluster(linked, b.id), ids)
  const [, c, d] = relocate(linked, ids, position(4, 12), Math.PI / 2)
  near(c.x, 4)
  near(c.z, 12)
  near(d.x - c.x, b.z - a.z)
  near(d.z - c.z, a.x - b.x)
  assert.deepEqual(cluster(linkGroup(linked, ids), b.id), [b.id])
})
test('slot assignment reuses gaps without merging identical filenames', () => {
  const [chest, book] = initial()
  const all = [chest, ...Array.from({ length: 13 }, (_, i) => ({ ...book, id: String(i) }))]
  const full = relocate(
    all,
    all.slice(1, 13).map((o) => o.id),
    chest,
    0,
    chest
  )
  assert.equal(new Set(full.slice(1, 13).map((o) => o.slot)).size, 12)
  assert.throws(() => relocate(full, ['12'], chest, 0, chest), /full/)
  const out = relocate(full, ['6'], position(4, 13))
  const next = relocate(out, ['12'], chest, 0, chest)
  assert.equal(next.at(-1).slot, 6)
  assert.throws(() => relocate(next, [chest.id], chest, 0, chest), /container/)
})
test('lifting, setting down and restoring the spatial address preserves height', () => {
  const objects = initial(),
    file = objects[1]
  const at = position(3.62, 9.97)
  const raised = relocate(objects, [file.id], { ...at, y: at.y + 1.21 })
  near(raised[1].y, at.y + 1.21)
  const down = relocate(raised, [file.id], at)
  near(down[1].y, at.y)
  near(down[1].x, at.x)
})
test('bridge traverses the stream, and water and buildings block walking', () => {
  assert.ok(onBridge(0, -5.45))
  assert.ok(surface(0, -5.45) > ground(0, -5.45))
  for (let i = -5; i <= 5; i += 0.17) assert.ok(traversable(i, -5.45))
  assert.ok(!traversable(0, -11))
  assert.ok(!traversable(10.14, -3.46))
  assert.ok(traversable(0, 12))
})
test('web lantern accepts HTTP(S) and search, excludes local and executable URLs', () => {
  assert.equal(cleanUrl('example.org'), 'https://example.org/')
  assert.equal(cleanUrl('find fiddleheads'), 'https://duckduckgo.com/?q=find%20fiddleheads')
  for (const bad of ['file:///C:/', 'javascript:void(0)', 'data:text/plain,hi', ''])
    assert.throws(() => cleanUrl(bad))
})
