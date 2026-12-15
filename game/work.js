import { cleanUrl, uid, names } from './space.js'
const $ = (id) => document.getElementById(id)
const isText = (o) =>
  o.blob.type.startsWith('text/') ||
  /\.(txt|md|csv|tsv|rs|js|jsx|tsx?|py|css|html?|json|xml|toml|yaml|yml|log|ini|sh|ps1|c|cpp|lua|go|java)$/i.test(
    o.name
  )
export function work({ add, change, lift, toast }) {
  const browser = $('browser'),
    dialog = $('reader'),
    address = $('address'),
    paper = $('paper'),
    frame = $('frame'),
    upload = $('upload')
  let opened, url, editor
  const hidden = (node, v) => {
    node.hidden = v
  }
  document.querySelectorAll('dialog').forEach((d) => {
    d.querySelector('.close').onclick = () => d.close()
    d.addEventListener('close', () => $('world').focus())
    d.onclick = (e) => {
      const r = d.getBoundingClientRect()
      if (
        e.target === d &&
        (e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom)
      )
        d.close()
    }
  })
  $('help').onclick = () => $('guide').showModal()
  $('add').onclick = () => ($('build').hidden = !$('build').hidden)
  $('toggle').onclick = () =>
    document.fullscreenElement ? document.exitFullscreen() : document.documentElement.requestFullscreen()
  for (const b of document.querySelectorAll('[data-kind]')) b.onclick = () => furnish(b.dataset.kind)
  function furnish(kind) {
    $('build').hidden = true
    add([{ id: uid(), kind, name: names[kind] }])
  }
  $('import').onclick = () => {
    upload.value = ''
    upload.click()
    $('build').hidden = true
  }
  function importFiles(files, point) {
    const incoming = Array.from(files, (f) => ({
      id: uid(),
      kind: 'file',
      name: f.name,
      blob: f.slice(0, f.size, f.type),
    }))
    if (incoming.length) add(incoming, point)
  }
  upload.onchange = () => importFiles(upload.files)
  $('note').onclick = () => {
    read(null)
    $('build').hidden = true
  }
  dialog.onkeydown = (e) => {
    if ((e.ctrlKey || e.metaKey) && e.code === 'KeyS') {
      e.preventDefault()
      $('save').click()
    }
  }
  dialog.onclose = () => {
    if (url) URL.revokeObjectURL(url)
    url = null
    paper.replaceChildren()
  }
  async function read(o) {
    opened = o
    $('filename').value = o?.name || 'New note.txt'
    hidden($('carry'), !o)
    hidden($('export'), !o)
    $('save').textContent = o ? 'Save' : 'Place note'
    editor = null
    paper.replaceChildren()
    if (!o || (isText(o) && o.blob.size <= 2_000_000)) {
      editor = document.createElement('textarea')
      editor.spellcheck = false
      editor.placeholder = 'Write something…'
      editor.value = o ? await o.blob.text() : ''
      paper.append(editor)
    } else {
      const type = o.blob.type
      const tag = type.startsWith('image/')
        ? 'img'
        : type.startsWith('audio/')
          ? 'audio'
          : type.startsWith('video/')
            ? 'video'
            : type === 'application/pdf'
              ? 'iframe'
              : null
      if (tag) {
        const view = document.createElement(tag)
        view.controls = true
        url = URL.createObjectURL(o.blob)
        view.src = url
        paper.append(view)
      } else {
        const p = document.createElement('p')
        p.textContent =
          'Stored here · ' +
          o.blob.size.toLocaleString() +
          ' bytes. Download a copy to open it with another application.'
        paper.append(p)
      }
    }
    dialog.showModal()
    if (o) editor?.focus()
    else $('filename').select()
  }
  $('export').onclick = () => {
    const a = document.createElement('a')
    a.href = URL.createObjectURL(opened.blob)
    a.download = opened.name
    a.click()
    setTimeout(() => URL.revokeObjectURL(a.href), 20000)
  }
  $('carry').onclick = () => {
    dialog.close()
    lift(opened.id)
  }
  $('save').onclick = async () => {
    const name = $('filename').value.trim() || 'Untitled.txt'
    const blob =
      editor && (!opened || editor.value !== (await opened.blob.text()).replace(/\r\n?/g, '\n'))
        ? new Blob([editor.value], { type: 'text/plain' })
        : opened.blob
    const o = { ...(opened || { id: uid(), kind: 'file' }), name, blob }
    if (opened) {
      if (await change(o)) dialog.close()
    } else {
      dialog.close()
      add([o])
    }
  }
  function navigate(to) {
    try {
      const link = cleanUrl(to)
      if (link.startsWith('https://duckduckgo.com/?q=')) {
        window.open(link, '_blank', 'noopener,noreferrer')
        return
      }
      if (new URL(link).origin === location.origin) throw Error('The valley is already open.')
      address.value = link
      frame.src = link
      frame.hidden = false
      $('home').hidden = true
      address.setCustomValidity('')
    } catch (e) {
      address.setCustomValidity(e.message)
      address.reportValidity()
    }
  }
  address.oninput = () => address.setCustomValidity('')
  $('browse').onsubmit = (e) => {
    e.preventDefault()
    navigate(address.value)
  }
  $('sample').onclick = () => navigate('https://example.org/')
  $('tab').onclick = () => {
    try {
      window.open(cleanUrl(address.value), '_blank', 'noopener,noreferrer')
    } catch {
      address.focus()
    }
  }
  $('pin').onclick = () => {
    try {
      const url = cleanUrl(address.value)
      browser.close()
      add([{ id: uid(), kind: 'link', url, name: new URL(url).hostname }])
    } catch {
      address.focus()
    }
  }
  function browse(link) {
    browser.showModal()
    if (link) navigate(link)
    address.select()
  }
  $('web').onclick = () => browse()
  return { read, browse, importFiles, furnish }
}
