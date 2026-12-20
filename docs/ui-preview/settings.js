group('Settings','settings')
register('settings','Settings','settings',null,'options preferences')
const terms={
  environment:'time day night sunset weather snow wildlife',
  appearance:'light dark theme color motion',
  graphics:'resolution render vsync battery fps ultra cinematic effects',
  audio:'music volume mute directional sound',
  desktop_hud:'window layout dock animation widgets',
  controls:'mouse pointer glove keyboard',
  connectivity:'wifi bluetooth network',
  integrations:'plugins devices agents home',
  agents:'agent model character assignment rules runtime',
  system:'shutdown restart resources power backup',
}
cats.forEach((id,i)=>register(id,categories[i],symbols[i],null,terms[id]))
const settingsRule='<hr class="settings-rule">'
function settingsLink(id,copy,label=name(id),symbol=screens.get(id)?.ico,external=false){
  return `<button class="entry bay-entry settings-link" data-go="${id}">${glyph(symbol)}<span><b>${esc(label)}</b><small>${esc(copy)}</small></span>${icon(external?'launch':'right')}</button>`
}
function settingsLevel(key,label,min=0,max=100,unit='%',step=1,tip='',disabled=false){
  return range(key,label,min,max,unit,step).replace('<input ',`<input ${tip?`data-tooltip="${esc(tip)}" `:''}${disabled?'disabled ':''}`)
}
const soundChannels=[['volume','Master volume'],['effects','Sound effects'],['ambience','Ambience'],['radio','Cove Radio']]
const soundSamples={volume:'click',effects:'click',ambience:'bird0',radio:'success'}
const themeTip='Sets the theme for Puffin Bay and supported apps. System follows the operating system’s appearance.'
for(const [part,image] of Object.entries(gameData.gloveCursor)){
  body.style.setProperty(`--glove-${part}`,`url("${image}") ${part==='arrow'?'5 3':'13 2'}`)
}
document.addEventListener('click',event=>{
  const choice=event.target.closest('[data-key=cursor]')
  if(choice)body.classList.toggle('glove-pointer',choice.dataset.val==='1')
})
let settingsSound
function playSettingsSound(sample,gain){
  if(gain<=0)return
  settingsSound?.pause()
  settingsSound=new Audio(gameData.audioSamples[sample])
  settingsSound.volume=gain
  settingsSound.play().catch(()=>{})
}
function auditionChannel(channel){
  const gain=values.volume*(channel==='volume'?100:values[channel])/10000
  playSettingsSound(soundSamples[channel],gain)
}
const graphicsEffect=(key,label,copy,available)=>available?set(key,label,copy):
  set(key,label,copy,true).replace('aria-checked="true"','aria-checked="false"').replace('>On</button>','>Off</button>')
values.fullscreen=false
const settingsPages={
  environment:()=>block(choices('time','Time of day',['Day','Sunset','Night','Local time'])+hint('Local time follows this computer’s clock.'))+
    groupRow('weather','Weather',['Clear','Rain','Snow'])+
    settingsRule+set('wildlife','Wildlife','Show birds, fish and insects around the island.'),
  appearance:()=>block(title('Color theme')+settingsChoices('theme','Color theme',['Dark','Light','System'],[themeTip,themeTip,themeTip])+
    hint('System follows the operating system’s light or dark appearance. Changes also apply to supported apps.'))+
    settingsRule+set('motion','Reduce motion','Limit animated decorations, launch indicators and flashes.'),
  graphics:()=>hint('60 FPS     16.7 ms/frame     1920 × 1080 px')+
    block(choices('quality','Graphics quality',['Low','Balanced','High','Ultra'])+hint(gameData.graphicsDetails[values.quality]))+
    block(level('render','3D render scale',50)+hint('Lower values reduce GPU load. Apps and the HUD stay sharp.'))+
    fps().replace('<h3>Frame rate limit</h3>','<div><h3>Frame rate limit</h3><p>Choose 30 FPS to save power on the desktop.</p></div>')+
    rows(set('show_fps','Show frame rate','Display a counter on the island.'),set('vsync','VSync','Sync frames with the display to prevent tearing.'),set('fullscreen','Full screen','Shortcut  F11'),set('battery_saver','Battery saver','Limit island FPS while running on battery power.'))+
    block(title('Effects')+rows(graphicsEffect('focus','Distance blur','Soften distant scenery at High or Ultra quality.',values.quality>=2),
      graphicsEffect('cinematic','Cinematic effects','Extra lighting and lens effects require Ultra and Forward+.',values.quality===3))),
  audio:()=>block(title('Volume')+rows(...soundChannels.map(pair=>speaker(...pair)))+
    hint('Release a slider to hear a sample. Speaker buttons mute each channel.')+actions(act('Reset volume levels','resetAudio','reload')))+
    set('directional','Directional sound','Hear nearby sounds from their position on the island.')+
    rows(settingsLink('sound_detail','Adjust footstep levels and try desk keypad sounds.'),settingsLink('tuner','Choose a station or play a song.','Cove Radio','note')),
  desktop_hud:()=>block(title('Desktop')+rows(settingsLink('window_settings','Set how new windows and the dock share space.'),settingsLink('dock_settings','Move the dock and arrange its shortcuts.'),settingsLink('app_shortcuts','Manage shortcuts for Linux programs without a menu entry.')))+
    settingsRule+block(title('Island')+rows(settingsLink('hud_shortcuts','Arrange shortcuts and widgets on the island.'),settingsLink('hud_animation','Preview transitions for the HUD, dock and windows.'))),
  controls:()=>block(title('Mouse pointer')+settingsChoices('cursor','Mouse pointer',['System','Glove'],[],['pointer','glove']))+
    rows(settingsLink('keys','Super + K',name('keys'),'keyboard',true),settingsLink('help','Movement, camera and interaction shortcuts.')),
  connectivity:()=>rows(settingsLink('connections','Find networks and manage connections.','Wi-Fi','wifi'),settingsLink('bluetooth','Pair and manage nearby devices.','Bluetooth','bluetooth'),values.tailscalePlugin?settingsLink('tailscale','View connected devices on your network.','Tailscale','link'):''),
  integrations:()=>rows(settingsLink('plugins','Manage installed plugins and their preferences.'),settingsLink('devices','Connect devices to objects on the island.'),settingsLink('agent_access','Manage permissions for connected agents.')),
  agents:()=>characterRules(),
  system:()=>rows(settingsLink('system_panel','System sound, power, date and accounts.'),settingsLink('backup','Find tools for backup and recovery.'),settingsLink('config','Edit configuration values, colors and shortcuts.'))+
    block(title('Resources')+hint('Engine memory  836 MiB     Video memory  2108 MiB')+hint('218 GiB free on the island save drive'))+
    settingsRule+block(title('End session')+hint('Quitting closes Puffin Bay and may disconnect open apps.')+actions(action('Quit game…','quit','power','danger')))
}
const speaker=(k,label)=>{
  const caption=(!values[k]?'Unmute ':'Mute ')+label
  return `<div class="bay-speaker">${round(`data-act="mute:${k}"`,caption,values[k]?'volume':'mute')}${range(k,label)}</div>`
}
commands.mute=k=>{
  if(values[k]){muted.set(k,values[k]);values[k]=0}
  else{values[k]=muted.get(k)||defaults[k];if(soundSamples[k])auditionChannel(k)}
  redraw()
}
commands.resetAudio=()=>{
  for(const [key] of soundChannels){values[key]=defaults[key];muted.delete(key)}
  redraw()
  toast('Volume levels reset')
}
document.addEventListener('change',e=>{
  if(view==='settings'&&cats[cat]==='audio'&&soundSamples[e.target.id])auditionChannel(e.target.id)
})
document.addEventListener('input',e=>{
  const id=e.target.id
  if(view==='sound_detail'&&['effects','typing'].includes(id)){
    content.querySelector('.typing-hint').textContent=typingHint()
  }
  if(view!=='settings'||cats[cat]!=='audio'||!soundSamples[id])return
  const mute=content.querySelector(`[data-act="mute:${id}"]`),label=soundChannels.find(([key])=>key===id)[1]
  const audible=Number(e.target.value)>0
  mute.setAttribute('aria-label',(audible?'Mute ':'Unmute ')+label)
  mute.innerHTML=glyph(audible?'volume':'mute')
})
const typingSwitches=[['Off','Silent'],['Felt','Soft'],['Maple','Warm'],['Porcelain','Crisp'],['Ink','Typewriter']]
const typingHint=()=>!values.typingSound?'Choose a switch to hear it and use it for this corner’s desk keys.':
  !values.effects||!values.typing?'Raise Sound effects and Desk keys to hear this corner’s keys.':'Press a desk key to hear the selected switch.'
