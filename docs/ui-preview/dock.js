const computers=['Work','Home','Personal']
const desktopIndex=()=>routeAvailable('projects')?values.desk:computers.length
const desktopTitle=()=>computers[desktopIndex()]||'Desktop'
const workspaceNumbers=[1,1,1,1],lastWorkspace=[0,0,0,0]
const workspaceNames=workspaceNumbers.map(()=>[]),maxWorkspaces=10
const deskWindows=['t3','browser','','t3'].map(app=>({app,title:'',workspace:1,state:app?'open':'closed'}))
const deskWindow=()=>deskWindows[desktopIndex()]
const deskTask=()=>deskWindow().app
const sampleApp=window=>window.app==='browser'?'chrome':window.app
const sampleName=window=>window.title||name(window.app)
const deskTaskName=()=>sampleName(deskWindow())
const deskLayoutKey=()=>`deskLayout${desktopIndex()}`
const deskLayout=()=>values[deskLayoutKey()]?values[deskLayoutKey()]-1:values.defaultLayout
const workspaceNumber=()=>workspaceNumbers[desktopIndex()]
const workspaceName=number=>workspaceNames[desktopIndex()][number-1]||''
const workspaceTitle=number=>workspaceName(number)||'Workspace '+number
const workspaceDisplayName=number=>workspaceName(number)||String(number)
const dockSymbols={projects:'desktop',launcher:'plus',system_panel:'sliders',
  sound_sources:'volume',stats:'clock',pip_activity:'agent',focus_mode:'moon'}
let workFocus=true
let nextDockWindow=1

function deskOpenWindows(index=desktopIndex()){
  const windows=[]
  for(let window=deskWindows[index];window;window=window.previous){
    if(window.state!=='closed')windows.push(window)
  }
  return windows
}

function selectSampleWindow(target){
  const current=deskWindow()
  if(target===current)return
  let above=current
  while(above&&above.previous!==target)above=above.previous
  if(!above)return
  above.previous=target.previous
  target.previous=current
  deskWindows[desktopIndex()]=target
}

function visibleWorkspaces(windows=deskOpenWindows(),includeCurrent=true){
  const pages=new Set(windows.map(window=>window.workspace))
  if(includeCurrent)pages.add(workspaceNumber())
  return [...pages].sort((a,b)=>a-b)
}

function switchWorkspace(number){
  const desk=desktopIndex()
  if(workspaceNumbers[desk]===number)return
  lastWorkspace[desk]=workspaceNumbers[desk]
  workspaceNumbers[desk]=number
  const target=deskOpenWindows().find(window=>window.workspace===number)
  if(target)selectSampleWindow(target)
}

function showWorkspace(number){
  switchWorkspace(number)
  if(view==='launcher')back()
  if(view!=='desktop')go('desktop')
  else render(false,`[data-workspace="${number}"]`)
}
function visibleDeskWindow(){
  const {workspace,state}=deskWindow()
  return workspace===workspaceNumber()&&['open','maximized'].includes(state)
}
function toggleWorkFocus(){
  if(view==='launcher')back()
  if(view==='desktop'){
    workFocus=!workFocus
    render(false,'[data-dock="projects"]')
  }else{
    workFocus=true
    go('desktop')
    if(!visibleDeskWindow())go('launcher')
  }
}
commands.toggleWorkFocus=toggleWorkFocus

const dockPlaces=()=>[{id:'island',name:'Island',art:'dock_island'},
  ...(values.officePlugin?[{id:'office',name:gameData.office.name,art:'dock_office'}]:[]),
  ...(values.moonPlugin?[{id:'moon',name:gameData.moon.name,art:'dock_moon'}]:[])]
