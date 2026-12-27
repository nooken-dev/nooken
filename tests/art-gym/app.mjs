import { io, release } from './resources.mjs'
import { $, action, adjust, choices, heading, icon, options, picker, pressed, row, tag, Thumbnails, tile, toggle } from './ui.mjs'
import { cast, clips, loadActor } from './actors.mjs'
import { loadObject, objects } from './objects.mjs'
import { lamps, Studio, surfaces } from './studio.mjs'
import { Overlay } from './overlay.mjs'

const params = new URLSearchParams(location.hash.slice(1))
const turn = { id: 'turn', label: 'Turntable', frames: 360, poster: 0,
  markers: { 0: 'Start', 90: '90°', 180: '180°', 270: '270°' } }
const cameras = { body: 'Body', head: 'Head', face: 'Face', eyes: 'Eyes', mouth: 'Mouth', hand_l: 'Left palm', hand_r: 'Right palm', feet: 'Feet' }
const labels = { poses: 'Poses', rig: 'Rig', keys: 'Keys', inspect: 'Inspect', library: 'Library', compare: 'Compare', light: 'Lighting' }
const threeDigits = v => String(v).padStart(3, '0')
const loopIndex = (n, items) => (n + items.length) % items.length
const props = () => view === 'objects'
const collection = () => props() ? objects : cast
const current = () => props() ? object : actor
const chapter = () => props() ? 'library' : view === 'animation' ? 'keys' : 'poses'
const find = (list, id) => list.find(item => item.id === id || item.kind === id)
const load = (item, prop, style) => prop ? loadObject(item, style, io) : loadActor(item, style, io)
let view = params.has('object') ? 'objects' : (['face', 'animation'].includes(params.get('view')) ? params.get('view') : 'body')
let actor = find(cast, params.get('actor')) || find(cast, 'rabbit')
let object = find(objects, params.get('object')) || find(objects, 'computer') || objects[0]
let tab = chapter(), style = 0, tick = 0, speed = 1, takes = [], take
let overrides = {}, fields = [], baseYaw = 0, running = false, cycle = false, loop = true, spinning = false
let last = 0, remainder = 0, generation = 0, pending = false
let query = '', group = '', page = 0
let stage, sheet, overlay, messageTimer, stats, refreshKeys

function notify(words = '', error = false) {
  clearTimeout(messageTimer)
  $('status').textContent = words
  $('status').hidden = !words
  $('status').classList.toggle('problem', error)
  if (words && !error) messageTimer = setTimeout(() => notify(), 2800)
}

function fail(error) {
  pending = false
  document.body.dataset.ready = 'error'
  console.error(error)
  notify(error.message || String(error), true)
}

function remember() {
  const params = new URLSearchParams()
  if (props()) params.set('object', object.id)
  else {
    params.set('actor', actor.id)
    params.set('view', view)
  }
  params.set('clip', take.id)
  if (style) params.set('style', style)
  history.replaceState(null, '', '#' + params)
}

function objectTakes() {
  const list = [turn]
  if (object.motion) list.unshift({ id: 'action', label: object.motion, frames: 360, poster: 0,
    markers: { 0: '0 s', 60: '1 s', 120: '2 s', 180: '3 s', 240: '4 s', 300: '5 s' } })
  return list
}

async function mount(id, frame, sameCamera = false) {
  const job = ++generation
  stop()
  pending = true
  document.body.dataset.ready = 'loading'
  const item = current()
  style = Math.max(0, Math.min(item.styles - 1, Math.trunc(style) || 0))
  notify('Loading ' + item.label + '…')
  try {
    const subject = await load(item, props(), style)
    if (job !== generation) return release(subject)
    takes = props() ? objectTakes() : clips(item.id)
    stage.mount(subject, props())
    if (!sameCamera) frameSubject()
    overlay.marks.length = 0
    pending = false
    choose(id, frame)
    resize()
    notify()
    document.body.dataset.ready = 'yes'
  } catch (err) {
    if (job === generation) fail(err)
  }
}