values.typingSound=0
register('sound_detail','Footsteps & desk keys','keyboard',()=>hint('Both levels follow the Sound effects slider.')+
  card('',`<div class="typing-heading">${glyph('volume')}<h3>Desk keypad sounds</h3>${hint('Seaside Studio')}</div>`,
    `<div class="typing-switches" role="group" aria-label="Desk keypad sounds">${typingSwitches.map(([label,feel],i)=>
      `<button class="choice typing-switch" data-act="auditionKey:${i}" data-finish="${label.toLowerCase()}" data-tooltip="${label} · ${feel}" aria-pressed="${i===values.typingSound}"><span aria-hidden="true">${i?label[0]:'–'}</span><b>${label}</b><small>${feel}</small>${i===values.typingSound?mark:''}</button>`).join('')}</div>`, `<p class="typing-hint">${typingHint()}</p>`)+
  card('',range('effects','Sound effects'),range('footsteps','Footsteps'),range('typing','Desk keys'))+
  block(title('Check your levels')+actions(...[['Grass','grass'],['Boards','wood'],['Snow','snow']].map(([label,surface])=>act(label,'auditionStep:'+surface)),act('Done','back','check','primary'))))
commands.auditionKey=index=>{
  values.typingSound=Number(index)
  if(values.typingSound)playSettingsSound(typingSwitches[index][0].toLowerCase(),values.volume*values.effects*values.typing/1000000)
  redraw()
}
commands.auditionStep=surface=>playSettingsSound(surface,values.volume*values.effects*values.footsteps/1000000)
register('keys','Keyboard shortcuts','keyboard',()=>keyboardShortcutsPage(),'bindings keys shortcuts')
register('config','Stock settings','sliders',()=>stockPage(),'defaults toml metrics palette')
register('help','Island controls','help',()=>{
  const index=values.guidePage||0
  const current=gameData.chapters[index]
  const chapter=current.name==='Work'&&!routeAvailable('projects')?
    {...current,title:'Open the desktop',tip:'Use the same desktop from the island or from a computer.',action:['All apps','app_library'],
      keys:[['F8','Open apps and screens.'],['Ctrl + Alt + K','Find windows, files and island tools.']]}:current
  const next=round('data-act="guideTopic:1" title="Next topic"','Next topic','right')
  const previous=round('data-act="guideTopic:-1" title="Previous topic"','Previous topic','left')
  return `<div class="guide-topics">${pick('guidePage','Field guide',gameData.chapters.map(x=>x.name))}${previous}${next}</div>`+
    card(chapter.title,hint(chapter.tip),keyList(chapter.keys||[]))+
    actions(...[chapter.action,chapter.also,chapter.extra].filter(Boolean).map(([title,id],i)=>to(id,title,'',i?'':'primary')))
})
commands.guideTopic=step=>{
  const count=gameData.chapters.length
  values.guidePage=((values.guidePage||0)+Number(step)+count)%count
  redraw()
}
group('Desktop','desktop')
const layouts=['Dwindle','Tiled','Floating','Niri']
const dockVisibility=['Reserve space','Overlay','Auto-hide']
const dockTips=['Keep the dock visible and make room for it.','Keep the dock visible above app windows.','Move to the dock’s screen edge to show it over your windows.']
function settingsChoices(key,label,options,tips=[],symbols=[]){
  return `<div class="choices choices-text settings-choices" style="--n:${options.length}" role="group" aria-label="${esc(label)}">${options.map((option,i)=>{
    const selected=values[key]===i
    const art=symbols[i]==='glove'?`<img class="sym" alt="" src="${gameData.gloveCursor.arrow}">`:symbols[i]?glyph(symbols[i]):''
    return `<button class="choice" data-key="${key}" data-val="${i}" aria-pressed="${selected}" ${tips[i]?`data-tooltip="${esc(tips[i])}"`:''}>${art}<span class="choice-label">${esc(option)}</span>${selected?mark:''}</button>`
  }).join('')}</div>`
}
const dockPosition=()=>[
  ['dockposition','Dock position',['Top','Bottom'],[]],['dockvisibility','Visibility',dockVisibility,dockTips],
].map(([key,label,options,tips])=>block(title(label)+settingsChoices(key,label,options,tips),'dock-choice-row')).join('')
register('window_settings','Window layout','tiled',()=>{
  const key=deskLayoutKey(),target=values[key]||0,options=['Use default',...layouts]
  bank[key]=['Desk layout',options]
  return block(title('Default layout')+settingsChoices('defaultLayout','Default layout',layouts,
    layouts.map(name=>gameData.layoutChoices[name.toLowerCase()][1]),layouts.map(name=>name.toLowerCase()))+
    hint(gameData.layoutChoices[layouts[values.defaultLayout].toLowerCase()][1]))+
    card('',`<div class="row current-desk">${glyph('laptop')}<div><h3>${esc(desktopTitle())}</h3>${hint((target?'Desk layout':'Follows default')+'   ·   '+layouts[deskLayout()])}</div>
      <button class="field" data-pick="${key}" aria-label="Desk layout, ${options[target]}" aria-controls="option-list" aria-expanded="false" aria-haspopup="listbox">${options[target]}${icon('down')}</button>
      ${target?round('data-act="deskLayoutDefault" title="Use default"','Use default','reload'):''}</div>`)+dockPosition()+
    to('window_style','Window appearance','window_restore')+to('dock_settings','Customize dock','sliders')+
    `<div class="settings-footer">${hint('Use Layout in the dock to change this desk only.')}${act('Done','back','check','primary')}</div>`
})
commands.deskLayoutDefault=()=>{values[deskLayoutKey()]=0;redraw()}
register('window_style','Window appearance','window_restore',()=>stockPage())
const dockRoutes={workspace:'projects',windows:'windows',new:'launcher',audio:'sound_sources',system:'system_panel',
  pip:'pip_activity',watch:'stats',focus:'focus_mode',layout:'window_settings',island:'hud',divider:'divider'}
const dockIds=gameData.dock.items.flatMap(id=>dockRoutes[id]||id.startsWith('app:')&&id.slice(4)||[])
// This sample desktop has a printer and a watch paired. The network pendant can be added in Edit HUD.
const widgetIds={printer:'printer_camera',watch:'watch',clock:'environment',tailscale:'tailscale'}
const sampleWidgets=gameData.widgetDefaults.order.filter(id=>id!=='tailscale'&&!gameData.widgetDefaults.hidden.includes(id)).map(id=>widgetIds[id])
const originalLists={top:gameData.shortcuts.top,bottom:gameData.shortcuts.bottom_wayland,widgets:sampleWidgets,dock:[...dockIds]}
const lists=Object.fromEntries(Object.entries(originalLists).map(([k,ids])=>[k,[...ids]]))
const widgetLabels={printer_camera:'Printer',watch:'System monitor',environment:'Clock & weather',tailscale:'Tailscale',divider:'Divider'}
const shortcutIds=['phone','bag','build','projects','camera','tuner','help','islands','album','search','visor','launcher','settings','app_library','devices','connections','tailscale','codex','t3','home_assistant','watch','printer_camera','system_panel','browser','drawer','editor','board','style','desktop']
const dockNames={projects:'Computers & workspaces',windows:'Other open windows',launcher:'Launcher',sound_sources:'Sound sources',system_panel:'System',pip_activity:'Pip activity',stats:'CPU, RAM & free space',focus_mode:'Exit Focus mode',window_settings:'Layout',hud:'Return to island',divider:'Divider'}
const dockItemTips={windows:'Open windows from apps without their own dock position.',sound_sources:'Appears when an app has a sound source.',pip_activity:'Appears during Pip activity or when replies are waiting.',stats:'Appears while wearing the Puffin Watch.',focus_mode:'Appears in Focus mode.'}
const shortcutName=id=>widgetLabels[id]||({connections:'Wi-Fi & Bluetooth',system_panel:'System tray',projects:'Work corners'})[id]||name(id)
const dockName=id=>id==='projects'&&!routeAvailable(id)?'Workspaces':dockNames[id]||shortcutName(id)
const shortcutIcon=id=>id==='divider'?'divider':screens.get(id)?.ico||'grid'
const directions=['Horizontal','Vertical','Both']
const storedDirection=key=>directions.findIndex(value=>value.toLowerCase()===gameData.shortcuts[key+'_direction'])
Object.assign(values,{dockposition:Number(gameData.dock.position==='bottom'),dockvisibility:['reserved','overlay','auto_hide'].indexOf(gameData.dock.visibility),corner:0,
  iconSize:gameData.shortcuts.icon_size_percent,customCircles:gameData.shortcuts.custom_icon_circles,topDirection:storedDirection('top'),bottomDirection:storedDirection('bottom')})
