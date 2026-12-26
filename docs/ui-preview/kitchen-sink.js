const parcel = sample('#sink-parcel')
const parcelName = sample('#sink-parcel-name')
const parcelCount = sample('#sink-parcel-quantity')
const parcelResult = sample('#sink-form-result')
const parcelDestination = parcel.elements.namedItem('destination')
const parcelDestinations = ['Seaside Studio', 'Harbor landing', 'Lighthouse lookout']
const masterCheck = sample('#sink-check-all')
const handlingChecks = [...parcel.querySelectorAll('[name=handling]')]
const pocketSearch = sample('#sink-search')
const pocketRows = [...kitchen.querySelectorAll('.sink-table tbody tr')]
const parcelProgress = sample('#sink-progress')

function cycleFocus(nodes, key) {
  const items = Array.from(nodes)
  const current = items.indexOf(document.activeElement)
  const step = key === 'ArrowUp' || key === 'ArrowLeft' ? -1 : 1
  const index = key === 'Home' ? 0 : key === 'End' ? items.length - 1 : (current + step + items.length) % items.length
  items[index].focus()
  return items[index]
}

function jumpTo(id) {
  if (!guide || page !== kitchenChapter) {
    guide = true
    navigate(kitchenChapter)
  }
  const target = sample('#' + id)
  if (!target) return
  if (!target.matches('input,button,summary')) target.tabIndex = -1
  target.scrollIntoView({ block: 'start', behavior: 'instant' })
  target.focus({ preventScroll: true })
}

const componentCatalog = [
  ['sink-controls','sliders','Buttons & choices','action primary quiet switch toggle slider radio volume'],
  ['sink-forms','edit','Fields & forms','text input textarea stepper picker dropdown select number label validation error'],
  ['sink-date-label','clock','Calendar & date picker','postmark month day'],
  ['sink-delivery','check','Radio buttons & checkboxes','checked mixed indeterminate handling labels'],
  ['sink-managed','lock','Read-only & managed inputs','disabled reference locked field'],
  ['sink-places-title','location','Destination list','selectable item row locked'],
  ['sink-postcards-title','photos','Postcard tiles','illustrations cards selected choice'],
  ['sink-pockets-title','grid','Search & inventory table','filter sort data columns empty state'],
  ['sink-accordion','down','Accordion','expand collapse disclosure'],
  ['sink-tabs','split','Tabs & vertical scroll','panel list view timetable ferry pagination'],
  ['sink-gallery','camera','Horizontal scroll & carousel','album gallery photo lightbox pagination'],
  ['sink-anchored','more','Popover, menu & tooltip','popup dropdown actions hints help'],
  ['sink-modals','window_restore','Dialogs & drawer','popup modal sheet alert confirm cancel'],
  ['sink-command','find','Command search','find components'],
  ['sink-skeleton','reload','Skeleton & spinner','loading placeholder avatar'],
  ['sink-packing','cube','Progress bar','meter percent'],
  ['sink-status','bell','Status tags, errors & toasts','alert retry badge feedback notification'],
  ['sink-hud','bag','HUD & plugins','plugin keyboard shortcuts quickbar kbd'],
  ['sink-motion','pointer','Button states','enabled disabled pressed hovered focus blocked selected busy'],
  ['sink-blocked','lock','Blocked action','reason unavailable requirement'],
  ['sink-timing','clock','Transition timing','duration hover press motion animation'],
  ['sink-easing','tracks','Easing curves','smoothing function cubic bezier linear reduced motion quint expo quart copy']
]
$('#find-controls').onclick = findComponent
function findComponent() {
  openDialog('Find a component',
    '<input id="find-query" type="search" class="sink-text" placeholder="Search the kitchen sink" aria-label="Search components" autocomplete="off" role="combobox" aria-expanded="true" aria-controls="find-results" aria-autocomplete="list">' +
    '<div class="matches" id="find-results" role="listbox" aria-label="Components"></div><p role="status" id="no-matches" hidden>No matches. Try “button” or “scroll”.</p>',
    '#find-query', 'finder')
  const query = $('#find-query')
  function results() {
    const words = query.value.toLowerCase().trim().split(/\s+/).map(term => term.replace(/s$/,''))
    const found = componentCatalog.filter(([, , name, terms]) => words.every(word => (name.toLowerCase() + ' ' + terms).includes(word)))
    $('#find-results').innerHTML = found.map(([id, symbol, name], i) =>
      '<button tabindex="-1" role="option" class="entry" id="result-' + id + '" data-result="' + id + '" aria-selected="' + (i === 0) + '">' + icon(symbol) + name + '<span class="trail">' + icon('right') + '</span></button>').join('')
    $('#no-matches').hidden = !!found.length
    if (found.length) query.setAttribute('aria-activedescendant', 'result-' + found[0][0])
    else query.removeAttribute('aria-activedescendant')
    $('#find-results').scrollTop = 0
  }
  query.addEventListener('input', results)
  results()
}
function moveResult(step) {
  const matches = all('[data-result]')
  if (!matches.length) return
  const index = matches.findIndex(item => item.getAttribute('aria-selected') === 'true')
  const next = matches[(index + step + matches.length) % matches.length]
  for (const match of matches) match.setAttribute('aria-selected', String(match === next))
  $('#find-query').setAttribute('aria-activedescendant', next.id)
  next.scrollIntoView({ block: 'nearest' })
}