const spatialAction=()=>onMoon()?'View on the Moon':inOffice()?'View in '+gameData.office.name:'View on the island'
const officeDoorWaiting=clip=>clip?.checkVisibility()&&clip.currentTime>=.37&&clip.currentTime<.88
function officeDoorHit(clip,event){
  if(!officeDoorWaiting(clip)||!clip.videoWidth)return false
  // Map the pointer back to the recorded frame after object-fit cropping.
  const rect=clip.getBoundingClientRect()
  const scale=Math.max(rect.width/clip.videoWidth,rect.height/clip.videoHeight)
  const x=.5+(event.clientX-rect.left-rect.width*.5)/(clip.videoWidth*scale)
  const y=.5+(event.clientY-rect.top-rect.height*.5)/(clip.videoHeight*scale)
  return x>=.51&&x<=.62&&y>=.35&&y<=.68
}
document.addEventListener('click',event=>{
  const clip=document.querySelector('.location-flight[data-transport="teleport"]')
  if(officeDoorHit(clip,event)){
    clip.currentTime=.88
    event.stopPropagation()
    event.preventDefault()
  }
},true)
document.addEventListener('keydown',event=>{
  if(event.altKey||event.ctrlKey||event.metaKey||!['w','d','arrowup','arrowright'].includes(event.key.toLowerCase()))return
  const clip=document.querySelector('.location-flight[data-transport="teleport"]')
  if(officeDoorWaiting(clip)){
    clip.currentTime=.88
    event.preventDefault()
  }
})
commands.chooseLocation=id=>{
  if(!dockPlaces().some(place=>place.id===id))return
  const flight=onMoon()!==(id==='moon')
  const relay=inOffice()||id==='office'
  const spell=(values.location==='island'&&id==='office')||(inOffice()&&id==='island')
  switchLocation(id)
  go('hud')
  document.querySelector('.location-flight')?.remove()
  if((!flight&&!spell)||values.motion)return
  const clip=document.createElement('video')
  clip.className='location-flight'
  clip.muted=true
  clip.playsInline=true
  clip.setAttribute('aria-hidden','true')
  clip.dataset.transport=spell?'teleport':relay?'relay':'rocket'
  if(spell)clip.src=id==='office'?gameData.office.fromIsland:gameData.office.toIsland
  else clip.src=relay?(onMoon()?gameData.moon.fromOffice:gameData.moon.toOffice)
                     :(onMoon()?gameData.moon.outbound:gameData.moon.returning)
  clip.playbackRate=gameplayStock('world.animation.travel_speed')
  clip.onended=clip.onerror=()=>clip.remove()
  const layer=spell?document.getElementById('scene'):body
  layer.append(clip)
  clip.play().catch(()=>clip.remove())
}

function changeDeskWindow(action){
  const sample=deskWindow()
  if(action==='visit'){go('hud');return}
  if(action==='raise'){
    switchWorkspace(sample.workspace)
    if(sample.state==='minimized')sample.state='open'
  }else if(action==='closed'&&sample.previous){
    deskWindows[desktopIndex()]=sample.previous
  }else sample.state=action
  if(view!=='desktop')go('desktop')
  else render(false,'[data-window-task]')
}
commands.raiseDeskWindow=()=>changeDeskWindow('raise')
function openSampleWindow(app,title){
  const used=new Set(deskOpenWindows().filter(window=>sampleApp(window)===app).map(window=>window.instance||1))
  let instance=1
  while(used.has(instance))instance++
  const previous=deskWindow()
  deskWindows[desktopIndex()]={app,title:instance===1?title:title+' '+instance,instance,dockOrder:nextDockWindow++,
    workspace:workspaceNumber(),state:'open',previous:previous.state==='closed'?undefined:previous}
  go('desktop')
}
function restoreSampleApp(id){
  const sample=deskOpenWindows().find(window=>sampleApp(window)===id)||deskWindow()
  if(sampleApp(sample)!==id)return false
  if(sample.state==='closed')sample.state='open'
  selectSampleWindow(sample)
  changeDeskWindow('raise')
  return true
}