const editorAction=(action,label,symbol,disabled=false)=>round(`data-act="${action}" data-tooltip="${esc(label)}" ${disabled?'disabled':''}`,label,symbol)
const moveListItem=(list,from,to)=>list.splice(to,0,...list.splice(from,1))
const originalHiddenDockApps=gameData.dock.items.filter(id=>id.startsWith('hide:')).map(id=>id.slice(5))
let dockDrag, hiddenDockApps=new Set(originalHiddenDockApps)
const dockApps=()=>['browser','t3'].filter(available)
function dockItem(id,index,shown){
  const label=dockName(id),data=shown?`data-dock-item="${index}"`:`data-dock-hidden="${id}"`
  return `<div class="short-row editor-item" ${data} draggable="true" data-tooltip="${esc(dockItemTips[id]||label)}">${glyph(dockSymbols[id]||shortcutIcon(id))}<b>${esc(label)}</b>
    ${shown?editorAction(`moveDock:${index}:-1`,'Move '+label+' earlier','up',index===0)+
      editorAction(`moveDock:${index}:1`,'Move '+label+' later','down',index===lists.dock.length-1)+editorAction(`hideDock:${index}`,'Hide '+label,'minus'):
      editorAction(`showDock:${id}`,'Show '+label,'plus')}</div>`
}
register('dock_settings','Customize dock','sliders',()=>{
  const hidden=[...Object.keys(dockNames).filter(id=>id!=='divider'),...dockApps()].filter(id=>!lists.dock.includes(id)&&
    (!dockApps().includes(id)||hiddenDockApps.has(id)||!lists.dock.includes('windows')))
  const modified=JSON.stringify(lists.dock)!==JSON.stringify(originalLists.dock)||
    hiddenDockApps.size!==originalHiddenDockApps.length||originalHiddenDockApps.some(id=>!hiddenDockApps.has(id))
  return dockPosition()+`<div class="dock-editor-preview" aria-label="Dock preview">${lists.dock.map(id=>`<span title="${esc(dockName(id))}">${glyph(dockSymbols[id]||shortcutIcon(id))}</span>`).join('')}</div>`+
    `<div class="editor-lanes">${card('',sub('On the dock','','<small>Left to right</small>'),
      `<div class="editor-lane" data-dock-lane="shown">${lists.dock.map((id,i)=>dockItem(id,i,true)).join('')||hint('Drop items here')}</div>`)}
      ${card('',sub('Hidden','',button('Divider','data-act="showDock:divider" draggable="true" data-dock-hidden="divider" data-tooltip="Drag to place a divider, or click to add one at the end."','plus')),
      `<div class="editor-lane" data-dock-lane="hidden">${hidden.map(id=>dockItem(id,0,false)).join('')||hint('Drop items here')}</div>`)}</div>`+
    `<div class="settings-footer">${button('Reset items',`data-act="restoreDock" ${modified?'':'disabled'}`,'undo')}${hint('Drag to show, hide or reorder.')}${act('Done','back','check','primary')}</div>`
})
commands.moveDock=(index,step)=>{
  const next=Number(index)+Number(step)
  moveListItem(lists.dock,Number(index),next)
  render(false,`[data-dock-item="${next}"] [data-act$=":${step}"]:enabled,[data-act="hideDock:${next}"]`)
}
commands.hideDock=index=>{
  const [id]=lists.dock.splice(Number(index),1)
  if(dockApps().includes(id))hiddenDockApps.add(id)
  render(false,`[data-act="showDock:${id}"]`)
}
commands.showDock=id=>{
  hiddenDockApps.delete(id)
  lists.dock.push(id)
  render(false,`[data-act="hideDock:${lists.dock.length-1}"]`)
}
commands.restoreDock=()=>{
  lists.dock=[...originalLists.dock]
  hiddenDockApps=new Set(originalHiddenDockApps)
  redraw()
}
content.addEventListener('dragstart',event=>{
  const item=event.target.closest('[data-dock-item],[data-dock-hidden]')
  if(!item)return
  dockDrag={index:item.dataset.dockItem,id:item.dataset.dockHidden}
  event.dataTransfer.effectAllowed='move'
  event.dataTransfer.setData('text/plain',dockDrag.id||lists.dock[dockDrag.index])
})
function dockDrop(event){
  if(!dockDrag)return
  const lane=event.target.closest('[data-dock-lane]')
  if(!lane)return
  event.preventDefault()
  if(event.type==='dragover')return
  const {index,id}=dockDrag
  dockDrag=undefined
  if(lane.dataset.dockLane==='hidden'){
    if(index!==undefined)commands.hideDock(index)
    return
  }
  const item=event.target.closest('[data-dock-item]')
  const rect=item?.getBoundingClientRect()
  let at=item?Number(item.dataset.dockItem)+Number(event.clientY>rect.top+rect.height/2):lists.dock.length
  if(index!==undefined&&Number(index)<at)at--
  const [entry]=index===undefined?[id]:lists.dock.splice(Number(index),1)
  hiddenDockApps.delete(entry)
  lists.dock.splice(at,0,entry)
  redraw()
}
content.addEventListener('dragover',dockDrop)
content.addEventListener('drop',dockDrop)
content.addEventListener('dragend',()=>{dockDrag=undefined})
const hudCorners=['top','bottom','widgets'],hudCornerTitles=['Top right','Bottom right','Widgets']
const hudCapacity={top:16,bottom:24},hudCatalogSize=9
const hudDeviceIds=['devices','connections','tailscale','home_assistant','watch','printer_camera','visor']
let hudQuery='',hudPage=0,hudEditorFocus=''
let hudWidgetOrder=gameData.widgetDefaults.order.map(id=>widgetIds[id])
function hudCatalog(corner){
  const term=hudQuery.trim().toLowerCase(),pins=lists[corner],other=lists[corner==='top'?'bottom':'top']
  const options=shortcutIds.filter(id=>available(id)&&!pins.includes(id)&&
    (term?(id+' '+shortcutName(id)).toLowerCase().includes(term):hudDeviceIds.includes(id)===(corner==='top')))
  const pages=Math.ceil(options.length/hudCatalogSize)
  hudPage=Math.max(0,Math.min(hudPage,pages-1))
  const caption=pages>1?editorAction('turnHud:-1','Previous page','left',hudPage===0)+`<small>${hudPage+1} / ${pages}</small>`+
    editorAction('turnHud:1','Next page','right',hudPage+1===pages):''
  const tiles=options.slice(hudPage*hudCatalogSize,(hudPage+1)*hudCatalogSize).map(id=>{
    const label=shortcutName(id),moving=other.includes(id),disabled=pins.length>=hudCapacity[corner]
    const tip=disabled?'Remove a shortcut to make room.':`${moving?'Move':'Add'} ${label} to ${hudCornerTitles[values.corner].toLowerCase()}`
    return `<button class="choice" data-act="addHud:${corner}:${id}" data-tooltip="${esc(tip)}" aria-label="${esc(tip)}" ${disabled?'disabled':''}>${badge(shortcutIcon(id))}<span>${esc(label)}</span>${glyph(moving?corner==='top'?'up':'down':'plus')}</button>`
  }).join('')
  return `<div class="hud-catalog-items">${caption?`<div class="hud-pager">${caption}</div>`:''}${tiles?`<div class="bay-tiles">${tiles}</div>`:hint('No matches')}</div>`
}
function hudPins(corner){
  const pins=lists[corner]
  const items=pins.map((id,index)=>{
    if(!available(id))return ''
    const label=shortcutName(id)
    return `<div class="short-row editor-item" ${id===hudEditorFocus?`data-hud-selected="${esc(id)}"`:''}>${badge(shortcutIcon(id))}<b title="${esc(label)}">${esc(label)}</b>
      ${editorAction(`moveHud:${corner}:${index}:-1`,'Move '+label+' earlier','up',index===0)}
      ${editorAction(`moveHud:${corner}:${index}:1`,'Move '+label+' later','down',index+1===pins.length)}
      ${editorAction(`removeHud:${corner}:${index}`,'Remove '+label,'close')}</div>`
  }).join('')
  return card('',`<div class="hud-pin-list">${items||sub('This corner is empty','Add a shortcut or leave it clear.')}</div>`,
    sub(`${pins.length} of ${hudCapacity[corner]} shortcuts`,'',button('Clear',
      `data-act="clearHud:${corner}" ${pins.length||corner==='top'&&values.show_fps?'':'disabled'}`,'minus')))
}
function hudWidgets(){
  const shown=lists.widgets,ids=hudWidgetOrder.filter(available)
  const managed=appliedStock('profile.override_saved_preferences')
  return card('',set('showWidgets','Show widgets','',managed),set('gameWidgets','Use game theme','',managed),
    `<div class="row settings-widget-width hud-compact-level">${range('widgetWidth','Width',widgetMin,widgetMax,' px',1,managed)}${editorAction('widgetDefault','Reset width','undo',managed)}</div>`)+
    hint(managed?'Managed in the game configuration.':'Drag the right edge of the column to resize. Drag a widget or press Alt + Up or Down to reorder it.')+
    card('',...ids.map((id,index)=>{
      const label=shortcutName(id),visible=shown.includes(id)
      return `<div class="short-row editor-item"><b>${esc(label)}</b>
        ${editorAction(`moveWidget:${id}:-1`,'Move '+label+' up','up',index===0||managed)}
        ${editorAction(`moveWidget:${id}:1`,'Move '+label+' down','down',index+1===ids.length||managed)}
        <button class="switch" data-act="showWidget:${id}" role="switch" aria-checked="${visible}" aria-label="Show ${esc(label)}" ${managed?'disabled':''}>${visible?'On':'Off'}</button></div>`
    }))+hint('Wear a device or pair a printer to see its widget on the island.')
}
register('hud_shortcuts','Edit HUD','grid',()=>{
  const corner=hudCorners[values.corner]
  const controls=corner==='widgets'?`<div class="hud-widget-options">${hudWidgets()}</div>`:
    card('',`<div class="row hud-icons hud-compact-level">${range('iconSize','Icon size',60,160,'%',5)}
      <div class="hud-circles" ${tooltipAttr('Give user-supplied app artwork a circular button background.')}>${set('customCircles','Icon circles')}</div></div>`)+
    `<div class="hud-directions">${title('Direction')}${settingsChoices(corner+'Direction','Direction',directions)}</div>
      <div class="editor-lanes">${hudPins(corner)}${card('Add shortcut',search('Search shortcuts and apps','hud',hudQuery),hudCatalog(corner))}</div>
      <div class="settings-footer">${act('Defaults','restoreHud','undo')}${act('Remove all','clearHud:all','trash')}${set('show_fps','Show FPS')}</div>`
  return `<div class="hud-edit-page">${miniChoices('corner',hudCornerTitles)}${controls}
    <div class="settings-footer">${to('hud_animation','HUD animation','play')}${to('hud','Done','check','primary')}</div></div>`
},'widgets shortcuts corner')
document.addEventListener('input',event=>{
  if(event.target.dataset.filter!=='hud')return
  hudQuery=event.target.value;hudPage=0
  content.querySelector('.hud-catalog-items').outerHTML=hudCatalog(hudCorners[values.corner])
})
document.addEventListener('click',event=>{
  if(event.target.closest('[data-set^="corner:"]')&&view==='hud_shortcuts'){hudQuery='';hudPage=0;hudEditorFocus=''}
},true)
commands.turnHud=step=>{hudPage+=Number(step);redraw()}
commands.moveHud=(corner,index,step)=>{
  const target=Number(index)+Number(step)
  moveListItem(lists[corner],Number(index),target)
  render(false,`[data-act="moveHud:${corner}:${target}:${step}"]:enabled,[data-act="removeHud:${corner}:${target}"]`)
}
commands.removeHud=(corner,index)=>{lists[corner].splice(Number(index),1);redraw()}
commands.addHud=(corner,id)=>{
  const other=corner==='top'?'bottom':'top'
  lists[other]=lists[other].filter(pin=>pin!==id)
  lists[corner].push(id)
  hudQuery='';hudPage=0
  render(false,`[data-act="removeHud:${corner}:${lists[corner].length-1}"]`)
}
commands.clearHud=corner=>{
  if(corner!=='bottom'){lists.top=[];values.show_fps=false}
  if(corner!=='top')lists.bottom=[]
  redraw()
}
commands.restoreHud=()=>{
  for(const corner of ['top','bottom'])lists[corner]=[...originalLists[corner]]
  Object.assign(values,{corner:0,iconSize:gameData.shortcuts.icon_size_percent,customCircles:gameData.shortcuts.custom_icon_circles,
    topDirection:storedDirection('top'),bottomDirection:storedDirection('bottom'),show_fps:false})
  hudQuery='';hudPage=0;redraw()
}
function syncHudWidgets(){lists.widgets=hudWidgetOrder.filter(id=>lists.widgets.includes(id))}
commands.moveWidget=(id,step)=>{
  const availableOrder=hudWidgetOrder.filter(available),neighbor=availableOrder[availableOrder.indexOf(id)+Number(step)]
  moveListItem(hudWidgetOrder,hudWidgetOrder.indexOf(id),hudWidgetOrder.indexOf(neighbor))
  syncHudWidgets();render(false,`[data-act="moveWidget:${id}:${step}"]:enabled,[data-act="showWidget:${id}"]`)
}
commands.showWidget=id=>{
  if(lists.widgets.includes(id))lists.widgets=lists.widgets.filter(item=>item!==id)
  else lists.widgets.push(id)
  syncHudWidgets();render(false,`[data-act="showWidget:${id}"]`)
}
const hudStyles=['Slide','Center first','Edges first','Fade','Instant']
const staggeredHud=()=>[1,2].includes(values.hudStyle)
const hudSample=(ids,side)=>`<div class="hud-sample-row" data-side="${side}">${ids.filter(available).map(id=>`<i>${badge(shortcutIcon(id))}</i>`).join('')}</div>`
register('hud_animation','HUD animation','play',()=>{
  const instant=values.hudStyle===4
  return `<div class="hud-motion-sample" role="img" aria-label="HUD entrance and exit animation">${hudSample(['phone','projects'],'left')}${hudSample(lists.top.slice(0,3),'right')}${hudSample(lists.bottom.slice(0,5),'bottom')}</div>`+
    block(title('Transition')+settingsChoices('hudStyle','Transition',hudStyles,['','Stagger icons from the middle of the screen outward.','Stagger icons from the edges toward the middle.']))+
    card('',settingsLevel('exitMs','Exit time',60,600,' ms',10,'How long each icon takes to leave.',instant),
      settingsLevel('returnMs','Return time',60,600,' ms',10,'How long the HUD and dock take to return or a game window takes to open.',instant),
      settingsLevel('staggerMs','Stagger spread',0,300,' ms',10,'Delay between the first and last icons.',!staggeredHud()),
      hint(instant?'Instant transitions skip the timing controls.':!staggeredHud()?'Choose Center first or Edges first to adjust the stagger.':''))+
    actions(act('Preview','demoMotion','play','primary'),act('Restore defaults','restoreMotion','undo'),act('Done','back','check'))+
    to('hud_shortcuts','Edit HUD shortcuts','grid')
})
commands.demoMotion=()=>{
  const sample=content.querySelector('.hud-motion-sample'),items=[...sample.querySelectorAll('i')]
  if(!items.length)return
  sample.scrollIntoView({block:'nearest'})
  const bounds=sample.getBoundingClientRect(),center=(bounds.left+bounds.right)/2
  const distances=items.map(item=>{const box=item.getBoundingClientRect();return Math.abs((box.left+box.right)/2-center)})
  const near=Math.min(...distances),far=Math.max(...distances),instant=values.hudStyle===4
  const wait=280,scale=appliedStock('ui.motion.duration_scale')
  const exit=instant?0:values.exitMs*scale,enter=instant?0:values.returnMs*scale,spread=staggeredHud()?values.staggerMs*scale:0
  const duration=exit+enter+2*spread+wait
  items.forEach((item,i)=>{
    for(const animation of item.getAnimations())animation.cancel()
    const distance=far===near ? .5 : (distances[i]-near)/(far-near)
    const delay=spread*(values.hudStyle===2?1-distance:distance)
    const transform=values.hudStyle>=3?'none':`translateY(${item.parentElement.dataset.side==='bottom'?110:-110}%)`
    const resting={opacity:1,transform:'none'},leaving={opacity:0,transform}
    item.animate([
      {...resting,offset:0}, {...resting,offset:delay/duration,easing:token('quart')},
      {...leaving,offset:(delay+exit)/duration},
      {...leaving,offset:(exit+2*spread+wait-delay)/duration,easing:token('expo')}, {...resting,offset:(duration-delay)/duration},
      {...resting,offset:1},
    ],{duration})
  })
}
commands.restoreMotion=()=>{
  const {style,exit_ms,return_ms,stagger_ms}=gameData.animation
  Object.assign(values,{exitMs:exit_ms,returnMs:return_ms,staggerMs:stagger_ms,hudStyle:['slide','center','edges','fade','instant'].indexOf(style)})
  redraw()
}
group('Connections','wifi')
const nativeExamples={bluetooth:'devices',tray:'apps',power:'battery',sound:'devices',accounts:'users'}
let connectionPrompt=null,computerPrompt=null
const connectionTitles={wifi:'Wi-Fi',bluetooth:'Bluetooth'}
const sampleNetworks={
  wifi:[{name:'Puffin Bay',saved:true,connected:true,secure:true,signal:91},{name:'Harbor landing',secure:true,signal:82},{name:'Lighthouse',signal:58},{name:'Studio guest',saved:true,secure:true}],
  bluetooth:[{name:'Cove headphones',paired:true,connected:true,id:'41:10:20:30:40:01'},{name:'Kitt’s keyboard',paired:true,id:'41:10:20:30:40:02'},{name:'Pebble speaker',id:'41:10:20:30:40:03'},{name:'Bay controller',id:'41:10:20:30:40:04'}],
}
const nativeCard=(classes,...items)=>`<section class="bay-card native-card ${classes}">${items.join('')}</section>`
const nativeBody=(subtitle,tabs,...parts)=>`<div class="native-settings">${hint(subtitle)}${tabs}${parts.join('')}</div>`
const nativeTabsMarkup=(label,...buttons)=>`<div class="native-tabs" role="group" aria-label="${label}">${buttons.join('')}</div>`
const nativeSymbol=(symbol,style='')=>`<span class="native-symbol ${style}" aria-hidden="true">${glyph(symbol)}</span>`
const nativeLabel=(label,detail='',symbol='',tail='',style='')=>`<div class="native-label ${style}">${symbol}<div><strong>${esc(label)}</strong>${hint(detail)}</div>${tail}</div>`
const nativeEmpty=(symbol,title,detail,tail='')=>`<div class="native-message">${nativeSymbol(symbol,'feature')}<h2>${esc(title)}</h2>${hint(detail)}${tail}</div>`
const nativeActions=(...items)=>`<div class="native-actions">${items.join('')}</div>`
function cancelNativeSettings(){
  if(!connectionPrompt&&!computerPrompt)return false
  const origin=connectionPrompt?.origin||computerPrompt?.origin
  connectionPrompt=computerPrompt=null
  render(false,origin?`[data-act="${origin}"]`:'')
  return true
}
commands.cancelNativeSettings=cancelNativeSettings
commands.nativeExample=(part,example)=>{
  if(!Object.hasOwn(nativeExamples,part))return
  nativeExamples[part]=example
  connectionPrompt=computerPrompt=null
  if(part==='bluetooth'){values.bluetooth=true;go('bluetooth');return}
  if(part==='power'&&example==='ac')Object.assign(values,{power:0,brightness:100})
  if(part==='sound'&&example==='single')Object.assign(values,{output:0,input:0,systemVolume:50,micVolume:100})
  values.systemTab={tray:0,sound:1,power:2,accounts:4}[part]
  go('system_panel')
}
const connectedItem=(item,kind,index)=>{
  const wifi=kind==='wifi',known=wifi?item.saved:item.paired
  const action=item.connected?'Disconnect':wifi||item.paired?'Connect':'Pair'
  const info=wifi?[item.saved?'Saved':'',item.secure?'WPA2':'Open',item.signal?`${item.signal}% signal`:''].filter(Boolean).join(' · '):item.id
  const connect=wifi&&!item.signal&&!item.connected?'':act(action,`confirmConnection:${kind}:${action.toLowerCase()}:${index}`,'',item.connected?'':'primary')
  const forget=known?editorAction(`confirmConnection:${kind}:forget:${index}`,'Forget '+item.name,'trash'):''
  return nativeLabel(item.name,info,glyph(item.connected?'check':kind),nativeActions(connect,forget),item.connected?'native-row current':'native-row')
}
function connectionsPage(kind){
  const title=connectionTitles[kind],wifi=kind==='wifi',powered=values[kind]
  const items=!wifi&&nativeExamples.bluetooth==='empty'?[]:sampleNetworks[kind]
  const sections=['Connected',wifi?'Available networks':'Paired',wifi?'Saved · out of range':'Nearby']
  const tabs=nativeTabsMarkup('Connections',...Object.entries(connectionTitles).map(([key,label])=>button(label,
    `data-act="connectionTab:${key}" aria-pressed="${kind===key}"`,key,kind===key?'primary':'')))
  const page=(...body)=>nativeBody('Wi-Fi and Bluetooth on this computer',tabs,nativeCard('native-radio',...body))
  if(!powered)return page(nativeEmpty(kind,title+' is off',wifi?'Turn on Wi-Fi to join a network.':'Turn on Bluetooth to connect accessories.',
    act('Turn on '+title,'powerConnection:'+kind,'power','primary')))
  if(connectionPrompt)return page(connectionConfirmation(kind))
  const entries=sections.map((section,group)=>{
    const sectionItems=items.map((item,index)=>{
      const slot=item.connected?0:(wifi?item.signal:item.paired)?1:2
      return group===slot?connectedItem(item,kind,index):''
    }).filter(Boolean)
    return sectionItems.length?`<section><h3>${esc(section)}</h3>${rows(...sectionItems)}</section>`:''
  }).join('')
  return page(nativeLabel(title+' is on',wifi?'Networks in range and saved connections':'Paired and nearby devices',nativeSymbol(kind),
    nativeActions(act('Turn off',`confirmConnection:${kind}:power`,'power'),act('Scan',`scanConnection:${kind}`,'reload','tint'))),
    items.length?`<div class="native-list">${entries}</div>`:
      nativeEmpty(kind,wifi?'No networks found':'No devices found',wifi?'Try scanning again closer to your router.':'Put your accessory in pairing mode, then scan.'))
}
register('connections','Connections','wifi',()=>connectionsPage('wifi'))
register('bluetooth','Connections','bluetooth',()=>connectionsPage('bluetooth'))
commands.connectionTab=kind=>{
  connectionPrompt=null
  go(kind==='wifi'?'connections':'bluetooth',true)
  content.querySelector(`[data-act="connectionTab:${kind}"]`).focus({preventScroll:true})
}
commands.powerConnection=kind=>{values[kind]=true;redraw()}
commands.scanConnection=kind=>toast(`Scanned ${connectionTitles[kind]}`)
function settingsConfirmation(title,copy,action,label,danger=false,extra='',disabled=false){
  const submit=button(label,`data-act="${action}" ${disabled?'disabled':''}`,'',danger?'danger':'primary')
  openDialog(esc(title),hint(copy)+extra+actions(actionCancel(),submit),extra?'input':'.actions .cancel','confirmation')
}
const actionCancel=()=>action('Cancel','cancel','','cancel')
function connectionConfirmation(kind){
  const {mode,index}=connectionPrompt
  const wifi=kind==='wifi',item=sampleNetworks[kind][index],label=connectionTitles[kind]
  const key=wifi&&mode==='connect'&&item.secure&&!item.saved
  const detail={power:`Turning off ${label} disconnects all active connections.`,
    disconnect:wifi?'Disconnect this computer from the network?':'Disconnect this accessory? It will stay paired.',
    forget:wifi?'Remove this saved network and its password from this computer?':'Remove the pairing? You’ll need to pair again to reconnect.',
    pair:`Check that ${item?.id} belongs to your accessory before pairing.`,
    connect:!wifi?'Connect to this paired accessory?':key?'Enter the Wi-Fi password. Your system manages saved passwords.':
      item?.saved?'Join this network using your saved settings?':'Join this network without a password?'}
  const extra=key?`<div class="row native-password"><input class="sink-text" id="preview-network-password" type="password" aria-label="Wi-Fi password" placeholder="Wi-Fi password" autocomplete="off">${editorAction('revealNetworkPassword','Show or hide password','eye')}</div>`:''
  const title=item?.name||label
  const call=mode==='power'?'Turn off':mode[0].toUpperCase()+mode.slice(1)
  return nativeEmpty(key?'lock':kind,title,detail[mode],extra+nativeActions(act('Cancel','cancelNativeSettings'),button(call,
    `data-act="applyConnection:${kind}:${mode}:${index||''}" ${key?'disabled':''}`,'',['power','disconnect','forget'].includes(mode)?'danger':'primary')))
}
commands.confirmConnection=(kind,mode,index)=>{
  connectionPrompt={mode,index,origin:`confirmConnection:${kind}:${mode}${index===undefined?'':':'+index}`}
  const item=sampleNetworks[kind][index]
  render(false,kind==='wifi'&&mode==='connect'&&item.secure&&!item.saved?'#preview-network-password':'[data-act=cancelNativeSettings]')
}
content.addEventListener('input',event=>{
  if(event.target.id==='preview-network-password')content.querySelector('[data-act^="applyConnection:"]').disabled=!event.target.value
})
content.addEventListener('keydown',event=>{
  if(event.target.id!=='preview-network-password'||event.key!=='Enter')return
  const submit=content.querySelector('[data-act^="applyConnection:"]:enabled')
  if(submit){event.preventDefault();submit.click()}
})
commands.revealNetworkPassword=()=>{
  const field=$('#preview-network-password')
  field.type=field.type==='password'?'text':'password'
  field.focus()
}
commands.applyConnection=(kind,mode,index)=>{
  const items=sampleNetworks[kind],item=items[index]
  if(mode==='power'){
    values[kind]=false
    for(const entry of items)entry.connected=false
  }else if(mode==='disconnect')item.connected=false
  else if(mode==='forget')Object.assign(item,{saved:false,paired:false,connected:false})
  else{
    if(kind==='wifi')for(const entry of items)entry.connected=false
    Object.assign(item,{connected:true,saved:kind==='wifi',paired:kind==='bluetooth'})
  }
  connectionPrompt=null
  redraw()
}
// The plugin owns its preferences. Devices embeds the same controls beside the directory.
const samplePlugin={id:'hello_settings',key:'helloPlugin',label:'Island add-on',ico:'group',
  summary:'Say hello from the phone and preview an island note.',
  access:'Show game notifications, Show a status line on the island HUD, Read the first 8 KiB of an island file when you open its preview',
  options:()=>actions(to('plugin_content','Plugin content','folder'))}