const shortDate = new Intl.DateTimeFormat('en', { day:'numeric', month:'short', year:'numeric' })
const longDate = new Intl.DateTimeFormat('en', { dateStyle:'full' })
const monthName = new Intl.DateTimeFormat('en', { month:'long', year:'numeric' })
let postmark, calendarDay
function setPostmark(day) {
  postmark = new Date(day)
  sample('#postmark-value').textContent = longDate.format(day)
  parcelResult.hidden = true
}
setPostmark(new Date())
function showCalendar() {
  calendarDay = new Date(postmark)
  openDialog('Postmark date',
    '<div class="row month-head"><button class="round" aria-label="Previous month" data-month="-1">' + icon('left') +
    '</button><h3 id="month-name" aria-live="polite"></h3><button class="round" aria-label="Next month" data-month="1">' +
    icon('right') + '</button></div><div class="calendar-grid" role="group" aria-labelledby="month-name"></div>' +
    '<div class="actions"><button class="chunk" data-today>Today</button>' + cancelAction + '</div>', '[data-do=cancel]', 'calendar')
  paintCalendar(true)
}
function paintCalendar(focus) {
  const y = calendarDay.getFullYear(), m = calendarDay.getMonth()
  const start = (new Date(y,m,1).getDay()+6)%7
  const length = new Date(y,m+1,0).getDate()
  const today = new Date().toDateString()
  $('#month-name').textContent = monthName.format(calendarDay)
  let html = ['Mo','Tu','We','Th','Fr','Sa','Su'].map(day=>'<span aria-hidden="true">'+day+'</span>').join('')
  for (let d=1; d<=length; d++) {
    const date = new Date(y,m,d)
    html += '<button data-day="' + d + '" aria-label="' + longDate.format(date) + '" tabindex="' + (d === calendarDay.getDate()?0:-1) + '"' +
      (d===1?' style="grid-column:'+(start+1)+'"':'') + (date.toDateString()===today?' aria-current="date"':'') +
      ' aria-pressed="' + (date.toDateString()===postmark.toDateString()) + '">' + d + '</button>'
  }
  $('.calendar-grid').innerHTML = html
  if (focus) $('.calendar-grid [tabindex="0"]').focus()
}
function shiftMonth(direction) {
  const day = calendarDay.getDate()
  calendarDay.setDate(1)
  calendarDay.setMonth(calendarDay.getMonth()+direction)
  calendarDay.setDate(Math.min(day,new Date(calendarDay.getFullYear(),calendarDay.getMonth()+1,0).getDate()))
}
function moveDate(key) {
  const weekday = (calendarDay.getDay()+6)%7
  const offsets = {ArrowLeft:-1,ArrowRight:1,ArrowUp:-7,ArrowDown:7,Home:-weekday,End:6-weekday}
  if (key==='PageUp'||key==='PageDown') shiftMonth(key==='PageUp'?-1:1)
  else if (Object.hasOwn(offsets,key)) calendarDay.setDate(calendarDay.getDate()+offsets[key])
  else return false
  paintCalendar(true)
  return true
}

const stops = ['Lighthouse lookout','Seaside Studio','West jetty','Shell beach','North cove','Gull point','Pebble quay','Clifftop path']
for (const [i, panel] of [...kitchen.querySelectorAll('.timetable')].entries()) {
  panel.innerHTML = stops.map((stop, n) => '<div class="sailing"><time>' + String(9+n).padStart(2,'0') +
    (i ? ':35' : ':00') + '</time><strong>' + (i ? stops.at(-1-n) : stop) + '</strong><small>Pier ' + (1 + (n+i)%3) + '</small></div>').join('')
  panel.addEventListener('scroll', updateSailings)
  new ResizeObserver(updateSailings).observe(panel)
}
function updateSailings() {
  const panel = sample('.timetable:not([hidden])')
  if (!panel.clientHeight) return
  const rect = panel.getBoundingClientRect()
  const rows = Array.from(panel.children)
  const visible = rows.filter(row => {
    const box = row.getBoundingClientRect()
    const middle = (box.top+box.bottom)/2
    return middle>=rect.top && middle<=rect.bottom
  })
  const summary = (rows.indexOf(visible[0])+1)+'–'+(rows.indexOf(visible.at(-1))+1)+' of '+rows.length
  const label = sample('#visible-sailings')
  if (label.textContent !== summary) label.textContent = summary
  const earlier = sample('[data-sail="-1"]'), later = sample('[data-sail="1"]')
  const current = document.activeElement
  earlier.disabled = panel.scrollTop < 1
  later.disabled = panel.scrollTop > panel.scrollHeight-panel.clientHeight-1
  if (current===earlier && earlier.disabled) later.focus({preventScroll:true})
  if (current===later && later.disabled) earlier.focus({preventScroll:true})
}
function selectTab(button) {
  for (const tab of kitchen.querySelectorAll('[role=tab]')) {
    const current = button === tab
    tab.setAttribute('aria-selected', String(current))
    tab.tabIndex = current ? 0 : -1
    const panel = sample('#' + tab.getAttribute('aria-controls'))
    panel.hidden = !current
    if (current) panel.scrollTop = 0
  }
  updateSailings()
}
function toggleFold(button) {
  const opening = button.getAttribute('aria-expanded') === 'false'
  for (const fold of button.closest('.folds,.sink-disclosure').querySelectorAll('button')) {
    const expanded = fold === button && opening
    fold.setAttribute('aria-expanded', String(expanded))
    sample('#' + fold.getAttribute('aria-controls')).inert = !expanded
  }
}

