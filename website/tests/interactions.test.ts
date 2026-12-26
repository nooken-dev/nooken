// @vitest-environment jsdom
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { githubUrl, setupDrafts } from '../src/lib/drafts'
import { setupCopy } from '../src/lib/clipboard'
import { setupSlides } from '../src/scripts/slides'
import { setupFilter } from '../src/lib/filter'

const get = <T extends HTMLElement = HTMLElement>(selector: string) => document.querySelector<T>(selector)!
const enter = (name: string, value: string) => { get<HTMLInputElement>('[name=' + name + ']').value = value }
const submit = (form: string) => get<HTMLFormElement>(form).requestSubmit()
const refreshListings = vi.fn()

function mount() {
  document.body.innerHTML = `<section data-drafts data-invalid="invalid" data-saved="saved" data-deleted="deleted" data-storage="storage" data-empty="empty" data-required="required">
    <form data-login><input name="nickname"></form>
    <div data-panel><b data-account></b><button data-logout>Leave</button>
      <form data-editor><input name="plugin"><input name="repository"><textarea name="description"></textarea></form>
      <ul data-list></ul>
    </div>
    <p role="status"></p>
  </section>`
  setupDrafts(get('section'), refreshListings)
}
function signIn(name = 'Pip') {
  enter('nickname', name)
  submit('[data-login]')
}

describe('demo submissions', () => {
  beforeEach(() => { localStorage.clear(); refreshListings.mockClear(); mount() })
  afterEach(() => { vi.restoreAllMocks() })

  it.each([
    'https://other.example/owner/repo', 'http://github.com/owner/repo', 'https://github.com/owner/..',
    'https://github.com/owner/repo?token=value', 'https://github.com@other.example/owner/repo',
    'https://github.com/org/repo/issues', 'https://github.com/user/%2E', 'javascript:alert(1)',
  ])('rejects %s', address => expect(githubUrl(address)).toBeUndefined())

  it('validates, persists and removes a local draft across sessions and nicknames', () => {
    signIn(' ')
    expect(get('[role=status]').textContent).toBe('required')
    signIn()
    enter('plugin', 'Bench')
    enter('description', '<img src=x>')
    enter('repository', 'https://github.com/org')
    submit('[data-editor]')
    expect(get('[role=status]').textContent).toBe('invalid')
    enter('repository', ' https://github.com/org/plugin.git/ ')
    submit('[data-editor]')
    expect(get('[role=status]').textContent).toBe('saved')
    expect(get('[data-list] a').getAttribute('href')).toBe('https://github.com/org/plugin')
    expect(document.querySelector('[data-list] img')).toBeNull()
    expect(refreshListings).toHaveBeenLastCalledWith([
      { name: 'Bench', description: '<img src=x>', url: 'https://github.com/org/plugin' },
    ])
    mount()
    expect(get('[data-account]').textContent).toBe('Pip')
    expect(get('[data-list]').textContent).toContain('Bench')
    get('[data-logout]').click()
    expect(get('[data-panel]').hidden).toBe(true)
    expect(refreshListings).toHaveBeenLastCalledWith([])
    signIn('Another')
    expect(get('[data-list]').textContent).toBe('empty')
    get('[data-logout]').click()
    signIn()
    get('[data-list] button').click()
    expect(get('[role=status]').textContent).toBe('deleted')
    expect(refreshListings).toHaveBeenLastCalledWith([])
    mount()
    expect(get('[data-list]').textContent).toBe('empty')
  })

  it('reports storage errors without claiming success', () => {
    vi.spyOn(Storage.prototype, 'setItem').mockImplementation(() => { throw Error('Quota') })
    signIn()
    expect(get('[role=status]').textContent).toBe('storage')
    expect(get('[data-panel]').hidden).toBe(true)
  })
})

it('combines type filters with case-insensitive text search and empty state', () => {
  document.body.innerHTML = `<div data-filters><input><button data-filter="all"><b></b></button><button data-filter="zip"><b></b></button></div>
    <div data-kind="zip">Harbor Notes</div><div data-kind="source">Office</div>
    <p data-empty></p><a data-submit hidden></a>`
  const refresh = setupFilter(document.body)
  get('[data-filter=zip]').click()
  expect(get('[data-kind=source]').hidden).toBe(true)
  const input = get<HTMLInputElement>('input')
  input.value = 'OFFICE'
  input.dispatchEvent(new Event('input'))
  expect(get('[data-empty]').hidden).toBe(false)
  get('[data-filter=all]').click()
  expect(get('[data-empty]').hidden).toBe(true)
  expect(get('[data-kind=source]').hidden).toBe(false)
  const draft = document.createElement('div')
  draft.dataset.kind = 'source'
  draft.textContent = 'Pip’s Workbench'
  document.body.append(draft)
  refresh()
  expect(draft.hidden).toBe(true)
  expect(get('[data-filter=all] b').textContent).toBe('3')
  expect(get('[data-filter=zip] b').textContent).toBe('1')
  input.value = 'WORKBENCH'
  input.dispatchEvent(new Event('input'))
  expect(draft.hidden).toBe(false)
  expect(get('[data-kind=zip]').hidden).toBe(true)
})

it('keeps plugin slides, keyboard navigation and captions in sync through wraparound', () => {
  vi.stubGlobal('matchMedia', () => ({ matches: true }))
  try {
    document.body.innerHTML = `<div data-stage>
      <figure data-slide data-caption="Desk"></figure>
      <figure data-slide data-caption="Layout" hidden></figure>
    </div>
    <div data-dots hidden><button data-dot></button><button data-dot></button></div>
    <button data-step="-1" hidden></button><button data-step="1" hidden></button>
    <p data-slide-caption>Desk</p>`
    setupSlides(document.body)
    expect(get('[data-dots]').hidden).toBe(false)
    get('[data-step="1"]').click()
    expect(get('[data-slide-caption]').textContent).toBe('Layout')
    expect(get('[data-dot]:last-child').getAttribute('aria-current')).toBe('true')
    get('[data-stage]').dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight' }))
    expect(get('[data-caption="Layout"]').hidden).toBe(true)
    expect(get('[data-slide-caption]').textContent).toBe('Desk')
    get('[data-step="-1"]').click()
    expect(get('[data-caption="Desk"]').hidden).toBe(true)
    get('[data-dot]').click()
    expect(get('[data-dot]').getAttribute('aria-current')).toBe('true')
  } finally {
    vi.unstubAllGlobals()
  }
})

it('copies code verbatim and selects it when clipboard permission is unavailable', async () => {
  document.body.innerHTML = '<code>test 1\ntest 2</code><button data-done="done" data-manual="select">Copy</button>'
  const writeText = vi.fn().mockResolvedValueOnce(undefined).mockRejectedValueOnce(new Error('Denied'))
  Object.defineProperty(navigator, 'clipboard', { value:{ writeText }, configurable:true })
  setupCopy(document.body)
  get('button').click()
  await Promise.resolve()
  expect(writeText).toHaveBeenCalledWith('test 1\ntest 2')
  expect(get('button').textContent).toBe('done')
  get('button').click()
  await Promise.resolve()
  expect(window.getSelection()?.toString()).toBe('test 1\ntest 2')
  expect(get('button').textContent).toBe('select')
})