let samplePluginInstalled=true, removingSamplePlugin=false
values.helloPlugin=true
const plugins=[
  {id:'watch_settings',key:'watchPlugin',label:'Puffin Watch',ico:'watch',device:'watch',
    summary:'Wear a watch that shows your CPU, memory, and free disk space.',reading:'CPU, memory and free space',
    access:'Read aggregate CPU, memory, and free disk space, Show a status line on the island HUD',
    options:()=>card('Watch',set('watch','Wear watch','Show your computer’s activity on your wrist and HUD.'),pick('watch_band','Strap',watchStraps))+
      watchMetricSettings()+actions(to('watch','Open Puffin Watch','eye'))},
  {id:'visor_settings',key:'visorPlugin',label:'VR Headset',ico:'visor',device:'visor',
    summary:'Wear the headset to see, use, and arrange live app screens on the island.',reading:'Ready for Work Focus',
    options:()=>card('Headset',set('visor','Wear headset','Equip the headset when you enter the island.'))},
  {id:'printer_settings',key:'printerPlugin',label:'Snapmaker U1',ico:'snapmaker_u1',device:'printer_camera',
    pages:['device_detail','device_preview','printer_camera','model','toolpath'],
    summary:'See live print status in the HUD, inspect mesh files, and preview G-code toolpaths.',reading:'Pair a printer',
    access:'Read print status from paired Moonraker addresses, Show a status line on the island HUD',options:()=>printerPluginOptions()},
  {id:'tailscale_settings',key:'tailscalePlugin',label:'Tailscale',ico:'tailscale_app',device:'tailscale',
    summary:'Wear a pendant that shows your tailnet and controls your computer’s Tailscale client.',reading:'Connected',
    access:'Read and control the local Tailscale client, use Taildrop, and open SSH sessions',
    options:()=>card('Private network',set('pendant','Wear pendant','See your Tailscale connection while you play.'))+
      card('This device',tailnetPreferences(true))+actions(to('tailscale','Open Tailscale','eye'))},
  {id:'meetings_settings',key:'meetingsPlugin',label:'Meetings',ico:'camera',pages:['meetings','meeting','meeting_sources'],
    summary:'Draw on whiteboards, present slides and let connected agents prepare meeting rooms.',
    options:()=>card('Recordings',actions(to('meeting_sources','Recording sources','settings'),to('meetings','Open meetings','eye')))},
  {id:'home_assistant_settings',key:'homePlugin',label:'Home Assistant',ico:'home',device:'home_assistant',summary:'Control paired lights and fans and link them to island props.',reading:'Smart home devices',
    access:'Read and control lights and fans on your paired Home Assistant server',
    options:()=>card('Connection',hint('Pair a server, update your token or manage your linked props.'),actions(to('home_assistant','Open Home Assistant','home')))},
  {id:'work_corners_settings',key:'workCornersPlugin',label:'Work Corners',ico:'work',
    pages:['projects','corner_form','corner_sites','corner_settings','corner_desks','corner_preset'],
    summary:'Organize project folders, saved desks, app sets and shortcuts into work corners.',
    options:()=>rows(to('projects','Open Work Corners','work'))},
  {id:'christmas_settings',key:'christmas',label:'Christmas in Puffin Bay',ico:'spark',
    summary:'Open Christmas in Builder for a winter village, holiday furniture and New Year fireworks. Placed pieces stay when disabled.',
    options:()=>card('Build catalog',itemGrid(['snowman','snow_globe','holiday_gifts','toy_train']),actions(act('View collection','seasonal','build','primary')))},
  samplePlugin
]
const pluginForPage=id=>plugins.find(p=>p.id===id)
const pluginForDevice=id=>plugins.find(p=>p.device===id)
const pluginForRoute=id=>plugins.find(p=>p.pages?.includes(id))
const routeAvailable=id=>{const plugin=pluginForRoute(id);return !plugin||values[plugin.key]}
const available=id=>{const plugin=pluginForDevice(id);return routeAvailable(id)&&(!plugin||values[plugin.key])}
const pluginLink=id=>{const p=pluginForDevice(id);return entry(p.id,'',p.label+' settings','settings')}
const installed=()=>plugins.filter(p=>p!==samplePlugin||samplePluginInstalled).map(p=>`<button class="entry bay-entry plugin-row" data-go="${p.id}" data-search="${esc(p.key+' '+p.label+' '+p.summary)}" aria-description="${values[p.key]?'Enabled':'Disabled'}">
    ${badge(p.ico)}<span><b>${esc(p.label)}</b><small>${esc(p.summary)}</small></span>
    <b class="sink-tag ${values[p.key]?'ready':''}">${values[p.key]?'Enabled':'Disabled'}</b>${icon('right')}</button>`).join('')