function defaultClip() {
  if (props()) return ''
  if (view === 'animation') return 'walk'
  if (actor.id === 'player') return 'idle'
  return view === 'face' ? 'smile' : 'wave'
}

function selectView(next) {
  if (next === view || pending) return
  const previous = props()
  view = next
  tab = chapter()
  if (props() !== previous) {
    style = 0
    mount(defaultClip())
    return
  }
  frameSubject()
  choose(defaultClip())
}

function selectItem(item) {
  if (props()) {
    object = item
    if (!matches().includes(item)) { group = ''; query = '' }
  } else actor = item
  style = 0
  mount(props() ? '' : take.id)
}

function choose(id, frame, play = false) {
  if (pending) return
  stop()
  overrides = {}
  fields = []
  stats = refreshKeys = null
  if (props()) stage.yaw = baseYaw
  take = find(takes, id) || takes[0]
  running = play
  options($('clip'), takes.map(row => [row.id, row.label]), take.id)
  $('scrub').max = take.frames - 1
  markers()
  sample(frame ?? take.poster)
  controls(true)
  remember()
}

function sample(at) {
  if (pending || !take) return
  tick = Math.min(take.frames - 1, Math.max(0, Math.round(at)))
  if (props()) {
    if (take.id === 'turn') stage.yaw = baseYaw + tick
    stage.subject.sample(tick / 60)
  } else stage.subject.sample(take.id, tick, overrides)
  paint()
  reflect()
}

function paint() {
  if (pending || !stage.subject) return
  stage.draw()
  overlay.paint()
}

function resize() {
  const ratio = Math.min(window.devicePixelRatio || 1, 2)
  stage.resize($('screen').clientWidth, $('screen').clientHeight, ratio)
  overlay.resize($('scene').clientWidth, $('scene').clientHeight, ratio)
  paint()
  if (take) markers()
}

function frameSubject(part = view === 'face' ? 'face' : 'body') {
  spinning = false
  stage.frame(part, props() ? object.angle : view === 'animation' ? [29, 6] : [-12, 6])
  baseYaw = stage.yaw
  if (!pending && take) {
    if (take.id === 'turn') stage.yaw += tick
    paint()
    reflect()
  }
}

function stop() {
  running = cycle = spinning = false
  remainder = 0
  last = 0
  playIcon()
}

function playIcon() {
  const word = running ? 'Pause' : 'Play'
  $('play').replaceChildren(icon(word.toLowerCase()))
  $('play').title = word + ' (Space)'
  $('play').setAttribute('aria-label', $('play').title)
  pressed($('loop'), loop)
  pressed($('orbit'), spinning)
  if ($('cycle')) $('cycle').replaceChildren(icon(cycle ? 'pause' : 'play'), cycle ? 'Stop cycle' : 'Cycle poses')
}

function play() {
  if (running) stop()
  else {
    if (tick === take.frames - 1) sample(0)
    if (take.id === 'turn') spinning = false
    running = true
    playIcon()
  }
}

function seek(at) {
  stop()
  sample(at)
}

function sequence(dir, advance = false) {
  const next = takes[loopIndex(takes.indexOf(take) + dir, takes)]
  choose(next.id, advance ? 0 : next.poster, advance)
  cycle = advance
  playIcon()
}

function update(time) {
  requestAnimationFrame(update)
  if (pending || (!running && !spinning)) {
    last = 0
    return
  }
  const dt = last ? Math.min(.1, (time - last) / 1000) : 0
  last = time
  if (spinning) {
    stage.yaw += dt * 25
    paint()
    reflect()
  }
  if (!running) return
  remainder += dt * 60 * speed
  const delta = Math.floor(remainder)
  if (!delta) return
  remainder -= delta
  const next = tick + delta
  if (next >= take.frames) {
    if (cycle) return sequence(1, true)
    if (!loop) return seek(take.frames - 1)
  }
  sample(next % take.frames)
}