const album = sample('.album')
const photos = [...album.children]
let photoIndex = 0, imageIndex = 0
const wrapPhoto = i => (i + photos.length) % photos.length
function displayIndex(i) {
  photoIndex = i
  sample('#album-page').textContent = (i + 1) + ' / ' + photos.length
}
function slideAlbum(by, focus = false) {
  const i = wrapPhoto(photoIndex + by)
  displayIndex(i)
  const photo = photos[i]
  const center = element => { const r = element.getBoundingClientRect(); return r.left + r.width / 2 }
  album.scrollBy({ left:center(photo) - center(album), behavior:values.motion ? 'instant' : 'smooth' })
  if (focus) photo.focus({preventScroll:true})
}
album.addEventListener('scrollend', () => {
  const middle = album.getBoundingClientRect().left + album.clientWidth / 2
  const distances = photos.map(item => Math.abs(item.getBoundingClientRect().left + item.clientWidth / 2 - middle))
  displayIndex(distances.indexOf(Math.min(...distances)))
})
function viewPhoto(i) {
  imageIndex = i
  openDialog(photos[i].textContent,
    '<div class="photo-detail" role="img" data-photo="' + i + '"></div><div class="album-nav">' +
    '<button class="round" aria-label="Previous photo" data-shift="-1">' + icon('left') + '</button><output></output>' +
    '<button class="round" aria-label="Next photo" data-shift="1">' + icon('right') + '</button></div>', '[data-do=cancel]', 'album-view')
  changePhoto(0)
}
function changePhoto(by) {
  imageIndex = wrapPhoto(imageIndex + by)
  $('#modalTitle').textContent = photos[imageIndex].textContent
  $('.photo-detail').dataset.photo = imageIndex
  $('.photo-detail').setAttribute('aria-label', 'Landside lighthouse · ' + photos[imageIndex].textContent)
  $('.album-view output').textContent = (imageIndex + 1) + ' / ' + photos.length
}