register('plugins','Plugins','group',()=>`<div class="bay-sticky">${search('Find an installed plugin')}</div>`+
  rows(installed())+empty+actions(act('Install from ZIP','chooseSampleZip','plus','primary'),to('plugin_content','Plugin content','folder')),'plugin configuration preferences')
group('Plugin settings','group')
for(const p of plugins){
  register(p.id,p.label+' settings',p.ico,()=>p===samplePlugin&&!samplePluginInstalled?hint('This plugin is no longer installed.'):
    card('',`<div class="plugin-title">${badge(p.ico)}${set(p.key,'Enable plugin',p.summary)}</div>`,
      hint((p===samplePlugin?'Installed':'Built in')+' · 1.0.0')+hint(p.access?'Access · '+p.access:''))+
    (values[p.key]?p.options():hint('Enable this plugin to use its controls. Your preferences will be kept.'))+
    (p===samplePlugin?(removingSamplePlugin?card('Remove Island add-on?',actions(act('Cancel','cancelSamplePluginRemoval','','cancel'),act('Remove plugin','removeSamplePlugin','trash','danger'))):
      actions(act('Remove plugin','askSamplePluginRemoval','trash','danger'))):''),
    'plugin configuration '+p.summary)
}
commands.chooseSampleZip=()=>openDialog('Choose a Puffin Bay plugin package',
  card('',sub('island-addon.zip','Sample package',act('Install','installSamplePlugin','plus','primary'))),'.actions button')
