// The mock is a local, in-memory session. Only stock configuration and artwork
// are bundled. No game bridge, account, machine or network APIs are connected.
gameData.album = gameData.album.map(([label, key, location]) => [label, samplePhotos[key], location])
const {badges,tiles,config,tracks,outfits,catalog}=gameData
const world=$('#world-hud'),book=$('#book'),heading=$('#heading')
body.classList.add('cinematic')
const screens=new Map(),groups=new Map(),history=[],commands={},muted=new Map()
let view='settings',section='',photo=0,held=-1,selectedItem='usb',root='settings',rootAt=0
const setupViews=['install_choice','desktop_setup','tour_plugins']
const fieldModes=['hud','camera','desktop','stats',...setupViews,'loading','loading_failed','builder','wire','tutorial','worker_menu','worker_helper','worker_failed']
const cats=Object.keys(nativeTabs)
const defaults={
  ...gameData.settingsDefaults,fps:Math.max(0,limits.indexOf(`${gameData.settingsDefaults.frame_limit} FPS`)),
  motion:systemMotion.matches||gameData.settingsDefaults.motion,fullscreen:true,preview:false,
  side:0,watch:true,pendant:true,printer:true,watchPlugin:true,tailscalePlugin:true,visorPlugin:true,printerPlugin:true,meetingsPlugin:true,homePlugin:true,workCornersPlugin:gameData.workCornersEnabled,christmas:true,visor:false,
  hermesPlugin:gameData.hermes.enabled,officePlugin:gameData.office.enabled,moonPlugin:gameData.moon.enabled,lunar:'landing',location:'island',officeFloor:1,
  officeCurtains1:true,officeCurtains2:true,
  watch_band:0,style:0,hat:0,hair:0,skin:0,playing:true,channel:0,track:0,pocket_slots:6,
  defaultLayout:0,deskLayout:0,dockposition:0,dockvisibility:0,iconSize:100,topDirection:2,bottomDirection:2,
  hudStyle:['slide','center','edges','fade','instant'].indexOf(gameData.animation.style),exitMs:gameData.animation.exit_ms,returnMs:gameData.animation.return_ms,staggerMs:gameData.animation.stagger_ms,typingSound:2,brightness:78,systemVolume:65,micVolume:60,
  power:1,autoTime:true,wifi:true,bluetooth:true,tailscale:true,dns:true,routes:true,updates:true,
  agentTools:true,permission:1,printerProgress:68,pattern:0,snap:1,roofs:true,grid:true,
  desk:0,showDock:true,showWidgets:true
}
Object.assign(values,defaults)
const esc=v=>String(v??'').replaceAll('&','&amp;').replaceAll('"','&quot;').replaceAll('<','&lt;').replaceAll('>','&gt;')
const lineIcons={travel:'location',game:'island',style:'shirt',all_apps:'grid',radio:'note',watch:'clock',snapmaker_u1:'cube',devices:'desktop',tailscale:'link',find:'find',drawer:'folder',album:'photos',keypad:'keyboard',editor:'file',t3:'terminal',claude:'spark'}
const glyph=k=>icon(paths[k]?k:lineIcons[k]||'grid')
const badge=(k,alt='')=>badges[k]?`<img class="badge" data-badge="${esc(k)}" src="${badges[k]}" alt="${esc(alt)}">`:glyph(k)
const hudShortcutArt=key=>key==='selected_agent'?'<img src="'+gameData.tourProviderIcons[chosenIslandAgent]+'" alt="">':
  gameData.hudControlSymbols[key]?glyph(gameData.hudControlSymbols[key]):badge(key)