const tip = sample('#sink-tip')
const tipButton = tip.previousElementSibling
const controlTip = $('#control-tooltip')
const tipSelector = '[data-tooltip], .round[aria-label]:not([title])'
let tipOwner, tipTimer
let flyout = null, anchor = null, flyoutScroll = 0, tipScroll = 0
function anchorScale(button) {
  if (button.closest('.removable-drive')) return nativeCanvasScale() || 1
  return Number(button.closest('[data-native-book]')?.style.getPropertyValue('--native-book-scale')) || 1
}
function placeNear(panel, button) {
  const box = button.getBoundingClientRect()
  const widgets = panel === controlTip ? button.closest('.widget-column.hud-left') : null
  const edge = (widgets || button.closest('.app-dock'))?.getBoundingClientRect() || box
  const locationPicker = button.matches('.dock-island')
  const scale = anchorScale(button)
  panel.style.zoom = scale
  const width = panel.offsetWidth * scale, height = panel.offsetHeight * scale
  const gap = (widgets ? paintMetric('SM') : Number.parseFloat(token(locationPicker?'picker-inset':panel===optionList?'picker-gap':'icon-gap'))) * scale
  const below = innerHeight - edge.bottom
  const downward = !widgets && (below >= height + gap || below > edge.top)
  let top = downward ? edge.bottom + gap : edge.top - height - gap
  const row=button.closest('.row')?.getBoundingClientRect()
  const alignEnd=button.closest('.removable-drive')||(row&&box.right>=row.right-2)
  let ideal = panel===optionList&&!locationPicker&&!panel.classList.contains('dock-desktop-menu') ? (alignEnd?box.right-width:box.left) : box.left+(box.width-width)/2
  if (widgets) {
    top -= widgets.querySelector('.widget-collapse').getBoundingClientRect().height
    const beside = edge.right + widgets.querySelector('.widget-edge').getBoundingClientRect().width + gap
    if ((box.top > edge.top || top < gap) && beside + width <= innerWidth - gap) {
      ideal = beside
      top = box.top + (box.height - height) / 2
    }
  }
  const inset = widgets ? gap : paintMetric('MD') * scale
  const left = Math.max(inset,Math.min(innerWidth-width-inset,ideal))
  panel.style.setProperty('--from-edge', downward ? '-6px' : '6px')
  panel.style.setProperty('--anchor-y', downward ? 'top' : 'bottom')
  panel.style.setProperty('--anchor-x', (box.left + box.width/2 - left) / scale + 'px')
  panel.style.top = Math.max(inset,Math.min(innerHeight - height - inset,top)) / scale + 'px'
  panel.style.left = left / scale + 'px'
}
function hideControlTip() {
  clearTimeout(tipTimer)
  if (controlTip.matches(':popover-open')) controlTip.hidePopover()
  if (tipOwner?.getAttribute('aria-describedby') === controlTip.id) tipOwner.removeAttribute('aria-describedby')
  tipOwner = null
}
function cueControlTip(target, keyboard) {
  if (target === tipOwner || target === tipButton) return
  hideControlTip()
  if (!target || target.matches('[aria-haspopup][aria-expanded=true]') ||
      target.disabled && !target.dataset.tooltip || flyout && !flyout.contains(target)) return
  const label = target.dataset.tooltip || target.getAttribute('aria-label')
  if (!label) return
  tipOwner = target
  const show = () => {
    if (!target.isConnected || !target.getClientRects().length || flyout && !flyout.contains(target)) return
    controlTip.textContent = label
    if (!target.hasAttribute('aria-describedby') && label !== target.getAttribute('aria-label')) {
      target.setAttribute('aria-describedby',controlTip.id)
    }
    controlTip.showPopover()
    placeNear(controlTip,target)
  }
  if (keyboard) show()
  else tipTimer = setTimeout(show,500)
}
document.addEventListener('pointerover', e => {
  if (e.pointerType === 'mouse') cueControlTip(e.target.closest(tipSelector),false)
})
document.addEventListener('pointerout', e => {
  if (tipOwner?.contains(e.target) && !tipOwner.contains(e.relatedTarget) && !tipOwner.matches(':focus-visible')) hideControlTip()
})
document.addEventListener('focusin', e => {
  if (e.target.matches(':focus-visible')) cueControlTip(e.target.closest(tipSelector),true)
})
document.addEventListener('focusout', e => {
  if (e.target === tipOwner && !tipOwner.matches(':hover')) hideControlTip()
})
for (const signal of ['pointerdown','scroll']) document.addEventListener(signal,hideControlTip,true)
function hideTip() { tip.hidden = true; hideControlTip() }
function showTip() {
  if (flyout || modal.open) return
  tip.hidden = false
  tipScroll = content.scrollTop
  placeNear(tip,tipButton)
}
tipButton.addEventListener('pointerenter', e => { if (e.pointerType === 'mouse') showTip() })
tipButton.addEventListener('pointerleave', () => { if (document.activeElement !== tipButton) hideTip() })
tipButton.addEventListener('focus', showTip)
tipButton.addEventListener('blur', hideTip)
tipButton.addEventListener('click', showTip)
function closeFlyout(restore = true, pointerChoice = false) {
  if (!flyout) return
  const last = anchor
  if (flyout.matches(':popover-open')) flyout.hidePopover()
  last.setAttribute('aria-expanded', 'false')
  flyout = anchor = null
  if (restore) {
    // A popover can restore an existing keyboard ring when it hides.
    if (pointerChoice && last.matches(':focus-visible')) last.blur()
    last.focus({preventScroll:true, focusVisible:pointerChoice ? false : undefined})
  }
}
const optionList=$('#option-list')
let optionPrefix='',optionTypedAt=0
function focusOption(letter){
  const now=performance.now(),options=Array.from(optionList.querySelectorAll('button:enabled'))
  optionPrefix=(now-optionTypedAt<650?optionPrefix:'')+letter.toLowerCase()
  optionTypedAt=now
  const start=options.indexOf(document.activeElement)+1
  const ordered=options.slice(start).concat(options.slice(0,start))
  const match=prefix=>ordered.find(b=>b.textContent.trim().toLowerCase().startsWith(prefix))
  const found=match(optionPrefix)||match(optionPrefix=letter.toLowerCase())
  found?.focus()
}
function openOptions(button,label,items,selected,choose,art=[],decorate=null){
  const same=anchor===button
  closeFlyout(false)
  if(same)return
  hideTip()
  anchor=button
  flyout=optionList
  flyoutScroll=content.scrollTop
  optionPrefix=''
  button.setAttribute('aria-expanded','true')
  button.setAttribute('aria-controls',optionList.id)
  const box=button.getBoundingClientRect()
  const edge=button.closest('.app-dock')?.getBoundingClientRect()||box
  const scale=anchorScale(button)
  optionList.setAttribute('aria-label',label)
  optionList.setAttribute('role',decorate?'dialog':'listbox')
  optionList.style.minWidth=Math.min((innerWidth-24)/scale,Math.max(box.width/scale,184))+'px'
  optionList.style.maxHeight=((Math.max(edge.top,innerHeight-edge.bottom)-24)/scale)+'px'
  optionList.classList.toggle('dock-desktop-menu',!!decorate)
  optionList.toggleAttribute('data-hide-scrollbar',button.hasAttribute('data-hide-scrollbar'))
  optionList.replaceChildren(...items.map((item,i)=>{
    const el=document.createElement('button')
    el.type='button'
    el.tabIndex=-1
    el.className='entry'
    el.setAttribute('role','option')
    el.setAttribute('aria-selected',String(i===selected))
    if(art[i])el.innerHTML=art[i]
    const check = document.createElement('span')
    check.className = 'option-check'
    check.setAttribute('aria-hidden','true')
    if(i===selected)check.innerHTML=icon('check')
    if(selected>=0)el.prepend(check)
    const text=document.createElement('span')
    if(button.dataset.pick==='language'&&i===3)text.lang='zh-CN'
    text.textContent=item
    el.append(text)
    el.onclick=e=>{closeFlyout(true,e.detail>0);choose(i)}
    return el
  }))
  const current=optionList.children[selected]||optionList.firstElementChild
  if(decorate)decorate(optionList)
  optionList.showPopover()
  placeNear(optionList,button)
  optionList.scrollTop=current.offsetTop-(optionList.clientHeight-current.offsetHeight)/2
  current.focus({preventScroll:true})
}
optionList.addEventListener('pointermove',e=>{
  const item=e.target.closest('[role=option]')
  if(item&&e.pointerType!=='touch'&&item!==document.activeElement)item.focus({preventScroll:true})
})
function openFlyout(button, last = false) {
  const previous = anchor
  closeFlyout(false)
  if (previous === button) return
  hideTip()
  anchor = button
  flyoutScroll = content.scrollTop
  flyout = sample('#' + button.dataset.popup)
  if (flyout.id === 'postage') {
    const count = parcelCount.validity.valid ? parcelCount.valueAsNumber : 0
    sample('#stamp-total').textContent = count ? count + (count === 1 ? ' parcel needs 1 stamp.' : ' parcels need ' + count + ' stamps.') : 'Choose a parcel count from 1 to 12.'
  }
  button.setAttribute('aria-expanded','true')
  flyout.showPopover()
  placeNear(flyout,button)
  const items = [...flyout.querySelectorAll('button')]
  items.at(last ? -1 : 0).focus({preventScroll:true})
}
for (const el of kitchen.querySelectorAll('.flyout')) {
  // One focused item drives both the highlight and Enter. A stationary pointer
  // must leave arrow-key and controller navigation alone.
  el.addEventListener('pointermove', event => {
    const item = event.target.closest('[role=menuitem]')
    if (!item || event.pointerType === 'touch' || item === document.activeElement) return
    document.activeElement?.classList.remove('padfocus')
    item.focus({preventScroll:true})
  })
  el.addEventListener('toggle', () => {
    if (flyout === el && !el.matches(':popover-open')) closeFlyout(false)
  })
}
document.addEventListener('pointerdown', e => {
  if (!e.target.closest('.sink-tooltip')) hideTip()
  if (flyout && !flyout.contains(e.target) && !anchor.contains(e.target)) closeFlyout(false)
},true)
document.addEventListener('focusin', e => {
  if (flyout && !flyout.contains(e.target) && e.target !== anchor) closeFlyout(false)
})
content.addEventListener('scroll', () => {
  if (flyout && content.scrollTop !== flyoutScroll) closeFlyout()
  if (content.scrollTop !== tipScroll) hideTip()
})
addEventListener('resize',()=>{closeFlyout();hideTip()})
const portrait = $('#puff').cloneNode(true)
portrait.removeAttribute('id')
portrait.setAttribute('viewBox','0 0 110 91')
sample('.portrait').append(portrait)
function loadLetter(button) {
  const panel = sample('.mail-sample')
  if (panel.getAttribute('aria-busy') === 'true') return
  const status = sample('#load-status')
  panel.setAttribute('aria-busy','true')
  sample('.placeholder').hidden = false
  sample('.mail-item').hidden = true
  button.setAttribute('aria-disabled','true')
  button.innerHTML = '<span class="spinner" aria-hidden="true"></span>Loading'
  status.textContent = 'Checking the mailbag…'
  setTimeout(() => {
    sample('.placeholder').hidden = true
    sample('.mail-item').hidden = false
    panel.setAttribute('aria-busy','false')
    button.removeAttribute('aria-disabled')
    button.innerHTML = icon('reload') + 'Replay'
    status.textContent = 'One letter received.'
  },1600)
}