commands.installSamplePlugin=()=>{
  modal.close()
  samplePluginInstalled=true
  values.helloPlugin=false
  redraw()
  toast('Plugin package installed.')
}
commands.askSamplePluginRemoval=()=>{
  removingSamplePlugin=true
  render(false,'[data-act=cancelSamplePluginRemoval]')
}
commands.cancelSamplePluginRemoval=()=>{
  removingSamplePlugin=false
  render(false,'[data-act=askSamplePluginRemoval]')
}
commands.removeSamplePlugin=()=>{
  removingSamplePlugin=samplePluginInstalled=values.helloPlugin=false
  back()
  toast('Plugin removed.')
}
commands.seasonal=()=>{values.buildSection=sections.indexOf('Christmas');go('build')}
group('Connections','wifi')
const permissionTag=(text,on)=>`<span class="sink-tag${on?' ready':''}">${esc(text)}</span>`
const permissionRow=(label,on,value,action,description,sharedWith='')=>`<section class="agent-permission"><div class="row"><h3>${esc(label)}</h3>${permissionTag(on?value:'Off',on)}${action}</div>${hint(sharedWith)}${hint(description)}</section>`
register('agent_access','Agent access','agent',()=>
  hint('Local MCP · This play session')+
  card('',`<div class="bay-object">${badge('agent')}<div><h3>Game tools are connected</h3>${hint('Agents can change the weather, build, move around, arrange windows and launch installed apps.')}</div></div>`)+
  permissionRow('Panel controls',values.panelAccess,'Allowed',act(values.panelAccess?'Turn off panel controls':'Allow for this session','toggleAgentPermission:panelAccess','check','primary'),
    'Agents can read desk and button labels, change settings and open apps using game controls. Private screens, messages and typing in apps stay private.')+
  permissionRow('Engine logs',values.engineLogs,'Shared',act(values.engineLogs?'Stop sharing':'Share for this session','toggleAgentPermission:engineLogs','terminal','primary'),
    'Agents can already see game events and metrics. Sharing engine logs includes terminal output, which can contain local paths and error details.')+
  (values.meetingsPlugin?meetingSourcePermission():'' )+
  sub('Permissions turn off when you quit.','',act('Done','back')))