function dockButton(id,title='',art='',kind=''){
  const menu=['projects','window_settings'].includes(id)
  const label={projects:'Desktop options · '+desktopTitle(),
    window_settings:'Window layout · '+layouts[deskLayout()]+' · '+desktopKeyLabel('layout'),
    launcher:'Launcher · '+desktopKeyLabel('launcher'),
    focus_mode:'Resume the game · '+desktopKeyLabel('focus'),
    system_panel:'Open the system tray and controls'}[id]||dockName(id)
  const action=menu?'aria-haspopup="'+(id==='projects'?'dialog':'listbox')+'" aria-expanded="false"':id==='focus_mode'?'data-act="toggleWorkFocus"':'data-go="'+id+'"'
  return `<button class="dock-control ${kind}" data-dock="${id}" ${action} aria-label="${esc(label)}" data-tooltip="${esc(label)}">
    ${art||glyph(dockSymbols[id]||shortcutIcon(id))}
    ${title?'<span class="dock-label">'+esc(title)+'</span>':''}
    </button>`
}

function locationButton(walking){
  const places=dockPlaces(),place=places.find(p=>p.id===values.location)||places[0]
  const canChoose=places.length>1
  const hint='Choose location · '+place.name
  const title=walking?(canChoose?hint:'You are on the island'):'Return to '+place.name+' · '+desktopKeyLabel('back')
  const menu='aria-haspopup="listbox" aria-expanded="false"'
  const action=walking?'aria-current="location" '+(canChoose?menu:'aria-disabled="true" tabindex="-1"'):'data-go="hud"'
  const contextHint=!walking&&canChoose?'Right-click or press Shift + F10 to choose a location':''
  const tooltip=contextHint?title+'\n'+contextHint:title
  return `<button type="button" class="dock-control dock-island" data-dock="hud" ${canChoose?'data-location-menu':''}
    ${action} aria-label="${esc(title)}" data-tooltip="${esc(tooltip)}"
    ${contextHint?`aria-description="${esc(contextHint)}"`:''}>
    ${badge(place.art)}<span class="dock-label">${esc(place.name)}</span></button>`
}

function workspaceStrip(island,windows){
  const tabs=visibleWorkspaces(windows,false).map(number=>{
    const title=workspaceTitle(number),key=desktopKeyLabel('page'+number),active=!island&&number===workspaceNumber()
    return `<button type="button" class="dock-control workspace-chip" data-workspace="${number}"
      aria-label="${esc(active?title+', active, open workspace options':title)}" data-tooltip="${esc(title+(key?' · '+key:'')+(active?'\nClick for workspace options':''))}"
      ${active?'data-dock="projects" aria-current="true" aria-haspopup="dialog" aria-expanded="false"':''}>${esc(active?workspaceDisplayName(number):String(number))}</button>`
  }).join('')
  return `<div class="dock-workspaces" role="group" aria-label="Workspaces">${tabs}</div>`
}

function dockTask(sample,index,island){
  const active=!island&&sample===deskWindow()&&visibleDeskWindow(),minimized=sample.state==='minimized'
  const id=sampleApp(sample),title=sampleName(sample)
  const label=(minimized?'Restore ':active?'Minimize ':'Focus ')+title+' · '+workspaceTitle(sample.workspace)+appKeyTip(id)
  return `<button type="button" class="dock-control dock-task" data-dock="${esc(sample.app)}" data-window-task="${index}"
    aria-label="${esc(label)}" data-tooltip="${esc(label+'\nRight-click for window actions')}" aria-haspopup="listbox" aria-expanded="false" ${active?'aria-current="true"':''} ${minimized?'data-minimized':''}>
    ${badge(gameData.launcher.badges[id]||shortcutIcon(sample.app))}${values.dockapptitles?'':`<span class="dock-label">${esc(title)}</span>`}</button>`
}

function dockWindowGroups(windows){
  const groups=new Map()
  const ordered=[...windows].sort((a,b)=>(a.dockOrder||0)-(b.dockOrder||0))
  for(const sample of ordered){
    if(sample.workspace!==workspaceNumber()||hiddenDockApps.has(sample.app))continue
    const key=lists.dock.includes(sample.app)?sample.app:'windows'
    if(!lists.dock.includes(key))continue
    if(!groups.has(key))groups.set(key,[])
    groups.get(key).push(sample)
  }
  return groups
}