function reflect() {
  if (!take || pending) return
  $('time').textContent = 'F' + threeDigits(tick) + ' · ' + (tick / 60).toFixed(2) + 's'
  $('scrub').value = tick
  $('scrub').style.setProperty('--position', 100 * tick / (take.frames - 1) + '%')
  $('lens').value = stage.mm
  $('lens').disabled = stage.ortho
  $('zoom').value = Math.log2(stage.zoom)
  pressed($('ortho'), stage.ortho)
  for (const node of document.querySelectorAll('[data-angle]')) {
    pressed(node, Math.abs((stage.yaw - +node.dataset.angle) % 360) < .01)
  }
  let currentKey = -1
  for (const at in take.markers) if (+at <= tick) currentKey = +at
  for (const marker of $('markers').children) marker.classList.toggle('current', +marker.dataset.at === currentKey)
  refreshKeys?.(currentKey)
  stats?.()
  if (fields.length) {
    const pose = { ...stage.subject.pose(), ...overrides }
    for (const { field, key, axis } of fields) field.update(axis == null ? pose[key] : pose[key][axis])
  }
}

function markers() {
  const bar = $('markers')
  bar.replaceChildren()
  let last = -10
  for (const [at, label] of Object.entries(take.markers)) {
    const tickX = bar.clientWidth * +at / (take.frames - 1)
    const button = action(label, () => seek(+at))
    button.dataset.at = at
    bar.append(button)
    const x = Math.max(0, Math.min(bar.clientWidth - button.offsetWidth, tickX - button.offsetWidth / 2))
    button.style.left = x + 'px'
    button.style.setProperty('--tick', (tickX - x) + 'px')
    if (x < last + 6) button.hidden = true
    else last = x + button.offsetWidth
  }
}

function keyStep(dir) {
  const keys = Object.keys(take.markers).map(Number)
  if (dir < 0) keys.reverse()
  if (keys.length) seek(keys.find(k => (k - tick) * dir > 0) ?? keys[0])
}

function controls(scroll = false) {
  if (pending) return
  const tools = $('tools')
  const top = scroll ? 0 : tools.scrollTop
  $('title').textContent = props() ? 'Object Gym' : 'Character Gym'
  $('number').textContent = String(collection().indexOf(current()) + 1).padStart(2, '0')
  $('caption').textContent = ({ keys: 'Animation', inspect: 'Inspector', light: 'Lighting', compare: 'Compare', library: 'Collection' })[tab] || 'Controls'
  for (const node of document.querySelectorAll('[data-view]')) pressed(node, node.dataset.view === view)
  pressed($('light'), tab === 'light')
  pressed($('clay'), stage.mode === 'clay')
  $('blink').hidden = props()
  $('prev-subject').hidden = $('next-subject').hidden = !props()
  options($('subject'), collection().map(p => [p.id, props() ? p.label + '  ·  ' + p.group : p.label]), current().id)
  const tabs = props() ? ['library', 'inspect', 'compare'] : [chapter(), 'rig', 'inspect', 'compare']
  $('tabs').replaceChildren(...tabs.map(id => {
    const button = action(labels[id], () => openTab(id))
    pressed(button, tab === id)
    return button
  }))
  tools.replaceChildren()
  fields = []
  stats = refreshKeys = null
  sheet.jobs.length = 0
  const add = (...nodes) => tools.append(...nodes)
  if (tab === 'poses') poses(add)
  if (tab === 'keys') keys(add)
  if (tab === 'rig') rig(add)
  if (tab === 'inspect') inspect(add)
  if (tab === 'compare') compare(add)
  if (tab === 'light') light(add)
  if (tab === 'library') library(add)
  playIcon()
  reflect()
  tools.scrollTop = top
}

function openTab(id) {
  tab = id
  controls(true)
}

