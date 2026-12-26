const pageSize = 20
const normalize = (value: string) => value.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase()

export function setupFilter(root: HTMLElement) {
  const controls = root.querySelector<HTMLElement>('[data-filters]')!
  const input = controls.querySelector('input')!
  const sort = controls.querySelector('select')!
  const filters = [...controls.querySelectorAll<HTMLButtonElement>('[data-filter]')]
  const refine = controls.querySelector<HTMLButtonElement>('[aria-controls="facets"]')!
  const rows = root.querySelector<HTMLElement>('[data-rows]')!
  const empty = root.querySelector<HTMLElement>('[data-empty]')!
  const count = root.querySelector<HTMLElement>('[data-count]')!
  const reset = root.querySelector<HTMLButtonElement>('[data-reset]')!
  const more = root.querySelector<HTMLButtonElement>('[data-more]')!
  const params = new URLSearchParams(location.search)
  const known = (facet: string, key: string | null) => filters.some(b => b.dataset.facet === facet && b.dataset.filter === key)
  let category = known('category', params.get('category')) ? params.get('category')! : 'all'
  const kinds = new Set(params.getAll('kind').filter(key => known('kind', key)))
  input.value = (params.get('q') ?? '').slice(0, input.maxLength)
  sort.value = params.get('sort') ?? 'featured'
  if (!sort.value) sort.value = 'featured'
  let limit = pageSize
  const featured = new Map([...rows.children].map((node, index) => [node, index]))
  let items: { node: HTMLElement; name: string; position: number; terms: string; category?: string; kind: string }[] = []
  const collator = new Intl.Collator(document.documentElement.lang || undefined, { numeric: true, sensitivity: 'base' })

  function render() {
    const terms = normalize(input.value.trim()).split(/\s+/)
    const termMatches = items.filter(item => terms.every(term => item.terms.includes(term)))
    const matches = termMatches.filter(item => (category === 'all' || item.category === category) && (!kinds.size || kinds.has(item.kind)))
    for (const button of filters) {
      const key = button.dataset.filter!
      const isCategory = button.dataset.facet === 'category'
      button.setAttribute('aria-pressed', String(isCategory ? key === category : kinds.has(key)))
      const total = termMatches.filter(item => isCategory
        ? (key === 'all' || key === item.category) && (!kinds.size || kinds.has(item.kind))
        : item.kind === key && (category === 'all' || category === item.category)).length
      button.querySelector('b')!.textContent = String(total)
      if (key === 'draft') button.hidden = !kinds.has(key) && !items.some(item => item.kind === key)
    }
    const active = kinds.size + Number(category !== 'all')
    refine.querySelector('b')!.textContent = active ? String(active) : ''
    count.textContent = String(matches.length)
    reset.hidden = !active && !input.value
    empty.hidden = matches.length > 0
    more.hidden = matches.length <= limit
    const visible = new Set(matches.slice(0, limit))
    for (const item of items) item.node.hidden = !visible.has(item)
    return matches
  }

  function reorder() {
    if (sort.value === 'featured') items.sort((a, b) => a.position - b.position)
    else {
      const direction = sort.value === 'asc' ? 1 : -1
      items.sort((a, b) => direction * collator.compare(a.name, b.name))
    }
    rows.replaceChildren(...items.map(item => item.node))
  }

  // Build the search index once per catalog change, including local previews.
  function refresh() {
    items = [...rows.querySelectorAll<HTMLElement>('[data-kind]')].map(node => ({
      node, name: node.querySelector('strong')!.textContent!, position: featured.get(node) ?? -1,
      terms: normalize([node.textContent, node.dataset.id, node.dataset.category].join(' ')),
      category: node.dataset.category, kind: node.dataset.kind!,
    }))
    if (!items.some(item => item.kind === 'draft')) kinds.delete('draft')
    reorder()
    render()
  }

  function update() {
    limit = pageSize
    render()
    const url = new URL(location.href)
    for (const key of ['q', 'kind', 'category', 'sort']) url.searchParams.delete(key)
    if (input.value.trim()) url.searchParams.set('q', input.value.trim())
    if (category !== 'all') url.searchParams.set('category', category)
    for (const kind of kinds) url.searchParams.append('kind', kind)
    if (sort.value !== 'featured') url.searchParams.set('sort', sort.value)
    history.replaceState(history.state, '', url)
  }

  for (const button of filters) {
    button.addEventListener('click', () => {
      const key = button.dataset.filter!
      if (button.dataset.facet === 'category') category = key
      else if (!kinds.delete(key)) kinds.add(key)
      update()
    })
  }
  sort.addEventListener('change', () => { reorder(); update() })
  input.addEventListener('input', update)
  reset.addEventListener('click', () => {
    category = 'all'
    kinds.clear()
    input.value = ''
    update()
    input.focus()
  })
  refine.addEventListener('click', () => {
    refine.setAttribute('aria-expanded', String(refine.getAttribute('aria-expanded') !== 'true'))
  })
  more.addEventListener('click', () => {
    const next = limit
    limit += pageSize
    render()[next]?.node.focus()
  })
  document.addEventListener('keydown', event => {
    if (event.key !== '/' || event.ctrlKey || event.altKey || event.metaKey ||
        document.querySelector('dialog[open]') || document.activeElement?.matches('input, textarea, select, [contenteditable]')) return
    event.preventDefault()
    input.focus()
  })
  controls.hidden = false
  return refresh
}