function cycleDockWindow(step){
  const windows=deskOpenWindows(),groups=dockWindowGroups(windows)
  let order=lists.dock.flatMap(key=>groups.get(key)||[])
  if(!order.length)order=windows.filter(window=>window.workspace===workspaceNumber())
  if(!order.length)return
  const current=order.indexOf(deskWindow())
  const next=current<0?(step<0?order.length-1:0):(current+step+order.length)%order.length
  selectSampleWindow(order[next])
  changeDeskWindow('raise')
  world.querySelector('.dock-task[aria-current="true"]')?.scrollIntoView({block:'nearest',inline:'nearest'})
}

function appDock(editing=false,island=view==='hud'){
  if(!values.showDock&&!editing)return ''
  const windows=deskOpenWindows(),tasks=dockWindowGroups(windows)
  const controls=lists.dock.flatMap(id=>{
    if(island&&['sound_sources','pip_activity','stats'].includes(id))return []
    if(editing&&(id==='focus_mode'&&history.at(-1)?.view!=='desktop'||id==='stats'&&!(values.watch&&values.watchPlugin)))return []
    if(id==='focus_mode'&&(island||!workFocus))return []
    if(tasks.has(id))return tasks.get(id).map(sample=>dockTask(sample,windows.indexOf(sample),island))
    if(id==='windows'||dockApp(id))return []
    if(id==='divider')return ['<i class="dock-rule" aria-hidden="true"></i>']
    if(id==='splitter')return [null]
    if(id==='projects')return windows.length?[workspaceStrip(island,windows)]:[]
    if(id==='hud')return [locationButton(island)]
    if(id==='window_settings')return [dockButton(id,'',icon(layouts[deskLayout()].toLowerCase()))]
    if(id==='launcher')return windows.length?[]:[dockButton(id,'',icon('plus'),'dock-new')]
    if(!available(id))return []
    if(!dockSymbols[id])return [dockButton(id,name(id),badge(shortcutIcon(id)),'dock-shortcut')]
    return [dockButton(id)]
  })
  const divider=markup=>markup.includes('dock-rule')
  const standard=!editing&&JSON.stringify(lists.dock)===JSON.stringify(originalLists.dock)
  const groups=[[]]
  for(const item of controls){
    if(item===null)groups.push([])
    else groups.at(-1).push(item)
  }
  const sections=groups.filter(group=>group.some(item=>!divider(item))).map(group=>{
    const items=standard?group.filter((item,i)=>!divider(item)||i&&i<group.length-1&&!divider(group[i-1])):group
    return `<div class="dock-group">${items.join('')}</div>`
  })
  if(!sections.length)return ''
  const mode=editing?'editor-preview':island?'island':['reserved','overlay','auto-hide'][values.dockvisibility]
  return `<nav aria-label="Desktop dock" class="app-dock ${values.dockposition?'below':'above'} ${mode}">
    <div class="dock-strip">${sections.join('')}</div></nav>`
}