function quick(add) {
  const button = action('Draw-over', pen, 'soft grow', 'edit')
  pressed(button, overlay.pen)
  const line = row(button, action('Pin view', pin, 'soft grow', 'pin'))
  if (overlay.pen) line.append(toolButton('undo', 'Undo stroke', undo))
  add(line)
}

function toolButton(symbol, title, callback) {
  const b = action('', callback, 'stroke', symbol)
  b.title = title
  b.setAttribute('aria-label', title)
  return b
}

function focus(add) {
  add(heading('Camera focus'), choices(cameras, stage.focus, id => {
    frameSubject(id)
    controls()
  }, 'choice-grid'))
}

function wardrobe(add) {
  if (actor.id === 'player') {
    add(tag('hr'), heading('Hair & headwear'), choices({ Cap: 'Cap', Hair: 'Hair', 'Hide both': 'Hide both' },
      overrides.hair || 'Cap', hair => {
        overrides.hair = hair
        sample(tick)
        controls()
      }))
  } else finishes(add)
}

function poses(add) {
  const items = takes.filter(t => t.group === take.group)
  const cycleButton = action('Cycle poses', () => {
    if (cycle) return stop()
    choose(take.id, 0, true)
    cycle = true
    playIcon()
  }, 'solid grow', 'play')
  cycleButton.id = 'cycle'
  const groups = [...new Set(takes.map(t => t.group))]
  const groupMenu = picker('Pose group', groups.map(g => [g, g]), take.group, g => choose(takes.find(t => t.group === g).id))
  const grid = tag('div', 'cards')
  add(heading(view === 'face' ? 'Expressions' : 'Body poses', take.label),
    row(cycleButton, tag('span', 'meta', (takes.indexOf(take) + 1) + ' / ' + takes.length),
      toolButton('back', 'Previous pose', () => sequence(-1)), toolButton('forward', 'Next pose', () => sequence(1))),
    row(groupMenu, action('Compare', () => openTab('compare'), 'stroke'), action('Neutral', () => choose('idle'), 'stroke')), grid)
  items.forEach((t, i) => {
    const card = tile(t.label, t === take, t.group[0] + (i + 1), () => choose(t.id))
    grid.append(card)
    sheet.add(card, actor, false, style, t.id, t.poster, view === 'face' ? 'head' : 'body', [-9, 5])
  })
  quick(add)
  add(tag('hr'))
  focus(add)
  wardrobe(add)
}

function guides(add) {
  add(tag('hr'), heading('Pose guides'),
    toggle('Skeleton', overlay.rig, value => { overlay.rig = value; overlay.paint() }),
    toggle('Line of action', overlay.action, value => { overlay.action = value; overlay.paint() }))
}

function keys(add) {
  add(tag('h2', 'take', take.label), tag('span', 'meta', (take.frames / 60).toFixed(2) + ' s  ·  ' + take.frames + ' frames  ·  60 fps'),
    choices({ idle: 'At rest', walk: 'Walk', run: 'Run' }, take.id, id => choose(id, 0, true)),
    toggle('Follow pose', stage.follow, value => { stage.follow = value; paint() }), tag('hr'), heading('Pose references'))
  const grid = tag('div', 'cards small')
  for (const at of Object.keys(take.markers)) {
    const card = tile('F' + threeDigits(at), false, '', () => seek(+at))
    card.dataset.at = at
    grid.append(card)
    sheet.add(card, actor, false, style, take.id, +at, 'body', [62, 5])
  }
  const name = heading('')
  refreshKeys = key => {
    name.firstChild.textContent = take.markers[key] || 'Lead-in'
    for (const card of grid.children) {
      card.classList.toggle('selected', key === +card.dataset.at)
      card.setAttribute('aria-current', String(key === +card.dataset.at))
    }
  }
  add(grid, name, row(action('Previous key', () => keyStep(-1), 'grow soft', 'back'),
    action('Next key', () => keyStep(1), 'grow soft', 'forward')))
  guides(add)
  quick(add)
}