function showFieldError(field, error, invalid) {
  field.setAttribute('aria-invalid', String(invalid))
  error.hidden = !invalid
}

function setParcelDestination(name) {
  parcelDestination.value = name
  sample('#sink-destination-value').textContent = name
  parcelResult.hidden = true
}

function syncHandlingLabels() {
  const selected = handlingChecks.filter(checkbox => checkbox.checked).length
  masterCheck.checked = selected === handlingChecks.length
  masterCheck.indeterminate = selected > 0 && !masterCheck.checked
  masterCheck.nextElementSibling.innerHTML = icon(masterCheck.indeterminate ? 'minus' : 'check')
}

function setExampleChoice(button, selected) {
  button.setAttribute('aria-pressed', String(selected))
  const slot = button.querySelector('[data-choice-mark]')
  if (slot) {
    slot.innerHTML = selected ? mark : ''
    return
  }
  button.querySelector('.mark')?.remove()
  if (selected) button.insertAdjacentHTML('beforeend', mark)
}

function filterPockets() {
  const query = pocketSearch.value.trim().toLocaleLowerCase()
  for (const row of pocketRows) row.hidden = !row.textContent.toLocaleLowerCase().includes(query)
  const matches = pocketRows.filter(row => !row.hidden).length
  sample('#sink-table-status').textContent = matches ? matches + (matches === 1 ? ' item' : ' items') : 'No items match your search.'
  sample('#sink-empty-reset').hidden = matches !== 0
}