function dockMenu(trigger){
  const id=trigger.dataset.dock
  if(id==='hud'){
    const places=dockPlaces()
    openOptions(trigger,'Choose location',places.map(p=>p.name),places.findIndex(p=>p.id===values.location),
      i=>commands.chooseLocation(places[i].id),places.map(p=>badge(p.art)))
  }else if(id==='projects'){
    const links=[['Rename workspace',()=>renameWorkspace(trigger),'edit',''],
      ['Focus mode',toggleWorkFocus,'moon',desktopKeyLabel('focus')],
      ['Keyboard shortcuts',()=>go('keys'),'keyboard',desktopKeyLabel('keys')],
      ['Customize dock',()=>go('dock_settings'),'sliders',''],
      ['Window layout',()=>go('window_settings'),'settings',layouts[values.defaultLayout]]]
    const profiles=routeAvailable('projects')?[2,0,1].filter(i=>i===2||i===desktopIndex()||deskWindows[i].state!=='closed'):[]
    const actions=[links[0],...profiles.map(i=>[computers[i],()=>{
      values.desk=i
      render(false,'[data-dock="projects"]')
    },i===2?'phone':'laptop','']),...links.slice(1)]
    openOptions(trigger,'Desktop options',actions.map(([label])=>label),-1,
      i=>actions[i][1](),actions.map(([, ,art])=>icon(art)),menu=>{
        const buttons=[...menu.querySelectorAll('button')]
        if(profiles.length){
          buttons[0].insertAdjacentHTML('afterend','<div class="dock-menu-heading"><strong>Computers</strong>'+
            button('Corners','data-dock-corners','work')+'</div>')
          menu.querySelector('[data-dock-corners]').onclick=()=>go('projects')
          profiles.forEach((profile,index)=>{
            const row=buttons[index+1],label=computers[profile]
            const location=profile===2?'Personal desktop':'Seaside Studio'
            row.dataset.tooltip=label+'\n'+location
            row.setAttribute('aria-label','Switch to '+label)
            if(profile===desktopIndex())row.setAttribute('aria-current','true')
            row.querySelector('span').innerHTML='<b>'+esc(label)+'</b><small>'+esc(location)+'</small>'
            row.insertAdjacentHTML('beforeend','<small>'+deskOpenWindows(profile).length+'</small>')
          })
        }
        actions.forEach((action,index)=>{
          if(action[3])buttons[index].insertAdjacentHTML('beforeend','<small>'+esc(action[3])+'</small>')
        })
        const focus=buttons[profiles.length+1]
        focus.dataset.tooltip=view==='desktop'&&workFocus?'Resume the game and audio':'Pause the game and mute its audio'
        if(view==='desktop'&&workFocus)focus.setAttribute('aria-current','true')
        for(const button of menu.querySelectorAll('button')){
          button.tabIndex=0
          button.removeAttribute('role')
          button.removeAttribute('aria-selected')
        }
      })
  }else if(id==='window_settings'){
    openOptions(trigger,'Window layout',layouts,deskLayout(),i=>{
      values[deskLayoutKey()]=i+1
      render(false,'[data-dock="window_settings"]')
    },layouts.map(label=>icon(label.toLowerCase())))
    if(flyout===optionList)optionList.querySelectorAll('[role=option]').forEach((row,index)=>{
      row.dataset.tooltip=gameData.layoutChoices[layouts[index].toLowerCase()][1]
    })
  }
}

function openWorkspaceDialog(trigger,panel,focus){
  closeFlyout(false)
  hideTip()
  anchor=trigger
  flyout=panel
  flyoutScroll=content.scrollTop
  trigger.setAttribute('aria-expanded','true')
  trigger.setAttribute('aria-controls',panel.id)
  panel.showPopover()
  placeNear(panel,trigger)
  focus.focus({preventScroll:true})
}

function renameWorkspace(trigger){
  const number=workspaceNumber()
  const names=workspaceNames[desktopIndex()]
  const panel=$('#workspace-rename')
  const field=panel.querySelector('input')
  field.value=workspaceName(number)
  field.placeholder='Workspace '+number
  panel.querySelector('form').onsubmit=event=>{
    event.preventDefault()
    names[number-1]=field.value.trim().slice(0,48)
    closeFlyout(false)
    render(false,'[data-dock="projects"]')
  }
  panel.querySelector('[data-workspace-cancel]').onclick=()=>closeFlyout()
  openWorkspaceDialog(trigger,panel,field)
  field.select()
}

function dockWindowMenu(button){
  const sample=deskOpenWindows()[Number(button.dataset.windowTask)]
  if(!sample)return
  const {state}=sample,maximized=state==='maximized',id=sampleApp(sample)
  const items=state==='minimized'?[['Restore','up','raise','']]:[
    [maximized?'Restore layout':'Maximize',maximized?'collapse':'full',maximized?'open':'maximized',desktopKeyLabel('maximize')],
    ['Minimize','minus','minimized',desktopKeyLabel('minimize')],[spatialAction(),values.location==='island'?'island':'work','visit','']]
  items.push(['Close app','close','closed',desktopKeyLabel('close')])
  items.push(['App keyboard shortcut','keyboard','shortcut',appKey(id)])
  openOptions(button,'Window actions',items.map(([label])=>label),-1,
    index=>{
      const action=items[index][2]
      if(action==='shortcut'){
        editAppKey(id,id==='chrome'?'Google Chrome':name(sample.app),gameData.launcher.badges[id]||shortcutIcon(sample.app))
      }else{
        selectSampleWindow(sample)
        changeDeskWindow(action)
      }
    },items.map(([,symbol])=>icon(symbol)))
  if(flyout!==optionList)return
  optionList.querySelectorAll('[role=option]').forEach((row,index)=>{
    const shortcut=items[index][3]
    if(shortcut)row.insertAdjacentHTML('beforeend',`<small>${esc(shortcut)}</small>`)
  })
  placeNear(optionList,button)
}