function rig(add) {
  focus(add)
  if (stage.subject.agent) guides(add)
  const section = (name, specs) => {
    add(tag('hr'), heading(name, action('Follow clip', () => {
      for (const [key] of specs) delete overrides[key]
      sample(tick)
      controls()
    }, 'soft', 'reload')))
    for (const [key, label, axis] of specs) {
      const gaze = key === 'gaze'
      const range = actor.id === 'player' ? .6 : 1
      const field = adjust(label, 0, value => {
        stop()
        if (axis == null) overrides[key] = value
        else {
          const vector = overrides[key] || [...stage.subject.pose()[key]]
          vector[axis] = value
          overrides[key] = vector
        }
        sample(tick)
      }, gaze ? -range : key === 'brows' ? -.6 : 0, gaze ? range : 1)
      fields.push({ key, axis, field })
      add(field)
    }
  }
  const eyes = [['closed', 'Left lid', 0], ['closed', 'Right lid', 1],
    ['brows', 'Left brow', 0], ['brows', 'Right brow', 1], ['gaze', 'Look across', 0], ['gaze', 'Look up', 1]]
  if (actor.id === 'player') eyes.splice(2, 0, ['arch', 'Smile arc'])
  if (stage.subject.agent) section('Blink morphs', eyes.slice(0, 2))
  else section('Eyes & brows', eyes)
  const lips = [['jaw', 'Jaw'], ['laugh', 'Smile'], ['ooh', 'Round lips']]
  if (actor.id === 'player') lips.push(['worry', 'Worry'], ['focus', 'Focus'])
  if (stage.subject.agent) section('Mouth morphs', lips.slice(0, 2))
  else section('Mouth & jaw', lips)
  if (stage.subject.agent) bonePose(add)
  if (actor.id === 'player') section('Palms', [['grip', 'Left grip', 0], ['grip', 'Right grip', 1]])
  wardrobe(add)
  if (!stage.subject.agent) guides(add)
}

function bonePose(add) {
  const names = stage.bones.map(bone => bone.name)
  const name = overrides.bone?.name || names[0]
  const degrees = overrides.bone?.degrees || [0, 0, 0]
  add(tag('hr'), heading('Bone rotation', action('Follow clip', () => {
    delete overrides.bone
    sample(tick)
    controls()
  }, 'soft', 'reload')), picker('Pose bone', names.map(id => [id, id]), name, id => {
    delete overrides.bone
    overrides.bone = { name: id, degrees: [0, 0, 0] }
    stage.skin.joint.value = stage.bones.find(bone => bone.name === id).index
    overlay.rig = true
    sample(tick)
    controls()
  }))
  for (const [axis, label] of ['Pitch', 'Yaw', 'Roll'].entries()) {
    add(adjust(label, degrees[axis], value => {
      stop()
      degrees[axis] = value
      overrides.bone = { name, degrees }
      stage.skin.joint.value = stage.bones.find(bone => bone.name === name).index
      sample(tick)
    }, -75, 75, '°'))
  }
}

function finishes(add) {
  if (current().styles < 2) return
  const grid = tag('div', 'cards small')
  add(tag('hr'), heading(props() ? 'Finishes' : 'Outfits', (style + 1) + ' / ' + current().styles), grid)
  for (let i = 0; i < current().styles; i++) {
    const card = tile(String(i + 1).padStart(2, '0'), style === i, '', () => {
      style = i
      mount(take.id, tick, true)
    })
    grid.append(card)
    sheet.add(card, current(), props(), i, take.id, take.poster, 'body', current().angle || [-18, 6])
  }
}

function matches() {
  const text = query.trim().toLowerCase()
  return objects.filter(p => (!group || p.group === group) &&
    (p.label + ' ' + p.group + ' ' + p.id).toLowerCase().includes(text))
}

