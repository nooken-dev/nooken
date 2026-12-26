// @vitest-environment jsdom
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { githubUrl, setupDrafts } from '../src/lib/drafts'
import { setupCopy } from '../src/lib/clipboard'
import { setupSlides } from '../src/scripts/slides'
import { setupFilter } from '../src/lib/filter'
import { builder } from '../src/scripts/builder'
import { launcher } from '../src/scripts/launcher'
import { tideBrowser } from '../src/scripts/tide-browser'
import { buildings } from '../src/lib/tour'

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
  document.body.innerHTML = '<button data-wrap>Wrap</button><button data-done="done" data-manual="select"><svg></svg><span>Copy</span></button><pre><code><span>test 1</span>\n<span>test 2</span></code></pre>'
  const writeText = vi.fn().mockResolvedValueOnce(undefined).mockRejectedValueOnce(new Error('Denied'))
  Object.defineProperty(navigator, 'clipboard', { value:{ writeText }, configurable:true })
  setupCopy(document.body)
  const copy = get('[data-done]')
  copy.click()
  await Promise.resolve()
  expect(writeText).toHaveBeenCalledWith('test 1\ntest 2')
  expect(copy.textContent).toBe('done')
  expect(copy.hasAttribute('data-copied')).toBe(true)
  copy.click()
  await Promise.resolve()
  expect(window.getSelection()?.toString()).toBe('test 1\ntest 2')
  expect(copy.textContent).toBe('select')
  expect(copy.hasAttribute('data-copied')).toBe(false)
  expect(copy.querySelector('svg')).not.toBeNull()
})

describe('guided Moon desktop', () => {
  const key = (element: HTMLElement, key: string, options?: KeyboardEventInit) =>
    element.dispatchEvent(new KeyboardEvent('keydown', { key, bubbles: true, ...options }))
  const search = (value: string) => {
    const input = get<HTMLInputElement>('input')
    input.value = value
    input.dispatchEvent(new Event('input'))
    return input
  }

  it('hands the scripted launcher over to pointer and keyboard input', () => {
    document.body.innerHTML = `<section><div class="palette"><input><button data-open></button>
      <button data-clear></button><button data-dismiss></button><span role="status"></span>
      <button data-app="chrome" id="chrome">Browser</button>
      <button data-app="terminal" id="terminal">Terminal</button></div></section>`
    const pause = vi.fn(), open = vi.fn(), dismiss = vi.fn()
    const app = launcher(get('section'), pause, open, dismiss)
    app.update(true, 'chr')
    expect(get('#terminal').hidden).toBe(true)
    const input = search('no matches')
    expect(get<HTMLButtonElement>('[data-open]').disabled).toBe(true)
    expect(get('[role=status]').hidden).toBe(false)
    app.update(true, 'chrome')
    expect(input.value).toBe('no matches')
    get('[data-clear]').click()
    expect(pause).toHaveBeenCalled()
    get('#terminal').dispatchEvent(new Event('pointerenter'))
    expect(input.getAttribute('aria-activedescendant')).toBe('terminal')
    key(input, 'Enter')
    expect(open).toHaveBeenLastCalledWith('terminal')
    key(input, 'ArrowDown')
    get('[data-open]').click()
    expect(open).toHaveBeenLastCalledWith('chrome')
    get('[data-dismiss]').click()
    expect(dismiss).toHaveBeenCalledOnce()
  })

  it('filters the builder, places a piece and discards redo history after a new choice', () => {
    document.body.innerHTML = `<section><button data-undo disabled></button><button data-redo disabled></button>
      <button data-find></button><input hidden>
      <div id="moon-pieces"><span role="status" hidden></span>
        ${buildings.map(id => '<button data-item="' + id + '">' + id + '</button>').join('')}
      </div></section>`
    const place = vi.fn()
    builder(get('section'), vi.fn(), place)
    get('[data-find]').click()
    expect(document.activeElement).toBe(get('input'))
    expect(get('#moon-pieces').hidden).toBe(false)
    search('none')
    expect(get('[role=status]').hidden).toBe(false)
    key(search('ROVER'), 'Enter')
    const tile = get('[data-item=rover]')
    expect(document.activeElement).toBe(tile)
    expect(get('input').hidden).toBe(true)
    expect(place).toHaveBeenLastCalledWith(buildings.indexOf('rover'))
    key(tile, 'z', { ctrlKey: true })
    expect(place).toHaveBeenLastCalledWith(0)
    get('[data-redo]').click()
    expect(tile.getAttribute('aria-pressed')).toBe('true')
    get('[data-undo]').click()
    get('[data-item=dish]').click()
    expect(get<HTMLButtonElement>('[data-redo]').disabled).toBe(true)
  })

  it('switches the browser tab, preserves bookmarks and restores the window', () => {
    document.body.innerHTML = `<section><button data-picker></button><div class="tab-list" hidden></div>
      <button data-tab="forecast" data-page="forecast"></button><button data-tab="tests" hidden></button>
      <button data-close-tab></button><button data-new-tab></button><button data-maximize></button>
      <button data-refresh></button><button data-bookmark></button><span class="path"></span></section>`
    const win = get('section')
    const restore = tideBrowser(win, vi.fn())
    get('[data-bookmark]').click()
    get('[data-new-tab]').click()
    expect(get('.path').textContent).toBe('/tests')
    expect(get('[data-bookmark]').getAttribute('aria-pressed')).toBe('false')
    get('[data-close-tab]').click()
    expect(get('.path').textContent).toBe('/forecast')
    expect(get('[data-bookmark]').getAttribute('aria-pressed')).toBe('true')
    get('[data-picker]').click()
    expect(get('.tab-list').hidden).toBe(false)
    key(win, 'Escape')
    expect(get('.tab-list').hidden).toBe(true)
    get('[data-maximize]').click()
    expect(win.hasAttribute('data-expanded')).toBe(true)
    restore()
    expect(win.hasAttribute('data-expanded')).toBe(false)
  })
})
