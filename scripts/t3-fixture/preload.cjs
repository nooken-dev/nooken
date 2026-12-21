// Isolated renderer. No host API is exposed to page scripts.
const { ipcRenderer } = require('electron')
window.addEventListener('DOMContentLoaded', () => {
  const element = (id) => document.getElementById(id)
  const role = new URL(location.href).searchParams.get('role')
  if (role !== 'main') {
    element('label').textContent = role === 'modal' ? 'Disposable dialog' : 'Second QA window'
    element('description').textContent = 'This window belongs to the same synthetic fixture.'
    element('actions').replaceChildren(
      Object.assign(document.createElement('button'), {
        textContent: 'Close',
        onclick: () => window.close(),
      })
    )
  } else {
    for (const action of ['click', 'modal', 'secondary']) {
      element(action).addEventListener('click', () => ipcRenderer.send('fixture-action', action))
    }
    element('draft').addEventListener('input', () => ipcRenderer.send('fixture-changed'))
    ipcRenderer.on('totals', (_event, clicks, shortcuts) => {
      element('result').textContent = 'Clicks ' + clicks + ' · Ctrl+B ' + shortcuts
    })
  }
  function size() {
    element('size').textContent = innerWidth + ' × ' + innerHeight
    if (role === 'main') ipcRenderer.send('fixture-changed')
  }
  window.addEventListener('resize', size)
  size()
})