function library(add) {
  const search = tag('input', 'grow')
  search.type = 'search'
  search.placeholder = 'Find an object'
  search.setAttribute('aria-label', 'Find an object')
  search.value = query
  const groups = [...new Set(objects.map(p => p.group))].map(g => [g, g])
  const list = picker('Collection', [['', 'All groups'], ...groups], group, g => { group = g; page = 0; results() })
  const rack = tag('div', 'library')
  search.oninput = () => { query = search.value; page = 0; results() }
  add(row(search, list), rack)
  const size = 9
  const where = matches().indexOf(object)
  if (where !== -1) page = Math.floor(where / size)
  function results() {
    const available = matches()
    const pages = Math.max(1, Math.ceil(available.length / size))
    const previous = toolButton('back', 'Previous page', () => { page--; results() })
    const next = toolButton('forward', 'Next page', () => { page++; results() })
    page = Math.max(0, Math.min(page, pages - 1))
    previous.disabled = page === 0
    next.disabled = page >= pages - 1
    const grid = tag('div', 'cards')
    rack.replaceChildren(heading(available.length + (available.length === 1 ? ' object' : ' objects'),
      row(tag('span', 'meta', (page + 1) + ' / ' + pages), previous, next)), grid)
    if (!available.length) rack.append(tag('p', 'hint', 'No matching objects. Try a different name or group.'))
    for (const item of available.slice(page * size, (page + 1) * size)) {
      const card = tile(item.label, item === object, '', () => selectItem(item))
      card.title = item.group + ' · ' + item.label
      grid.append(card)
      sheet.add(card, item, true, item === object ? style : 0, 'turn', 0, 'body', item.angle)
    }
  }
  results()
  quick(add)
  finishes(add)
  add(tag('hr'), heading('Source'), tag('code', 'hint', object.id))
}

function surface(mode) {
  stage.mode = mode
  paint()
  controls()
}

function inspect(add) {
  const modes = { ...surfaces }
  if (stage.subject.agent) modes.albedo = 'Base color'
  if (stage.hasCage) modes.cage = 'Cage edges'
  if (stage.bones.length) modes.weights = 'Skin weights'
  add(heading('Surface'), choices(modes, stage.mode, surface, 'choice-grid'))
  const atlases = stage.subject.agent?.atlases ?? []
  for (const { name, texture: map } of atlases) {
    const texture = map.image
    const atlas = tag('details', 'atlas')
    const canvas = tag('canvas')
    canvas.width = texture.width
    canvas.height = texture.height
    canvas.setAttribute('role', 'img')
    canvas.setAttribute('aria-label', 'Base color texture')
    canvas.getContext('2d').drawImage(texture, 0, 0)
    const part = atlases.length > 1 ? ` · ${name}` : ''
    atlas.append(tag('summary', '', `Texture atlas${part} · ${texture.width} × ${texture.height}`), canvas)
    add(atlas)
  }
  if (stage.mode === 'weights') {
    const joint = stage.skin.joint
    add(heading('Bone influence'), picker('Bone influence',
      stage.bones.map(b => [String(b.index), b.name.replace('mixamorig_', '') + ' · ' + b.count + ' vertices']), String(joint.value),
      value => { joint.value = Number(value); paint() }),
      tag('p', 'hint', 'Blue is zero, teal is half, red is full weight.'))
  }
  if (stage.mode === 'cage') add(tag('p', 'hint', 'Blender edge loops on the posed game mesh. Edges shows the exported triangles.'))
  if (stage.mode === 'uv') add(tag('p', 'hint', 'Orange marks U, teal marks V. Gray meshes have no mapped area. Some materials use UV coordinates as data.'))
  const parts = picker('Isolate mesh', [], '', name => {
    stage.solo = name
    stage.pan.setScalar(0)
    stage.zoom = 1
    paint()
    reflect()
  })
  const summary = tag('dl')
  add(tag('hr'), heading('Visible geometry'), parts, summary,
    tag('p', 'hint', 'Counts include visible instances. Size uses the loaded bounds in metres.'))
  const labels = { meshes: 'Meshes', surfaces: 'Surfaces', vertices: 'Vertices', triangles: 'Triangles', uv: 'Meshes with UV area' }
  let previous = ''
  stats = () => {
    const { names, numbers } = stage.inspect()
    if (previous !== names.join('|') || !parts.length) {
      previous = names.join('|')
      if (stage.solo && !names.includes(stage.solo)) { stage.solo = ''; paint() }
      options(parts, [['', 'All visible parts'], ...names.map(name => [name, name])], stage.solo)
    }
    const text = Object.entries(numbers).flatMap(([k, count]) => [tag('dt', '', labels[k]), tag('dd', '', count.toLocaleString('en'))])
    summary.replaceChildren(...text, tag('dt', '', 'Size'), tag('dd', '', stage.extent.toArray().map(n => n.toFixed(2)).join(' × ')))
  }
  if (!props()) guides(add)
  quick(add)
}

