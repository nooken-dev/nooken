interface Draft { name: string; url: string; description: string }

export function githubUrl(input: string): string | undefined {
  const match = /^https:\/\/github\.com\/([a-z0-9](?:[a-z0-9-]{0,37}[a-z0-9])?)\/([\w.-]{1,100})\/?$/i.exec(input.trim())
  if (!match) return
  const [, owner, raw] = match
  const repo = raw.replace(/\.git$/i, '')
  if (!repo || repo === '.' || repo === '..' || owner.includes('--')) return
  return 'https://github.com/' + owner + '/' + repo
}

function validDraft(value: unknown): value is Draft {
  if (!value || typeof value !== 'object') return false
  const { name, url, description } = value as Draft
  return typeof name === 'string' && typeof description === 'string'
    && typeof url === 'string' && githubUrl(url) === url
}

export function setupDrafts(root: HTMLElement, refreshListings: (drafts: readonly Draft[]) => void) {
  const messages = root.dataset
  const auth = root.querySelector<HTMLFormElement>('[data-login]')!
  const panel = root.querySelector<HTMLElement>('[data-panel]')!
  const account = root.querySelector<HTMLElement>('[data-account]')!
  const editor = root.querySelector<HTMLFormElement>('[data-editor]')!
  const logout = root.querySelector<HTMLButtonElement>('[data-logout]')!
  const list = root.querySelector<HTMLElement>('[data-list]')!
  const status = root.querySelector<HTMLElement>('[role=status]')!
  const prefix = 'puffin-bay:marketplace:' + import.meta.env.BASE_URL
  const key = prefix + ':nickname'
  let user = ''
  let drafts: Draft[] = []
  const bucket = () => prefix + ':drafts:' + user

  function render() {
    auth.hidden = !!user
    panel.hidden = !user
    account.textContent = user
    refreshListings(drafts)
    list.replaceChildren()
    if (!drafts.length) {
      const empty = document.createElement('li')
      empty.textContent = messages.empty!
      list.append(empty)
    }
    for (const [index, draft] of drafts.entries()) {
      const row = document.createElement('li')
      const title = document.createElement('a')
      title.href = draft.url
      title.textContent = draft.name
      const text = document.createElement('p')
      text.textContent = draft.description
      const button = document.createElement('button')
      button.type = 'button'
      button.textContent = messages.remove!
      button.setAttribute('aria-label', messages.remove + ' · ' + draft.name)
      button.addEventListener('click', () => {
        if (save(drafts.filter((_, i) => i !== index), messages.deleted!)) {
          const buttons = list.querySelectorAll('button')
          const focus = buttons[index] ?? buttons[index - 1] ?? editor.querySelector('input')
          focus?.focus()
        }
      })
      row.append(title, text, button)
      list.append(row)
    }
  }

  function save(items: Draft[], success: string) {
    try {
      localStorage.setItem(bucket(), JSON.stringify(items))
      drafts = items
      render()
      status.textContent = success
      return true
    } catch {
      status.textContent = messages.storage!
      return false
    }
  }

  function load(nickname?: string) {
    try {
      if (nickname !== undefined) {
        if (nickname) localStorage.setItem(key, nickname)
        else localStorage.removeItem(key)
      }
      user = localStorage.getItem(key) ?? ''
      drafts = []
      const stored = user && JSON.parse(localStorage.getItem(bucket()) ?? '[]')
      if (Array.isArray(stored)) drafts = stored.filter(validDraft)
      status.textContent = ''
    } catch {
      status.textContent = messages.storage!
    }
    render()
  }

  auth.addEventListener('submit', event => {
    event.preventDefault()
    const name = auth.querySelector('input')!
    if (!name.value.trim()) {
      status.textContent = messages.required!
      name.focus()
      return
    }
    load(name.value.trim())
    if (user) editor.querySelector('input')!.focus()
  })
  logout.addEventListener('click', () => {
    editor.reset()
    auth.reset()
    load('')
    auth.querySelector('input')!.focus()
  })
  editor.addEventListener('submit', event => {
    event.preventDefault()
    const values = new FormData(editor)
    const name = String(values.get('plugin') ?? '').trim()
    const description = String(values.get('description') ?? '').trim()
    const url = githubUrl(String(values.get('repository') ?? ''))
    if (!name || !description) {
      status.textContent = messages.required!
      editor.querySelector<HTMLElement>(!name ? '[name=plugin]' : 'textarea')!.focus()
    } else if (!url) {
      status.textContent = messages.invalid!
      editor.querySelector<HTMLInputElement>('[name=repository]')!.focus()
    } else if (save([{ name, description, url }, ...drafts], messages.saved!)) {
      editor.reset()
      editor.querySelector('input')!.focus()
    }
  })
  root.hidden = false
  load()
}
