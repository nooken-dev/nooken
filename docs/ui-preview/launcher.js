// Preview activity starts with sample uses and stays in memory.
const launcherHistory=new Map([['t3',[4,Date.now()]],['chrome',[2,Date.now()]],['editor',[1,Date.now()]]])
const launcherRoutes={grid:'app_library',focus:'focus_mode',files:'drawer',firefox:'browser',chrome:'browser',
  nautilus:'drawer'}
const appKeyStore='puffin-bay.app-launch-letters'
const replacedKeyStore='puffin-bay.replaced-app-shortcuts'
const appLaunchShortcuts=new Map(),replacedAppActions=new Map()
let shortcutApp={id:'calculator',title:'Calculator',art:'calculator',hud:null}
const appShortcutHelp='Right-click or Shift + F10 for keyboard shortcut'
const appModifiers=['Super','Ctrl','Alt','Shift']
function normalizeAppKey(value){
  const parts=String(value||'').toLowerCase().split('+').map(part=>part.trim())
  const letter=parts.pop()
  if(!/^[a-z]$/.test(letter))return ''
  const aliases={super:'Super',win:'Super',windows:'Super',meta:'Super',ctrl:'Ctrl',control:'Ctrl',alt:'Alt',shift:'Shift'}
  const mods=new Set(parts.map(part=>aliases[part]))
  if(mods.has(undefined)||mods.size!==parts.length)return ''
  return [...appModifiers.filter(mod=>mods.has(mod)),letter.toUpperCase()].join(' + ')
}
try{
  for(const [id,key] of Object.entries(JSON.parse(localStorage.getItem(appKeyStore)||'{}')))
    if(normalizeAppKey(key))appLaunchShortcuts.set(id,normalizeAppKey(key))
  const saved=JSON.parse(localStorage.getItem(replacedKeyStore)||'{}')
  for(const [id,key] of Array.isArray(saved)?saved.map(id=>[id,'']):Object.entries(saved))
    replacedAppActions.set(id,key)
}catch{}
const appKey=id=>appLaunchShortcuts.get(id)||''
const appKeyTip=id=>appKey(id)?' · Launch shortcut '+appKey(id):''
const compactAppKey=key=>key.replace('Super + ','⊞').replace('Ctrl + ','⌃').replace('Alt + ','⌥').replace('Shift + ','⇧')
const appKeycap=id=>appKey(id)?`<kbd class="app-shortcut-badge" aria-hidden="true">${esc(compactAppKey(appKey(id)))}</kbd>`:''
const appIconWithKey=(art,id)=>`<span class="app-key-art">${art}${appKeycap(id)}</span>`
const appContextKey=e=>e.key==='ContextMenu'||e.shiftKey&&e.key==='F10'
const appEventKey=e=>e.isComposing||e.getModifierState('AltGraph')?'':normalizeAppKey(eventDesktopChord(e,eventShortcutKey(e)))
const builtInAppConflicts=key=>key?[...desktopShortcuts.values()].filter(row=>row.group!=='Build'&&
  normalizeAppKey(translateDesktopChord(desktopBinding(row.key)))===key):[]
const appForKey=e=>{
  const key=appEventKey(e)
  if(!key||e.repeat||builtInAppConflicts(key).length)return ''
  return [...appLaunchShortcuts].find(([,binding])=>binding===key)?.[0]||''
}