function light(add) {
  add(heading('Studio light'), choices(Object.fromEntries(Object.keys(lamps).map(l => [l, l])), stage.lamp, lamp => {
    stage.lamp = lamp
    stage.light()
    paint()
    controls()
  }, 'choice-grid pairs'),
  adjust('Angle', stage.azimuth, value => { stage.azimuth = value; stage.light(); paint() }, -180, 180, '°'),
  adjust('Exposure', stage.gain, value => { stage.gain = value; stage.light(); paint() }, .4, 1.8),
  tag('hr'), heading('Surface'), choices(surfaces, stage.mode, surface, 'choice-grid'),
  tag('p', 'hint', 'Three.js uses local studio lighting. Check final shaders and shadows in the game.'))
  quick(add)
}

function pen() {
  stop()
  overlay.draw(!overlay.pen)
  controls()
}

function undo() {
  overlay.marks.pop()
  overlay.paint()
}

async function pin() {
  stop()
  await overlay.pin(current().label + ' · ' + take.label + ' · F' + threeDigits(tick))
  resize()
  openTab('compare')
}

function compare(add) {
  add(heading('Reference'), row(action('Pin current', pin, 'grow soft', 'pin'),
    action('Open image', () => $('reference').click(), 'grow stroke', 'folder')))
  if (overlay.label) {
    add(tag('p', 'hint', overlay.label), choices({ single: 'Single', pair: 'Pair', wipe: 'Wipe' },
      overlay.mode, mode => { overlay.compare(mode); resize(); controls() }))
  } else add(tag('p', 'hint', 'Pin a still or open a local image, then change the model, camera or pose.'))
  const draw = action('Pencil', pen, 'soft grow', 'edit')
  pressed(draw, overlay.pen)
  add(tag('hr'), heading('Draw-over'), row(draw, action('Undo', undo, '', 'undo'),
    action('Clear', () => { overlay.marks = []; overlay.paint() }, '', 'trash')))
  if (!props()) guides(add)
  add(tag('hr'), action('Save view', save, 'solid', 'camera'))
}

function save() {
  overlay.save(current().label + '-' + take.id + '-' + threeDigits(tick))
}

function reset() {
  stop()
  loop = true
  style = 0
  $('speed').value = speed = 1
  overlay.rig = overlay.action = false
  overlay.compare('single')
  overlay.draw(false)
  stage.reset()
  mount(props() ? '' : 'idle')
}

function cameraChanged() {
  spinning = false
  pressed($('orbit'), false)
  baseYaw = stage.yaw - (take?.id === 'turn' ? tick : 0)
  paint()
  reflect()
}

