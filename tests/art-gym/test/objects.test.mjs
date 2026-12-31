import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { build } from 'esbuild'
import { Box3, Texture } from 'three'
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js'
import { unzipSync } from 'three/addons/libs/fflate.module.js'
import { prepareObjects } from '../objects-build.mjs'
import { objects } from '../object-catalog.mjs'

const base = resolve(dirname(fileURLToPath(import.meta.url)), '../../..')
const read = path => readFileSync(join(base, path))

test('every library entry has an unambiguous selection and an authored style', () => {
  assert.equal(new Set(objects.map(item => item.id)).size, objects.length)
  for (const item of objects) {
    if (item.kind === 'messenger') assert.equal(item.path, 'tests/game/fixtures/messenger_art/messenger.glb')
    else assert.match(item.path, /^(game|plugins)\/.+\.glb$/)
    assert.ok(item.group && item.label && item.kind)
    assert.ok(Number.isInteger(item.styles) && item.styles > 0, item.id)
    assert.equal(item.angle.length, 2)
    assert.ok(item.angle.every(Number.isFinite))
    assert.equal(typeof item.motion, 'string')
  }
})

async function loadViewer(entry) {
  // Bundle as the browser does so the character adapter can read its source
  // tables as text. The test does not require an editor, GPU or user profile.
  const bundle = await build({
    absWorkingDir: base, entryPoints: ['tests/art-gym/' + entry], bundle: true, write: false,
    platform: 'node', format: 'esm', loader: { '.gd': 'text', '.gdshader': 'text' }
  })
  const viewer = await import('data:text/javascript;base64,' + Buffer.from(bundle.outputFiles[0].contents).toString('base64'))
  const loader = new GLTFLoader()
  // Verify embedded image signatures here. The browser provides image decoding.
  loader.register(parser => ({
    name: 'Embedded artwork',
    async loadTexture(index) {
      const image = parser.json.images[parser.json.textures[index].source]
      const bytes = await parser.getDependency('bufferView', image.bufferView)
      const body = Buffer.from(bytes)
      if (image.mimeType === 'image/jpeg') assert.equal(body.readUInt16BE(), 0xffd8)
      else {
        assert.equal(image.mimeType, 'image/png')
        assert.equal(body.toString('ascii', 1, 4), 'PNG')
      }
      return new Texture()
    }
  }))
  const io = {
    data: { objects: prepareObjects(base) },
    bytes: read,
    async image(path) {
      const bytes = read(path)
      if (path.endsWith('.jpg')) assert.equal(bytes.readUInt16BE(), 0xffd8)
      else assert.equal(bytes.toString('ascii', 1, 4), 'PNG')
      return new Texture()
    },
    async model(path) {
      const [file, member] = path.split('#')
      const bytes = member ? unzipSync(read(file))[member] : read(file)
      return loader.parseAsync(bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength), '')
    }
  }
  return { ...viewer, io }
}

test('the seated player keeps both hands on the keyboard when seeking', async () => {
  const { loadActor, io } = await loadViewer('actors.mjs')
  const actor = await loadActor({ id: 'player', label: 'Kitt' }, 0, io)
  const keyboard = actor.root.getObjectByName('Keyboard')
  assert.ok(keyboard)
  for (const frame of [54, 168, 26]) {
    actor.sample('work', frame)
    assert.ok(keyboard.parent.visible)
    const keys = new Box3().setFromObject(keyboard, true)
    const joints = actor.joints()
    for (const side of ['L', 'R']) {
      const wrist = joints['Red_Hand_' + side]
      const offset = wrist.y - keys.max.y
      assert.ok(offset > .04 && offset < .09, 'wrist height ' + offset)
      assert.ok(joints['Red_Forearm_' + side].y < wrist.y)
    }
    actor.sample('idle', 135)
    assert.equal(keyboard.parent.visible, false)
    assert.ok(Math.abs(actor.joints().Red_Root.y) < .001, 'cap joint does not move the scene')
    const head = actor.root.getObjectByName('KittFace')
    assert.ok(head.morphTargetInfluences[head.morphTargetDictionary.Gasp] > .4)
  }
  actor.dispose()
})

test('every object and style mounts, isolates its assembly and seeks both ways', async () => {
  const { loadObject, io } = await loadViewer('objects.mjs')
  const names = {
    moon_rover: ['moon_rover_Craft', 'rover_left', 'rover_right'],
    moon_habitat: ['moon_habitat_Craft', 'moon_habitat_Hatch'],
    office_elevator: ['office_elevator', 'Left', 'Right', 'First', 'Second'],
    lens: ['Lens', 'Glass'], umbrella: ['Shaft', 'Grip', 'Ribs', 'Canopy'],
    helmet: ['helmet_shell', 'helmet_visor'], curtain6: ['Curtain6']
  }
  const selections = objects.flatMap(item => Array.from({ length: item.styles }, (_, style) => ({ item, style })))
  for (const { item, style } of selections) {
    const subject = await loadObject(item, style, io)
    const label = item.id + ' style ' + style
    const sample = t => {
      subject.sample(t)
      subject.root.updateMatrixWorld(true)
      const bounds = new Box3().setFromObject(subject.root, true)
      assert.ok(!bounds.isEmpty() && Number.isFinite(bounds.max.length() + bounds.min.length()), label)
      return bounds
    }
    const first = sample(.73)
    sample(2.24)
    const again = sample(.73)
    assert.ok(first.min.distanceTo(again.min) + first.max.distanceTo(again.max) < .00001, label)
    if (names[item.kind]) {
      const parts = new Set()
      subject.root.traverse(node => { if (node.isMesh) parts.add(node.name) })
      assert.deepEqual(parts, new Set(names[item.kind]), label)
    }
    subject.dispose?.()
  }
})