world.addEventListener('click',event=>{
  const workspace=event.target.closest('[data-workspace]')
  if(workspace){
    const number=Number(workspace.dataset.workspace)
    if(view!=='desktop'||number!==workspaceNumber())showWorkspace(number)
    else if(anchor===workspace&&flyout)closeFlyout()
    else dockMenu(workspace)
    return
  }
  const control=event.target.closest('[data-dock][aria-haspopup]')
  if(control?.hasAttribute('data-window-task')){
    const sample=deskOpenWindows()[Number(control.dataset.windowTask)]
    if(!sample)return
    const minimize=view==='desktop'&&sample===deskWindow()&&visibleDeskWindow()
    closeFlyout(false)
    selectSampleWindow(sample)
    changeDeskWindow(minimize?'minimized':'raise')
  }else if(control)dockMenu(control)
  const windowControl=event.target.closest('[data-desktop-window]')
  if(windowControl)changeDeskWindow(windowControl.dataset.desktopWindow)
})
function dockContextMenu(event){
  if(event.type==='keydown'&&!(event.key==='ContextMenu'||event.shiftKey&&event.key==='F10'))return
  const control=event.target.closest('[data-window-task],[data-location-menu]')
  if(!control)return
  event.preventDefault()
  if(control.hasAttribute('data-location-menu'))dockMenu(control)
  else dockWindowMenu(control)
}
world.addEventListener('contextmenu',dockContextMenu)
world.addEventListener('keydown',dockContextMenu)
world.addEventListener('pointermove',event=>{
  const dock=world.querySelector('.app-dock.auto-hide')
  if(!dock)return
  const edge=values.dockposition?innerHeight-event.clientY:event.clientY
  dock.classList.toggle('edge-reveal',edge<=gameData.desktopDock.revealEdge)
})
world.addEventListener('pointerleave',()=>world.querySelector('.app-dock.edge-reveal')?.classList.remove('edge-reveal'))