function editAppKey(id,title,art,hud=null){
  shortcutApp={id,title,art,hud}
  go('app_key_shortcut')
}
document.addEventListener('contextmenu',event=>{
  const app=event.target.closest('[data-desk-app]')
  if(!app)return
  event.preventDefault()
  editAppKey(app.dataset.deskApp,app.dataset.deskTitle,app.dataset.deskArt)
})
document.addEventListener('keydown',event=>{
  const app=event.target.closest?.('[data-desk-app]')
  if(!app||event.defaultPrevented)return
  if(appContextKey(event)){
    event.preventDefault()
    editAppKey(app.dataset.deskApp,app.dataset.deskTitle,app.dataset.deskArt)
  }else{
    const id=appForKey(event)
    if(!id)return
    event.preventDefault()
    const tile=content.querySelector(`[data-desk-app="${CSS.escape(id)}"]`)
    if(tile)tile.click()
    else if(!restoreSampleApp(id))showDemo(launcherEntries().find(item=>item.app===id)?.label||id)
  }
})
function saveAppKey(key){
  if(key){
    const conflicts=builtInAppConflicts(key)
    for(const [id,chord] of appLaunchShortcuts)if(chord===key)appLaunchShortcuts.delete(id)
    for(const row of conflicts)replacedAppActions.set(row.key,key)
    appLaunchShortcuts.set(shortcutApp.id,key)
  }else appLaunchShortcuts.delete(shortcutApp.id)
  persistAppKeys()
  back()
}
function persistAppKeys(){
  for(const [id,key] of replacedAppActions){
    const chord=key||normalizeAppKey(translateDesktopChord(desktopBaseBinding(id)))
    if(![...appLaunchShortcuts.values()].includes(chord))replacedAppActions.delete(id)
  }
  try{
    localStorage.setItem(appKeyStore,JSON.stringify(Object.fromEntries(appLaunchShortcuts)))
    localStorage.setItem(replacedKeyStore,JSON.stringify(Object.fromEntries(replacedAppActions)))
  }catch{}
}
function setupAppKeyEditor(){
  const field=$('#app-shortcut-letter'),status=$('#app-shortcut-status'),save=$('[data-save-app-key]')
  const record=$('[data-record-app-key]')
  const key=()=>normalizeAppKey(field.value)
  let recording=false,conflicts=[]
  function setRecording(active){
    recording=active
    record.lastChild.textContent=active?'Listening…':'Record'
    if(!active)field.focus()
  }
  function validate(){
    const owner=[...appLaunchShortcuts].find(([id,binding])=>binding===key()&&id!==shortcutApp.id)?.[0]
    const title=owner&&(launcherEntries().find(item=>item.app===owner)?.label||owner)
    conflicts=[...(title?[title]:[]),...builtInAppConflicts(key()).map(row=>row.title)]
    status.textContent=conflicts.length?`${key()} is assigned to ${conflicts.join(', ')}. Replace shortcut will give it to this app.`:
      field.value&&!key()?'Use a letter with optional Ctrl, Alt, Shift or Super.':''
    status.hidden=!status.textContent
    save.lastChild.textContent=conflicts.length?'Replace shortcut':'Save'
    save.disabled=!key()
  }
  record.onclick=()=>setRecording(!recording)
  record.onkeydown=e=>{
    if(!recording)return
    e.preventDefault()
    e.stopPropagation()
    if(e.key==='Escape'){setRecording(false);return}
    const chord=appEventKey(e)
    if(chord&&!e.repeat){field.value=chord;validate();setRecording(false)}
  }
  field.oninput=validate
  field.onkeydown=e=>{
    if(e.key==='Enter'&&!e.isComposing&&!save.disabled&&!conflicts.length){e.preventDefault();save.click()}
  }
  save.onclick=()=>saveAppKey(key())
  $('[data-remove-app-key]')?.addEventListener('click',()=>saveAppKey(''))
  $('[data-edit-app-hud]')?.addEventListener('click',()=>openHudShortcutEditor(shortcutApp.hud.corner,shortcutApp.hud.id))
  validate()
  field.focus({preventScroll:true})
  field.select()
}

function launcherDesktop(from){
  if(from==='desktop')return desktopHUD()
  const app=screens.get(from)
  return desktopHUD(false)+`<section class="launcher-app-background">
    <h2>${esc(app.name)}</h2><div class="bay-page">${app.draw()}</div></section>`
}

$('main').addEventListener('click',event=>{
  if(['launcher','app_library','app_key_shortcut','keys'].includes(view)&&event.target===event.currentTarget)back()
})

function launcherWeight(id){
  const [weight,at]=launcherHistory.get(id)||[0,Date.now()]
  return weight*2**(-Math.max(0,Date.now()-at)/(86400000*gameData.launcher.halfLife))
}

