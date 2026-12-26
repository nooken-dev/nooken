import assert from 'node:assert/strict'
import test from 'node:test'
import { checkResident } from './residents.mjs'

// Tiny decoded meshes for the resident checks. The GLB reader has its own fixtures.
function fixture(kind = 'otter') {
  const names = ['Head', 'EyeL', 'LashL', 'BrowL', 'EyeR', 'LashR', 'BrowR',
    ...(kind === 'puffin' ? ['Beak'] : ['Smile', 'Joy'])]
  const nodes = names.map((name, mesh) => ({ name, mesh, translation: [0, 0, mesh * 0.01] }))
  nodes[0].children = nodes.slice(1).map(n => n.mesh)
  const eyes = {}
  const meshes = names.map(name => {
    const attributes = {
      POSITION: [[0, 0, 0], [0.01, 0, 0], [0, 0.01, 0]],
      NORMAL: Array.from({ length: 3 }, () => [0, 0, 1]),
      COLOR_0: Array.from({ length: 3 }, () => [128, 129, 128, 0]),
      TEXCOORD_1: Array.from({ length: 3 }, () => [0.5 / 64, 0.5])
    }
    eyes[name] = attributes
    return { primitives: [{ attributes }] }
  })
  function read(rows, name) {
    const color = name === 'COLOR_0'
    return { type: 'VEC' + rows[0].length, componentType: color ? 5121 : 5126,
      normalized: color, count: rows.length, row: i => rows[i] }
  }
  return { nodes, ...eyes, check: () => checkResident({ doc: { nodes, meshes }, read }, kind) }
}

test('checks both facial rigs and rejects a detached feature or lost shader channel', () => {
  fixture('puffin').check()
  const rig = fixture()
  rig.check()
  rig.nodes[0].children.pop()
  assert.throws(rig.check, /Joy.*Head/)
  const lost = fixture()
  delete lost.EyeL.COLOR_0
  assert.throws(lost.check, /EyeL.*COLOR_0/)
})

test('compares surfaces after placing each node in head space', () => {
  const rig = fixture()
  rig.nodes[2].translation = rig.nodes[1].translation
  assert.throws(rig.check, /duplicate faces.*EyeL.*LashL/)
})

test('detects a fold between rest, midpoint and closed poses', () => {
  const rig = fixture()
  rig.LashL.POSITION = [[0, 0, 0], [0.011, 0, 0], [0, 0.019, 0]]
  rig.LashL.COLOR_0 = [[128, 128, 128, 0], [28, 128, 128, 0], [128, 65, 128, 0]]
  // The two edges reverse at about 22% and 38% of the stroke.
  assert.throws(rig.check, /LashL.*triangle 0.*orientation/)
})

test('subdivision permits a rotating triangle whose coarse bound straddles zero', () => {
  const rig = fixture()
  rig.EyeL.COLOR_0 = [[128, 128, 128, 0], [88, 133, 128, 0], [120, 103, 128, 0]]
  rig.check()
})

test('tests each shading normal even when the projected triangle stays upright', () => {
  const rig = fixture()
  rig.EyeR.NORMAL[2] = [0.8, 0, 0.6]
  rig.EyeR.COLOR_0[1][2] = 160
  assert.throws(rig.check, /EyeR.*triangle 0.*orientation/)
})

test('includes the larger owl eyelid arch', () => {
  const rig = fixture('owl')
  rig.LashR.POSITION[2][1] = 0.016
  rig.LashR.COLOR_0[2][3] = 255
  assert.throws(rig.check, /LashR.*triangle 0.*orientation/)
})

test('uses the jaw opening implied by a smile, and checks the UV2 lip mask', () => {
  const rig = fixture()
  rig.Joy.POSITION[2][1] = 0.006
  rig.Joy.COLOR_0 = [[128, 118, 128, 0], [128, 118, 128, 0], [128, 118, 128, 255]]
  rig.check()
  rig.Smile.POSITION = [[0.02, 0, 0], [0.03, 0, 0], [0.03, 0.006, 0]]
  rig.Smile.TEXCOORD_1[2][0] = 0.875 / 64
  assert.throws(rig.check, /Smile.*triangle 0.*orientation/)
})