commands.toggleAgentPermission=key=>{values[key]=!values[key];redraw()}
register('backup','Island backups','history',()=>hint('Restore on this PC with the same Windows account and save location.')+
  card('',`<h3>${glyph('folder')}Before you close the game</h3>`,hint('Finish any imports, save your work and use Show tools below. Quit the game and close any editors using island files.'),
    `<h3>${glyph('history')}When the island is closed</h3>`,hint('Run Backup.cmd to make a new .baybackup file. Run Restore.cmd to check and restore a trusted copy. Your previous island stays in a rollback folder.'))+
  `<div class="settings-privacy">${card('Keep your backup private',hint('Island files, local code, chats and browsing history are unencrypted. Back up linked project folders separately. Cookies, website logins and Windows credentials stay outside the archive.'))}</div>`+
  actions(button('Show tools','data-act="previewBackupTools" data-tooltip="PuffinBayBackup.exe"','folder','primary')))
commands.previewBackupTools=()=>toast('Run Setup.cmd to install the backup tools beside the game.')
const systemTabs=[['Tray','grid'],['Sound','volume'],['Power','power'],['Date & time','clock'],['Accounts','person']]
const sessionActions={lock:['Lock','lock'],suspend:['Sleep','moon','Lock this computer and put it to sleep?'],restart:['Restart','reload','Restart this computer? Open apps will close.'],
  shutdown:['Shut down','power','Shut down this computer? Open apps will close.']}
const systemOutput={output:['Sound output','volume','systemVolume','muted',['Speakers','Cove headphones','HDMI']],
  input:['Microphone','mic','micVolume','muteMic',['Built-in microphone','Headset']]}
let sampleClock='10:30:00',sampleDate='2026-12-20',sampleTrayPaused=false
const sampleZones=['Africa/Abidjan','Africa/Accra','Africa/Addis_Ababa','Africa/Algiers','Africa/Asmara','Africa/Bamako',
  'Africa/Bangui','Africa/Banjul','Africa/Bissau','Africa/Blantyre','Africa/Johannesburg','America/Los_Angeles','America/New_York',
  'Asia/Shanghai','Asia/Tokyo','Europe/London','Pacific/Auckland']
let sampleZone='Asia/Shanghai'
const sampleAccounts=[{login:'kitt',name:'Kitt',current:true},{login:'puffin',name:'Puffin'}]
const accountInputs=(name,login='')=>`<label class="sink-field"><span>Full name</span><input class="sink-text" id="preview-account-name" value="${esc(name)}"></label>`+
  (login?`<label class="sink-field"><span>User name</span><input class="sink-text" id="preview-account-login" value="${esc(login)}"></label>`:'')
const profileNotes=['Reduce energy use to extend battery life.','Balance performance and energy use.','Prioritise speed and use more power.']
const systemDevices=key=>nativeExamples.sound==='single'?['Built-in Audio Analog Stereo']:systemOutput[key][4]
const systemUsers=()=>nativeExamples.accounts==='local'?[{login:'local-user',name:'Local account',current:true}]:sampleAccounts
function systemSession(){
  const unavailable=nativeExamples.power==='ac'
  return nativeTabsMarkup('Session actions',...Object.entries(sessionActions).map(([key,[label,symbol]])=>
    button(label,`data-act="previewSession:${key}" ${unavailable?'disabled':''}`,symbol,key==='shutdown'?'warning':'')))
}
function systemRefresh(label=''){
  return `<div class="native-footer"><p data-tooltip="${esc(label)}">${esc(label)}</p>${act('Refresh','refreshComputer','reload','tint')}</div>`
}
const systemBack=(text,description)=>`<div class="native-picker-heading">${round('data-act="cancelNativeSettings" data-tooltip="'+description+'"',description,'back')}<h2>${esc(text)}</h2></div>`
const soundHint='Changes apply to all apps on this computer.'
const accountHint='Complete changes in Terminal, then reopen Accounts to see the result.'
const systemPages=[
  ()=>`<div class="native-tray-quick">${act(values.muted?'Muted':'Volume  '+values.systemVolume+'%','systemTab:1','volume','tint')}
    ${act(nativeExamples.power==='ac'?'AC power':'Battery  82%','systemTab:2','power','tray-power')}
    ${button(sampleClock.slice(0,5),'data-act="systemTab:3" data-tooltip="Date &amp; time"','clock','tray-clock')}</div>`+
    nativeCard('native-stack',nativeLabel('System tray','','',act('Refresh','refreshComputer','reload','tint')),
      nativeExamples.tray==='empty'?nativeEmpty('grid','No tray apps','Apps that publish a tray icon will appear here.'):
        nativeLabel('Harbor Sync',sampleTrayPaused?'Paused':'Active',nativeSymbol('grid'),nativeActions(
          act('Open','openTraySample','launch'),editorAction('menuTraySample','Harbor Sync menu','more')),'native-row current'))+systemSession(),
  ()=>Object.entries(systemOutput).map(([key,[title,symbol,volume,muted]])=>nativeCard('native-centered',
    nativeLabel(title,systemDevices(key)[values[key]||0]||systemDevices(key)[0],nativeSymbol(symbol,key==='input'?'blue':''),
      act('Choose '+key,'chooseComputerAudio:'+key,'down','tint')),
    `<div class="native-audio-range">${range(volume,title+' level')}${act(values[muted]?'Unmute':'Mute','muteComputer:'+muted)}</div>`)).join('')+
    systemRefresh(soundHint),
  ()=>`<div class="native-power-row">${nativeCard('native-centered',nativeLabel(nativeExamples.power==='ac'?'Power source':'Battery',
    nativeExamples.power==='ac'?'AC power':'Plugged in',glyph(nativeExamples.power==='ac'?'power':'battery'),nativeExamples.power==='ac'?'':'<strong>82%</strong>'),
    nativeExamples.power==='ac'?'':progress(82))}${nativeCard('native-centered',nativeLabel('Screen brightness','',glyph('sun')),range('brightness','Screen brightness'))}</div>`+
    nativeCard('native-centered',nativeLabel('Power profile','',glyph('settings'),hint(profileNotes[values.power])),
      nativeTabsMarkup('Power profile',...['Power saver','Balanced','Performance'].map((label,index)=>button(label,
        `data-set="power:${index}" aria-pressed="${values.power===index}"`,values.power===index?'check':'',values.power===index?'primary':''))))+systemSession()+
    systemRefresh('You’ll confirm before this computer sleeps, restarts or shuts down.'),
  ()=>nativeCard('native-centered',nativeLabel(sampleClock,new Date(sampleDate+'T12:00:00').toLocaleDateString('en-GB',{weekday:'long',year:'numeric',month:'long',day:'numeric'}),
      nativeSymbol('history','feature'),button('Set manually',`data-act="setComputerClock" ${values.autoTime?'disabled data-tooltip="Turn off automatic time to set the clock manually."':''}`,'edit','tint'),'native-clock'))+
    nativeCard('native-centered',nativeLabel('Time zone',sampleZone.replaceAll('_',' '),glyph('location'),act('Change zone','chooseComputerZone','find','tint')))+
    nativeCard('native-centered',nativeLabel('Automatic time',values.autoTime?'On · Synchronized with network time.':'Off · The clock is set manually.',glyph('browser'),
      act(values.autoTime?'Turn off':'Turn on','toggleComputerTime','',values.autoTime?'':'primary')))+
    systemRefresh(values.autoTime?'Turn off automatic time to set the clock manually.':soundHint),
  ()=>nativeCard('native-stack',nativeLabel('On this computer','',glyph('laptop'),act('Add user','editComputerUser:new','plus','primary')),
    `<div class="native-list">${systemUsers().map((user,index)=>nativeLabel(user.name,(user.current?'You · ':'')+user.login+' · '+(user.current?'Administrator':'Standard'),
      `<span class="native-avatar" aria-hidden="true">${esc(user.name[0])}</span>`,nativeActions(act('Edit name','editComputerUser:'+index,'edit'),
      act(user.current?'Change password':'Set password','passwordComputerUser:'+index,'lock',user.current?'primary':'')),user.current?'native-row current':'native-row')).join('')}</div>`)+
    systemRefresh(accountHint),
]
register('system_panel','Computer settings','sliders',()=>nativeBody('Controls for this computer',
  nativeTabsMarkup('Computer settings',...systemTabs.map(([name,symbol],i)=>button(name,`data-act="systemTab:${i}" aria-pressed="${i===values.systemTab}"`,symbol,i===values.systemTab?'primary':''))),
  computerPrompt?systemPrompt():systemPages[values.systemTab]()))
