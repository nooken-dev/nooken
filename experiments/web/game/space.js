import { benches, cos, sin, area, supported } from './land.js'

export const vessels = ['case', 'basket', 'barrel']
export const holder = (o) => o && vessels.includes(o.kind)
export const heights = { case: 0.65, basket: 0.58, barrel: 1.03, link: 0.8, file: 0.52 }
export const names = { case: 'Oak chest', basket: 'Woven basket', barrel: 'Cider barrel' }
export const uid = () => crypto.randomUUID()
export function onDesk(index, amount, depth = 0) {
  const desk = benches[index],
    yaw = desk.angle
  return {
    x: desk.x + amount * cos(yaw) + depth * sin(yaw),
    y: desk.y + 0.91,
    z: desk.z - amount * sin(yaw) + depth * cos(yaw),
    yaw,
  }
}
export function initial() {
  const note = (name, txt) => ({
    id: uid(),
    kind: 'file',
    name,
    blob: new Blob([txt], { type: 'text/plain' }),
  })
  return [
    { id: uid(), kind: 'case', name: 'Letters', ...onDesk(0, -0.77) },
    {
      ...note(
        'Welcome.txt',
        'Welcome to Mossfall.\n\nPick up this journal and put it anywhere in the valley. Drop it on a chest, then open the lid to find it again.\n\nDrop files from your computer into the meadow to make local copies. You can always save a copy back to your computer.\n\nF flies to a worktable. B opens the web. N starts a blank page. Press ? for more.'
      ),
      ...onDesk(0, 0.32, 0.12),
    },
    {
      ...note(
        'Field notes.md',
        '# A morning by the mill\n\nSunlight reaches the little bridge first. Dragonflies gather where the river bends.\n\nThings to try\n\n• Arrange a collection of photographs on the other table.\n• Place a basket under the pine and fill it with research.\n• Leave a favourite web page by the water.'
      ),
      ...onDesk(0, 1.054, -0.128),
    },
    { id: uid(), kind: 'link', name: 'Web lantern', url: '', ...onDesk(1, -1.11) },
    { id: uid(), kind: 'basket', name: 'Gatherings', ...onDesk(1, 0.9) },
    { id: uid(), kind: 'barrel', name: 'River store', x: 2.09, z: 5.73, y: supported(2.09, 5.73), yaw: -0.4 },
  ]
}
export function scenePoint(o, collection) {
  if (!o.inside) return { ...o }
  const p = collection.find((v) => v.id === o.inside)
  if (!p) throw Error('Missing container')
  return {
    ...o,
    x: p.x + o.x * cos(p.yaw) + o.z * sin(p.yaw),
    y: p.y + o.y,
    z: p.z + o.z * cos(p.yaw) - o.x * sin(p.yaw),
    yaw: p.yaw + o.yaw,
  }
}
export function zone(o, collection) {
  const p = scenePoint(o, collection)
  return o.inside ? collection.find((v) => v.id === o.inside).name : area(p.x, p.z)
}
export function cluster(items, id) {
  const o = items.find((i) => i.id === id)
  return o?.group ? items.filter((i) => i.group === o.group).map((i) => i.id) : [id]
}
export function linkGroup(items, ids) {
  if (ids.length < 2) throw Error('Shift-click at least two objects first.')
  const selected = items.filter((o) => ids.includes(o.id))
  if (selected.some((o) => o.inside !== selected[0].inside))
    throw Error('Set the objects together before grouping.')
  const undo = selected.every((o) => o.group && o.group === selected[0].group)
  const group = undo ? null : uid()
  return items.map((o) => (ids.includes(o.id) ? { ...o, group } : o))
}
export function slot(index, target) {
  const i = index % 4,
    j = Math.floor(index / 4)
  return {
    x: [-0.121, 0.121, -0.363, 0.363][i] * (target.kind === 'case' ? 1 : 0.7),
    y: heights[target.kind] - 0.261 + j * 0.052,
    z: 0.13 - j * 0.137,
    yaw: 0,
  }
}
// Transform a set about its first member. Closed containers move their contents
// implicitly, since a stored book's address is relative to its holder.
export function relocate(items, ids, point, angle = 0, target = null) {
  const moves = ids.map((id) => items.find((o) => o.id === id))
  const anchor = scenePoint(moves[0], items),
    taken = new Set()
  if (target) {
    if (!holder(target) || moves.some(holder)) throw Error('A container needs its own spot on the ground.')
    for (const o of items) if (o.inside === target.id && !ids.includes(o.id)) taken.add(o.slot)
    if (taken.size + ids.length > 12) throw Error('This container is full. Place another with C.')
  }
  return items.map((o) => {
    if (!ids.includes(o.id)) return o
    if (target) {
      let i = 0
      while (taken.has(i)) i++
      taken.add(i)
      return { ...o, ...slot(i, target), inside: target.id, slot: i }
    }
    const from = scenePoint(o, items)
    const dx = from.x - anchor.x,
      dz = from.z - anchor.z
    const x = point.x + dx * cos(angle) + dz * sin(angle),
      z = point.z + dz * cos(angle) - dx * sin(angle)
    const height = Math.max(0, point.y - supported(point.x, point.z))
    const lift = o.inside
      ? height
      : height +
        Math.max(0, o.y - supported(from.x, from.z)) -
        (moves[0].inside ? 0 : Math.max(0, anchor.y - supported(anchor.x, anchor.z)))
    return {
      ...o,
      x,
      z,
      y: supported(x, z) + Math.max(0, lift),
      yaw: from.yaw + angle,
      inside: null,
      slot: null,
    }
  })
}
export function cleanUrl(value) {
  let str = value.trim()
  if (!str) throw Error('Enter a web address or a search.')
  if (!/^[a-z][a-z\d+.-]*:/i.test(str)) {
    if (!str.includes('.') || /\s/.test(str)) return 'https://duckduckgo.com/?q=' + encodeURIComponent(str)
    str = 'https://' + str
  }
  const url = new URL(str)
  if (!['http:', 'https:'].includes(url.protocol))
    throw Error('Use a web address beginning with http or https.')
  return url.href
}
