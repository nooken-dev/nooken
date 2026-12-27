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
    if (id !== 'player') {
      const path = id === 'hermes' ? '../../../plugins/hermes/godot/character/hermes_tripo.glb'
        : '../../../game/world/people/agents/' + id + '.glb'
      const glb = readFileSync(new URL(path, import.meta.url))
      const model = JSON.parse(glb.toString('utf8', 20, 20 + glb.readUInt32LE(12)))
      assert.deepEqual(nodes.filter(n => n.startsWith('Agent/')).sort(),
        model.skins[0].joints.map(j => 'Agent/' + model.nodes[j].name).sort())
      assert.deepEqual(model.meshes[0].extras.targetNames, ['BlinkL', 'BlinkR', 'Smile', 'Jaw'])
      for (const activity of ['search', 'read', 'reply', 'tool', 'confirm', 'balloon_attention']) assert.ok(rows[activity])
    }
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
      assert.equal(offsets.length, 31 + 11 * nodes.length, key)
      for (const offset of offsets) {
        assert.ok([1, take.frames].includes(sizes.get(offset)), key + ' has an invalid channel')
      }
    }
  }
})