Object.assign(values,{systemTab:0,readIsland:true})
commands.systemTab=index=>{computerPrompt=null;values.systemTab=Number(index);redraw()}
commands.toggleComputerTime=()=>{values.autoTime=!values.autoTime;redraw()}
commands.refreshComputer=()=>toast('Computer settings refreshed')
commands.openTraySample=()=>toast('Harbor Sync')
commands.menuTraySample=()=>{
  const anchor=content.querySelector('[data-act=menuTraySample]')
  openOptions(anchor,'Harbor Sync',[sampleTrayPaused?'Resume sync':'Pause sync'],-1,()=>{
    sampleTrayPaused=!sampleTrayPaused;redraw()
  })
}
commands.muteComputer=key=>{values[key]=!values[key];redraw()}
function systemPrompt(){
  const {kind,key}=computerPrompt
  if(kind==='audio'){
    const choices=systemDevices(key),active=values[key]||0
    return nativeCard('native-stack',systemBack('Choose '+key,'Back to sound'),
      `<div class="native-list native-picker">${choices.map((label,i)=>act(label,`selectComputerAudio:${key}:${i}`,i===active?'check':systemOutput[key][1],i===active?'tint':'')).join('')}</div>`)+
      '<div class="native-footer">'+hint('Choose the default device for this computer.')+'</div>'
  }
  if(kind==='zone')return nativeCard('native-stack',
    `<div class="native-picker-heading">${systemBack('Choose a time zone','Back to clock')}
      <input class="sink-text" id="preview-zone-query" type="search" aria-label="Search by region or city" placeholder="Search by region or city"></div>`,
    `<div class="native-list native-picker">${sampleZones.map((zone,i)=>button(zone.replaceAll('_',' '),`data-act="chooseZone:${i}" data-zone="${zone}"`,zone===sampleZone?'check':'location',zone===sampleZone?'tint':'')).join('')}</div>`)
  const cancel=act('Cancel','cancelNativeSettings')
  if(kind==='account'){
    const user=systemUsers()[key],mine=user?.current
    const title=key==='new'?'Add a standard user':computerPrompt.edit?'Edit display name for '+user.login:mine?'Change your password?':'Set a password for '+user.login+'?'
    const detail=key==='new'?'Create the account in Terminal. Password sign-in stays disabled until you reopen Accounts, choose Set password for the new user and finish in Terminal.':
      computerPrompt.edit?'Confirm as an administrator in Terminal. The username stays the same.':
        mine?`In Terminal, enter your current password for ${user.login}, then your new password twice.`:
          'This replaces any existing password. Confirm as an administrator in Terminal, then enter the new password twice.'
    return nativeCard('native-stack',nativeEmpty(computerPrompt.edit?'edit':key==='new'?'plus':'lock',title,detail,
      (computerPrompt.edit||key==='new'?accountInputs(user?.name||'',key==='new'?'new-user':''):'')+
      nativeActions(cancel,act('Open Terminal','previewAccountTerminal','terminal','primary'))))
  }
  const [label,symbol,copy]=sessionActions[key]
  return nativeCard('native-stack',nativeEmpty(symbol,copy,key==='suspend'?'':'Save your work first. Unsaved changes in other apps may be lost.',
    nativeActions(cancel,act(label,`finishComputerSession:${key}`,symbol,key==='suspend'?'primary':'danger'))))
}
function openSystemPrompt(kind,key,origin,focus,extra={}){
  computerPrompt={kind,key,origin,...extra}
  render(false,focus)
}
commands.chooseComputerAudio=key=>openSystemPrompt('audio',key,'chooseComputerAudio:'+key,'[data-act=cancelNativeSettings]')
commands.selectComputerAudio=(key,index)=>{values[key]=Number(index);cancelNativeSettings()}
commands.previewSession=key=>{
  if(key==='lock'){commands.finishComputerSession(key);return}
  openSystemPrompt('session',key,'previewSession:'+key,'[data-act=cancelNativeSettings]')
}
commands.finishComputerSession=key=>{computerPrompt=null;go('hud');toast(sessionActions[key][0]+' · Preview only')}
commands.chooseComputerZone=()=>openSystemPrompt('zone','','chooseComputerZone','#preview-zone-query')
content.addEventListener('input',event=>{
  if(event.target.id!=='preview-zone-query')return
  const query=event.target.value.trim().toLowerCase()
  for(const zone of content.querySelectorAll('[data-zone]'))zone.hidden=!zone.textContent.trim().toLowerCase().includes(query)
})
commands.chooseZone=index=>{sampleZone=sampleZones[index];cancelNativeSettings()}
commands.setComputerClock=()=>settingsConfirmation('Set date and time','Local time', 'applyComputerClock','Set time',false,
  `<label class="sink-field"><span>Date · YYYY-MM-DD</span><input class="sink-text" id="preview-clock-date" type="date" value="${esc(sampleDate)}"></label>
    <label class="sink-field"><span>Time · HH:MM:SS</span><input class="sink-text" id="preview-clock-time" type="time" step="1" value="${esc(sampleClock)}"></label>`)
commands.applyComputerClock=()=>{
  const date=$('#preview-clock-date').value,time=$('#preview-clock-time').value
  if(!date||!time)return
  sampleDate=date;sampleClock=time.length===5?time+':00':time
  modal.close();redraw()
}
commands.editComputerUser=id=>openSystemPrompt('account',id,'editComputerUser:'+id,id==='new'?'#preview-account-login':'#preview-account-name',{edit:id!=='new'})
commands.passwordComputerUser=id=>openSystemPrompt('account',id,'passwordComputerUser:'+id,'[data-act=cancelNativeSettings]')
commands.previewAccountTerminal=()=>{computerPrompt=null;go('terminal')}
register('confirm_quit','Quit game…','power',()=>'', 'confirmation')