function launcherEntries(){
  const {apps,badges,terms,actions,tools}=gameData.launcher
  const detail=desktopTitle()
  const installed=[...apps.map(([id,title])=>[id,id==='chrome'?'Google Chrome':title,badges[id],terms[id]]),
    ...previewAppShortcuts.map(({id,label,art,terms})=>[id,label,art,terms])]
  const catalog=installed.map(([id,label,art,keywords])=>{
    const categories=['Tools']
    if(['firefox','chrome'].includes(id))categories.push('Web')
    if(['t3','codex','opencode','claude'].includes(id))categories.push('Agents')
    return {id,label,art,terms:keywords,detail,tag:'App',rank:25,
      app:id,newWindow:true,action:'New window',categories}
  })
  const toolsHere=tools.filter(([, ,id])=>routeAvailable(id)&&id!=='browser').map(([label,art,id,terms])=>
    ({id,label,art,terms,tag:'Tool',detail:'Landside',rank:24,app:'tool:'+id,categories:['Tools']}))
  const commands=actions.filter(([,id])=>id!=='files').map(([label,id,symbol,terms])=>
    ({id,label,symbol,terms,detail,tag:'Action',rank:23,categories:['Tools']}))
  const contexts=[
    {id:'item',document:'pdf',label:'Tide report.pdf',symbol:'file',terms:'island file document',tag:'Document',detail:'Pockets',categories:['Files','Island'],rank:22},
    {id:'item',document:'sheet',label:'Garden plan.csv',symbol:'grid',terms:'island file spreadsheet',tag:'File',detail:'Shelf',categories:['Files','Island'],rank:20},
    {id:'board',label:'Harbor tides',symbol:'link',terms:'web link reference',tag:'Web link',detail:'Research board',categories:['Web'],rank:10}
  ]
  const windows=deskOpenWindows().flatMap(window=>{
    const running=catalog.find(item=>item.id===sampleApp(window))
    if(!running)return []
    const minimized=window.state==='minimized'
    return [{...running,label:sampleName(window),appName:running.label,window,
      categories:['Windows',...running.categories.filter(id=>id!=='Tools')],open:true,
      action:minimized?'Restore':'Focus',tag:minimized?'Minimized':'Open',rank:62}]
  })
  return [...windows,...contexts,...catalog,...toolsHere,...commands,...settingsDestinations(true)]
}

function launcherPage(){
  const label='Search apps, windows, files and settings'
  const filters=gameData.launcher.filters
  return `<div class="launcher-head">
    ${badge('launcher')}<h2>Launcher</h2>
    <button class="round" data-go="app_library" aria-label="All apps" data-tooltip="${esc('All apps · '+desktopKeyLabel('app_library'))}">${badge('all_apps')}</button>
    <button class="round" data-go="keys" aria-label="Keyboard shortcuts" data-tooltip="${esc('Keyboard shortcuts · '+desktopKeyLabel('keys'))}">${icon('keyboard')}</button>
    <button class="round" data-act="back" aria-label="Dismiss launcher" data-tooltip="Dismiss · Esc">${icon('close')}</button>
    </div>
    <div class="launcher-search"><div class="launcher-field">
      <input id="launcher-query" role="combobox" aria-autocomplete="list" aria-controls="launcher-results"
        aria-expanded="true" autocomplete="off" spellcheck="false" maxlength="200" aria-label="Search" placeholder="${label}">
      <button hidden aria-label="Clear search" title="Clear search">${icon('close')}</button></div>
      <select id="launcher-filter" aria-label="Filter launcher results">${filters.map(id=>
        `<option value="${id}">${id==='Tools'?'Apps &amp; tools':id}</option>`).join('')}</select>
    </div>
    <div id="launcher-results" role="listbox" aria-label="Launcher results" style="--rows:${gameData.launcher.rows}"></div>
    <div class="launcher-hints"><output aria-live="polite"></output>
      <button class="round" id="launcher-name" data-go="window_name" aria-label="Name this window">${icon('edit')}</button>
      <button class="round" id="launcher-new" aria-label="Open another window" data-tooltip="Open another window · Shift + Enter">${icon('plus')}</button>
      <button class="chunk" id="launcher-visit" aria-label="Visit selected place" title="Walk over to this object · Ctrl + Enter">${icon('location')}<span>Visit</span></button>
      <button class="chunk primary" id="launcher-open" aria-label="Open selected result" aria-keyshortcuts="Enter" data-tooltip="Open the highlighted match · Enter">${icon('enter')}<span>Open</span></button>
    </div>`
}

