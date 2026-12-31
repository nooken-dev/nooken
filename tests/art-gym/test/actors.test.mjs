import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { gunzipSync } from 'node:zlib'
import { cast, clips } from '../actors-clips.mjs'

test('every actor, pose thumbnail and timeline marker resolves to recorded motion', () => {
  const raw = gunzipSync(readFileSync(new URL('../tracks/actors.bin', import.meta.url)))
  const start = raw.readUInt32LE(0) + 4
  const tracks = JSON.parse(raw.toString('utf8', 4, start))
  assert.deepEqual(Object.keys(tracks), cast.map(actor => actor.id))
  const sizes = new Map()
  for (let pos = start; pos < raw.length;) {
    const length = raw.readInt16LE(pos)
    assert.ok(length > 0)
    sizes.set((pos - start) / 2, length)
    pos += (length + 1) * 2
    assert.ok(pos <= raw.length, 'A channel runs beyond its recording')
  }
  for (const { id } of cast) {
    const { nodes, rows } = tracks[id]
    const takes = clips(id)
    assert.deepEqual(Object.keys(rows), takes.map(clip => clip.id))
    for (const required of ['idle', 'blink', 'wave', 'walk', 'run']) {
      assert.ok(rows[required], id + ' is missing ' + required)
    }
    for (const take of takes) {
      const key = id + ' / ' + take.id
      for (const frame of [take.poster, ...Object.keys(take.markers).map(Number)]) {
        assert.ok(Number.isInteger(frame) && frame >= 0 && frame < take.frames, key)
      }
      const offsets = rows[take.id]
      // 31 expression and target components, then a transform and visibility per joint.
      // Kitt also records three hair channels, the lip rim and both brow presses.
      const jointEnd = 31 + 11 * nodes.length
      assert.equal(offsets.length, jointEnd + (id === 'player' ? 6 : 0), key)
      if (id === 'player' && take.id === 'run') {
        for (const offset of offsets.slice(jointEnd, jointEnd + 3)) assert.equal(sizes.get(offset), take.frames)
      }
      if (id === 'player' && take.id === 'idle') {
        assert.equal(sizes.get(offsets.at(-3)), take.frames, 'curious expression')
        assert.equal(sizes.get(offsets[9]), 1, 'no pucker layered over the opening')
      }
      if (id === 'player' && take.id === 'work') {
        for (const side of ['L', 'R']) {
          const start = 31 + 11 * nodes.indexOf('Red_Index_2_' + side) + 3
          assert.ok(start >= 34 && offsets.slice(start, start + 4).some(o => sizes.get(o) === take.frames))
        }
      }
      for (const offset of offsets) {
        assert.ok([1, take.frames].includes(sizes.get(offset)), key + ' has an invalid channel')
      }
    }
  }
})
