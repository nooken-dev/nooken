type App = 'chrome' | 'terminal' | 'build'

export function launcher(root: HTMLElement, pause: () => void, open: (app: App) => void, dismiss: () => void) {
  const panel = root.querySelector<HTMLElement>('.palette')!
  const input = panel.querySelector('input')!
  const clear = panel.querySelector<HTMLButtonElement>('[data-clear]')!
  const submit = panel.querySelector<HTMLButtonElement>('[data-open]')!
  const apps = [...panel.querySelectorAll<HTMLButtonElement>('[data-app]')]
  const empty = panel.querySelector<HTMLElement>('[role=status]')!
  let selected: HTMLButtonElement | undefined
  let manual = false

  function select(active?: HTMLButtonElement) {
    selected = active
    apps.forEach(item => item.setAttribute('aria-selected', String(item === active)))
    if (active) input.setAttribute('aria-activedescendant', active.id)
    else input.removeAttribute('aria-activedescendant')
    submit.disabled = !active
    empty.hidden = !!active
  }
  function filter() {
    const query = input.value.toLocaleLowerCase().trim()
    clear.hidden = !query
    apps.forEach(item => {
      const text = item.dataset.app + ' ' + item.textContent
      item.hidden = !text.toLocaleLowerCase().includes(query)
    })
    select(apps.find(item => !item.hidden))
  }
  function interact() {
    manual = true
    pause()
  }
  function activate() {
    if (selected) open(selected.dataset.app as App)
  }

  input.addEventListener('focus', interact)
  input.addEventListener('input', () => { interact(); filter() })
  input.addEventListener('keydown', event => {
    if (event.isComposing) return
    if (event.key === 'Enter') return activate()
    if (!selected || !['ArrowUp', 'ArrowDown'].includes(event.key)) return
    event.preventDefault()
    const visible = apps.filter(item => !item.hidden)
    const delta = event.key === 'ArrowDown' ? 1 : -1
    select(visible[(visible.indexOf(selected) + delta + visible.length) % visible.length])
  })
  apps.forEach(item => {
    item.addEventListener('pointerenter', () => select(item))
    item.addEventListener('click', () => open(item.dataset.app as App))
  })
  clear.addEventListener('click', () => {
    interact()
    input.value = ''
    filter()
    input.focus({ preventScroll: true })
  })
  submit.addEventListener('click', activate)
  panel.querySelector('[data-dismiss]')!.addEventListener('click', dismiss)
  root.addEventListener('click', event => { if (event.target === root) dismiss() })
  filter()

  // Scripted typing gives way to the visitor as soon as they start searching.
  return {
    panel,
    update(active: boolean, text: string) {
      if (!active) { manual = false; return }
      if (manual || input.value === text) return
      input.value = text
      filter()
    },
  }
}
