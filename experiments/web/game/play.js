import * as T from 'three'
import { V, night } from './palette.js'
import {
  benches,
  clamp,
  cos,
  sin,
  hypot,
  abs,
  PI,
  mix,
  ground,
  surface,
  supported,
  traversable,
  local,
  onBridge,
  bridgeY,
  mills,
} from './land.js'
import { heights, holder, relocate, cluster, linkGroup } from './space.js'
import { work } from './work.js'
import { makeProps } from './props.js'
const $ = (id) => document.getElementById(id)
const ease = (dt, k = 11) => 1 - Math.exp(-dt * k)
const diff = (a, b) => Math.atan2(sin(a - b), cos(a - b))
export function play(scene, camera, player, land, vault) {
  const canvas = $('world'),
    ray = new T.Raycaster(),
    p = player.pivot.position
  const props = makeProps(scene),
    keys = new Set(),
    selection = new Set(),
    labels = new Map()
  let pointer = new T.Vector2(-5, -5),
    yaw = 0,
    tilt = 0.193,
    distance = 5,
    drag = null,
    held = null,
    focus = null,
    hover = null
  let searchResults = [],
    matchIndex = 0
  let toastTimer,
    editing = false,
    started = false,
    pace = 0,
    dusk = localStorage.getItem('mossfall-light') === 'night'
  const byId = (id) => vault.items.find((o) => o.id === id)
  const inDialog = () => document.querySelector('dialog[open]')
  const current = () => (focus?.id ? byId(focus.id) : null)
  const text = (id, t) => {
    const el = $(id)
    if (el.textContent !== t) el.textContent = t
  }
  const setTip = (t) => text('tips', t)
  function toast(t, ms = 2750) {
    clearTimeout(toastTimer)
    $('toast').textContent = t
    $('toast').hidden = false
    toastTimer = setTimeout(() => ($('toast').hidden = true), ms)
  }
  async function commit(next, txt) {
    if (editing) return false
    editing = true
    try {
      await vault.commit(next)
      selection.clear()
      if (txt) toast(txt)
      return true
    } catch (e) {
      toast('Could not save. ' + e.message, 6000)
      return false
    } finally {
      editing = false
    }
  }
  function home() {
    p.set(0, surface(0, 12), 12)
    player.pivot.rotation.y = -0.19
    tilt = 0.193
    distance = 5
    yaw = 0
    focus = null
    held = null
    selection.clear()
  }
  home()
  function desk(i = 0) {
    focus = { index: i }
    selection.clear()
    $('build').hidden = true
  }
  function close() {
    if (held) {
      held = null
      toast('Placement cancelled')
      return
    }
    if (!$('build').hidden) {
      $('build').hidden = true
      return
    }
    if (selection.size) {
      selection.clear()
      if (!focus?.located) return
    }
    focus = focus?.previous ?? null
  }
  function findAt(index) {
    matchIndex = (index + searchResults.length) % searchResults.length
    const o = byId(searchResults[matchIndex])
    if (!o) {
      focus = null
      return
    }
    focus = { id: o.inside || (holder(o) ? o.id : null), located: o.id }
    selection.clear()
    selection.add(o.id)
  }
  $('find').onclick = () => {
    if (held) {
      toast('Place the object first.')
      return
    }
    $('finder').showModal()
    $('query').select()
    $('query').dispatchEvent(new Event('input'))
  }
  $('query').oninput = () => {
    const term = $('query').value.trim().toLowerCase()
    searchResults = vault.items
      .filter((o) => (o.name + ' ' + (o.url || '')).toLowerCase().includes(term))
      .map((o) => o.id)
    $('matches').textContent = term
      ? searchResults.length
        ? searchResults.length + ' found · follow the light ring'
        : 'No matches in this valley.'
      : 'The camera will take you to its exact spot.'
  }
  $('look').onsubmit = (e) => {
    e.preventDefault()
    if (!searchResults.length) return
    $('finder').close()
    findAt(0)
  }
  function toggleTable() {
    if (focus) focus = null
    else desk(p.x > 0.65 ? 1 : 0)
  }
  $('files').onclick = toggleTable
  function cycle(step) {
    if (focus?.located) findAt(matchIndex + step)
    else if (!focus?.id) desk(1 - (focus?.index || 0))
  }
  $('left').onclick = () => cycle(-1)
  $('right').onclick = () => cycle(1)
  $('back').onclick = () => {
    held = null
    selection.clear()
    focus = focus?.previous ?? null
  }
  $('day').onclick = () => {
    dusk = !dusk
    localStorage.setItem('mossfall-light', dusk ? 'night' : 'day')
  }
  const ui = work({
    add,
    change: (o) =>
      commit(
        vault.items.map((i) => (i.id === o.id ? o : i)),
        'Saved ' + o.name
      ),
    lift,
    toast,
  })
  function aim(x, y) {
    pointer.set((x / innerWidth) * 2 - 1, 1 - (y / innerHeight) * 2)
  }
  function makeRay() {
    ray.setFromCamera(pointer, camera)
  }
  function pick(exclude = [], onlyHolders = false) {
    makeRay()
    const candidates = []
    for (const [id, node] of props.nodes)
      if (node.obj.visible && !exclude.includes(id) && (!onlyHolders || holder(byId(id))))
        candidates.push(node.obj)
    for (const hit of ray.intersectObjects(candidates, true)) {
      const id = hit.object.userData.objectId
      if (hit.object.visible && id && !hit.object.material?.transparent && byId(id)) return id
    }
    return null
  }
  function position() {
    makeRay()
    const result = V(),
      plane = new T.Plane(V(0, 1, 0), 0)
    const planeAt = (y) => {
      plane.constant = -y
      return ray.ray.intersectPlane(plane, result)
    }
    for (const b of benches) {
      if (planeAt(b.y + 0.91)) {
        const [x, z] = local(result.x, result.z, b)
        if (abs(x) < 1.8 && abs(z) < 0.716) return { x: result.x, y: b.y + 0.91, z: result.z }
      }
    }
    if (planeAt(1.5) && onBridge(result.x, result.z))
      return { x: result.x, y: bridgeY(result.x), z: result.z }
    // Intersect the same height field used by the mesh, then refine the crossing.
    // Scanning the whole triangle mesh while carrying would stall input.
    const { origin, direction } = ray.ray
    for (let t = 0.1; t < 49; t += 0.15) {
      const q = result.copy(direction).multiplyScalar(t).add(origin)
      if (q.y > ground(q.x, q.z)) continue
      let low = t - 0.15,
        high = t
      for (let k = 0; k < 9; k++) {
        const mid = (low + high) * 0.5
        result.copy(direction).multiplyScalar(mid).add(origin)
        if (result.y > ground(result.x, result.z)) low = mid
        else high = mid
      }
      return { x: result.x, y: supported(result.x, result.z), z: result.z }
    }
    return null
  }
  function valid(q) {
    if (!q || Math.abs(q.x) > 22.8 || q.z > 18.7 || q.z < -16.31 || q.y < 0.07 || surface(q.x, q.z) < 0.076)
      return false
    for (const m of mills) {
      const [x, z] = local(q.x, q.z, m)
      if (abs(x) < 2.54 * m.size && abs(z) < 2.2 * m.size) return false
    }
    const onTable = supported(q.x, q.z) - surface(q.x, q.z) > 0.34
    return onTable || !land.blockers.some((b) => hypot(b.x - q.x, b.z - q.z) < b.radius - 0.08)
  }
  function placeAtCursor() {
    if (!held) return
    const target = held.objects.some(holder) ? null : byId(pick(held.ids, true))
    const point = target || position()
    held.target = target
    held.ok = !!target || valid(point)
    if (!held.ok) return
    const base = target ? { ...target, y: target.y + heights[target.kind] + 0.12 } : point
    held.point = { x: base.x, y: base.y + held.up, z: base.z }
    const moved = relocate(held.items, held.ids, held.point, held.turn)
    if (!target && moved.some((o) => held.ids.includes(o.id) && !valid(o))) {
      held.ok = false
      return
    }
    held.preview = moved
  }
  function begin(items, ids) {
    held = {
      ids,
      items,
      objects: ids.map((id) => items.find((o) => o.id === id)),
      turn: 0,
      up: 0,
      ok: false,
      preview: items,
    }
    selection.clear()
    if (focus?.id || focus?.located) {
      focus = focus.previous || null
    }
    if (Math.abs(pointer.x) > 1) pointer.set(0, -0.26)
    placeAtCursor()
  }
  function lift(id) {
    if (!id || editing) return
    let ids = selection.has(id) ? [id, ...[...selection].filter((k) => k !== id)] : cluster(vault.items, id)
    ids = [id, ...ids.filter((k) => k !== id)]
    begin(vault.items, ids)
  }
  async function drop() {
    if (!held || editing) return
    if (!held.ok) {
      toast('Choose a clear spot on land or a table.')
      return
    }
    try {
      const text = held.target
        ? 'Stored in ' + held.target.name
        : held.ids.length > 1
          ? 'Moved ' + held.ids.length + ' objects'
          : 'Placed ' + held.objects[0].name
      const next = relocate(held.items, held.ids, held.point, held.turn, held.target)
      if (await commit(next, text)) held = null
    } catch (e) {
      toast(e.message)
    }
  }
  function add(objects, here) {
    if (held || editing) {
      toast('Finish placing the current object first.')
      return false
    }
    const list = objects.map((o, i) => {
      const x = (i % 5) * 0.59,
        z = Math.floor(i / 5) * 0.49
      return { ...o, x, z, y: supported(x, z), yaw: focus ? benches[focus.index ?? 0].angle : yaw }
    })
    if (here || (current() && !objects.some(holder))) {
      const at = current() || here
      const target = holder(at) ? at : null
      try {
        if (!target && !valid(at)) throw Error('Choose a spot for the files.')
        const next = relocate(
          [...vault.items, ...list],
          list.map((o) => o.id),
          at,
          0,
          target
        )
        if (!target && next.some((o) => list.some((n) => n.id === o.id) && !valid(o)))
          throw Error('Choose a spot with more room.')
        commit(next, 'Brought in ' + list.length + (list.length === 1 ? ' file' : ' files'))
        return
      } catch (e) {
        toast(e.message)
      }
    }
    begin(
      [...vault.items, ...list],
      list.map((o) => o.id)
    )
    toast('Click to place ' + (objects.length === 1 ? objects[0].name : objects.length + ' files'))
  }
  function open(id) {
    const o = byId(id)
    if (!o) return
    selection.clear()
    if (holder(o)) {
      if (focus?.id === id) {
        close()
        return
      }
      focus = { id, previous: focus?.id ? focus.previous : focus }
    } else if (o.kind === 'link') ui.browse(o.url)
    else ui.read(o)
  }
  function nearest() {
    return vault.items
      .filter((o) => !o.inside)
      .sort((a, b) => hypot(p.x - a.x, p.z - a.z) - hypot(p.x - b.x, p.z - b.z))[0]?.id
  }
  canvas.addEventListener('contextmenu', (e) => e.preventDefault())
  canvas.onpointerdown = (e) => {
    canvas.focus()
    $('build').hidden = true
    aim(e.clientX, e.clientY)
    canvas.setPointerCapture(e.pointerId)
    if (e.button === 2 || (e.button === 0 && e.altKey)) drag = { look: true }
    else if (e.button === 0) {
      if (held) {
        placeAtCursor()
        drop()
        return
      }
      drag = { x: e.clientX, y: e.clientY, id: pick(), shift: e.shiftKey }
    }
  }
  canvas.onpointermove = (e) => {
    aim(e.clientX, e.clientY)
    if (drag?.look) {
      if (!focus) {
        yaw -= e.movementX * 0.005
        tilt = clamp(tilt + e.movementY * 0.004, -0.053, 1.137)
      }
      return
    }
    if (drag && hypot(e.clientX - drag.x, e.clientY - drag.y) > 6 && !drag.moved) {
      drag.moved = true
      if (drag.id) lift(drag.id)
    }
  }
  canvas.onpointerup = (e) => {
    const action = drag
    drag = null
    if (!action || action.look) return
    aim(e.clientX, e.clientY)
    if (action.moved) {
      if (held) {
        placeAtCursor()
        drop()
      }
      return
    }
    if (!action.id) {
      selection.clear()
      return
    }
    if (action.shift) {
      const ids = cluster(vault.items, action.id),
        remove = selection.has(action.id)
      for (const id of ids)
        if (remove) selection.delete(id)
        else selection.add(id)
    } else open(action.id)
  }
  canvas.onwheel = (e) => {
    e.preventDefault()
    if (!focus) distance = clamp(distance + Math.sign(e.deltaY) * 0.47, 2.36, 8.7)
  }
  window.addEventListener('dragover', (e) => {
    e.preventDefault()
    if (e.dataTransfer) e.dataTransfer.dropEffect = 'copy'
  })
  window.addEventListener('drop', (e) => {
    e.preventDefault()
    if (inDialog()) return
    aim(e.clientX, e.clientY)
    ui.importFiles(e.dataTransfer.files, byId(pick([], true)) || position())
  })
  window.onblur = () => {
    keys.clear()
    drag = null
  }
  window.onkeyup = (e) => keys.delete(e.code)
  window.onkeydown = (e) => {
    if (inDialog()) return
    const key = e.code
    if ((e.ctrlKey || e.metaKey) && key === 'KeyF') {
      e.preventDefault()
      $('find').click()
      return
    }
    if ((e.ctrlKey || e.metaKey) && key === 'KeyG') {
      e.preventDefault()
      if (e.repeat) return
      try {
        const next = linkGroup(vault.items, [...selection])
        commit(next, next.find((o) => selection.has(o.id)).group ? 'Grouped' : 'Ungrouped')
      } catch (err) {
        toast(err.message)
      }
      return
    }
    if (e.ctrlKey || e.metaKey || e.altKey || e.repeat) return
    keys.add(key)
    if (key === 'Escape') {
      e.preventDefault()
      close()
      return
    }
    if (key === 'KeyH') {
      $('hud').hidden = !$('hud').hidden
      return
    }
    if (key === 'Home') {
      e.preventDefault()
      home()
      return
    }
    if (key === 'KeyT') $('day').click()
    if (held) {
      if (focus && (key === 'ArrowLeft' || key === 'ArrowRight')) cycle(key === 'ArrowRight' ? 1 : -1)
      if (key === 'KeyR') held.turn += PI / 8
      if (key === 'KeyQ' || key === 'KeyZ')
        held.up = clamp(held.up + (key === 'KeyQ' ? 0.144 : -0.144), 0, 3.5)
      if (key === 'KeyG' || key === 'Enter') drop()
      if (key === 'KeyF') toggleTable()
      return
    }
    if (key === 'KeyF') toggleTable()
    if (key === 'KeyB') $('web').click()
    if (key === 'KeyI') $('import').click()
    if (key === 'KeyN') $('note').click()
    if (key === 'KeyC') ui.furnish('case')
    if (key === 'KeyG') lift(focus?.located || hover || selection.values().next().value || nearest())
    if (key === 'KeyE') open(focus?.located || hover || nearest())
    if (key === 'Slash' || key === 'F1') {
      e.preventDefault()
      $('help').click()
    }
    if (focus && (key === 'ArrowLeft' || key === 'ArrowRight')) cycle(key === 'ArrowRight' ? 1 : -1)
    if (key === 'Delete' && holder(byId(hover))) {
      if (vault.items.some((o) => o.inside === hover)) toast('Take the contents out first.')
      else {
        const id = hover
        focus = null
        commit(
          vault.items.filter((o) => o.id !== id),
          'Removed empty container'
        )
      }
    }
  }

  function move(dt) {
    const dx = Number(keys.has('KeyD')) - Number(keys.has('KeyA')),
      dz = Number(keys.has('KeyS')) - Number(keys.has('KeyW'))
    const moving = !!(dx || dz) && !inDialog()
    const speed = keys.has('ShiftLeft') || keys.has('ShiftRight') ? 1.58 : 1
    pace = mix(pace, moving ? speed : 0, ease(dt, 15))
    if (moving) {
      focus = null
      const dir = Math.atan2(dx, dz) + yaw
      const step = dt * speed * 3.12,
        x = p.x + step * sin(dir),
        z = p.z + step * cos(dir)
      const can = (x, z) => traversable(x, z, land.blockers) && abs(surface(x, z) - p.y) < 0.34
      if (can(x, p.z)) p.x = x
      if (can(p.x, z)) p.z = z
      p.y = surface(p.x, p.z)
      player.pivot.rotation.y += diff(dir + PI, player.pivot.rotation.y) * ease(dt, 13)
    }
    return pace
  }
  function frameCamera(dt) {
    let a = yaw,
      t = tilt,
      origin = p,
      dist = distance,
      up = 1.98 + distance * sin(t)
    if (focus) {
      const o = current()
      const object = o || byId(focus.located)
      origin = object || benches[focus.index]
      a = object ? object.yaw : origin.angle
      t = o ? 0.699 : object ? 0.45 : 0.63
      dist = object ? Math.max(o ? 1.76 : 1.36, 1.79 / camera.aspect) : Math.max(3.32, 4.33 / camera.aspect)
      up = (object ? heights[object.kind] * (o ? 0.95 : 0.5) : 1.13) + dist * Math.tan(t)
    }
    const pos = V(origin.x + dist * sin(a), origin.y + up, origin.z + dist * cos(a))
    if (!focus) {
      pos.y = Math.max(pos.y, surface(pos.x, pos.z) + 0.37)
      for (let i = 1; i <= 24; i++) {
        const mid = p
          .clone()
          .add(V(0, 1.12, 0))
          .lerp(pos, i / 24)
        if (
          mills.some((m) => {
            const [x, z] = local(mid.x, mid.z, m)
            return abs(x) < 3.27 * m.size && abs(z) < 2.94 * m.size && mid.y < m.y + 5.7 * m.size
          })
        ) {
          pos
            .copy(p)
            .add(V(0, 1.29, 0))
            .lerp(mid, 0.83)
          break
        }
      }
    }
    const k = started ? ease(dt, 9) : 1
    camera.position.lerp(pos, k)
    camera.rotation.set(
      mix(camera.rotation.x, -t, k),
      camera.rotation.y + diff(a, camera.rotation.y) * k,
      0,
      'YXZ'
    )
    camera.updateMatrixWorld()
    player.pivot.visible = !focus && camera.position.distanceTo(p) > 1.79
    started = true
  }
  function hud() {
    const o = current()
    $('focused').hidden = !focus
    $('add').disabled = $('web').disabled = !!held
    if (held) $('build').hidden = true
    text('where', dusk ? 'Mossfall · Dusk' : 'Mossfall')
    $('left').hidden = $('right').hidden = focus?.located ? searchResults.length < 2 : !!o
    if (focus?.located)
      text(
        'title',
        (byId(focus.located)?.name || 'Object') + ' · ' + (matchIndex + 1) + '/' + searchResults.length
      )
    else if (focus)
      text(
        'title',
        o
          ? o.name + ' · ' + vault.items.filter((i) => i.inside === o.id).length + '/12'
          : focus.index
            ? 'East table'
            : 'West table'
      )
    const floating = $('float')
    floating.hidden = !hover || !!held || !!drag || !!inDialog()
    if (!floating.hidden) {
      const obj = byId(hover)
      floating.textContent =
        obj.name +
        (holder(obj) ? ' · ' + vault.items.filter((i) => i.inside === obj.id).length + ' inside' : '')
      floating.style.left =
        clamp(((pointer.x + 1) * innerWidth) / 2 + 12, 7, innerWidth - floating.offsetWidth - 6) + 'px'
      floating.style.top = clamp(((1 - pointer.y) * innerHeight) / 2 - 46, 6, innerHeight - 56) + 'px'
    }
    canvas.style.cursor = held ? 'grabbing' : drag?.look ? 'move' : hover ? 'pointer' : 'default'
    const active = new Set()
    for (const item of vault.items) {
      if (!focus || held) continue
      const node = props.nodes.get(item.id)
      if (!node?.obj.visible) continue
      if (
        focus.located
          ? focus.located !== item.id
          : o
            ? item.inside !== o.id
            : hypot(item.x - benches[focus.index].x, item.z - benches[focus.index].z) > 2.12
      )
        continue
      if (
        o &&
        !focus.located &&
        vault.items.filter((b) => b.inside === o.id).length > 4 &&
        hover !== item.id &&
        !selection.has(item.id)
      )
        continue
      const v = node.obj.position
        .clone()
        .add(V(0, heights[item.kind] * (o ? 0.47 : 1) + 0.092, 0))
        .project(camera)
      if (abs(v.x) > 0.96 || abs(v.y) > 0.843 || v.z > 1) continue
      const id = item.id
      active.add(id)
      let el = labels.get(id)
      if (!el) {
        el = document.createElement('span')
        el.className = 'tag'
        $('labels').append(el)
        labels.set(id, el)
      }
      if (el.textContent !== item.name) el.textContent = item.name
      el.style.left = (v.x + 1) * 50 + '%'
      el.style.top = (1 - v.y) * 50 + '%'
    }
    for (const [id, el] of labels)
      if (!active.has(id)) {
        el.remove()
        labels.delete(id)
      }
    if (held)
      setTip(
        held.target
          ? 'Store in ' + held.target.name
          : held.ok
            ? 'Click to place   ·   R rotate   ·   Q / Z height   ·   Esc cancel'
            : 'Choose a clear spot   ·   Esc cancel'
      )
    else if (focus?.located) setTip('G to carry   ·   Esc to return')
    else if (selection.size) setTip(selection.size + ' selected   ·   Ctrl + G group / ungroup   ·   G carry')
    else if (o) setTip('Click to open   ·   G to take out   ·   Esc return')
    else if (focus) setTip('Click to open   ·   Drag to move   ·   Shift-click to select')
    else setTip('W A S D  walk   ·   Right drag to look   ·   Drop files here')
  }
  return (dt) => {
    night.value = mix(night.value, Number(dusk), ease(dt, 3))
    const stride = move(dt)
    frameCamera(dt)
    if (held) placeAtCursor()
    hover = held ? held.target?.id : drag?.look ? null : pick()
    props.sync(held?.preview || vault.items, focus?.id, selection, hover, held?.ids || [], dt)
    hud()
    return stride
  }
}
