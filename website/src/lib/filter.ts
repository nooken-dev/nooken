export function setupFilter(root: HTMLElement) {
  const controls = root.querySelector<HTMLElement>('[data-filters]')!
  const input = controls.querySelector('input')!
  const filters = controls.querySelectorAll<HTMLButtonElement>('[data-filter]')
  const empty = root.querySelector<HTMLElement>('[data-empty]')!
  let selected = 'all'
  function refresh() {
    const items = Array.from(root.querySelectorAll<HTMLElement>('[data-kind]'))
    const term = input.value.trim().toLowerCase()
    for (const button of filters) {
      const kind = button.dataset.filter
      button.setAttribute('aria-pressed', String(kind === selected))
      const count = button.querySelector('b')
      if (count) count.textContent = String(items.filter(item => kind === 'all' || item.dataset.kind === kind).length)
    }
    for (const item of items) {
      item.hidden = (selected !== 'all' && item.dataset.kind !== selected) || !item.textContent?.toLowerCase().includes(term)
    }
    empty.hidden = items.some(item => !item.hidden)
  }
  for (const button of filters) {
    button.disabled = false
    button.addEventListener('click', () => {
      selected = button.dataset.filter!
      refresh()
    })
  }
  input.disabled = false
  input.addEventListener('input', refresh)
  root.querySelector<HTMLElement>('[data-submit]')!.hidden = false
  controls.hidden = false
  refresh()
  return refresh
}