function sortPockets(button) {
  const key = button.value
  const direction = button.parentElement.getAttribute('aria-sort') === 'ascending' ? 'descending' : 'ascending'
  const factor = direction === 'ascending' ? 1 : -1
  for (const header of kitchen.querySelectorAll('.table-sort')) {
    header.parentElement.removeAttribute('aria-sort')
    header.querySelector('[data-sort-icon]').innerHTML = ''
  }
  button.parentElement.setAttribute('aria-sort', direction)
  button.querySelector('[data-sort-icon]').innerHTML = icon(direction === 'ascending' ? 'up' : 'down')
  const ordered = [...pocketRows].sort((a, b) => {
    const difference = key === 'count' ? Number(a.dataset.count) - Number(b.dataset.count) : a.dataset.item.localeCompare(b.dataset.item)
    return factor * difference
  })
  sample('.sink-table tbody').append(...ordered)
}

function updatePackingProgress(value) {
  parcelProgress.value = value
  parcelProgress.nextElementSibling.style.setProperty('--progress', parcelProgress.position * 100 + '%')
  sample('#sink-progress-value').value = parcelProgress.value + '%'
  const next = sample('#sink-progress-next')
  const wasFocused = document.activeElement === next
  next.disabled = parcelProgress.value === 100
  if (next.disabled && wasFocused) sample('[data-example=reset-progress]').focus()
}

updatePackingProgress(parcelProgress.value)

