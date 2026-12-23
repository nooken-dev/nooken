// The mock is a local, in-memory session. Only stock configuration and artwork
// are bundled. No game bridge, account, machine or network APIs are connected.
gameData.album = gameData.album.map(([label, key, location]) => [label, samplePhotos[key], location])
const {badges,tiles,config,catalog}=gameData
const world=$('#world-hud'),book=$('#book'),heading=$('#heading')
body.classList.add('cinematic')
const screens=new Map(),groups=new Map(),history=[],commands={},muted=new Map()
let view='settings',section='',photo=0,held=-1,selectedItem='usb',rootAt=0
const setupViews=['install_choice','desktop_setup','tour_plugins']
const fieldModes=['hud','desktop','stats',...setupViews,'loading','loading_failed','builder','wire','tutorial','worker_menu','worker_helper','worker_failed']
const cats=Object.keys(nativeTabs)
const defaults={
  ...gameData.settingsDefaults,fps:Math.max(0,limits.indexOf(`${gameData.settingsDefaults.frame_limit} FPS`)),
  motion:systemMotion.matches||gameData.settingsDefaults.motion,fullscreen:true,preview:false,
  side:0,watch:true,printer:true,watchPlugin:true,tailscalePlugin:true,visorPlugin:true,printerPlugin:true,christmas:true,visor:false,
  hermesPlugin:false,officePlugin:gameData.office.enabled,moonPlugin:gameData.moon.enabled,lunar:'landing',location:'island',officeFloor:1,
  officeCurtains1:true,officeCurtains2:true,locationInstance:'island-0',
  watch_band:0,pocket_slots:6,
  defaultLayout:0,deskLayout:0,dockposition:0,dockvisibility:0,iconSize:100,topDirection:2,bottomDirection:2,
  hudStyle:['slide','center','edges','fade','instant'].indexOf(gameData.animation.style),exitMs:gameData.animation.exit_ms,returnMs:gameData.animation.return_ms,staggerMs:gameData.animation.stagger_ms,typingSound:2,brightness:78,systemVolume:65,micVolume:60,
  power:1,autoTime:true,wifi:true,bluetooth:true,tailscale:true,dns:true,routes:true,updates:true,
  agentTools:true,panelAccess:true,engineLogs:false,permission:1,printerProgress:68,pattern:0,snap:1,roofs:true,grid:true,
  desk:3,showDock:true,showWidgets:true
}
Object.assign(values,defaults)
const esc=v=>String(v??'').replaceAll('&','&amp;').replaceAll('"','&quot;').replaceAll('<','&lt;').replaceAll('>','&gt;')
const lineIcons={travel:'location',game:'island',all_apps:'grid',radio:'note',watch:'clock',snapmaker_u1:'cube',devices:'desktop',tailscale:'link',find:'find',drawer:'folder',album:'photos',editor:'file',t3:'terminal',claude:'spark'}
const glyph=k=>icon(paths[k]?k:lineIcons[k]||'grid')
const categoryBookmark=()=>`<span class="category-bookmark" aria-hidden="true">${glyph('bookmark')}</span>`
const badge=(k,alt='')=>badges[k]?`<img class="badge" data-badge="${esc(k)}" src="${badges[k]}" alt="${esc(alt)}">`:glyph(k)
const hudShortcutArt=key=>key==='selected_agent'?(chosenIslandAgent?'<img src="'+gameData.tourProviderIcons[chosenIslandAgent]+'" alt="">':glyph('terminal')):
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
    const furniture=gameData.furnitureKinds.indexOf(id)
    if(furniture>=0)return `<span class="miniature" aria-hidden="true" style="background-image:url(${gameData.furniturePortraits});background-size:${gameData.furnitureKinds.length*100}% 600%;background-position:${100*furniture/(gameData.furnitureKinds.length-1)}% ${finish%6*20}%"></span>`
    const n=tiles.indexOf(id)
    return n<0?badge(id):`<span class="miniature" aria-hidden="true" style="background-position:${n%12*100/11}% ${Math.floor(n/12)*100/(Math.ceil(tiles.length/12)-1)}%"></span>`
}
const name=id=>screens.get(id)?.name||categories[cats.indexOf(id)]||({guide:'UI guide',kitchen:'Kitchen sink',index:'All screens',hud:'Island',settings:'Settings'})[id]||id
const register=(id,label,ico,draw,keywords='')=>{
  const [name,symbol]=[gameData.menu.titles[id]||label,ico]
  screens.set(id,{id,name,ico:symbol,draw,group:section,keywords:[keywords,gameData.native[id]].filter(Boolean).join(' ')})
}
const group=(label,ico)=>{section=label;groups.set(label,ico)}
const button=(label,attrs,ico='',type='')=>`<button type="button" class="chunk ${type}" ${attrs}>${ico?glyph(ico):''}${esc(label)}</button>`
const to=(id,label=name(id),ico='',type='')=>routeAvailable(id)?button(label,`data-go="${id}"`,ico,type):''
const act=(label,key,ico='',type='')=>button(label,`data-act="${key}"`,ico,type)
const demo=(label,ico='',type='')=>button(label,`data-demo="${esc(label)}"`,ico,type)
const actions=(...items)=>`<div class="actions">${items.join('')}</div>`
const decisions=(...items)=>`<div class="actions gameplay-commit">${items.join('')}</div>`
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
  const chinese=key==='language'&&values[key]===3?' lang="zh-CN"':''
  return `<button class="field" data-pick="${key}" aria-label="${esc(label+', '+value)}" aria-controls="option-list" aria-expanded="false" aria-haspopup="listbox"><span${chinese}>${esc(value)}</span>${icon('down')}</button>`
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
// Settings subpages keep the selected category from their parent.
const settingOwners={
  screens:'graphics',keys:'controls',bluetooth:'connectivity',
  window_appearance_stock:'desktop_hud',window_settings_stock:'desktop_hud',dock_settings_stock:'desktop_hud',
  character_rule:'agents',...gameData.menu.owners
}
function beginMenu(){
  rootAt=history.length
  if(guide||closed||isSettings()||view==='index')return
  const owner=settingOwners[view]
  if(owner||pluginForPage(view))cat=cats.indexOf(owner||'integrations')
}
function snapshot(){
  const el=document.activeElement
  return {view,cat,guide,page,rootAt,scroll:content.scrollTop,held,selectedItem,
    directoryScroll:content.querySelector('.directory-list')?.scrollTop,
    settingsScroll:content.querySelector('.window-settings-scroll')?.scrollTop,
    inventoryBox,sendItem,sendDevice,drawerDrive,drawerSource,
    launcher:view==='launcher'?[$('#launcher-query')?.value,$('#launcher-filter')?.value,Number($('#launcher-results [aria-selected=true]')?.getAttribute('aria-posinset')||1)-1]:null,
    library:view==='app_library'?[$('#library-query')?.value,Number($('#library-results [aria-selected=true]')?.dataset.index||0)]:null,
    origin:el?.dataset.go||el?.dataset.act,query:content.querySelector('[data-filter]')?.value,
    stockPage:Number(content.querySelector('#stock-results')?.dataset.page||0)}
}
function go(id,replace=false,keyboardActivation=false,destination=''){
  if(!id)return
  if(id!=='hud'&&values.lunar==='rover')values.lunar='landing'
  id=routeAliases[id]||id
  if(id==='selected_agent'){commands.openSampleIslandAgent();return}
  if(id==='browser'){
    if(!['windows','macos'].includes(new URLSearchParams(location.search).get('platform')))openSampleWindow('chrome','Google Chrome')
    else toast('Opens in your default web browser.','launch')
    return
  }
  if(id==='hud'&&returnToTutorial())return
  if(id==='tutorial'&&!replace){resetTutorial();history.length=0;replace=true}
  if(id!==view)connectionPrompt=computerPrompt=null
  if(setupViews.includes(id)&&id!==view){
    installStep={install_choice:'portable',desktop_setup:'choose',tour_plugins:'plugins'}[id]
    installMode='alongside';installMessage='';installPlugins={}
    if(id==='tour_plugins')installPlugins=Object.fromEntries(installPluginEntries().map(p=>[p.startup,values[p.key]??false]))
  }
  if(!routeAvailable(id)){
    id=pluginForRoute(id)?.id
    if(!id)return
  }
  const active=document.activeElement
  const keyboard=active?.matches(':focus-visible')||active===heading
  const editHudFromSettings=keyboardActivation&&!replace&&id==='hud_shortcuts'&&isSettings()&&!guide&&active?.matches('#content [data-go="hud_shortcuts"]')
  if(modal.open)modal.close()
  closeFlyout()
  if(id==='keys'&&view==='launcher')back()
  if(id==='keys'){shortcutReference=openingShortcutReference;openingShortcutReference=false}
  if(id==='trial_apps'){trialApps();return}
  if(id==='confirm_quit'){dialog('quit');return}
  if(id==='devices'&&view!=='devices'&&history.at(-1)?.view!=='devices')resetDeviceList()
  if(id==='islands'&&view!=='islands')values.travelQuery=''
  if(id==='tailscale'&&view!=='tailscale')resetTailnet()
  const previous=history.at(-1)
  if(!replace&&!guide&&id!=='settings'&&previous?.view===id&&id!=='hud'){
    // An item inside a drive has a different Details page from its drive.
    const sameItem=id!=='item'||previous.selectedItem===selectedItem
    const sameBox=id!=='storage'||previous.inventoryBox===(nextInventoryBox||'trunk')
    if(sameItem&&sameBox){
      if(id==='storage')nextInventoryBox=''
      back()
      return
    }
  }
  const entering=closed||guide||view==='index'||replace
  const fromSettings=isSettings()||settingsDetail()||printerPairBook()
  if(id==='hud_shortcuts'&&view!=='hud_shortcuts'&&view!=='hud_animation'){
    hudLocations.clear()
    hudQuery='';hudPage=0
  }
  if(id==='hud'){history.length=0;workFocus=true}
  else if(!replace&&(id!==view||guide))history.push(snapshot())
  if(id==='hud_shortcuts'&&!replace&&view!=='hud'&&view!=='hud_shortcuts'&&!(view==='app_key_shortcut'&&shortcutApp.hud)){
    values.corner=destination==='HudTab_widgets'?hudCorners.indexOf('widgets'):0
    hudEditorFocus=''
  }
  if(id==='display'&&view!=='display')resetRack()
  if(id==='wire'&&view!=='wire'){wirePan=[0,0];wireCursor=null}
  if(id==='player_characters'&&view!=='player_characters')resetCharacterPreview()
  if(id==='pocket_slots'&&view!==id&&replace){slotItem='';pocketCount=null}
  if(id==='storage'&&view!==id)storageRoute()
  if(id==='drawer'&&view!==id)enterDrawer()
  if(id==='send_to')sendRoute(view)
  if(cats.includes(id)){cat=cats.indexOf(id);id='settings'}
  const chapter=guideChapter(id)
  guide=chapter>=0
  if(guide)page=chapter
  view=guide?'settings':screens.has(id)?id:'settings'
  detail='';closed=fieldModes.includes(view)&&!guide
  if(entering||closed||guide||isSettings()||id==='index'||(!fromSettings&&settingsDetail()))beginMenu()
  if(printerPairBook())cat=cats.indexOf(settingOwners.devices)
  render(true)
  if(id==='motion-states')jumpTo('sink-motion')
  if(id==='remove_layout'||id==='plugin_install')content.querySelector('.cancel')?.focus({preventScroll:true})
  else if(id==='name_layout')content.querySelector('[data-store=layoutNameDraft]')?.select()
  else if(!closed&&keyboard&&!['launcher','app_library','app_key_shortcut','keys','window_name','islands','location_types','location_form','island_map','region_form'].includes(id)){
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
  if(view==='plugin_catalog')return 'plugins'
  if(view==='plugin_install')return 'plugin_catalog'
  return settingsDetail()?cats[cat]:''
}
function back(keyboard=false){
  if(modal.open){modal.close();return}
  if(view==='hud_shortcuts'&&cancelHudChange())return
  const restoreSettingsFocus=keyboard||document.activeElement?.matches(':is(#trail [data-act="back"],#preferences-back):focus-visible')
  if(['connections','bluetooth','system_panel'].includes(view)&&cancelNativeSettings())return
  if(view===removingSamplePlugin){commands.cancelSamplePluginRemoval();return}
  if(view===reviewingSampleSetup){commands.closeSampleSetup();return}
  if((view==='devices'||view==='device_edit')&&confirmDeviceRemove){commands.keepDevice();return}
  if(view==='devices'&&(deviceTask||book.classList.contains('device-only'))){commands.returnDevice();return}
  if(view==='device_edit'||view==='device_link'){
    deviceTask=formDevice='';pairHere=confirmDeviceRemove=false
    delete values.deviceName;delete values.deviceHost
  }
  if(setupViews.includes(view)){
    if(installStep==='dedicated')commands.installBack()
    return
  }
  if(view==='builder'&&builderBack())return
  if(['builder','wire'].includes(view)&&!history.length){go('hud');return}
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
  ;({view,cat,guide,page,held,selectedItem,rootAt,inventoryBox,sendItem,sendDevice,drawerDrive,drawerSource}=state)
  closed=fieldModes.includes(view)&&!guide
  render(true)
  if(state.launcher)setupLauncher(...state.launcher)
  if(state.library)setupAppLibrary(...state.library)
  const query=content.querySelector('[data-filter]')
  if(query&&(state.query||state.stockPage)){query.value=state.query||'';filter(query,state.stockPage)}
  content.scrollTop=state.scroll
  const directory=content.querySelector('.directory-list')
  if(directory&&state.directoryScroll!=null)directory.scrollTop=state.directoryScroll
  const settingsBody=content.querySelector('.window-settings-scroll')
  if(settingsBody&&state.settingsScroll!=null)settingsBody.scrollTop=state.settingsScroll
  const settingsParent=isSettings()&&!guide
  if((settingsParent||directory)&&!restoreSettingsFocus)return
  const matches=b=>state.origin&&!b.disabled&&(b.dataset.go===state.origin||b.dataset.act===state.origin)&&b.getClientRects().length
  const source=[...content.querySelectorAll('[data-go],[data-act]')].find(matches)||all('[data-go],[data-act]').find(matches)
  if(!['launcher','app_library','app_key_shortcut','keys','window_name'].includes(view))
    (source||(!closed?heading:null))?.focus({preventScroll:true})
  if((settingsParent||directory)&&source)source.scrollIntoView({block:'nearest'})
}
commands.back=back
commands.ancestor=i=>{history.length=+i+1;back()}
function showTrail(){
  const trail=$('#trail')
  const preferencesBack=$('#preferences-back')
  preferencesBack.hidden=true
  trail.replaceChildren()
  trail.hidden=true
  const singleParent=settingsDetail()||printerPairBook()
  trail.toggleAttribute('data-settings-parent',singleParent)
  if(closed||guide)return
  const labelFor=state=>state.guide?chapters[state.page]:state.view==='settings'?categories[state.cat]:name(state.view)
  if(singleParent){
    const caller=history.at(-1)
    const parent=defaultParent()
    const label=view===removingSamplePlugin?'Plugin settings':caller&&caller.view!=='hud'?labelFor(caller):parent&&name(parent)
    if(!label)return
    if(settingsPreferences()){
      preferencesBack.hidden=false
      return
    }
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
  view='settings';closed=false
}
function menuItems(kind,ids){
  const preferred=activeInterface()?.layout.menus[kind]||[]
  return [...new Set([...preferred.filter(id=>ids.includes(id)),...ids])]
}
const categoryItems=()=>guide?chapterIds:menuItems('settings',cats)
const categoryIds=()=>guide?chapterIds:cats
const categoryInfo=id=>(guide?guidePages:nativeTabs)[id]
function stepCategory(current,dir){
  const items=categoryItems(),ids=categoryIds()
  return ids.indexOf(items[(items.indexOf(ids[current])+dir+items.length)%items.length])
}
function openNavigation(button){
  button.toggleAttribute('data-hide-scrollbar',!guide)
  const ids=categoryIds(),items=categoryItems()
  openOptions(button,guide?'UI guide':'Settings category',items.map(id=>categoryInfo(id)[0]),items.indexOf(ids[index()]),
    i=>navigate(ids.indexOf(items[i])),items.map(id=>icon(categoryInfo(id)[1])))
}
function redraw(){render(false)}
function panel(){
  if(closed)return ''
  const plugin=pluginForDevice(view)
  if(plugin&&!values[plugin.key])return '<div class="bay-page">'+card(plugin.label+' is disabled',hint('Open the plugin’s settings to enable it.'),pluginLink(view))+'</div>'
  return '<div class="bay-page">'+(isSettings()?settingsPages[cats[cat]]():selected().draw())+'</div>'
}
function drawRail(rail){
  const ids=categoryIds(),current=ids[index()]
  const leading=!body.dataset.menuNavigation||body.dataset.menuNavigation==='leading'
  const preferences=!guide&&settingsPreferences()
  const recipe=activeInterface()?.layout
  const starts=preferences?(recipe?.pages?.settings?.dividers??recipe?.menu?.dividers??[]):[]
  const buttons=categoryItems().map((id,position)=>{
    const [label,symbol]=categoryInfo(id)
    const text=esc(label)
    const divider=position&&starts.includes(id)?'<hr class="settings-sidebar-divider" aria-hidden="true">':''
    return divider + `<span class="rail-slot"><button data-nav="${ids.indexOf(id)}" aria-label="${text}" ${id===current?'aria-current="page"':''}>${glyph(symbol)}${leading?`<span aria-hidden="true">${text}</span>${categoryBookmark()}`:''}</button><span class="rail-label" aria-hidden="true">${text}</span></span>`
  }).join('')
  if(preferences){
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
  let divider=null, matches=0
  for(const slot of rail.querySelector('.settings-sidebar-items').children){
    if(slot.matches('.settings-sidebar-divider')){
      divider=slot
      divider.hidden=true
      continue
    }
    slot.hidden=!slot.querySelector('button').getAttribute('aria-label').toLowerCase().includes(needle)
    if(!slot.hidden){
      if(divider){divider.hidden=matches===0;divider=null}
      matches++
    }
  }
  filter.querySelector('[role=status]').hidden=matches>0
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
commands.settingsMenu=()=>openOptions($('#settings-menu'),'Main menu',['Keyboard shortcuts','Help','About Nooken'],-1,
  i=>{
    if(i===2)openDialog('About Nooken',hint(runningBuild))
    else go(i===0?'keys':'help')
  },[],menu=>{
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
  if(values.lunar!=='rover'||values.motion)$('#scene .lunar-drive')?.remove()
  syncLunarSky()
  const opacity=id==='watch'?appliedStock('ui.watch.backdrop_opacity'):
    id==='photo'?appliedStock('media.photo.backdrop_opacity'):
    gameData.menu.dialogOpacity[id]??appliedStock('ui.hud.dialog_backdrop_opacity')
  body.style.setProperty('--scene-shade-opacity',`${100*opacity}%`)
  body.style.setProperty('--confirmation-opacity',`${100*gameData.menu.dialogOpacity.confirm_quit}%`)
  body.style.setProperty('--scene-shade-ink',gameplayColor('hud.backdrop'))
  if(closed&&!guide&&id==='hud'&&held>=0&&!pockets[held])held=-1
  const travelWindow=['islands','location_controls','location_form','location_types','island_map','region_form'].includes(id)
  const behind=['launcher','app_library','app_key_shortcut','keys','window_name'].includes(id)||travelWindow?
    history.findLast(state=>fieldModes.includes(state.view))?.view:''
  const desktop=behind==='desktop'||['editor','t3'].includes(behind)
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
  resume.dataset.tooltip=values.lunar==='rover'?'Settings':'Settings · Esc'
  resume.innerHTML=icon('settings')+'<span>Settings</span>'+(values.lunar==='rover'?'':'<kbd>Esc</kbd>')
  $('#move').hidden=!isSettings()&&!guide
  $('#switch').hidden=!guide
  $('#flip').innerHTML=icon(guide?'settings':'bookmark')+'<span>'+(guide?'Settings':'UI guide')+'</span>'
  $('#flip').setAttribute('aria-label',guide?'Settings':'UI guide')
  showTrail()
  const returnToDockCaller=id==='dock_settings'&&history.length>0&&history.at(-1).view!=='hud'&&
    !history.some(entry=>entry.view==='settings'&&!entry.guide)
  $('#close').toggleAttribute('data-return',returnToDockCaller)
  const rail=$('.rail')
  rail.setAttribute('aria-label',guide?'Guide chapters':'Settings categories')
  const layoutDialog=['name_layout','remove_layout'].includes(id)
  const pairBook=printerPairBook()
  const settingsNavigation=guide||isSettings()||settingsDetail()||pairBook
  const itemDetails=id==='item'
  const conferencePanel=['conference_tv','conference_tv_sources'].includes(id)
  const inventoryWindow=conferencePanel||['bag','storage','pocket_slots','import_issues','send_to'].includes(id)
  const computerWindow=['computer','computer_transfer'].includes(id)
  const gameWindow=['build','my_layouts','remove_layout','archive','organize','search','customize','rename'].includes(id)
  const deviceWindow=gameWindow||travelWindow||computerWindow||itemDetails||inventoryWindow||!pairBook&&['device_detail','device_edit','device_link','device_preview','printer_camera','watch',
    'tailscale','plugin_file_viewer','display','machine','route'].includes(id)
  body.toggleAttribute('data-device-window',deviceWindow)
  body.toggleAttribute('data-item-details',itemDetails)
  body.toggleAttribute('data-inventory-window',inventoryWindow)
  body.toggleAttribute('data-computer-window',computerWindow)
  body.toggleAttribute('data-travel-window',travelWindow)
  body.toggleAttribute('data-game-window',gameWindow)
  $('#computer-windows')?.remove()
  $('#computer-footer')?.remove()
  if(id==='computer'){
    content.insertAdjacentHTML('beforebegin',computerResumeBar())
    content.insertAdjacentHTML('afterend',`<footer id="computer-footer">${computerFooter()}</footer>`)
    if(previous!==id)$('#computer-windows button')?.focus({preventScroll:true})
  }
  if(itemDetails||inventoryWindow||computerWindow||travelWindow||gameWindow){
    const dialogHeight=id==='computer_transfer'?paintMetric('EDIT_PAGE')+paintMetric('ROW_LG'):
      selected()?.height?.()??paintMetric('BOOK_HEIGHT')
    const wide=['storage','island_map'].includes(id)
    const fixedSize=itemDetails?gameData.menu.windowSize:gameData.menu.fileWindows[id]
    const [width,height]=fixedSize||[paintMetric(wide?'BOOK_WIDE_WIDTH':'BOOK_WIDTH'),dialogHeight]
    book.style.setProperty('--panel-width',`${width}px`)
    book.style.setProperty('--panel-height',`${height}px`)
  }
  book.toggleAttribute('data-printer-pair-book',pairBook)
  book.toggleAttribute('data-device-unlinked',id==='device_detail'&&!worldPrinter())
  const backToBuilder=id==='my_layouts'&&history.at(-1)?.view==='builder'
  $('#device-back').hidden=!(deviceWindow||layoutDialog)||!history.length||(!layoutDialog&&!backToBuilder&&fieldModes.includes(history.at(-1).view))
  rail.hidden=!settingsNavigation||deviceWindow||layoutDialog
  if(rail.hidden)rail.replaceChildren()
  else drawRail(rail)
  $('.perch').hidden=!settingsNavigation&&id!=='index'
  heading.disabled=rail.hidden
  heading.setAttribute('aria-expanded','false')
  if(!guide&&!closed){
    if(!$('.perch').hidden){
      const label=id==='index'?'Nooken':'Settings'
      $('.ribbon').innerHTML=glyph(id==='index'?'island':'settings')+'<span>'+label+'</span>'
    }
    const title=pairBook?'Pair printer':typeof selected()?.title==='function'?selected().title():selected()?.title||selected()?.name
    $('.sheet').setAttribute('aria-label',isSettings()?categories[cat]:title)
    $('#close').setAttribute('aria-label',settingsNavigation?'Close settings':'Close')
    if(!isSettings())heading.innerHTML=esc(title)+(rail.hidden?'':icon('down'))
  }
  if(deviceWindow){
    const record=id==='printer_camera'?currentDevice(cameraDevice)||worldPrinter()||localPrinters()[0]:
      id==='device_detail'?worldPrinter():editedDevice()||currentDevice(formDevice)
    const title=id==='device_detail'?record?.label||'3D printer':id==='device_edit'&&deviceTask==='printer'?'Pair printer':
      id==='route'?deliveryTitle():
      typeof selected().title==='function'?selected().title():selected().name
    const subtitle={device_detail:printerSubtitle,device_edit:printerSubtitle,device_link:record?.label,printer_camera:record?.label,
      plugin_file_viewer:importedFiles.get(selectedItem)||'Island notes.puffnote',display:rackIntro,
      machine:'Connect each kind of delivery to a place on your island.',route:'A full destination leaves deliveries in the tray.',
      organize:'Select prints, tapes, documents and bookmarks. Hold Shift to include a range.',
      archive:'Find files you’ve put away. Every cabinet opens the same archive.',
      computer:locationName(),computer_transfer:desks[values.selectedDesk],conference_tv_sources:'Conference TV'}[id]||
      (travelWindow||gameWindow?selected()?.subtitle?.():'')
    heading.innerHTML=`<span>${esc(title)}</span>${subtitle?'<small>'+esc(subtitle)+'</small>':''}`
    $('.sheet').setAttribute('aria-label',title)
    $('#close').setAttribute('aria-label','Close')
    if((itemDetails||inventoryWindow||travelWindow||gameWindow)&&previous!==id&&!conferencePanel){
      $('#close').focus({preventScroll:true})
      // The initial tab stop should not cover the page with a Close hint.
      hideControlTip()
    }
  }
  $('#rack-heading-tools')?.remove()
  if(id==='display')$('#close').insertAdjacentHTML('beforebegin',rackToolbar())
  if(previous==='watch'&&id!=='watch')watchBandPreview=null
  if(id==='character_rule')refreshCharacterActions()
  if(id==='launcher')setupLauncher()
  if(id==='keys')setupKeyboardShortcuts()
  if(id==='window_name')setupWindowName()
  if(id==='app_key_shortcut')setupAppKeyEditor()
  if(travelWindow)commands.setupTravel(previous!==id)
  libraryResize?.disconnect()
  if(id==='app_library')setupAppLibrary()
  if(['hud','hud_shortcuts'].includes(id)||shortcutIsland)refreshClock()
  fitHUD()
  fitNativeBook()
  syncPerformance()
  fitEditHud(previous)
  placeWorkerMenu()
  if(id==='tour_plugins'||previous==='tour_plugins')setupInstallPlugins()
  if(setupViews.includes(id)&&id!==previous)focusInstall()
  if(id==='loading')playLaunchPreview()
  if(id==='loading_failed')world.querySelector('.launch-sample button').focus({preventScroll:true})
  previewPage()
  fitLeadingRail()
  layoutDevices()
  if(id==='storage'||previous==='storage')setupStorageLabels()
  if(!guide&&id==='settings'&&cats[cat]==='environment')book.dataset.sky=String(values.time)
  layoutTutorial()
  setupSettingsSearch()
  document.title='Nooken · '+(guide?chapters[page]:id==='settings'?categories[cat]:name(id))
}
function nativeCanvasScale(){
  const {canvas,minimumWindow}=gameData.menu
  if(innerWidth<minimumWindow[0]||innerHeight<minimumWindow[1])return 0
  return Math.min(innerWidth/canvas[0],innerHeight/canvas[1])
}
function companionWidth(){
  const box=book.getBoundingClientRect()
  if(!box.width)return 0
  const scale=box.width/book.offsetWidth
  return Math.max(0,Math.min(paintMetric('BOOK_WIDTH'),(innerWidth-box.right)/scale-2*paintMetric('SECTION')))
}
function paintMetric(token){
  const [key]=gameData.paint.metrics[token]
  const row=stockByPath.get('ui.metrics.'+key)
  return stockApplied.get(row.i)??activeInterface()?.metrics[key]??row.initial
}
function fitNativeBook(){
  const scale=nativeCanvasScale()
  const plain=body.dataset.menuChrome==='plain'
  body.toggleAttribute('data-small-preview',!scale)
  body.style.setProperty('--native-canvas-scale',scale||1)
  if(['display','machine','route','wire'].includes(view))body.style.setProperty('--workshop-scale',scale||1)
  const ownedSettings=settingsDetail()&&!['keys','screens'].includes(view)
  const native=!closed&&!body.matches('[data-device-window]')&&
    (guide||isSettings()||ownedSettings||!!desktopStockScopes[view]||printerPairBook())&&!!scale
  book.toggleAttribute('data-native-book',native)
  const sidebar=native&&!body.dataset.menuNavigation&&!$('.rail').hidden&&
    innerWidth/scale>=paintMetric('BOOK_WIDTH')+paintMetric('BOOK_NAV_WIDTH')+3*paintMetric('LG')
  book.toggleAttribute('data-sidebar',sidebar)
  if(!guide&&!$('.rail').hidden)heading.disabled=sidebar&&!isSettings()
  if(!native)return
  const pixels=paintMetric
  const width=innerWidth/scale,height=innerHeight/scale
  const centered=body.dataset.menuAnchor==='center'
  const centerY=body.dataset.menuAlign==='center'
  const preferred=Math.max(pixels('GUTTER')+pixels('XL'),Math.min(width*.055,pixels('TILE_MD')))
  const leftInset=sidebar?Math.min(preferred,width-pixels('BOOK_WIDTH')-pixels('BOOK_NAV_WIDTH')-2*pixels('LG')):
    body.dataset.menuNavigation==='rail'?preferred:pixels('LG')
  const room=Math.max(centered?width-2*pixels('LG'):width-leftInset-pixels('LG'),0)
  const maxHeight=pixels('BOOK_HEIGHT')
  const bookHeight=Math.min(maxHeight,height-pixels('LG')-(plain?pixels('LG'):pixels('GUTTER')))
  const top=Math.max(pixels('GUTTER'),(height-bookHeight)*.5-pixels('GAP'))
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
    caption.textContent=isSettings()?categories[cat]:name(view)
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
  if(book.hasAttribute('data-leading-rail')){
    book.style.setProperty('--rail-top',content.offsetTop+'px')
    book.style.setProperty('--rail-bottom',Math.max(paintMetric('LG'),book.clientHeight-content.offsetTop-content.offsetHeight)+'px')
  }
  if(book.matches('[data-sidebar],[data-leading-rail]')&&rail.scrollHeight>rail.clientHeight){
    const target=rail.querySelector('button:focus')||rail.querySelector('[aria-current]')
    target?.scrollIntoView({block:'nearest'})
  }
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
  if(view==='dock_settings'&&['dockposition','dockapptitles','dockdensity','dockwidth'].includes(key)){world.innerHTML=appDock(true);fitDock()}
  if(key==='pockets'||key==='dockposition')fitHUD()
  if(key==='channel')values.track=stationIds[values.channel][0]
  if(key==='theme'&&['player_characters','builder','tutorial','customize'].includes(view)){redraw();return}
  if(key==='theme'||key==='motion'||key==='weather'||key==='time'||key==='wildlife')return
  if(key==='tailscale'){
    if(!values.tailscale)tailnetMenu=false
    renderTailnet('[data-key=tailscale]')
    return
  }
  if(['gameWidgets','showWidgets'].includes(key)||plugins.some(p=>p.key===key)||['defaultLayout','quality','hudStyle','preview','wifi','bluetooth','previewCharacter'].includes(key)){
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
  if(view==='help'&&(k==='ArrowLeft'||k==='ArrowRight')){commands.guideTopic(k==='ArrowLeft'?-1:1);return true}
  if(k==='/'&&view==='hud'){go('index');content.querySelector('[data-filter]')?.focus();return true}
  if(k==='Escape'&&view==='hud'&&onMoon()&&values.lunar==='rover'){commands.leaveRover();return true}
  return false
}

// Use the editor's physical chord, including the active Super key and app reservations.
// Builder has its own bindings, so the same key can have a different meaning there.
function islandShortcut(event,assigned,run){
  if(event.target.closest?.('input,textarea,select,[contenteditable],dialog'))return false
  if(view==='builder'){
    const actions={
      grid:commands.buildSnap,roofs:commands.builderRoofs,exit:commands.buildDone,rotate:()=>commands.buildAngle(90),
      reverse_rotate:()=>commands.buildAngle(gameplayStock('builder.grid.fine_rotation_degrees')),
      tint:()=>commands.buildFinish((builderState.finish+1)%6),move:()=>commands.builderTool('move'),
      lower:()=>commands.buildLift(-5),raise:()=>commands.buildLift(5),delete:commands.builderRemove,
      select_all:commands.builderSelectAll,find:()=>commands.builderGroup('Find'),
      undo:()=>commands.buildHistory('undo'),redo:()=>commands.buildHistory('redo'),redo_alt:()=>commands.buildHistory('redo'),
      save:()=>{if(builderState.selection)commands.saveSelectedLayout()},
      copy:()=>{if(builderState.selection)commands.copyBuildSelection()}
    }
    const action=Object.keys(actions).find(name=>assigned('build_'+name))
    return action?run(actions[action]):false
  }
  if(!['hud','bag','storage'].includes(view))return false
  if(assigned('import'))return run(()=>{
    if(view!=='storage'){commands.pocketImport();return}
    const target=storageImportTarget()
    if(target)commands.storageImport('',target)
    else toast('Open Pockets to import files.')
  })
  if(assigned('paste_note'))return run(()=>commands.pasteIntoPockets())
  if(view==='bag'&&assigned('bag'))return run(()=>go('hud'))
  if(view!=='hud')return false
  if(onMoon()&&values.lunar==='rover'&&roverShortcut(assigned))return true
  for(let i=0;i<10;i++)if(assigned('slot'+(i+1)))return run(()=>equip(i))
  if(assigned('interact')||assigned('use')){
    const nearby=world.querySelector('.bay-hit:hover,.bay-hit:focus-visible')
    return run(()=>nearby&&(assigned('interact')||held<0)?nearby.click():go('item'))
  }
  if(assigned('inspect')){
    const item=world.querySelector('[data-inspect-item]:is(:hover,:focus-visible)')
    return run(()=>item?commands.item(item.dataset.inspectItem):go('item'))
  }
  if(onMoon()&&values.lunar!=='cabin'&&['orbit_left','orbit_right'].some(assigned)){
    if(values.lunar==='rover')return true
    values.lunar=values.lunar==='far'?'landing':'far'
    redraw()
    return true
  }
  if(assigned('build'))return run(()=>commands.startBuilder())
  if(assigned('place')&&held>=0)return run(()=>commands.placeHeld())
  if(assigned('address'))return run(()=>go('browser'))
  if(assigned('code'))return run(()=>go('editor'))
  const route=['bag','watch','visor','islands','help','search','t3'].find(assigned)
  return route&&routeAvailable(route)?run(()=>go(route)):false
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
    empty.hidden=!!total||(!term&&field.dataset.filter==='pockets')
  }
}
document.addEventListener('input',e=>{
  const el=e.target
  if(el.hasAttribute('data-filter'))filter(el)
  if(el.dataset.filter==='catalog'){
    const match=catalogSamples.find(item=>['nooken plugin install '+item.slug,'nooken://install/'+item.slug,
      'https://plugins.nooken.dev/'+(item.slug==='office'?'office/':item.publisher+'/'+item.slug)].includes(el.value.trim()))
    if(match){el.value='';commands.reviewPlugin(match.slug)}
  }
  if(el.dataset.filter==='devices')deviceQuery=el.value
  if(el.dataset.store)values[el.dataset.store]=el.value
  if(el.hasAttribute('data-unit')){
    const counter=el.closest('.level').querySelector('output')
    if(counter)counter.textContent=el.value+el.dataset.unit
  }
})
document.addEventListener('click',e=>{
  const b=e.target.closest('button')
  if(!b||b.disabled||b.getAttribute('aria-disabled')==='true')return
  const d=b.dataset
  if(d.go){go(d.go,false,e.detail===0);return}
  if(d.demo){showDemo(d.demo);return}
  if(d.pick){popupPick(b,d.pick);return}
  if(d.set){
    const [k,n]=d.set.split(':')
    if(k==='corner'&&view==='hud_shortcuts'){selectHudTab(Number(n));return}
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