function launcherShortcut(event){
  if(event.defaultPrevented||guide||modal.open||flyout||event.isComposing||event.getModifierState('AltGraph'))return false
  const chord=eventDesktopChord(event,eventShortcutKey(event))
  const assigned=id=>translateDesktopChord(desktopBinding(id))===chord
  const run=action=>{if(!event.repeat)action();return true}
  const alias=usesCtrlAltAlias()
  if((view==='hud'||view==='desktop')&&!event.target.closest?.('input,textarea,[contenteditable],.desktop-window')){
    const id=appForKey(event)
    if(id)return run(()=>{
      if(!restoreSampleApp(id))openSampleWindow(id,launcherEntries().find(item=>item.app===id)?.label||id)
    })
  }
  if(islandShortcut(event,assigned,run))return true
  if(assigned('launcher')||assigned('quick_find')||alias&&chord==='Ctrl+Alt+Space')
    return run(()=>view==='launcher'?back():go('launcher'))
  if(assigned('app_library')||assigned('all_apps'))return run(()=>view==='app_library'?back():go('app_library'))
  if(assigned('keys')||alias&&chord==='Ctrl+Alt+Slash')return run(()=>{
    if(view==='keys'){back();return}
    openingShortcutReference=chord==='Ctrl+Alt+Slash'
    go('keys')
  })
  if(assigned('focus')||alias&&desktopBinding('focus')!=='off'&&chord==='Ctrl+Alt+P')return run(toggleWorkFocus)
  if(view==='hud'&&assigned('screens'))return run(()=>go('screens'))
  if(['hud','desktop','stats'].includes(view)&&(assigned('desktop_stats')||view!=='desktop'&&assigned('stats')))
    return run(togglePerformance)
  if(view==='hud'||view==='desktop'||view==='launcher'&&!$('#launcher-query')?.value){
    const target=Array.from({length:maxWorkspaces},(_,i)=>i+1).find(number=>['page','move','send'].some(action=>assigned(action+number)))
    if(target)return run(()=>{
      const send=assigned('send'+target),move=send||assigned('move'+target)
      if(move){
        if(view!=='desktop'||!visibleDeskWindow()||workspaceNumber()===target)return
        deskWindow().workspace=target
      }
      showWorkspace(send?workspaceNumber():target)
    })
    if(assigned('page_last'))return run(()=>{
      const previous=lastWorkspace[desktopIndex()]
      if(previous)showWorkspace(previous)
    })
    if(assigned('page_next')||assigned('page_prev'))return run(()=>{
      const pages=visibleWorkspaces(),step=assigned('page_prev')?-1:1
      if(pages.length>1)showWorkspace(pages[(pages.indexOf(workspaceNumber())+pages.length+step)%pages.length])
    })
  }
  if(view!=='desktop')return false
  if(['focus_left','prev','reverse'].some(assigned))return run(()=>cycleDockWindow(-1))
  if(['focus_right','next','cycle'].some(assigned))return run(()=>cycleDockWindow(1))
  if(assigned('back')||alias&&desktopBinding('back')!=='off'&&chord==='Ctrl+Alt+Shift+Escape')return run(()=>go('hud'))
  if(assigned('desktop_screens'))return run(()=>go('screens'))
  if(assigned('desktop_stats'))return run(()=>go('stats'))
  if(assigned('layout')||assigned('layout_prev'))return run(()=>{
    const step=assigned('layout_prev')?-1:1
    values[deskLayoutKey()]=(deskLayout()+step+layouts.length)%layouts.length+1
    redraw()
  })
  if(!visibleDeskWindow())return false
  if(assigned('minimize'))return run(()=>changeDeskWindow('minimized'))
  if(assigned('maximize'))return run(()=>changeDeskWindow(deskWindow().state==='maximized'?'open':'maximized'))
  if(assigned('close')||assigned('close_q'))return run(()=>changeDeskWindow('closed'))
  return false
}