// Read the timing reference from the same tokens used by the controls.
const timings = [
  ['Press','press-time','Ease Out Quint'],
  ['Hover & release','hover-time','Ease Out Quint'],
  ['Tabs, switches & accordion','change-time','Ease Out Quint'],
  ['Progress bar','progress-time','Ease Out Quint'],
  ['Popup entry','enter-time','Ease Out Expo'],
  ['Popup exit','exit-time','Ease In Out Quart'],
  ['Page change','page-time','Ease In Out Quart'],
  ['Weather tint','scene-time','Ease In Out Quart'],
  ['Toast hold','toast-hold','Still']
]
sample('.timing-list').innerHTML = timings.map(([label, duration, easing]) =>
  '<div><dt>' + label + '</dt><dd>' + token(duration).replace('ms',' ms') + '</dd><dd>' + easing + '</dd></div>'
).join('')
const timeline = sample('#curve-time')
const playbackButton = sample('#play-curves')
async function copyCurve(node) {
  try {
    await navigator.clipboard.writeText(node.textContent)
    toast('Curve copied')
  } catch {
    const selection = window.getSelection()
    selection.selectAllChildren(node)
    if (document.execCommand?.('copy')) {
      selection.removeAllRanges()
      toast('Curve copied')
    } else toast('Curve selected. Use Copy to save it.')
  }
}
const curves = [
  ['Ease Out Quint',token('quint')],
  ['Ease Out Expo',token('expo')],
  ['Ease In Out Quart',token('quart')],
  ['Linear','linear']
].map(([label, formula]) => {
  const [x1,y1,x2,y2] = formula === 'linear' ? [0,0,1,1] : formula.slice(13,-1).split(',').map(Number)
  const view = document.createElement('div')
  view.className = 'curve'
  view.innerHTML = '<svg class="curve-plot" viewBox="-12 -12 124 124" aria-hidden="true">' +
    '<path class="axis" d="M0 0V100H100"/><path d="M0 100 C' + [x1*100,100-y1*100,x2*100,100-y2*100,100,0].join(' ') + '"/><circle r="9"/></svg>' +
    '<div><div class="row"><strong>' + label + '</strong><b></b></div><div class="formula-row"><p class="formula">' + formula + '</p>' +
    '<button type="button" class="chunk curve-copy" aria-label="Copy ' + label + ' curve">' + icon('copy') + 'Copy curve</button></div>' +
    '<div class="curve-track" aria-hidden="true"><i></i></div></div>'
  view.querySelector('.curve-copy').addEventListener('click', () => copyCurve(view.querySelector('.formula')))
  sample('#curve-examples').append(view)
  // The x coordinate is elapsed time. Solve it before sampling the y coordinate.
  const cubic = (t,a,b) => 3*(1-t)*(1-t)*t*a + 3*(1-t)*t*t*b + t*t*t
  function evaluate(x) {
    if (x === 0 || x === 1 || formula === 'linear') return x
    let lo = 0, hi = 1
    for (let j=0;j<20;j++) {
      const t = (lo+hi)/2
      if (cubic(t,x1,x2) < x) lo=t
      else hi=t
    }
    return cubic((lo+hi)/2,y1,y2)
  }
  return {evaluate, circle:view.querySelector('circle'), dot:view.querySelector('i'), label:view.querySelector('b')}
})
let playback = 0
function drawCurves(milliseconds) {
  const x = milliseconds / 1000
  timeline.value = milliseconds
  timeline.setAttribute('aria-valuetext',milliseconds + ' milliseconds')
  timeline.parentElement.style.setProperty('--fraction', x)
  sample('#curve-clock').textContent = milliseconds + ' ms'
  for (const curve of curves) {
    const travel = 100 * curve.evaluate(x)
    curve.circle.setAttribute('cx',100*x)
    curve.circle.setAttribute('cy',100-travel)
    curve.dot.style.left = travel + '%'
    curve.label.textContent = Math.round(travel) + '%'
  }
}
function stopPlayback() {
  if (!playback) return
  cancelAnimationFrame(playback)
  playback = 0
  playbackButton.innerHTML = icon('play') + 'Play'
}
function playCurves() {
  if (playback) {stopPlayback();return}
  if (values.motion) return
  playbackButton.innerHTML = icon('pause') + 'Pause'
  const start = performance.now()
  function frame(now) {
    const ms = Math.min(1000,Math.max(0,Math.round(now-start)))
    drawCurves(ms)
    if (ms < 1000) playback = requestAnimationFrame(frame)
    else stopPlayback()
  }
  playback = requestAnimationFrame(frame)
}
function syncMotion() {
  if (values.motion) stopPlayback()
  const toggle = sample('[data-example=motion]')
  toggle.setAttribute('aria-checked',String(values.motion))
  toggle.textContent = values.motion ? 'On' : 'Off'
  playbackButton.disabled = values.motion
  sample('#motion-hint').textContent = values.motion ?
    'Transitions are instant. The island stays still. Drag the timeline below to inspect each curve.' :
    'Skip transitions and keep the island still. Focus, color and status messages stay visible.'
}
drawCurves(350)
function stampState(attached) {
  const toggle = sample('[data-example=stamp]')
  toggle.setAttribute('aria-checked',String(attached))
  toggle.textContent = attached ? 'On' : 'Off'
  const send = sample('#mail-send')
  send.setAttribute('aria-disabled',String(!attached))
  send.classList.toggle('primary',attached)
  send.innerHTML = icon(attached ? 'send':'lock') + 'Send letter'
  sample('#stamp-hint').textContent = attached ? 'Ready to send.' : 'Attach a stamp to send this letter.'
}
const kitchenActions = {
  calendar: showCalendar,
  pin(button) {
    const pinned = button.getAttribute('aria-pressed') === 'false'
    button.setAttribute('aria-pressed',String(pinned))
    button.classList.toggle('primary',pinned)
    button.innerHTML = icon(pinned?'check':'pin') + (pinned?'Pinned':'Try pinning')
  },
  stamp(button) { stampState(button.getAttribute('aria-checked') !== 'true') },
  send(button) {
    if (button.getAttribute('aria-disabled') === 'true') return
    stampState(false)
    toast('Sample letter sent')
  },
  motion() {
    values.motion = !values.motion
    scene()
    syncMotion()
  },
  play: playCurves,
  finder: findComponent,
  load: loadLetter,
  letter() {
    openDialog('A letter from Pip',
      '<div class="dialog-stack"><div class="mail-item">' + sample('.portrait').outerHTML + '<div><strong>Pip</strong><p>Harbor landing · 9 am</p></div></div>' +
      '<p>Your parcel is at the pier. I left it under the blue awning so it stays dry.</p><div class="actions">' +
      action('Got it','cancel','check','primary') + '</div></div>', '.actions .chunk')
  },
  drawer() {
    const rows = parcelDestinations.map((name,i) => '<button class="entry" data-drawer-item="' + i + '">' +
      icon(['file','cube','photos'][i]) + ['Letter','Parcel','Postcard'][i] + '<small>' + name + '</small>' + icon('right') + '</button>').join('')
    openDialog('Mailbag','<div class="dialog-stack"><p>Choose a delivery to see where it’s going.</p><div>' + rows +
      '</div><div class="sink-surface" aria-live="polite" id="bag-detail" hidden></div></div>', '[data-do=cancel]','drawer')
  },
  switch(button) {
    const on = button.getAttribute('aria-checked') !== 'true'
    button.setAttribute('aria-checked', String(on))
    button.textContent = on ? 'On' : 'Off'
  },
  destination(button) {
    openOptions(button,'Destination',parcelDestinations,parcelDestinations.indexOf(parcelDestination.value),
      i=>setParcelDestination(parcelDestinations[i]),parcelDestinations.map(()=>icon('location')))
  },
  'clear-search'() {
    pocketSearch.value = ''
    filterPockets()
    pocketSearch.focus()
  },
  sort: sortPockets,
  'table-select'(button) {
    for (const item of kitchen.querySelectorAll('.table-item')) item.setAttribute('aria-pressed', String(item === button))
  },
  advance() {
    updatePackingProgress(parcelProgress.value + 20)
  },
  'reset-progress'() {
    updatePackingProgress(40)
  },
  retry(button) {
    const status = sample('#sink-printer-status')
    status.textContent = 'Connecting to the label printer…'
    button.disabled = true
    setTimeout(() => {
      status.textContent = 'Label printer ready.'
      button.disabled = false
    }, 600)
  },
  confirm() {
    confirmAction('Clear the test label?', 'Clear the fields and label preview on this page?',
      '<button type="button" class="chunk danger" data-clear-label>' + icon('trash') + 'Clear label</button>')
  },
}