function keyboard(event) {
  if (pending || !take || $('shortcuts').open || event.target.matches('input:not([type=range]):not([type=checkbox]),select')) return
  const key = event.key.toLowerCase()
  if (event.ctrlKey || event.metaKey) {
    if (key === 's') save()
    else if (key === 'z') undo()
    else return
  } else if (key === ' ') {
    if (!event.repeat) play()
  } else if (key === 'd') pen()
  else if (key === 'r') reset()
  else if (key === 'f') frameSubject()
  else if (key === 'escape') {
    overlay.draw(false)
    overlay.compare('single')
    stop()
    resize()
    controls()
  } else if (event.target.matches('input[type=range]')) return
  else if (key === 'home' || key === 'end') seek(key === 'home' ? 0 : take.frames - 1)
  else if (key === 'arrowleft' || key === 'arrowright') {
    const dir = key === 'arrowleft' ? -1 : 1
    if (event.shiftKey) keyStep(dir)
    else seek(tick + dir)
  } else return
  event.preventDefault()
}

function start() {
  stage = new Studio($('model'))
  sheet = new Thumbnails(load)
  overlay = new Overlay(stage, cameraChanged, () => frameSubject(), stop)
  for (const node of document.querySelectorAll('[data-icon]')) {
    if (!node.textContent) node.classList.add('icon-only')
    node.prepend(icon(node.dataset.icon))
    node.title = node.ariaLabel || node.textContent
  }
  for (const node of document.querySelectorAll('[data-view]')) node.onclick = () => selectView(node.dataset.view)
  for (const node of document.querySelectorAll('[data-angle]')) node.onclick = () => {
    stage.yaw = +node.dataset.angle
    stage.elevation = props() ? 12 : 5
    cameraChanged()
  }
  $('subject').onchange = e => selectItem(find(collection(), e.target.value))
  $('prev-subject').onclick = () => selectItem(objects[loopIndex(objects.indexOf(object) - 1, objects)])
  $('next-subject').onclick = () => selectItem(objects[loopIndex(objects.indexOf(object) + 1, objects)])
  $('clay').onclick = () => surface(stage.mode === 'clay' ? 'lit' : 'clay')
  $('light').onclick = () => openTab(tab === 'light' ? chapter() : 'light')
  $('reset').onclick = reset
  $('frame').onclick = () => frameSubject()
  $('orbit').onclick = () => {
    if (take.id === 'turn' && running) stop()
    spinning = !spinning
    if (!spinning) cameraChanged()
    playIcon()
  }
  $('ortho').onclick = () => { stage.ortho = !stage.ortho; cameraChanged() }
  options($('lens'), [24, 35, 50, 65, 85, 105, 135].map(n => [n, n + ' mm']), 65)
  $('lens').onchange = e => { stage.mm = +e.target.value; cameraChanged() }
  $('zoom').oninput = e => { stage.zoom = 2 ** e.target.value; cameraChanged() }
  $('play').onclick = play
  $('blink').onclick = () => { loop = false; choose('blink', 0, true) }
  $('previous').onclick = () => seek(tick - 1)
  $('next').onclick = () => seek(tick + 1)
  $('loop').onclick = () => { loop = !loop; playIcon() }
  $('scrub').oninput = e => seek(+e.target.value)
  $('clip').onchange = e => choose(e.target.value, running ? 0 : null, running)
  options($('speed'), [.125, .25, .5, 1, 1.5, 2].map(v => [v, v + '×']), 1)
  $('speed').onchange = e => { speed = +e.target.value }
  $('save').onclick = save
  $('keys').onclick = () => $('shortcuts').showModal()
  $('reference').onchange = async e => {
    const file = e.target.files[0]
    if (!file) return
    e.target.value = ''
    const url = URL.createObjectURL(file)
    try {
      await overlay.pin(file.name, url)
      resize()
      controls()
    } catch { notify('Choose a readable PNG, JPEG or WebP image.') }
    finally { URL.revokeObjectURL(url) }
  }
  document.addEventListener('keydown', keyboard)
  new ResizeObserver(resize).observe($('screen'))
  document.fonts.ready.then(resize)
  style = Number(params.get('style'))
  const id = params.get('clip') || defaultClip()
  mount(id, params.has('frame') ? Number(params.get('frame')) || 0 : null)
  requestAnimationFrame(update)
}

try { start() } catch (error) { fail(error) }