const itemTitle=id=>catalog.find(o=>o[0]===id)?.[1]||id.replaceAll('_',' ')
const inOffice=()=>values.location==='office'
const onMoon=()=>values.location==='moon'
function syncLunarSky(){
  const existing=$('#scene .lunar-sky')
  if(!onMoon()||values.lunar!=='landing'||values.motion||guide||view==='builder'){
    existing?.remove()
    return
  }
  if(existing)return
  const sky=document.createElement('video')
  sky.className='lunar-sky'
  sky.muted=sky.loop=sky.playsInline=true
  sky.setAttribute('aria-hidden','true')
  sky.src=gameData.moon.comets
  $('#scene').append(sky)
  sky.play().catch(()=>sky.remove())
}
systemMotion.addEventListener('change',syncLunarSky)
const awayFromIsland=()=>values.location!=='island'
const locationName=()=>onMoon()?gameData.moon.name:inOffice()?gameData.office.name:'Island'
function artTile(id,finish=0){
    const lunar=gameData.moon.kinds.indexOf(id)
    if(lunar>=0)return `<span class="miniature moon-miniature" aria-hidden="true" style="background-position:${lunar%8*100/7}% ${finish%6*20}%"></span>`
    const slot=gameData.office.kinds.indexOf(id)
    if(slot>=0)return `<span class="miniature office-miniature" aria-hidden="true" style="background-position:${slot%8*100/7}% ${(Math.floor(slot/8)+2*(finish%6))*100/11}%"></span>`
    if(id==='printer')return `<img class="miniature" src="${gameData.printerPortrait}" alt="">`
    const n=tiles.indexOf(id)
    return n<0?badge(id):`<span class="miniature" aria-hidden="true" style="background-position:${n%12*100/11}% ${Math.floor(n/12)*100/(Math.ceil(tiles.length/12)-1)}%"></span>`
}
const name=id=>id==='islands'&&awayFromIsland()?'Travel':screens.get(id)?.name||categories[cats.indexOf(id)]||({guide:'UI guide',kitchen:'Kitchen sink',index:'All screens',hud:'Island',settings:'Settings'})[id]||id
const register=(id,label,ico,draw,keywords='')=>{
  const [name,symbol]=gameData.menu.island[id]||[gameData.menu.titles[id]||label,ico]
  screens.set(id,{id,name,ico:symbol,draw,group:section,keywords:[keywords,gameData.native[id]].filter(Boolean).join(' ')})
}
const group=(label,ico)=>{section=label;groups.set(label,ico)}
const button=(label,attrs,ico='',type='')=>`<button type="button" class="chunk ${type}" ${attrs}>${ico?glyph(ico):''}${esc(label)}</button>`
const to=(id,label=name(id),ico='',type='')=>routeAvailable(id)?button(label,`data-go="${id}"`,ico,type):''
const act=(label,key,ico='',type='')=>button(label,`data-act="${key}"`,ico,type)
const demo=(label,ico='',type='')=>button(label,`data-demo="${esc(label)}"`,ico,type)
const actions=(...items)=>`<div class="actions">${items.join('')}</div>`
const round=(attrs,label,ico)=>`<button class="round${ico==='close'?' round-close':''}" ${attrs} aria-label="${esc(label)}">${glyph(ico)}</button>`
const hint=s=>s?`<p>${esc(s)}</p>`:''
const card=(label,...items)=>`<section class="bay-card">${label?'<h3>'+esc(label)+'</h3>':''}${items.join('')}</section>`
const sub=(label,info,tail='')=>`<div class="row bay-row"><div><strong>${esc(label)}</strong>${hint(info)}</div>${tail}</div>`
const rows=(...list)=>`<div class="bay-rows">${list.join('')}</div>`
function entry(id,info='',label=name(id),ico=''){
  if(!routeAvailable(id))return ''
  const pic=ico||screens.get(id)?.ico||'right'
  return `<button class="entry bay-entry" data-go="${id}" data-link="${esc(label)}">${badge(pic)}<span><b>${esc(label)}</b>${info?'<small>'+esc(info)+'</small>':''}</span>${icon('right')}</button>`
}
const links=(...ids)=>rows(...ids.map(id=>Array.isArray(id)?entry(...id):entry(id)))
const set=(key,label,info='',locked=false)=>{values[key]??=false;return toggle(key,label,info,locked)}
const groupRow=(key,label,list)=>block(choices(key,label,list))
const miniChoices=(k,labels)=>`<div class="bay-select" role="group" aria-label="${esc(k.replaceAll('_',' '))}">${labels.map((l,i)=>button(l,`data-set="${k}:${i}" aria-pressed="${values[k]===i}"`,'',values[k]===i?'primary':'')).join('')}</div>`
const tabLinks=ids=>`<nav class="bay-tabs" aria-label="Sections">${ids.map(id=>to(id,name(id),'',id===view?'primary':'')).join('')}</nav>`
const range=(key,label,min=0,max=100,unit='%',step=1,locked=false)=>`<div class="level"><div class="row"><h3>${esc(label)}</h3><output for="${key}">${values[key]}${unit}</output></div><div class="range" style="--fraction:${(values[key]-min)/(max-min)}"><input type="range" id="${key}" data-unit="${unit}" min="${min}" max="${max}" step="${step}" value="${values[key]}" aria-label="${esc(label)}" ${locked?'disabled':''}></div></div>`
function input(label,key,initial='',placeholder='',area=false,maxLength=0){
  const attrs=`class="sink-text" data-store="${key}" placeholder="${esc(placeholder)}"${maxLength?' maxlength="'+maxLength+'"':''}`
  const value=esc(values[key]??initial)
  const field=area?`<textarea ${attrs} rows="5">${value}</textarea>`:`<input ${attrs} autocomplete="off" value="${value}">`
  return `<label class="sink-field"><span class="sink-label">${esc(label)}</span>${field}</label>`
}
const search=(label,key='list',value='')=>`<label class="bay-search">${icon('find')}<input class="sink-text" type="search" data-filter="${key}" value="${esc(value)}" placeholder="${esc(label)}" aria-label="${esc(label)}" autocomplete="off"></label>`
const chips=entries=>`<div class="bay-tiles">${entries.map(id=>`<button class="choice" data-go="${id}">${badge(screens.get(id)?.ico||'grid')}<span>${esc(name(id))}</span></button>`).join('')}</div>`
const progress=(n=68,label='')=>`<div class="bay-meter" role="progressbar"${label?` aria-label="${esc(label)}"`:''} aria-valuenow="${n}" aria-valuemin="0" aria-valuemax="100"><i style="width:${n}%"></i></div>`
const preview=(n,caption='')=>`<div role="img" aria-label="${esc(caption||'Island preview')}" class="bay-picture scene-${n}">${caption?'<b>'+esc(caption)+'</b>':''}</div>`
const status=(text)=>`<span class="sink-tag ready">${icon('check')}${esc(text)}</span>`
const keyList=list=>`<div class="key-list">${list.map(([k,info])=>`<div><kbd>${esc(k)}</kbd><span>${esc(info)}</span></div>`).join('')}</div>`
const bank={}
function pickField(key,label,list){
  bank[key]=[label,list]
  const value=list[values[key]||0]
  return `<button class="field" data-pick="${key}" aria-label="${esc(label+', '+value)}" aria-controls="option-list" aria-expanded="false" aria-haspopup="listbox">${esc(value)}${icon('down')}</button>`
}
function pick(key,label,list,info=''){
  return sub(label,info,pickField(key,label,list))
}
function popupPick(button,key){
  const [label,list]=bank[key]
  openOptions(button,label,list,values[key]||0,i=>{
    if(key==='language'){
      if(i!==(values[key]||0))dialog('language',i)
      return
    }
    values[key]=i
    if(key==='channel')values.track=stationIds[values.channel][0]
    redraw()
    previewChange(key)
    book.querySelector('[data-pick="'+key+'"]')?.focus({preventScroll:true})
  })
}
function showDemo(label){toast(label+' · Preview only')}
const selected=()=>screens.get(view)
const isSettings=()=>view==='settings'
// Rails contain only top-level destinations. A page inherits the rail it was entered from.
const islandTabs=Object.keys(gameData.menu.island)
const settingOwners={
  screens:'graphics',keys:'controls',bluetooth:'connectivity',
  window_appearance_stock:'system',window_settings_stock:'desktop_hud',dock_settings_stock:'desktop_hud',
  character_rule:'agents',...gameData.menu.owners
}
function beginMenu(){
  rootAt=history.length
  root='settings'
  if(guide||closed||isSettings()||view==='index')return
  const owner=settingOwners[view]
  if(owner||pluginForPage(view)){cat=cats.indexOf(owner||'integrations');return}
  else if(islandTabs.includes(view))root=view
  else if(view==='archive')root=history.findLast(state=>islandTabs.includes(state.view))?.view||'phone'
  else root=({'Build':'build','Media':'album','Workspace':'projects','Assistants':'projects','Desktop':'projects','Devices':'devices','Connections':'devices'})[selected()?.group]||'phone'
  if(!routeAvailable(root))root=routeAvailable('phone')?'phone':'bag'
}
function snapshot(){
  const el=document.activeElement
  return {view,cat,guide,page,root,rootAt,scroll:content.scrollTop,held,selectedItem,
    inventoryBox,sendItem,sendDevice,
    phoneTab:view==='phone'?values.phoneTab:null,
    launcher:view==='launcher'?[$('#launcher-query')?.value,$('#launcher-filter')?.value,Number($('#launcher-results [aria-selected=true]')?.getAttribute('aria-posinset')||1)-1]:null,
    library:view==='app_library'?[$('#library-query')?.value,Number($('#library-results [aria-selected=true]')?.dataset.index||0)]:null,
    origin:el?.dataset.go||el?.dataset.act,query:content.querySelector('[data-filter]')?.value,
    stockPage:Number(content.querySelector('#stock-results')?.dataset.page||0)}
}
function go(id,replace=false,keyboardActivation=false){
  if(!id)return
  id=routeAliases[id]||id
  if(id==='selected_agent'){commands.openSampleIslandAgent();return}
  if(id==='hud'&&returnToTutorial())return
  if(id==='tutorial'&&!replace){resetTutorial();history.length=0;replace=true}
  if(id!==view)connectionPrompt=computerPrompt=null
  if(setupViews.includes(id)&&id!==view){
    installStep={install_choice:'portable',desktop_setup:'choose',tour_plugins:'plugins'}[id]
    installMode='alongside';installMessage='';installPlugins={}
    if(id==='tour_plugins')installPlugins=Object.fromEntries(installPluginEntries().map(p=>[p.startup,values[p.key]??false]))
  }
  if(!routeAvailable(id))id=pluginForRoute(id).id
  const active=document.activeElement
  const keyboard=active?.matches(':focus-visible')||active===heading
  const editHudFromSettings=keyboardActivation&&!replace&&id==='hud_shortcuts'&&isSettings()&&!guide&&active?.matches('#content [data-go="hud_shortcuts"]')
  if(modal.open)modal.close()
  closeFlyout()
  if(id==='keys'&&view==='launcher')back()
  if(id==='keys'){shortcutReference=openingShortcutReference;openingShortcutReference=false}
  if(id==='confirm_quit'){dialog('quit');return}
  if(id==='devices'&&view!=='devices'&&history.at(-1)?.view!=='devices')resetDeviceList()
  if(id==='tailscale'&&view!=='tailscale')resetTailnet()
  if(id==='meeting_sources'&&view!=='meeting_sources')meetingSourceReview=-1
  if(!replace&&!guide&&id!=='settings'&&history.at(-1)?.view===id&&id!=='hud'){back();return}
  const entering=closed||guide||view==='index'||replace
  if(id==='hud'){history.length=0;workFocus=true}
  else if(!replace&&(id!==view||guide))history.push(snapshot())
  if(id==='hud_shortcuts'&&!replace&&view!=='hud'&&view!=='hud_shortcuts'&&!(view==='app_key_shortcut'&&shortcutApp.hud)){values.corner=0;hudEditorFocus=''}
  if(id==='camera'&&view!=='camera')resetCamera()
  if(id==='display'&&view!=='display')resetRack()
  if(id==='wire'&&view!=='wire'){wirePan=[0,0];wireCursor=null}
  if(id==='style'&&view!=='style')resetLook()
  if(id==='bag'&&view!=='bag')lockerOpen=false
  if(id==='pocket_slots'&&view!==id&&replace){slotItem='';pocketCount=null}
  if(id==='storage'&&view!==id)storageRoute()
  if(id==='send_to')sendRoute(view)
  if(id==='phone'&&!replace&&view!=='phone')values.phoneTab=phoneOpeningTab()
  if(cats.includes(id)){cat=cats.indexOf(id);id='settings'}
  const chapter=guideChapter(id)
  guide=chapter>=0
  if(guide)page=chapter
  view=guide?'settings':screens.has(id)?id:'settings'
  detail='';closed=fieldModes.includes(view)&&!guide
  if(entering||closed||guide||isSettings()||id==='index'||(root!=='settings'&&settingsDetail()))beginMenu()
  else if(root!=='settings'&&islandTabs.includes(view))root=view
  if(printerPairBook()){
    const settings=history.findLast(state=>state.view==='settings')
    root=settings?'settings':history.findLast(state=>islandTabs.includes(state.view))?.view||'phone'
    if(settings)cat=settings.cat
  }
  render(true)
  if(id==='motion-states')jumpTo('sink-motion')
  if(!closed&&keyboard&&!['launcher','app_library','app_key_shortcut','keys','window_name'].includes(id)){
    const initial=editHudFromSettings?content.querySelector('.hud-edit-page [data-set^="corner:"][aria-pressed="true"]'):
      id==='index'?content.querySelector('[data-filter]'):heading
    initial?.focus({preventScroll:true})
  }
}
function settingsDetail(){
  return !guide&&!closed&&!!(settingOwners[view]||pluginForPage(view))
}
function defaultParent(){
  if(['launcher','app_library','device_detail','printer_camera'].includes(view))return 'hud'
  if(view==='archive')return ''
  if(view==='device_edit'||view==='device_link')return 'device_detail'
  if(guide||closed||isSettings()||view==='index')return ''
  if(pluginForPage(view))return 'plugins'
  if(view==='phone_defaults')return 'phone_settings'
  if(['home_link','home_reconnect','home_disconnect'].includes(view))return 'home_assistant'
  return root==='settings'?cats[cat]:root!==view?root:''
}
function back(keyboard=false){
  if(modal.open){modal.close();return}
  const restoreSettingsFocus=keyboard||document.activeElement?.matches('#trail [data-act="back"]:focus-visible')
  if(['connections','bluetooth','system_panel'].includes(view)&&cancelNativeSettings())return
  if(view===removingSamplePlugin){commands.cancelSamplePluginRemoval();return}
  if(view==='devices'&&(deviceTask||book.classList.contains('device-only'))){commands.returnDevice();return}
  if(view==='device_edit'||view==='device_link'){
    deviceTask=formDevice='';pairHere=confirmDeviceRemove=false
    delete values.deviceName;delete values.deviceHost
  }
  if(view==='islands'&&content.querySelector('.region-directory:not([hidden])')){commands.browseIslands();return}
  if(setupViews.includes(view)){
    if(installStep==='dedicated')commands.installBack()
    return
  }
  if(view==='builder'&&builderBack())return
  if(['builder','camera','tuner','wire'].includes(view)&&!history.length){go('hud');return}
  if(view==='pocket_slots'){slotItem='';pocketCount=null}
  if(view==='name_layout'){layoutDraft=null;delete values.layoutNameDraft}
  if(view==='remove_layout')layoutRemoval=''
  if(returnToTutorial())return
  while(history.length&&!routeAvailable(history.at(-1).view))history.pop()
  const state=history.pop()
  if(!state||(state.view==='hud'&&settingsDetail())){
    const parent=defaultParent()
    if(parent){
      go(parent,true)
      if(restoreSettingsFocus&&isSettings()&&!guide)heading.focus({preventScroll:true})
      return
    }
    if(guide||closed){go('settings',true);return}
    go('hud');return
  }
  ;({view,cat,guide,page,held,selectedItem,root,rootAt,inventoryBox,sendItem,sendDevice}=state)
  if(view==='phone')values.phoneTab=state.phoneTab
  closed=fieldModes.includes(view)&&!guide
  render(true)
  if(state.launcher)setupLauncher(...state.launcher)
  if(state.library)setupAppLibrary(...state.library)
  const query=content.querySelector('[data-filter]')
  if(query&&(state.query||state.stockPage)){query.value=state.query||'';filter(query,state.stockPage)}
  content.scrollTop=state.scroll
  const settingsParent=isSettings()&&!guide
  if(settingsParent&&!restoreSettingsFocus)return
  const matches=b=>state.origin&&!b.disabled&&(b.dataset.go===state.origin||b.dataset.act===state.origin)&&b.getClientRects().length
  const source=[...content.querySelectorAll('[data-go],[data-act]')].find(matches)||all('[data-go],[data-act]').find(matches)
  if(!['launcher','app_library','app_key_shortcut','keys','window_name'].includes(view))
    (source||(!closed?heading:null))?.focus({preventScroll:true})
  if(settingsParent&&source)source.scrollIntoView({block:'nearest'})
}
commands.back=back
commands.ancestor=i=>{history.length=+i+1;back()}
function showTrail(){
  const trail=$('#trail')
  trail.replaceChildren()
  trail.hidden=true
  const singleParent=settingsDetail()||printerPairBook()
  trail.toggleAttribute('data-settings-parent',singleParent)
  if(closed||guide)return
  const labelFor=state=>state.guide?chapters[state.page]:state.view==='settings'?categories[state.cat]:name(state.view)
  if(singleParent){
    const caller=history.at(-1)
    const parent=defaultParent()
    const label=caller&&caller.view!=='hud'?labelFor(caller):parent&&name(parent)
    if(!label)return
    trail.hidden=false
    trail.innerHTML=act('Back','back','back')+`<span class="parent-label">${esc(label)}</span>`
    return
  }
  const parts=[]
  for(let i=history.length-1;i>=0&&parts.length<2;i--){
    const state=history[i]
    if(fieldModes.includes(state.view))break
    parts.unshift(`<button class="crumb" data-act="ancestor:${i}">${esc(labelFor(state))}</button>`)
    if(i<=rootAt||state.view==='settings'||state.view==='index'||state.guide)break
  }
  if(!parts.length&&!history.length&&defaultParent())parts.push(`<button class="crumb" data-act="back">${esc(name(defaultParent()))}</button>`)
  if(!parts.length)return
  trail.hidden=false
  trail.innerHTML=act('Back','back','back')+parts.join(icon('right'))
}
function category(){
  history.length=Math.min(rootAt,history.length)
  root='settings';view='settings';closed=false
}
function chooseTab(i){
  if(islandTabs[i]==='devices')resetDeviceList()
  if(islandTabs[i]==='phone'&&view!=='phone')values.phoneTab=phoneOpeningTab()
  history.length=Math.min(rootAt,history.length)
  root=view=islandTabs[i]
  render(true,'#heading')
}
function menuItems(kind,ids){
  const preferred=activeInterface()?.layout.menus[kind]||[]
  return [...new Set([...preferred.filter(id=>ids.includes(id)),...ids])]
}
const categoryItems=()=>guide?chapterIds:menuItems('settings',cats)
const categoryIds=()=>guide?chapterIds:cats
const categoryInfo=id=>(guide?guidePages:nativeTabs)[id]
const islandSymbol=id=>id==='islands'&&awayFromIsland()?'location':screens.get(id).ico
const islandItems=()=>menuItems('island',islandTabs).filter(routeAvailable)
function stepCategory(current,dir){
  const items=categoryItems(),ids=categoryIds()
  return ids.indexOf(items[(items.indexOf(ids[current])+dir+items.length)%items.length])
}
function openNavigation(button){
  button.toggleAttribute('data-hide-scrollbar',!guide&&root==='settings')
  if(guide||root==='settings'){
    const ids=categoryIds(),items=categoryItems()
    openOptions(button,guide?'UI guide':'Settings category',items.map(id=>categoryInfo(id)[0]),items.indexOf(ids[index()]),
      i=>navigate(ids.indexOf(items[i])),items.map(id=>icon(categoryInfo(id)[1])))
  }else{
    const items=activeInterface()?islandItems():islandTabs
    openOptions(button,locationName()+' menu',items.map(name),items.indexOf(root),i=>chooseTab(islandTabs.indexOf(items[i])),items.map(id=>glyph(islandSymbol(id))))
  }
}
function redraw(){render(false)}
function turn(dir){
  if(body.hasAttribute('data-device-window'))return false
  if(view==='index')return true
  if(root==='settings')return false
  const availableTabs=islandItems()
  const next=(availableTabs.indexOf(root)+dir+availableTabs.length)%availableTabs.length
  chooseTab(islandTabs.indexOf(availableTabs[next]))
  return true
}
function panel(){
  syncRadioCorner()
  if(closed)return ''
  const plugin=pluginForDevice(view)
  if(plugin&&!values[plugin.key])return '<div class="bay-page">'+card(plugin.label+' is disabled',hint('Open the plugin’s settings to enable it.'),pluginLink(view))+'</div>'
  return '<div class="bay-page">'+(isSettings()?settingsPages[cats[cat]]():selected().draw())+'</div>'
}
function drawRail(rail,island){
  const ids=island?islandTabs:categoryIds()
  const items=island?islandItems():categoryItems()
  const current=island?root:ids[index()]
  const leading=body.dataset.menuNavigation==='leading'
  const buttons=items.map(id=>{
    const [label,symbol]=island?[name(id),islandSymbol(id)]:categoryInfo(id)
    const text=esc(label)
    return `<span class="rail-slot"><button data-${island?'hub':'nav'}="${ids.indexOf(id)}" aria-label="${text}" ${id===current?'aria-current="page"':''}>${glyph(symbol)}${leading?`<span aria-hidden="true">${text}</span>`:''}</button><span class="rail-label" aria-hidden="true">${text}</span></span>`
  }).join('')
  if(!island&&settingsPreferences()){
    rail.innerHTML=`<div class="settings-sidebar-header">
      ${round('id="settings-find" data-act="settingsSearch" aria-controls="settings-filter" aria-expanded="false"','Search settings','find')}
      <span>Settings</span>
      ${round('id="settings-menu" data-act="settingsMenu" aria-haspopup="menu" aria-expanded="false"','Main menu','more')}
    </div>
    <form id="settings-filter" hidden>
      <input class="field" type="search" aria-label="Search settings" placeholder="Search settings">
      <p role="status" hidden>No matches</p>
    </form>
    <div class="settings-sidebar-items">${buttons}</div>`
    const filter=$('#settings-filter')
    filter.oninput=()=>filterSettingsSidebar(rail,filter)
    filter.onsubmit=event=>{
      event.preventDefault()
      rail.querySelector('.rail-slot:not([hidden]) button')?.click()
    }
  }else rail.innerHTML=buttons
}
function filterSettingsSidebar(rail,filter){
  const needle=filter.querySelector('input').value.trim().toLowerCase()
  for(const slot of rail.querySelectorAll('.rail-slot')){
    slot.hidden=!slot.querySelector('button').getAttribute('aria-label').toLowerCase().includes(needle)
  }
  filter.querySelector('[role=status]').hidden=!!rail.querySelector('.rail-slot:not([hidden])')
}
function settingsSidebarKey(event){
  const filter=$('#settings-filter')
  if(!filter||!book.hasAttribute('data-leading-rail')||modal.open||flyout)return false
  if(event.key==='Escape'&&!filter.hidden){
    commands.settingsSearch()
    return true
  }
  if((event.ctrlKey||event.metaKey)&&!event.altKey&&event.key.toLowerCase()==='f'){
    if(filter.hidden)commands.settingsSearch()
    filter.querySelector('input').select()
    return true
  }
  return false
}
commands.settingsSearch=()=>{
  const filter=$('#settings-filter'),find=$('#settings-find'),input=filter.querySelector('input')
  filter.hidden=!filter.hidden
  find.setAttribute('aria-expanded',String(!filter.hidden))
  if(filter.hidden){
    input.value=''
    filterSettingsSidebar(filter.closest('.rail'),filter)
    find.focus()
  }else input.focus()
}
commands.settingsMenu=()=>openOptions($('#settings-menu'),'Main menu',['Controls','Island controls'],-1,
  i=>i===0?navigate(cats.indexOf('controls')):go('help'),[],menu=>{
    menu.classList.remove('dock-desktop-menu')
    menu.setAttribute('role','menu')
    for(const item of menu.children){
      item.setAttribute('role','menuitem')
      item.removeAttribute('aria-selected')
    }
  })