for (const button of kitchen.querySelectorAll('[data-choice][aria-pressed=true]')) setExampleChoice(button, true)
syncHandlingLabels()

kitchen.addEventListener('click', event => {
  const button = event.target.closest('button')
  if (!button || button.disabled) return
  if (button.hasAttribute('data-popup')) { openFlyout(button); return }
  if (button.closest('.flyout')) closeFlyout()
  if (button.dataset.jump) jumpTo(button.dataset.jump)
  if (button.matches('.folds button,.sink-disclosure button')) toggleFold(button)
  if (button.matches('[role=tab]')) selectTab(button)
  if (button.hasAttribute('data-slide')) slideAlbum(Number(button.dataset.slide))
  if (button.hasAttribute('data-sail')) {
    const target = sample('.timetable:not([hidden])')
    const last = target.scrollHeight - target.clientHeight
    const next = target.scrollTop + target.clientHeight * Number(button.dataset.sail)
    const margin = target.firstElementChild.offsetHeight / 2
    const top = next < margin ? 0 : next > last-margin ? last : next
    target.scrollTo({top,behavior:values.motion?'instant':'smooth'})
  }
  if (button.hasAttribute('data-photo')) viewPhoto(Number(button.dataset.photo))
  if (button.hasAttribute('data-choice')) {
    for (const choice of button.closest('[data-choose]').querySelectorAll('[data-choice]')) setExampleChoice(choice, choice === button)
  }
  if (button.dataset.step) {
    const step = Number(button.dataset.step)
    if (step > 0) parcelCount.stepUp(step)
    else parcelCount.stepDown(-step)
    parcelCount.dispatchEvent(new Event('input', { bubbles: true }))
  }
  if (button.dataset.toast) toast(button.dataset.toast)
  if (button.dataset.example) kitchenActions[button.dataset.example](button)
})

kitchen.addEventListener('input', event => {
  if (event.target === pocketSearch) filterPockets()
})

parcel.addEventListener('change', event => {
  const input = event.target
  if (input === masterCheck) {
    for (const checkbox of handlingChecks) checkbox.checked = masterCheck.checked
  }
  if (input === masterCheck || input.name === 'handling') syncHandlingLabels()
})

parcel.addEventListener('input', event => {
  parcelResult.hidden = true
  if (event.target === parcelName && parcelName.value.trim()) showFieldError(parcelName, sample('#sink-name-error'), false)
  if (event.target === parcelCount && parcelCount.validity.valid) showFieldError(parcelCount, sample('#sink-quantity-error'), false)
})

parcel.addEventListener('submit', event => {
  event.preventDefault()
  const name = parcelName.value.trim()
  const quantityValid = parcelCount.validity.valid
  showFieldError(parcelName, sample('#sink-name-error'), !name)
  showFieldError(parcelCount, sample('#sink-quantity-error'), !quantityValid)
  if (!name || !quantityValid) {
    parcelResult.hidden = true
    const invalidField = name ? parcelCount : parcelName
    invalidField.focus()
    return
  }
  const data = new FormData(parcel)
  const quantity = Number(data.get('quantity'))
  const summary = [name, quantity + (quantity === 1 ? ' parcel' : ' parcels'), data.get('destination'), data.get('delivery')]
  summary.push(shortDate.format(postmark))
  summary.push(...data.getAll('handling'))
  const note = data.get('note').trim()
  if (note) summary.push(note)
  parcelResult.textContent = summary.join(' · ')
  parcelResult.hidden = false
})

parcel.addEventListener('reset', () => queueMicrotask(() => {
  showFieldError(parcelName, sample('#sink-name-error'), false)
  showFieldError(parcelCount, sample('#sink-quantity-error'), false)
  setParcelDestination(parcelDestinations[0])
  setPostmark(new Date())
  syncHandlingLabels()
}))

modal.addEventListener('click', event => {
  const button = event.target.closest('button')
  if (button?.dataset.result) {
    modal.close()
    jumpTo(button.dataset.result)
  }
  if (button?.dataset.shift) changePhoto(Number(button.dataset.shift))
  if (button?.dataset.month) {
    shiftMonth(+button.dataset.month)
    paintCalendar(false)
  }
  if (button?.dataset.day || button?.hasAttribute('data-today')) {
    if (button.dataset.day) calendarDay.setDate(Number(button.dataset.day))
    setPostmark(button.dataset.day ? calendarDay : new Date())
    modal.close()
  }
  if (button?.hasAttribute('data-drawer-item')) {
    const i = Number(button.dataset.drawerItem)
    const info = $('#bag-detail')
    info.textContent = ['A note from Pip for the studio desk.', 'Two notebooks for the harbor office.', 'A night view of the bay for the lighthouse keeper.'][i]
    info.hidden = false
    for (const row of all('[data-drawer-item]')) {
      row.classList.toggle('picked', row === button)
      row.setAttribute('aria-pressed', String(row === button))
    }
  }
  if (event.target.closest('[data-clear-label]')) {
    parcel.reset()
    modal.close()
    toast('Test label cleared')
  }
})
