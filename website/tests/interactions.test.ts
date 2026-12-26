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

describe('marketplace browsing', () => {
  function catalog(extra = '') {
    document.body.innerHTML = `<div data-filters>
      <input maxlength="120"><select><option value="featured"></option><option value="asc"></option></select>
      <button aria-controls="facets"><b></b></button>
      <button data-filter="all" data-facet="category"><b></b></button>
      <button data-filter="places" data-facet="category"><b></b></button>
      <button data-filter="zip" data-facet="kind"><b></b></button>
      <button data-filter="draft" data-facet="kind"><b></b></button>
      </div><div data-rows>
      <a data-kind="zip" data-category="tools"><strong>Harbor Notes</strong></a>
      <a data-kind="source" data-category="places"><strong>Office</strong></a>
      ${extra}</div><p data-empty></p><span data-count></span><button data-reset></button><button data-more></button>`
    const refresh = setupFilter(document.body)
    refresh()
    return refresh
  }
  function search(value: string) {
    const input = get<HTMLInputElement>('input')
    input.value = value
    input.dispatchEvent(new Event('input'))
  }
  afterEach(() => history.replaceState(null, '', '/'))

  it('combines facets, search, reset and newly saved local drafts', () => {
    const refresh = catalog()
    get('[data-filter=zip]').click()
    expect(get('[data-kind=source]').hidden).toBe(true)
    search('OFFICE')
    expect(get('[data-empty]').hidden).toBe(false)
    get('[data-filter=zip]').click()
    expect(get('[data-empty]').hidden).toBe(true)
    expect(get('[data-kind=source]').hidden).toBe(false)
    expect(get('[data-filter=draft]').hidden).toBe(true)
    get('[data-rows]').insertAdjacentHTML('afterbegin', '<a data-kind="draft"><strong>Workbench</strong>João</a>')
    refresh()
    expect(get('[data-kind=draft]').hidden).toBe(true)
    search('joao work')
    expect(get('[data-kind=draft]').hidden).toBe(false)
    expect(get('[data-kind=zip]').hidden).toBe(true)
    get('[data-reset]').click()
    expect(get('[data-filter=all] b').textContent).toBe('3')
    expect(get('[data-filter=zip] b').textContent).toBe('1')
    expect(get('[data-filter=draft] b').textContent).toBe('1')
    expect(location.search).toBe('')
  })

  it('restores a filtered link and reverts alphabetical ordering', () => {
    history.replaceState(null, '', '/?category=places&sort=asc')
    catalog('<a data-kind="external" data-category="places"><strong>A dock</strong>Ferry</a>')
    expect(get('[data-count]').textContent).toBe('2')
    expect(get('[data-rows] strong').textContent).toBe('A dock')
    const select = get<HTMLSelectElement>('select')
    select.value = 'featured'
    select.dispatchEvent(new Event('change'))
    expect(get('[data-rows] strong').textContent).toBe('Harbor Notes')
    expect(location.search).toBe('?category=places')
    get('[data-filter=zip]').click()
    expect(get('[data-empty]').hidden).toBe(false)
    expect(get('[data-filter=places] b').textContent).toBe('0')
    get('[data-filter=all]').click()
    expect(get('[data-count]').textContent).toBe('1')
  })

  it('limits long lists, reveals more and searches every entry', () => {
    catalog(Array.from({length: 45}, (_, i) => `<a href="#" data-kind="external"><strong>Beacon ${i}</strong></a>`).join(''))
    const shown = () => document.querySelectorAll('[data-kind]:not([hidden])')
    expect(shown()).toHaveLength(20)
    get('[data-more]').click()
    expect(shown()).toHaveLength(40)
    expect(document.activeElement).toBe(shown()[20])
    search('beacon 44')
    expect(shown()).toHaveLength(1)
    expect(get('[data-more]').hidden).toBe(true)
    get('[data-reset]').click()
    expect(shown()).toHaveLength(20)
  })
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