let lastDockIsland
function fitDock(){
  const dock=world.querySelector('.app-dock')
  if(!dock)return
  const cell=appliedStock('desktop.dock.item_size_px')
  const measure={
    '--cell':cell,'--art':Math.min(cell-4,appliedStock('desktop.dock.app_icon_px')),
    '--tool-size':Math.min(cell-4,appliedStock('desktop.dock.tool_icon_px')),
    '--dock-pad':appliedStock('desktop.dock.vertical_padding_px'),'--dock-gap':appliedStock('desktop.dock.item_gap_px'),
    '--dock-reveal':gameData.desktopDock.revealEdge,
  }
  for(const [key,value] of Object.entries(measure))dock.style.setProperty(key,value+'px')
  dock.style.setProperty('--dock-hide-delay',gameData.desktopDock.hideDelay+'ms')
  const scale=view==='dock_settings'?(nativeCanvasScale()||Math.min(1,Math.max(.6,innerWidth/gameData.menu.minimumWindow[0]))):1
  dock.style.setProperty('--dock-preview-scale',scale)
  const width=innerWidth*gameData.desktopDock.widthFraction/scale
  const strip=dock.querySelector('.dock-strip')
  dock.classList.remove('short','compact','overflow')
  strip.style.maxWidth=''
  if(dock.offsetWidth>width)dock.classList.add('short')
  if(dock.offsetWidth>width)dock.classList.add('compact')
  if(dock.offsetWidth>width){
    dock.classList.add('overflow')
    strip.style.maxWidth=Math.max(cell,width-dock.offsetWidth+strip.offsetWidth)+'px'
  }
  const top=dock.classList.contains('above'),island=dock.classList.contains('island')
  const spacing=name=>parseFloat(token(name))||0
  const appEdge=appliedStock('desktop.dock.app_edge_margin_px')
  const islandSetting=appliedStock('desktop.dock.edge_margin_px')
  const islandEdge=islandSetting>=0?islandSetting:Math.max(0,spacing(top?'top-shortcut-top':'bottom-shortcut-bottom')+
    (spacing(top?'settings-shortcut-size':'bottom-shortcut-size')-dock.offsetHeight)/2)
  const edge=island?islandEdge:appEdge
  dock.style.setProperty('--edge-space',edge+'px')
  if(lastDockIsland!==undefined&&lastDockIsland!==island&&view!=='dock_settings'&&values.hudStyle<3){
    dock.dataset.edgeMotion=''
    body.style.setProperty('--dock-shift',((island?appEdge-islandEdge:islandEdge-appEdge)*(top?1:-1))+'px')
    body.style.setProperty('--dock-shift-time',(island?values.returnMs:values.exitMs)*appliedStock('ui.motion.duration_scale')+'ms')
  }
  if(view!=='dock_settings')lastDockIsland=island
  dock.classList.remove('own-row')
  if(dock.classList.contains('island')&&!values.dockposition){
    const margin=parseFloat(token('menu-gap'))
    const left=(innerWidth-dock.offsetWidth)/2,right=left+dock.offsetWidth,bottom=edge+dock.offsetHeight
    const controls=all('.hud-home,.reference-row,.hud-corner.top,#resume').filter(control=>control.getClientRects().length)
    dock.classList.toggle('own-row',controls.some(control=>{
      const box=control.getBoundingClientRect()
      return box.left-margin<right&&box.right+margin>left&&box.top-margin<bottom&&box.bottom+margin>edge
    }))
  }
  body.style.setProperty('--dock-clearance',edge+dock.offsetHeight+'px')
  body.style.setProperty('--dock-pocket-shift',!top&&island?
    Math.max(0,edge+dock.offsetHeight+paintMetric('SNUG')-spacing('quickbar-bottom'))+'px':'0px')
  strip.onscroll=()=>{
    if(anchor?.closest('.app-dock')===dock)placeNear(flyout,anchor)
  }
  strip.onwheel=event=>{
    if(dock.classList.contains('overflow')&&event.deltaY&&!event.deltaX)strip.scrollLeft+=event.deltaY
  }
}

function desktopWindowMarkup(){
  if(!visibleDeskWindow())return ''
  const sample=deskWindow(),frame=sample.state==='maximized'?'maximized':layouts[deskLayout()].toLowerCase()
  const controls=[['visit','visor',spatialAction()],['minimized','minus','Minimize'],
    [sample.state==='maximized'?'open':'maximized',sample.state==='maximized'?'collapse':'full',sample.state==='maximized'?'Restore layout':'Maximize'],['closed','close','Close app']]
  const header=controls.map(([action,symbol,label])=>round(`data-desktop-window="${action}"`,label,symbol)).join('')
  const app=screens.get(launcherRoutes[deskTask()]||deskTask())
  const margin=appliedStock('desktop.layout.margin_px')
  const border=appliedStock('desktop.windows.show_border')?appliedStock('desktop.windows.border_width_px'):0
  const radius=appliedStock('desktop.windows.corner_radius_px')
  const borderColor=resolveStockColor(stockByPath.get('desktop.windows.border_color'),appliedStock('desktop.windows.border_color'))
  const shadow=appliedStock('desktop.windows.show_shadow')?' data-shadow':''
  return `<section class="desktop-sample-window ${frame}"${shadow} style="--desktop-margin:${margin}px;--desktop-frame-width:${border}px;--desktop-frame-radius:${radius}px;--desktop-window-border:${borderColor}" aria-label="${esc(deskTaskName())}">
    <header>${badge(shortcutIcon(deskTask()))}<b>${esc(deskTaskName())}</b>${header}</header>
    <div class="desktop-sample-content">${app?.draw?.()||''}</div></section>`
}