function layout(){
  closeHudOverflow(false)
  cancelPocketDrop()
  const id=guide?'guide':view
  const previous=body.dataset.view
  if(removingSamplePlugin&&id!==removingSamplePlugin)removingSamplePlugin=''
  if(id!==body.dataset.view)dismissToast()
  body.style.setProperty('--return-time',values.hudStyle===4?'0ms':values.returnMs+'ms')
  body.dataset.view=id
  body.dataset.location=values.location
  body.dataset.floor=values.officeFloor
  body.dataset.lunar=values.lunar
  syncLunarSky()
  const opacity=id==='watch'?appliedStock('ui.watch.backdrop_opacity'):
    id==='photo'?appliedStock('media.photo.backdrop_opacity'):
    gameData.menu.dialogOpacity[id]??appliedStock('ui.hud.dialog_backdrop_opacity')
  body.style.setProperty('--scene-shade-opacity',`${100*opacity}%`)
  body.style.setProperty('--confirmation-opacity',`${100*gameData.menu.dialogOpacity.confirm_quit}%`)
  body.style.setProperty('--scene-shade-ink',gameplayColor('hud.backdrop'))
  body.style.setProperty('--camera-magnification',id==='camera'?cameraScale(values.lens):1)
  applyCameraPan()
  if(closed&&!guide&&id==='hud'&&held>=0&&!pockets[held])held=-1
  const behind=['launcher','app_library','app_key_shortcut','keys','window_name'].includes(id)?history.at(-1)?.view:''
  const desktop=behind==='desktop'||['browser','editor','t3'].includes(behind)
  const shortcutIsland=id==='keys'&&!desktop
  const dockPreview=id==='dock_settings'
  body.toggleAttribute('data-shortcut-island',shortcutIsland)
  world.hidden=!closed&&!desktop&&!dockPreview&&!shortcutIsland
  world.inert=desktop||dockPreview||shortcutIsland
  if(closed)world.innerHTML=workerRoutes.includes(id)?workerMenu(id):worldView()
  else if(desktop)world.innerHTML=launcherDesktop(behind)
  else if(shortcutIsland)world.innerHTML=islandHUD(false)
  else if(dockPreview)world.innerHTML=appDock(true)
  else world.replaceChildren()
  syncSharingIndicator()
  syncDriveIndicator()
  refreshGameplay()
  $('#brand').dataset.go='index'
  $('#brand').hidden=closed||id==='index'
  const pinnedSettings=lists.top.includes('settings')||lists.bottom.includes('settings')
  body.toggleAttribute('data-pinned-settings',pinnedSettings)
  const resume=$('#resume')
  resume.hidden=id!=='hud'&&!shortcutIsland||pinnedSettings
  resume.inert=shortcutIsland
  resume.setAttribute('aria-label','Settings')
  resume.dataset.tooltip='Settings · Esc'
  resume.innerHTML=icon('settings')+'<span>Settings</span><kbd>Esc</kbd>'
  $('#move').hidden=!isSettings()&&!guide
  $('#switch').hidden=!guide
  $('#flip').innerHTML=icon(guide?'settings':'bookmark')+'<span>'+(guide?'Settings':'UI guide')+'</span>'
  $('#flip').setAttribute('aria-label',guide?'Settings':'UI guide')
  showTrail()
  $('#close').toggleAttribute('data-return',id==='dock_settings'&&history.length>0&&history.at(-1).view!=='hud')
  const rail=$('.rail')
  const island=!guide&&root!=='settings'
  rail.setAttribute('aria-label',guide?'Guide chapters':island?locationName()+' menu':'Settings categories')
  const homePanel=['home_assistant','home_link','home_reconnect','home_disconnect'].includes(id)
  const homeConnection=id==='home_disconnect'||id==='home_reconnect'||id==='home_assistant'&&!values.homeConnected
  const layoutDialog=['name_layout','remove_layout'].includes(id)
  const pairBook=printerPairBook()
  const itemDetails=id==='item'
  const inventoryWindow=['bag','storage','pocket_slots','import_issues','send_to'].includes(id)
  const computerWindow=['computer','computer_transfer'].includes(id)
  const deviceWindow=computerWindow||itemDetails||inventoryWindow||!pairBook&&['device_detail','device_edit','device_link','device_preview','printer_camera','watch',
    'tailscale','model','toolpath','meeting','plugin_file_viewer','display','machine','route'].includes(id)
  body.toggleAttribute('data-device-window',deviceWindow)
  body.toggleAttribute('data-item-details',itemDetails)
  body.toggleAttribute('data-inventory-window',inventoryWindow)
  body.toggleAttribute('data-computer-window',computerWindow)
  $('#computer-windows')?.remove()
  $('#computer-footer')?.remove()
  if(id==='computer'){
    content.insertAdjacentHTML('beforebegin',computerResumeBar())
    content.insertAdjacentHTML('afterend',`<footer id="computer-footer">${computerFooter()}</footer>`)
    if(previous!==id)$('#computer-windows button')?.focus({preventScroll:true})
  }
  if(itemDetails||inventoryWindow||computerWindow){
    const dialogHeight=id==='computer_transfer'?paintMetric('EDIT_PAGE')+paintMetric('ROW_LG'):paintMetric('BOOK_HEIGHT')
    const [width,height]=itemDetails?gameData.menu.windowSize:[paintMetric(id==='storage'?'BOOK_WIDE_WIDTH':'BOOK_WIDTH'),dialogHeight]
    book.style.setProperty('--panel-width',`${width}px`)
    book.style.setProperty('--panel-height',`${height}px`)
    if(previous!==id&&!computerWindow)$('#close').focus({preventScroll:true})
  }
  body.toggleAttribute('data-home-connection',homeConnection)
  body.toggleAttribute('data-meeting-full',id==='meeting'&&meetingFull)
  book.toggleAttribute('data-printer-pair-book',pairBook)
  book.toggleAttribute('data-device-unlinked',id==='device_detail'&&!worldPrinter())
  $('#device-back').hidden=!(deviceWindow||layoutDialog||homeConnection)||!history.length||(!layoutDialog&&fieldModes.includes(history.at(-1).view))
  rail.hidden=id==='index'||homePanel||deviceWindow||layoutDialog
  if(!rail.hidden)drawRail(rail,island)
  heading.disabled=id==='index'||homePanel||deviceWindow||layoutDialog
  heading.setAttribute('aria-expanded','false')
  if(!guide&&!closed){
    const label=id==='index'?'Puffin Bay':island?locationName():'Settings'
    $('.ribbon').innerHTML=glyph(island&&onMoon()?'moon':island&&inOffice()?'work':island||id==='index'?'island':'settings')+'<span>'+label+'</span>'
    const title=pairBook?'Pair printer':typeof selected()?.title==='function'?selected().title():selected()?.title||selected()?.name
    $('.sheet').setAttribute('aria-label',isSettings()?categories[cat]:title)
    $('#close').setAttribute('aria-label',id==='phone'?'Close phone':isSettings()||pairBook&&!island?'Close settings':pairBook?'Close menu':'Return to island')
    if(!isSettings())heading.innerHTML=esc(title)+(id==='index'||homePanel||deviceWindow||layoutDialog?'':icon('down'))
  }
  if(id==='phone')$('#close').dataset.tooltip='Close phone · Tab or Esc'
  else delete $('#close').dataset.tooltip
  if(deviceWindow){
    const record=id==='printer_camera'?currentDevice(cameraDevice)||worldPrinter()||localPrinters()[0]:
      id==='device_detail'?worldPrinter():editedDevice()||currentDevice(formDevice)
    const title=id==='device_detail'?record?.label||'3D printer':id==='device_edit'&&deviceTask==='printer'?'Pair printer':
      id==='route'?deliveryTitle():
      id==='meeting'?(meetingSharing?'Share on the TV':meetingKind==='presentation'?'Island design review':meetingMaterials[meetingKind]):
      (itemDetails||inventoryWindow||computerWindow)&&typeof selected().title==='function'?selected().title():selected().name
    const subtitle={device_detail:printerSubtitle,device_edit:printerSubtitle,device_link:record?.label,printer_camera:record?.label,
      model:'Seashell.obj',toolpath:'Buoy stand.gcode',meeting:meetingSharing?'This room only · Sharing stops when you leave':'',
      plugin_file_viewer:importedFiles.get(selectedItem)||'Island notes.puffnote',display:rackIntro,
      machine:'Connect each kind of delivery to a place on your island.',route:'A full destination leaves deliveries in the tray.',
      computer:locationName(),computer_transfer:desks[values.selectedDesk]}[id]
    heading.innerHTML=`<span>${esc(title)}</span>${subtitle?'<small>'+esc(subtitle)+'</small>':''}`
    $('.sheet').setAttribute('aria-label',title)
    $('#close').setAttribute('aria-label','Close')
  }
  $('#home-connection-badge')?.remove()
  if(homeConnection){
    const {EDIT_PAGE,ROW_LG,ICON_HERO,ICON_XL}=gameData.paint.metrics
    book.style.setProperty('--home-window-height',id==='home_disconnect'?`${EDIT_PAGE[1]+ROW_LG[1]}px`:'var(--book-height)')
    book.style.setProperty('--home-header-icon',`${ICON_HERO[1]}px`)
    book.style.setProperty('--home-warning-icon',`${ICON_XL[1]}px`)
    for(const [key,role,ink] of [['intro','smarthome.cool'],['intro-ink','dark',true],['warning','smarthome.peach'],
      ['warning-ink','smarthome.brick',true],['disconnect','smarthome.brick'],['disconnect-ink','white',true]])
      book.style.setProperty('--home-'+key,(ink&&gameplayColor(role+'_text'))||gameplayColor(role))
    heading.insertAdjacentHTML('beforebegin',`<span id="home-connection-badge" aria-hidden="true">${badge('home')}</span>`)
    $('#close').setAttribute('aria-label','Close')
    if(id!==previous&&id!=='home_disconnect'){
      content.querySelector(id==='home_reconnect'?'#home-token':'[data-store=homeAddress]')?.focus({preventScroll:true})
    }
  }
  $('#rack-heading-tools')?.remove()
  if(id==='display')$('#close').insertAdjacentHTML('beforebegin',rackToolbar())
  if(previous==='watch'&&id!=='watch')watchBandPreview=null
  setupModelStudio()
  if(id==='character_rule')refreshCharacterActions()
  if(id==='launcher')setupLauncher()
  if(id==='keys')setupKeyboardShortcuts()
  if(id==='window_name')setupWindowName()
  if(id==='app_key_shortcut')setupAppKeyEditor()
  libraryResize?.disconnect()
  if(id==='app_library')setupAppLibrary()
  if(['hud','hud_shortcuts','phone'].includes(id)||shortcutIsland)refreshClock()
  fitHUD()
  fitNativeBook()
  syncPerformance()
  fitEditHud(previous)
  placeWorkerMenu()
  if(setupViews.includes(id)&&id!==previous)focusInstall()
  if(id==='loading')playLaunchPreview()
  if(id==='loading_failed')world.querySelector('.launch-sample button').focus({preventScroll:true})
  previewPage()
  fitLeadingRail()
  layoutDevices()
  if(id==='storage'||previous==='storage')setupStorageLabels()
  if(!guide&&id==='settings'&&cats[cat]==='environment')book.dataset.sky=String(values.time)
  layoutTutorial()
  document.title='Puffin Bay · '+(guide?chapters[page]:id==='settings'?categories[cat]:name(id))
}
function nativeCanvasScale(){
  const {canvas,minimumWindow}=gameData.menu
  if(innerWidth<minimumWindow[0]||innerHeight<minimumWindow[1])return 0
  return Math.min(innerWidth/canvas[0],innerHeight/canvas[1])
}
function paintMetric(token){
  const [key]=gameData.paint.metrics[token]
  const row=stockByPath.get('ui.metrics.'+key)
  return stockApplied.get(row.i)??activeInterface()?.metrics[key]??row.initial
}
function fitNativeBook(){
  const {books,owners}=gameData.menu
  const scale=nativeCanvasScale()
  const plain=body.dataset.menuChrome==='plain'
  body.style.setProperty('--native-canvas-scale',scale||1)
  if(['display','machine','route','wire'].includes(view))body.style.setProperty('--workshop-scale',scale||1)
  const ownedSettings=settingsDetail()&&!['keys','screens'].includes(view)
  const native=!closed&&!guide&&!body.matches('[data-device-window],[data-home-connection]')&&
    (isSettings()||view==='phone'||books.includes(view)||Object.hasOwn(owners,view)||ownedSettings||!!desktopStockScopes[view]||printerPairBook())&&!!scale
  book.toggleAttribute('data-native-book',native)
  if(!native)return
  const pixels=paintMetric
  const width=innerWidth/scale,height=innerHeight/scale
  const centered=body.dataset.menuAnchor==='center'
  const centerY=body.dataset.menuAlign==='center'
  const leftInset=Math.max(pixels('GUTTER')+pixels('XL'),Math.min(width*.055,pixels('TILE_MD')))
  const room=Math.max(centered?width-2*pixels('LG'):width-leftInset-pixels('LG'),0)
  const maxHeight=view==='phone'?appliedStock('ui.phone.max_height_px'):pixels('BOOK_HEIGHT')
  const bookHeight=Math.min(maxHeight,height-pixels('LG')-(plain?pixels('LG'):pixels('GUTTER')))
  const top=Math.max(pixels('GUTTER'),(height-bookHeight)*.5-pixels('GAP'))
  if(view==='phone')book.style.setProperty('--phone-height-fitted',bookHeight+'px')
  for(const [key,value] of Object.entries({'--native-book-scale':scale,'--native-book-x':leftInset+'px','--native-book-y':top+'px','--native-book-room':room+'px'})){
    book.style.setProperty(key,value)
  }
  book.style.setProperty('--native-book-height-fitted',bookHeight+'px')
  if(centered)book.style.setProperty('--native-book-x',(width-book.offsetWidth)/2+'px')
  if(centerY)book.style.setProperty('--native-book-y',(height-book.offsetHeight)/2+'px')
}
function fitLeadingRail(){
  const rail=$('.rail')
  const leading=body.dataset.menuNavigation==='leading'&&!rail.hidden&&!closed
  const caption=$('#preferences-title')
  if(settingsPreferences()){
    const wide=leading&&book.clientWidth>paintMetric('PREFERENCES_BREAKPOINT')
    const focused=heading===document.activeElement||rail.contains(document.activeElement)
    book.toggleAttribute('data-leading-rail',wide)
    heading.hidden=wide
    caption.hidden=!wide
    caption.textContent=categories[cat]
    if(focused){
      const target=wide?rail.querySelector('[aria-current]'):heading
      if(target!==document.activeElement&&(!wide||document.activeElement===heading))target?.focus({preventScroll:true})
    }
    rail.querySelector('[aria-current]')?.scrollIntoView({block:'nearest'})
    return
  }
  heading.hidden=false
  caption.hidden=true
  const availableWidth=book.clientWidth-2*(paintMetric('LG')+paintMetric('SELECT'))
  const width=paintMetric('BOOK_NAV_WIDTH')+paintMetric('LIMIT')+paintMetric('MD')
  const height=paintMetric('ROW_MD')+paintMetric('TOOL')
  book.toggleAttribute('data-leading-rail',leading&&availableWidth>=width&&content.clientHeight>=height)
  if(!book.hasAttribute('data-leading-rail'))return
  book.style.setProperty('--rail-top',content.offsetTop+'px')
  book.style.setProperty('--rail-bottom',Math.max(paintMetric('LG'),book.clientHeight-content.offsetTop-content.offsetHeight)+'px')
  rail.querySelector('[aria-current]')?.scrollIntoView({block:'nearest'})
}
function fitHUD(){
  if(view==='dock_settings'&&!guide){fitDock();return}
  if(!closed&&!['hud_shortcuts','keys'].includes(view))return
  if(view==='hud'||body.hasAttribute('data-shortcut-island')){
    fitHudSpacing()
    fitHudShortcuts()
  }
  fitDock()
  sizeWidgetColumn()
  fitHudShortcuts()
}
addEventListener('resize',()=>{closeHudOverflow();fitHUD();fitNativeBook();fitLeadingRail();placeWorkerMenu()})
document.fonts.ready.then(fitHUD)
function changed(key,b){
  if(guide)return
  if((key==='officePlugin'&&inOffice()&&!values.officePlugin)||(key==='moonPlugin'&&onMoon()&&!values.moonPlugin))switchLocation('island')
  if(key.startsWith('watchMetric_'))changeWatchMetric(key.slice('watchMetric_'.length),values[key])
  previewChange(key)
  if(view==='dock_settings'&&['dockposition','dockapptitles'].includes(key)){world.innerHTML=appDock(true);fitDock()}
  if(key==='pockets'||key==='dockposition')fitHUD()
  if(key==='channel')values.track=stationIds[values.channel][0]
  if(key==='theme'&&['style','tuner','camera','builder','tutorial','customize'].includes(view)){redraw();return}
  if(key==='theme'||key==='motion'||key==='weather'||key==='time'||key==='wildlife')return
  if(key==='tailscale'){
    if(!values.tailscale)tailnetMenu=false
    renderTailnet('[data-key=tailscale]')
    return
  }
  if(['gameWidgets','showWidgets'].includes(key)||plugins.some(p=>p.key===key)||['defaultLayout','channel','quality','hudStyle','preview','wifi','bluetooth','playing','style'].includes(key)){
    redraw()
    content.querySelector('[data-key="'+key+'"][aria-pressed=true],[data-key="'+key+'"][role=switch]')?.focus({preventScroll:true})
  }
}
function key(k){
  if(setupViews.includes(view)){
    const focused=document.activeElement.dataset.installMode
    if(focused&&['ArrowLeft','ArrowRight','ArrowUp','ArrowDown'].includes(k)){
      commands.installMode(focused==='alongside'?'dedicated':'alongside')
      return true
    }
    return false
  }
  if(view==='wire'&&'wasd'.includes(k)&&k.length===1){wireMove(k);return true}
  const dock=document.activeElement.closest('.app-dock')
  if(dock&&k==='Tab')return false
  if(dock&&['ArrowLeft','ArrowRight','Home','End'].includes(k)){
    cycleFocus(dock.querySelectorAll('button:not([hidden],[aria-disabled=true])'),k)
    return true
  }
  if(view==='tuner'){
    if(k===' '){commands.listen();return true}
    if((k==='ArrowLeft'||k==='ArrowRight')&&!document.activeElement.matches('input')){commands.skip(k==='ArrowLeft'?-1:1);return true}
  }
  if(view==='help'&&(k==='ArrowLeft'||k==='ArrowRight')){commands.guideTopic(k==='ArrowLeft'?-1:1);return true}
  if(k==='F1'){go('help');return true}
  if(k==='F8'){go('screens');return true}
  if(k==='/'&&view==='hud'){go('index');content.querySelector('[data-filter]')?.focus();return true}
  if(view==='phone'&&k==='Tab'&&[heading,body].includes(document.activeElement)){go('hud');return true}
  if(view==='camera'){
    const run={g:commands.grid,' ':commands.capture,c:commands.capture}
    if(k==='Enter'&&!document.activeElement.matches('button')){commands.capture();return true}
    if(run[k]){run[k]();return true}
  }
  if(view==='builder'){
    const run={g:commands.buildSnap,h:commands.builderRoofs,b:commands.buildDone,r:()=>commands.buildAngle(90),
      c:()=>commands.buildFinish((builderState.finish+1)%6),m:()=>commands.builderTool('move'),
      '[':()=>commands.buildLift(-5),']':()=>commands.buildLift(5),Delete:commands.builderRemove}
    if(run[k]){run[k]();return true}
  }
  if(view==='bag'&&k==='i'){go('hud');return true}
  if(!closed)return false
  if(view==='hud'&&/^[0-9]$/.test(k)){equip(k==='0'?9:Number(k)-1);return true}
  if(view==='hud'&&(k==='e'||k===' ')){
    const nearby=world.querySelector('.bay-hit:hover,.bay-hit:focus-visible')
    if(nearby&&(k==='e'||held<0)){nearby.click();return true}
  }
  if(view==='hud'&&k==='f'){
    const item=world.querySelector('[data-inspect-item]:is(:hover,:focus-visible)')
    if(item){commands.item(item.dataset.inspectItem);return true}
  }
  if(view==='hud'&&onMoon()&&values.lunar!=='cabin'&&['orbit_left','orbit_right'].some(id=>desktopBinding(id).toLowerCase()===k)){
    values.lunar=values.lunar==='far'?'landing':'far'
    redraw()
    return true
  }
  if(view==='hud'&&k==='b'){commands.startBuilder();return true}
  if(view==='hud'&&k==='x'&&held>=0){commands.placeHeld();return true}
  const shortcut={Tab:'phone',i:'bag',c:'camera',m:'projects',h:'watch',v:'visor',e:'item',' ':'item',f:'item',t:'islands'}
  if(shortcut[k]&&desktopShortcuts.has(shortcut[k])&&desktopBinding(shortcut[k])==='off')return false
  if(shortcut[k]&&view==='hud'&&routeAvailable(shortcut[k])){go(shortcut[k]);return true}
  return false
}
function workCornerShortcut(event){
  if(!routeAvailable('projects')||!event.ctrlKey||event.metaKey||event.altKey||modal.open||flyout||
      event.target.closest('input,textarea,select,[contenteditable]'))return false
  if(view==='hud'&&event.code==='Space'&&!event.shiftKey){go('desktop');return true}
  if(!/^Digit[1-6]$/.test(event.code)||(!event.shiftKey&&view!=='hud'))return false
  const slot=Number(event.code.at(-1))-1
  const desk=cornerSlots[slot]
  if(desk<0){toast('Assign Ctrl + '+(slot+1)+' in Work corners.');return true}
  values.selectedDesk=desk
  inspectedDesk=desk
  if(event.shiftKey)go('desktop')
  else redraw()
  return true
}
function filter(field,stockPage=0){
  if(field.dataset.filter.startsWith('guide-'))return
  if(field.dataset.filter==='stock'){renderStockResults(field.value,stockPage);return}
  if(['buildCatalog','buildTray'].includes(field.dataset.filter)){filterBuild(field);return}
  const target=field.closest('.bay-page,.world-panel')
  if(!target)return
  const term=field.value.trim().toLowerCase()
  target.querySelectorAll('[data-pocket-empty]').forEach(el=>el.hidden=!!term)
  let total=0
  target.querySelectorAll('[data-search]').forEach(el=>{
    el.hidden=!(el.textContent+' '+el.dataset.search).toLowerCase().includes(term)
    if(!el.hidden)total++
  })
  target.querySelectorAll('[data-cluster]').forEach(el=>el.hidden=!el.querySelector('[data-search]:not([hidden])'))
  const empty=target.querySelector('.bay-empty')
  if(empty){
    empty.hidden=!!total||(!term&&field.dataset.filter==='pockets'&&!lockerOpen)
    if(field.dataset.filter==='pockets')empty.textContent=lockerOpen&&!term?'Locker is empty.':'No matches here.'
  }
}
document.addEventListener('input',e=>{
  const el=e.target
  if(el.hasAttribute('data-filter'))filter(el)
  if(el.dataset.filter==='devices')deviceQuery=el.value
  if(el.dataset.store)values[el.dataset.store]=el.value
  if(el.dataset.store==='homeAddress'){
    values.homeTrust=false
    const consent=content.querySelector('[data-home-consent]')
    consent.hidden=!el.value.trim().toLowerCase().startsWith('http://')
    const control=consent.querySelector('[role=switch]')
    control.setAttribute('aria-checked','false')
    control.textContent='Off'
  }
  if(el.hasAttribute('data-unit')){
    const counter=el.closest('.level').querySelector('output')
    if(counter)counter.textContent=el.value+el.dataset.unit
    if(el.id==='homeLevel')content.querySelector('[data-act=applyHomeLevel]').disabled=Number(el.value)===homeDevice().level
  }
})
document.addEventListener('click',e=>{
  const b=e.target.closest('button')
  if(!b||b.disabled||b.getAttribute('aria-disabled')==='true')return
  const d=b.dataset
  if(d.hub!=null){chooseTab(+d.hub);return}
  if(d.go){go(d.go,false,e.detail===0);return}
  if(d.demo){showDemo(d.demo);return}
  if(d.pick){popupPick(b,d.pick);return}
  if(d.set){
    const [k,n]=d.set.split(':')
    values[k]=Number(n)
    if(k==='channel')values.track=stationIds[values.channel][0]
    if(modal.open)modal.close()
    redraw()
    content.querySelector('[data-set="'+d.set+'"],[data-pick="'+k+'"]')?.focus({preventScroll:true})
    return
  }
  if(d.act){
    const [key,...args]=d.act.split(':')
    commands[key]?.(...args)
    if(!modal.open&&document.activeElement===body)all('[data-act]').find(el=>el.dataset.act===d.act)?.focus({preventScroll:true})
  }
})
const empty='<p class="bay-empty" hidden>No matches. Try a different search.</p>'
function tileList(ids){
  return `<div class="bay-tiles">${ids.map(id=>`<button class="choice" data-search="${id}" data-go="${id}">${badge(screens.get(id).ico)}${esc(name(id))}</button>`).join('')}</div>`
}
function directory(){
  const results=[...groups].map(([g])=>{
    const visible=[...screens.values()].filter(s=>s.group===g&&s.id!=='index'&&routeAvailable(s.id))
    if(!visible.length)return ''
    return `<section data-cluster><h3>${esc(g)}</h3><div class="screen-links">${visible.map(s=>`<button class="entry" data-search="${esc(g+' '+s.id+' '+s.keywords)}" data-go="${s.id}">${badge(s.ico)}<span>${esc(s.name)}</span>${icon('right')}</button>`).join('')}</div></section>`
  }).join('')
  return `<div class="bay-sticky">${search('Search all screens and settings')}</div>`+
    actions(to('hud','Island','island','primary'),to('settings','Settings','settings'),to('guide','UI guide','bookmark'),to('kitchen','Kitchen sink','build'))+results+empty
}