function rankLauncherItems(entries,text,category='All'){
  const words=text.trim().toLowerCase().split(/\s+/).filter(Boolean)
  const needle=words.join(' ')
  const fuzzy=(word,label)=>{
    let offset=0
    for(const part of label.split(/[-_( ]+/)){
      let single=0
      for(const letter of part)if(word[single]===letter)single++
      if(single===word.length)return true
      if(!part.startsWith(word[offset]))continue
      for(const letter of part)if(word[offset]===letter)offset++
      if(offset===word.length)return true
    }
    return false
  }
  function rate(item){
    if(item.category&&!needle)return []
    const label=item.label.toLowerCase(),appName=(item.appName||'').toLowerCase()
    const all=[label,appName,item.terms,item.detail,item.tag].join(' ').toLowerCase()
    if(category!=='All'&&!item.categories.includes(category))return []
    let score=item.rank
    for(const word of words){
      if(!all.includes(word)){
        if(!item.app&&item.tag!=='Action'||word.length<2||!fuzzy(word,label)&&!fuzzy(word,appName))return []
        score-=24
      }
      if(label.startsWith(word))score+=49
      else if(label.includes(word))score+=25
    }
    const weight=launcherWeight(item.app)
    const alias=needle===item.app||needle===item.alias||needle==='finder'&&item.id==='nautilus'
    const exact=needle&&(alias||needle===label||needle===appName)
    const suggestion=!needle&&!item.open&&weight>=.25?weight:0
    if(needle){
      if(exact)score+=150
      else if(label.startsWith(needle))score+=60
      else if(label.includes(needle))score+=22
      score+=Math.floor(Math.min(36,12*Math.log1p(weight)))
    }
    return [{...item,exact:Number(!!exact),startsApp:Number(!!exact&&item.tag==='App'),
      suggestion,access:Number(!needle&&!!item.app),score}]
  }
  return entries.flatMap(rate).sort((a,b)=>
    b.suggestion-a.suggestion||b.access-a.access||b.exact-a.exact||b.startsApp-a.startsApp||b.score-a.score)
}

function setupLauncher(text='',category='All',selection=0){
  const query=$('#launcher-query'),clear=$('.launcher-field button'),list=$('#launcher-results'),filter=$('#launcher-filter')
  const newWindow=$('#launcher-new'),openButton=$('#launcher-open'),nameButton=$('#launcher-name'),visitButton=$('#launcher-visit')
  const entries=launcherEntries()
  let results=[],selected=0,limit=gameData.launcher.chunk
  function mark(reveal=false){
    const option=list.children[selected]?.firstElementChild,item=results[selected]
    for(const button of list.querySelectorAll('[role=option]'))button.setAttribute('aria-selected',String(button===option))
    if(item){
      query.setAttribute('aria-activedescendant',option.id)
      if(reveal){
        const row=option.parentElement
        if(row.offsetTop<list.scrollTop)list.scrollTop=row.offsetTop
        if(row.offsetTop+row.offsetHeight>list.scrollTop+list.clientHeight)
          list.scrollTop=row.offsetTop+row.offsetHeight-list.clientHeight
      }
    }else query.removeAttribute('aria-activedescendant')
    $('.launcher-hints output').textContent=filter.value==='Windows'&&results.length
      ? results.filter(item=>item.open).length+' running · '+results.filter(item=>!item.open).length+' recent'
      : results.length+' match'+(results.length===1?'':'es')
    const action=item?.action||'Open'
    openButton.disabled=!item
    openButton.setAttribute('aria-label',action==='New window'?'Open a new window for '+item.label:action+' selected result')
    openButton.lastElementChild.textContent=action
    newWindow.hidden=!item?.open||!item.newWindow
    nameButton.hidden=!item?.open
    visitButton.hidden=!item?.visit
  }
  function drawResults(){
    const rows=results.slice(0,limit).map(({label,art,symbol,tag,detail,action,open,visit,app},i)=>{
      const editable=app&&!app.startsWith('tool:'),image=art?badge(art):glyph(symbol||'grid')
      const shortcut=editable?appKeyTip(app):''
      return `<div class="launcher-result"><button id="launch-${i}" role="option" tabindex="-1" data-tooltip="${esc(label+'\n'+detail+shortcut+(editable?'\n'+appShortcutHelp:''))}" aria-label="${esc((action||'Open')+' '+label+' · '+detail+' · '+tag+shortcut)}" aria-posinset="${i+1}" aria-setsize="${results.length}">
        ${image}<span class="launcher-copy"><b>${esc(label)}</b><em>${esc(detail)}</em></span>
        <small data-launcher-tag="${esc(tag)}">${esc(tag)}</small>${editable?appKeycap(app):''}</button>
        ${open?`<button class="round launcher-result-action" data-go="window_name" data-launcher-name="${i}" aria-label="Name ${esc(label)}">${icon('edit')}</button>`:''}
        ${visit?`<button class="round launcher-result-action" data-go="hud" aria-label="Visit ${esc(label)}">${icon('location')}</button>`:''}</div>`
    }).join('')
    list.innerHTML=(rows||hint('No matches. Try a shorter name or another filter.'))+
      (results.length>limit?button('More results','data-launcher-more','down'):'')
  }
  function search(initial=0){
    clear.hidden=!query.value
    results=rankLauncherItems(entries,query.value,filter.value)
    selected=bound(initial,0,Math.max(0,results.length-1))
    limit=gameData.launcher.chunk*Math.ceil((selected+1)/gameData.launcher.chunk)
    drawResults()
    list.scrollTop=0
    mark(Boolean(initial))
  }
  function open(item,fresh=false){
    if(!item||fresh&&!item.newWindow)return
    if(item.category){openSettingsDestination(item);return}
    if(item.app)launcherHistory.set(item.app,[launcherWeight(item.app)+1,Date.now()])
    if(item.id==='focus'){toggleWorkFocus();return}
    if(item.open&&!fresh){selectSampleWindow(item.window);changeDeskWindow('raise');return}
    if(item.newWindow){openSampleWindow(item.app,item.appName||item.label);return}
    const layout=layouts.findIndex(label=>label.toLowerCase()===item.id)
    if(layout>=0){values[deskLayoutKey()]=layout+1;back();return}
    if(item.document){back();commands.openDefaultFile(item.document);return}
    const id=launcherRoutes[item.id]||item.id
    if(screens.has(id))go(id)
    else back()
    if(!screens.has(id))showDemo(item.label)
  }
  query.value=text
  filter.value=[...filter.options].some(option=>option.value===category)?category:'All'
  query.oninput=()=>search()
  filter.onchange=()=>{search();query.focus()}
  clear.onclick=()=>{query.value='';search();query.focus()}
  openButton.onclick=()=>open(results[selected])
  newWindow.onclick=()=>open(results[selected],true)
  nameButton.onclick=()=>selectSampleWindow(results[selected].window)
  visitButton.onclick=()=>go('hud')
  list.onclick=e=>{
    const name=e.target.closest('[data-launcher-name]')
    if(name)selectSampleWindow(results[Number(name.dataset.launcherName)].window)
    const option=e.target.closest('[role=option]')
    if(option)open(results[Number(option.getAttribute('aria-posinset'))-1])
    if(e.target.closest('[data-launcher-more]')){
      const start=limit
      limit+=gameData.launcher.chunk
      drawResults()
      selected=start
      mark(true)
      query.focus({preventScroll:true})
    }
  }
  function edit(item,e){
    if(!item?.app||item.app.startsWith('tool:'))return
    e.preventDefault()
    editAppKey(item.app,item.appName||item.label,item.art)
  }
  list.oncontextmenu=e=>{
    const option=e.target.closest('[role=option]')
    if(option)edit(results[Number(option.getAttribute('aria-posinset'))-1],e)
  }
  list.onkeydown=e=>{
    const option=e.target.closest('[role=option]')
    if(!option)return
    if(appContextKey(e))edit(results[Number(option.getAttribute('aria-posinset'))-1],e)
    else{
      const id=appForKey(e)
      const item=id&&entries.find(item=>item.app===id)
      if(item){e.preventDefault();open(item)}
    }
  }
  query.onkeydown=e=>{
    if(e.isComposing||e.altKey||e.metaKey)return
    if(appContextKey(e)){edit(results[selected],e);return}
    if(e.ctrlKey){
      if(e.key==='Enter'){
        e.preventDefault()
        if(results[selected]?.visit)go('hud')
      }
      return
    }
    const step={ArrowDown:1,ArrowUp:-1,PageDown:6,PageUp:-6}[e.key]
    if(!step&&!['Tab','Enter'].includes(e.key))return
    e.preventDefault()
    e.stopPropagation()
    if(e.key==='Enter'){open(results[selected],e.shiftKey);return}
    if(e.key==='Tab'){
      filter.selectedIndex=(filter.selectedIndex+(e.shiftKey?-1:1)+filter.length)%filter.length
      search()
    }else if(results.length){
      selected=Math.max(0,Math.min(results.length-1,selected+step))
      if(selected>=limit){limit+=gameData.launcher.chunk;drawResults()}
      mark(true)
    }
  }
  search(selection)
  query.focus({preventScroll:true})
}

const libraryPreference='puffin-bay.app-library-view'
let libraryView=gameData.appLibrary.defaultView,libraryResize
try{
  const saved=localStorage.getItem(libraryPreference)
  if(['grid','list'].includes(saved))libraryView=saved
}catch{}

function appLibraryPage(){
  const control=(id,symbol,label)=>`<button class="round" id="library-${id}" aria-label="${label}">${icon(symbol)}</button>`
  return `<div class="library-head">${badge('all_apps')}<div class="library-title"><h2>All apps</h2><span>${esc(desktopTitle())}</span></div>
    ${control('new','window_restore','New window · Shift + Enter')}
    <button class="round" data-act="back" aria-label="Back · Esc">${icon('close')}</button></div>
    <div class="library-search"><div class="library-field">
      <input id="library-query" role="combobox" aria-autocomplete="list" aria-controls="library-results" aria-expanded="true"
        autocomplete="off" spellcheck="false" aria-label="Search apps" placeholder="Search apps">
      <button id="library-clear" hidden aria-label="Clear search">${icon('close')}</button></div>
      ${control('refresh','reload','Refresh apps and icons · F5')}</div>
    <div class="library-toolbar"><output id="library-count" aria-live="polite"></output>
      <div class="library-pages">${control('prev','back','Previous page · Page Up')}${control('next','right','Next page · Page Down')}</div>
      <div class="library-views" role="group" aria-label="App view">
        ${['Grid','List'].map(label=>`<button class="chunk" data-library-view="${label.toLowerCase()}" aria-pressed="false"><span class="library-view-symbol"></span>${label}</button>`).join('')}
      </div></div>
    <div class="library-scroll">
      <div id="library-results" role="listbox" aria-label="Installed apps"></div></div>`
}

function setupAppLibrary(text='',selection=0){
  libraryResize?.disconnect()
  const {columns:maxColumns,gridRows,listRows}=gameData.appLibrary
  book.style.setProperty('--library-columns',maxColumns)
  book.style.setProperty('--library-grid-rows',gridRows)
  book.style.setProperty('--library-list-rows',listRows)
  const {apps,badges,terms}=gameData.launcher
  const query=$('#library-query'),list=$('#library-results'),scroll=list.parentElement,count=$('#library-count')
  const clear=$('#library-clear'),refresh=$('#library-refresh'),newWindow=$('#library-new')
  const prev=$('#library-prev'),next=$('#library-next'),views=[...$('.library-views').children]
  const installed=[...apps.map(([id,label])=>[id,id==='chrome'?'Google Chrome':label,badges[id],terms[id]]),
    ['papertrail.desktop','Papertrail PDF','file','pdf reader'],['disk','Disk Usage Analyzer','stats','storage'],
    ['image','Image Viewer','photos','picture'],['kicad','KiCad','build','electronics'],
    ['gerber','KiCad Gerber Viewer','grid','electronics'],['converter','KiCad Image Converter','camera','electronics'],
    ['pcb_calc','KiCad PCB Calculator','calculator','electronics'],['pcb','KiCad PCB Editor (Standalone)','build','electronics'],
    ['schematic','KiCad Schematic Editor (Standalone)','edit','electronics'],['archive','Archive Manager','archive','zip'],
    ...previewAppShortcuts.map(({id,label,art,terms})=>[id,label,art,terms])]
    .sort((a,b)=>a[1].localeCompare(b[1],'en',{numeric:true,sensitivity:'base'}))
  const running=deskWindow().state==='closed'?'':deskTask()==='browser'?'chrome':deskTask()
  let results=[],selected=0,columns=maxColumns,page=gridRows*maxColumns

  function status(){
    const first=selected-selected%page,n=results.length
    const range=n>page?(first+1)+'–'+Math.min(first+page,n)+' of '+n:n+' app'+(n===1?'':'s')
    count.value=range+(refresh.disabled?'   ·   Checking for apps…':'')
    count.title=count.value
    prev.parentElement.hidden=n<=page
    prev.disabled=first===0
    next.disabled=first+page>=n
    newWindow.disabled=!n
  }
  function mark(reveal=false){
    const option=list.querySelector(`[data-index="${selected}"]`)
    for(const row of list.querySelectorAll('[role=option]'))row.setAttribute('aria-selected',String(row===option))
    if(option){
      query.setAttribute('aria-activedescendant',option.id)
      if(reveal)option.scrollIntoView({block:'nearest'})
    }else query.removeAttribute('aria-activedescendant')
  }
  function draw(){
    const first=selected-selected%page
    list.dataset.layout=libraryView
    list.style.setProperty('--app-columns',columns)
    list.innerHTML=results.slice(first,first+page).map(([id,title,art],i)=>{
      const label=title+(id===running?' · 1 open':'')+appKeyTip(id)
      return `<button class="chunk library-app" id="library-app-${i+first}" data-index="${i+first}" role="option"
        aria-label="${esc(label)}" data-tooltip="${esc(label+'\n'+appShortcutHelp)}">${art?badge(art):glyph('grid')}<b>${esc(title)}</b>
        <small>${id===running?'1 open':''}</small>${appKeycap(id)}</button>`
    }).join('')||`<div class="library-empty">${icon('find')}<b>${refresh.disabled?'Checking for apps…':'No matching apps'}</b><span>Try a different name or keyword.</span></div>`
    scroll.scrollTop=0
    mark(true)
    status()
  }
  function fit(){
    const gap=parseFloat(token('icon-gap')),inset=parseFloat(token('library-pad')),width=parseFloat(token('library-min-tile'))
    columns=libraryView==='list'?1:Math.min(maxColumns,Math.max(1,Math.floor((scroll.offsetWidth-2*inset+gap)/(width+gap))))
    page=libraryView==='list'?listRows:columns*gridRows
  }
  function find(index=0){
    const words=query.value.trim().toLowerCase().split(/ +/).filter(Boolean)
    results=installed.filter(([id,label,,keywords])=>words.every(word=>`${id} ${label} ${keywords||''} app apps applications`.toLowerCase().includes(word)))
    selected=Math.max(0,Math.min(index,results.length-1))
    clear.hidden=!query.value
    draw()
  }
  function select(index){
    if(!results.length)return
    const first=selected-selected%page
    selected=Math.min(results.length-1,Math.max(0,index))
    if(selected-selected%page!==first)draw()
    else mark(true)
  }
  function turnPage(step){
    const index=selected-selected%page+page*step
    if(index>=0&&index<results.length){select(index);query.focus({preventScroll:true})}
  }
  function open(entry,fresh=false){
    if(!entry)return
    const [id,title]=entry,target=launcherRoutes[id]||id
    launcherHistory.set(id,[launcherWeight(id)+1,Date.now()])
    if(history.at(-1)?.view==='computer')rememberComputerApp(id)
    if(!fresh&&restoreSampleApp(id))return
    if(screens.has(target))go(target)
    else back()
    if(fresh||!screens.has(target))showDemo(fresh?'New '+title+' window':title)
  }
  function markView(){
    for(const button of views){
      const selected=libraryView===button.dataset.libraryView
      button.setAttribute('aria-pressed',String(selected))
      button.firstElementChild.innerHTML=icon(selected?'check':button.dataset.libraryView)
    }
  }
  for(const button of views)button.onclick=()=>{
    try{localStorage.setItem(libraryPreference,button.dataset.libraryView)}catch{}
    if(libraryView===button.dataset.libraryView)return
    libraryView=button.dataset.libraryView
    markView()
    fit()
    draw()
    query.focus({preventScroll:true})
  }
  query.value=text
  query.oninput=()=>find()
  clear.onclick=()=>{query.value='';find();query.focus()}
  prev.onclick=()=>turnPage(-1)
  next.onclick=()=>turnPage(1)
  newWindow.onclick=()=>open(results[selected],true)
  refresh.onclick=()=>{
    refresh.disabled=true
    if(!results.length)draw()
    else status()
    setTimeout(()=>{refresh.disabled=false;draw()},parseFloat(token('change-time')))
  }
  list.onclick=e=>{
    const option=e.target.closest('[role=option]')
    if(option)open(results[Number(option.dataset.index)])
  }
  function edit(index,e){
    if(!results[index])return
    e.preventDefault()
    const [id,title,art]=results[index]
    editAppKey(id,title,art)
  }
  list.oncontextmenu=e=>{
    const option=e.target.closest('[role=option]')
    if(option)edit(Number(option.dataset.index),e)
  }
  list.onfocusin=e=>{
    if(!e.target.matches('[role=option]'))return
    selected=Number(e.target.dataset.index)
    mark()
  }
  $('.library-head').closest('.bay-page').onkeydown=e=>{
    if(e.isComposing||e.ctrlKey||e.metaKey)return
    const step={ArrowUp:-columns,ArrowDown:columns,ArrowLeft:-1,ArrowRight:1}[e.key]
    const horizontal=['ArrowLeft','ArrowRight'].includes(e.key)
    const option=e.target.closest('[role=option]')
    const shortcut=option&&installed.find(([id])=>id===appForKey(e))
    if(appContextKey(e))edit(option?Number(option.dataset.index):selected,e)
    else if(shortcut)open(shortcut)
    else if(e.key==='F5'){if(!e.repeat)refresh.click()}
    else if(e.key==='PageUp'||e.key==='PageDown')turnPage(e.key==='PageUp'?-1:1)
    else if(e.target!==query)return
    else if(e.key==='Enter'){if(!e.repeat)open(results[selected],e.shiftKey)}
    else if(step&&(!horizontal||libraryView==='grid'&&(!query.value||e.altKey)))select(selected+step)
    else return
    e.preventDefault()
    e.stopPropagation()
  }
  markView()
  fit()
  find(selection)
  query.focus({preventScroll:true})
  libraryResize=new ResizeObserver(()=>{
    const previous=columns
    fit()
    if(columns!==previous)draw()
  })
  libraryResize.observe(scroll)
}
