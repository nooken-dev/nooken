const computers=['Work','Home','Personal']
const desktopIndex=()=>values.desk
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
  sound_sources:'volume',stats:'clock',focus_mode:'moon'}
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
function visibleDeskWindow({workspace,state}=deskWindow()){
  return workspace===workspaceNumber()&&['open','maximized'].includes(state)
}
function toggleWorkFocus(){
  if(view==='launcher')back()
  if(view==='desktop'){
    workFocus=!workFocus
    render(false,'[data-dock="projects"]')
  }else{
    const depart=departingHud()
    workFocus=true
    go('desktop')
    if(!visibleDeskWindow())go('launcher')
    depart?.()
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
commands.chooseLocation=(id,instance=id==='island'?'island-0':id)=>{
  if(!dockPlaces().some(place=>place.id===id))return
  const flight=onMoon()!==(id==='moon')
  const relay=inOffice()||id==='office'
  const spell=(values.location==='island'&&id==='office')||(inOffice()&&id==='island')
  switchLocation(id,undefined,undefined,instance)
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
  }else if(action==='closed'){
    if(sample.previous)deskWindows[desktopIndex()]=sample.previous
    else sample.state='closed'
    const next=deskOpenWindows().find(visibleDeskWindow)
    if(!next){go('hud');return}
    selectSampleWindow(next)
  }else sample.state=action
  if(view!=='desktop')go('desktop')
  else render(false,'[data-window-task]')
}
commands.raiseDeskWindow=()=>changeDeskWindow('raise')
function openSampleWindow(app,title){
  const previous=deskWindow()
  deskWindows[desktopIndex()]={app,title,dockOrder:nextDockWindow++,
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

function dockDevice(id){
  const hint=dockStatus[id],label=previewWsl?'Open Windows '+hint+' settings':hint
  const symbol=id==='volume'&&values.muted?'mute':id==='wifi'&&!values.wifi?'wifi_off':dockItemSymbols[id]
  const face=id==='clock'?sampleClock.slice(0,5):glyph(symbol)
  return `<button class="dock-control" data-dock="${id}" aria-label="${esc(label)}" data-tooltip="${esc(label)}" aria-haspopup="dialog" aria-expanded="false">${face}</button>`
}

function openDockDevice(trigger,id){
  if(previewWsl){toast(trigger.getAttribute('aria-label'));return}
  if(id==='wifi'||id==='bluetooth'){go(id==='wifi'?'connections':'bluetooth');return}
  if(id==='battery'||id==='clock'){values.systemTab=id==='clock'?3:2;go('system_panel');return}
  if(anchor===trigger){closeFlyout();return}
  const sound=id==='volume',key=sound?'systemVolume':'brightness'
  const mute=()=>values.muted?'Unmute this computer':'Mute this computer'
  const panel=optionList
  closeFlyout(false)
  panel.classList.remove('dock-desktop-menu')
  panel.setAttribute('role','dialog')
  panel.setAttribute('aria-label',dockStatus[id])
  panel.style.minWidth=''
  panel.style.maxHeight=''
  panel.innerHTML=level(key,dockStatus[id],sound?0:1)+
    '<div class="row">'+(sound?round('data-mute-computer',mute(),values.muted?'mute':'volume'):'')+
    button(sound?'Sound settings':'Power settings','data-device-settings','settings','tint')+'</div>'
  const input=panel.querySelector('input')
  input.oninput=()=>{
    values[key]=Number(input.value)
    panel.querySelector('output').textContent=input.value+'%'
    input.closest('.range').style.setProperty('--fraction',(input.value-input.min)/(input.max-input.min))
  }
  if(sound)panel.querySelector('[data-mute-computer]').onclick=event=>{
    values.muted=!values.muted
    const art=glyph(values.muted?'mute':'volume')
    event.currentTarget.innerHTML=art
    world.querySelector('[data-dock=volume]').innerHTML=art
    event.currentTarget.setAttribute('aria-label',mute())
  }
  panel.querySelector('[data-device-settings]').onclick=()=>{
    closeFlyout(false)
    values.systemTab=sound?1:2
    go('system_panel')
  }
  openWorkspaceDialog(trigger,panel,input)
}

function showMoreDockItems(trigger){
  const parked=[...trigger.closest('.app-dock').querySelectorAll('.dock-control[hidden]')]
  const labels=parked.map(b=>b.dataset.windowTask!==undefined?sampleName(deskOpenWindows()[Number(b.dataset.windowTask)]):
    b.dataset.workspace?workspaceTitle(Number(b.dataset.workspace)):dockName(b.dataset.dock))
  const art=parked.map(b=>b.dataset.workspace?icon('laptop'):b.querySelector('.badge,.sym')?.outerHTML||icon('clock'))
  openOptions(trigger,'More dock items',labels,-1,index=>{
    const target=parked[index]
    if(target.hasAttribute('aria-haspopup')&&!target.hasAttribute('data-window-task'))dockMenu(trigger,target.dataset.dock)
    else target.click()
  },art)
  if(flyout!==optionList)return
  const forward=event=>{
    if(event.type==='keydown'&&event.key!=='ContextMenu'&&!(event.shiftKey&&event.key==='F10'))return
    event.preventDefault()
    closeFlyout(false)
    dockWindowMenu(trigger,parked[Number(event.currentTarget.dataset.parked)])
  }
  ;[...optionList.querySelectorAll('button')].forEach((row,i)=>{
    if(!parked[i].hasAttribute('data-window-task'))return
    row.dataset.parked=i
    row.oncontextmenu=forward
    row.onkeydown=forward
  })
}

function dockButton(id,title='',art='',kind=''){
  const menu=['projects','window_settings','more'].includes(id)
  // One playing source, sampled from SoundSources._wave at the start of its cycle.
  if(id==='sound_sources')art=`<svg class="sym" aria-hidden="true" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2.65">
    <path d="M3 7.4v9.2M7.5 4.8v14.4M12 8.4v7.2M16.5 4.5v15M21 7.7v8.6"/></svg>`
  const label={projects:'Desktop options · '+desktopTitle(),
    window_settings:'Window layout · '+layouts[deskLayout()]+' · '+desktopKeyLabel('layout'),
    launcher:'Launcher · '+desktopKeyLabel('launcher'),
    focus_mode:'Resume the game · '+desktopKeyLabel('focus'),
    system_panel:'Open the system tray and controls',more:'More dock items'}[id]||dockName(id)
  const action=menu?'aria-haspopup="'+(id==='projects'?'dialog':'listbox')+'" aria-expanded="false"':id==='focus_mode'?'data-act="toggleWorkFocus"':'data-go="'+id+'"'
  return `<button class="dock-control ${kind}" data-dock="${id}" ${action} aria-label="${esc(label)}" data-tooltip="${esc(label)}">
    ${art||glyph(dockSymbols[id]||shortcutIcon(id))}
    ${title?'<span class="dock-label">'+esc(title)+'</span>':''}
    </button>`
}

function locationButton(walking){
  const places=dockPlaces(),place=places.find(p=>p.id===values.location)||places[0]
  const label=commands.travelDestinations().find(destination=>destination.id===values.locationInstance)?.name||place.name
  let key=desktopBinding('back')==='off'?'':desktopKeyLabel('back')
  if(previewWsl)key=key.replace(/^Win \+ /,usesCtrlAltAlias()?'Ctrl + Alt + ':'Super + ')
  const title=walking?'Choose location · '+label:'Return to '+label+(key?' · '+key:'')
  const action=walking?'aria-haspopup="listbox" aria-expanded="false"':'data-go="hud"'
  const contextHint=walking?'':'Right-click or press Shift + F10 to choose a location'
  const tooltip=contextHint?title+'\n'+contextHint:title
  return `<button type="button" class="dock-control dock-island" data-dock="hud" data-location-menu
    ${action} aria-label="${esc(title)}" data-tooltip="${esc(tooltip)}"
    ${contextHint?`aria-description="${esc(contextHint)}"`:''}>
    ${badge(place.art)}<span class="dock-label">${esc(label)}</span></button>`
}

function workspaceStrip(island,windows){
  const tabs=visibleWorkspaces(windows,false).map(number=>{
    const title=workspaceTitle(number),key=desktopKeyLabel('page'+number),active=!island&&number===workspaceNumber()
    const label=esc(values.dockdensity?String(number):workspaceDisplayName(number))
    return `<button type="button" class="dock-control workspace-chip" data-workspace="${number}"
      data-label="${label}"
      aria-label="${esc(active?title+', active, open workspace options':title)}" data-tooltip="${esc(title+(key?' · '+key:'')+(active?'\nClick for workspace options':''))}"
      ${active?'data-dock="projects" aria-current="true" aria-haspopup="dialog" aria-expanded="false"':''}><span>${label}</span>${active?icon(values.dockposition?'up':'down'):''}</button>`
  }).join('')
  return `<div class="dock-workspaces" role="group" aria-label="Workspaces">${tabs}</div>`
}

function dockTask(sample,index,island){
  const active=!island&&sample===deskWindow()&&visibleDeskWindow(),minimized=sample.state==='minimized'
  const id=sampleApp(sample),title=sampleName(sample)
  const label=(minimized?'Restore ':active?'Minimize ':'Focus ')+title+' · '+workspaceTitle(sample.workspace)+appKeyTip(id)
  return `<button type="button" class="dock-control dock-task" data-dock="${esc(sample.app)}" data-window-task="${index}"
    aria-label="${esc(label)}" data-tooltip="${esc(label+'\nRight-click or Shift + F10 for window actions')}" aria-haspopup="listbox" aria-expanded="false" ${active?'aria-current="true"':''} ${minimized?'data-minimized':''}>
    ${badge(gameData.launcher.badges[id]||shortcutIcon(sample.app))}${values.dockapptitles===1?'':`<span class="dock-label">${esc(title)}</span>`}</button>`
}

function dockWindows(windows){
  return windows.filter(window=>window.workspace===workspaceNumber())
    .sort((a,b)=>(a.dockOrder||0)-(b.dockOrder||0))
}

function cycleDockWindow(step){
  const order=dockWindows(deskOpenWindows())
  if(!order.length)return
  const current=order.indexOf(deskWindow())
  const next=current<0?(step<0?order.length-1:0):(current+step+order.length)%order.length
  selectSampleWindow(order[next])
  changeDeskWindow('raise')
}

function appDock(editing=false,island=view==='hud'){
  if(!values.showDock&&!editing)return ''
  const windows=deskOpenWindows()
  const controls=lists.dock.flatMap(id=>{
    if(island&&['sound_sources','stats'].includes(id))return []
    if(editing&&(id==='focus_mode'&&history.at(-1)?.view!=='desktop'||id==='stats'&&!(values.watch&&values.watchPlugin)))return []
    if(id==='focus_mode'&&(island||!workFocus))return []
    if(id==='applications')return dockWindows(windows).map(sample=>dockTask(sample,windows.indexOf(sample),island))
    if(id==='divider')return ['<i class="dock-rule" aria-hidden="true"></i>']
    if(id==='splitter')return [null]
    if(id==='projects')return windows.length?[workspaceStrip(island,windows)]:[]
    if(id==='hud')return [locationButton(island)]
    if(id==='window_settings')return [dockButton(id,'',icon(layouts[deskLayout()].toLowerCase()))]
    if(id==='launcher')return windows.length?[]:[dockButton(id,'',icon('plus'),'dock-new')]
    if(dockStatus[id])return [dockDevice(id)]
    if(!available(id))return []
    if(!dockSymbols[id])return [dockButton(id,name(id),badge(shortcutIcon(id)),'dock-shortcut')]
    return [dockButton(id)]
  })
  const divider=markup=>markup.includes('dock-rule')
  const groups=[[]]
  for(const item of controls){
    if(item===null)groups.push([])
    else groups.at(-1).push(item)
  }
  const sections=groups.flatMap(group=>{
    const first=group.findIndex(item=>!divider(item))
    if(first<0)return []
    const last=group.findLastIndex(item=>!divider(item))
    const items=group.filter((item,i)=>!divider(item)||(i>first&&i<last&&!divider(group[i-1])))
    return [`<div class="dock-group">${items.join('')}</div>`]
  })
  if(!sections.length)return ''
  const mode=editing?'editor-preview':island?'island':['reserved','overlay','auto-hide'][values.dockvisibility]
  return `<nav aria-label="Desktop dock" class="app-dock ${values.dockposition?'below':'above'} ${mode}">
    <div class="dock-strip">${sections.join('')}</div></nav>`
}

function dockMenu(trigger,id=trigger.dataset.dock){
  if(id==='more')return showMoreDockItems(trigger)
  if(dockStatus[id])return openDockDevice(trigger,id)
  if(id==='hud'){
    const all=commands.travelDestinations(),here=all.find(place=>place.id===values.locationInstance)
    const kinds=new Set()
    const places=here?[here]:[]
    for(const place of all){
      if(kinds.has(place.kind))continue
      kinds.add(place.kind)
      if(place!==here)places.push(place)
    }
    const labels=places.map(place=>place.name).concat('All locations')
    const artwork=places.map(place=>badge(dockPlaces().find(type=>type.id===place.kind).art)).concat(icon('location'))
    openOptions(trigger,'Choose location',labels,here?0:-1,
      i=>i===places.length?go('islands'):commands.visitDestination(places[i].id),artwork)
    if(flyout===optionList){
      places.forEach((place,i)=>{optionList.children[i].dataset.dockDestination=place.id})
      optionList.lastElementChild.dataset.allLocations=''
    }
  }else if(id==='projects'){
    const links=[['Rename workspace',()=>renameWorkspace(trigger),'edit',''],
      ['Focus mode',toggleWorkFocus,'moon',desktopKeyLabel('focus')],
      ['Keyboard shortcuts',()=>go('keys'),'keyboard',desktopKeyLabel('keys')],
      ['Customize dock',()=>go('dock_settings'),'sliders',''],
      ['Window layout',()=>go('window_settings'),'settings',layouts[values.defaultLayout]]]
    const firstComputer=links.length
    computers.forEach((label,index)=>{
      if(index===desktopIndex()||!deskOpenWindows(index).length)return
      links.push([label,()=>{
        values.desk=index
        showWorkspace(deskWindow().workspace)
      },'laptop',''])
    })
    openOptions(trigger,'Desktop options',links.map(([label])=>label),-1,
      i=>links[i][1](),links.map(([, ,art])=>icon(art)),menu=>{
        const buttons=[...menu.querySelectorAll('button')]
        buttons[firstComputer]?.insertAdjacentHTML('beforebegin','<small>Switch computer</small>')
        links.forEach((action,index)=>{
          if(action[3])buttons[index].insertAdjacentHTML('beforeend','<small>'+esc(action[3])+'</small>')
        })
        const focus=buttons[1]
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

function dockWindowMenu(button,task=button){
  const sample=deskOpenWindows()[Number(task.dataset.windowTask)]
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

function arrangeDock(dock,width,titleWidth){
  dock.classList.remove('short','compact','numbered','full-width')
  dock.style.width=''
  dock.querySelectorAll('.dock-center,[data-dock=more]').forEach(el=>el.remove())
  const strip=dock.querySelector('.dock-strip')
  const groups=[...strip.children],controls=[...strip.querySelectorAll('.dock-control')]
  for(const b of controls){
    b.hidden=false
    b.style.minWidth=''
    if(b.dataset.workspace)b.querySelector('span').textContent=b.dataset.label
  }
  const separate=()=>{
    for(const group of groups){
      group.classList.remove('stretched')
      let seen=false,divider=null
      for(const item of group.children){
        if(item.matches('.dock-rule')){item.hidden=true;divider=item;continue}
        if(item.matches('.dock-workspaces'))item.hidden=![...item.children].some(b=>!b.hidden)
        if(item.hidden)continue
        if(seen&&divider)divider.hidden=false
        seen=true;divider=null
      }
      group.hidden=!seen
    }
  }
  separate()
  const auto=values.dockapptitles===2,full=!!values.dockwidth,small=!!values.dockdensity
  const limit=width-(full?paintMetric('GAP'):0)
  if(auto&&(small||full||dock.offsetWidth>titleWidth))dock.classList.add('short')
  if(small||dock.offsetWidth>limit)dock.classList.add('compact')
  if(small||dock.offsetWidth>limit){
    dock.classList.add('numbered')
    for(const b of controls.filter(b=>b.dataset.workspace))b.querySelector('span').textContent=b.dataset.workspace
  }
  const tasks=controls.filter(b=>b.hasAttribute('data-window-task'))
  if(dock.offsetWidth>limit){
    const more=dockButton('more','',icon('more'))
    ;(tasks.at(-1)||controls.at(-1)).insertAdjacentHTML('afterend',more)
    const slot=Math.max(...tasks.map(b=>b.offsetWidth))
    for(const task of tasks)task.style.minWidth=slot+'px'
    const priority=b=>b.matches('[aria-current]')?95:b.dataset.workspace?40:
      b.hasAttribute('data-window-task')?[80,55,55][tasks.indexOf(b)]||0:
      ({hud:90,launcher:90,focus_mode:90,window_settings:75,clock:70,wifi:60,volume:60,sound_sources:50,system_panel:50})[b.dataset.dock]||30
    for(const b of [...controls].reverse().sort((a,b)=>priority(a)-priority(b))){
      if(dock.offsetWidth<=limit)break
      b.hidden=true
      separate()
    }
  }
  if(!full)return
  const visible=groups.filter(g=>!g.hidden)
  const spring=document.createElement('span')
  spring.className='dock-center'
  if(visible.length>1)visible[1].before(spring)
  else{
    const group=visible[0]
    const left=[...group.querySelectorAll(':scope > :is(.dock-task,.dock-workspaces,[data-dock=launcher],[data-dock=more])')].at(-1)
    if(left)left.after(spring)
    else group.prepend(spring)
    group.classList.add('stretched')
  }
  dock.classList.add('full-width')
  dock.style.width=width+'px'
  const active=tasks.find(task=>task.hasAttribute('aria-current'))
  if(visible.length===1&&auto&&active){
    const mid=dock.getBoundingClientRect().left+dock.getBoundingClientRect().width/2
    const rect=spring.getBoundingClientRect(),radius=Math.min(mid-rect.left,rect.right-mid)
    if(radius>paintMetric('SHORT')/2){
      const label=document.createElement('span')
      label.style.width=(radius*2/dock.getBoundingClientRect().width*100)+'%'
      label.textContent=deskTaskName()
      spring.append(label)
    }
  }
}

let lastDockIsland
function fitDock(){
  const dock=world.querySelector('.app-dock')
  if(!dock)return
  const compact=!!values.dockdensity||body.hasAttribute('data-compact-hud')
  dock.classList.toggle('small-dock',compact)
  const size=(path,max)=>Math.min(appliedStock('desktop.dock.'+path),compact?paintMetric(max):Infinity)
  const cell=size('item_size_px','MINI')
  const measure={
    '--cell':cell,'--art':Math.min(cell-4,size('app_icon_px','ICON_MD')),
    '--tool-size':Math.min(cell-4,size('tool_icon_px','ICON_MD')),
    '--dock-pad':size('vertical_padding_px','XS'),'--dock-gap':size('item_gap_px','XXS'),
  }
  for(const [key,value] of Object.entries(measure))dock.style.setProperty(key,value+'px')
  const motion=values.motion||values.hudStyle===4?0:appliedStock('ui.motion.duration_scale')
  dock.style.setProperty('--dock-show-time',values.returnMs*motion+'ms')
  dock.style.setProperty('--dock-hide-time',values.exitMs*motion+'ms')
  dock.toggleAttribute('data-fade',values.hudStyle===3)
  dock.style.setProperty('--dock-hide-delay',gameData.desktopDock.hideDelay+'ms')
  const scale=view==='dock_settings'?(nativeCanvasScale()||Math.min(1,Math.max(.6,innerWidth/gameData.menu.minimumWindow[0]))):1
  dock.style.setProperty('--dock-preview-scale',scale)
  dock.style.setProperty('--dock-caption',scale*paintMetric('CAPTION')<paintMetric('MICRO')?'var(--library-name)':'var(--library-caption)')
  const available=innerWidth/scale-2*paintMetric('SM')
  const fit=Math.min(available,innerWidth*gameData.desktopDock.widthFraction/scale)
  const width=values.dockwidth||view==='desktop'?available:fit
  arrangeDock(dock,width,fit)
  const top=dock.classList.contains('above'),island=dock.classList.contains('island')
  const spacing=name=>parseFloat(token(name))||0
  const appEdge=appliedStock('desktop.dock.app_edge_margin_px')
  const islandSetting=appliedStock('desktop.dock.edge_margin_px')
  const islandEdge=islandSetting>=0?islandSetting:Math.max(0,spacing(top?'top-shortcut-top':'bottom-shortcut-bottom')+
    (spacing(top?'settings-shortcut-size':'bottom-shortcut-size')-dock.offsetHeight)/2)
  const edge=view==='dock_settings'||(island&&values.dockwidth&&islandSetting<0)?paintMetric('SM'):island?islandEdge:appEdge
  dock.style.setProperty('--edge-space',edge+'px')
  if(lastDockIsland!==undefined&&lastDockIsland!==island&&view!=='dock_settings'&&values.hudStyle<3){
    dock.dataset.edgeMotion=''
    body.style.setProperty('--dock-shift',((island?appEdge-islandEdge:islandEdge-appEdge)*(top?1:-1))+'px')
    body.style.setProperty('--dock-shift-time',(island?values.returnMs:values.exitMs)*motion+'ms')
  }
  if(view!=='dock_settings')lastDockIsland=island
  dock.classList.remove('own-row')
  if(dock.classList.contains('island')&&!values.dockposition){
    const margin=parseFloat(token('menu-gap'))
    const left=(innerWidth-dock.offsetWidth)/2,right=left+dock.offsetWidth,bottom=edge+dock.offsetHeight
    const controls=all('.reference-row,.hud-corner.top,#resume').filter(control=>control.getClientRects().length)
    dock.classList.toggle('own-row',controls.some(control=>{
      const box=control.getBoundingClientRect()
      return box.left-margin<right&&box.right+margin>left&&box.top-margin<bottom&&box.bottom+margin>edge
    }))
  }
  body.style.setProperty('--dock-clearance',edge+dock.offsetHeight+'px')
  body.style.setProperty('--dock-pocket-shift',!top&&island?
    Math.max(0,edge+dock.offsetHeight+paintMetric('SNUG')-spacing('quickbar-bottom'))+'px':'0px')

}

function desktopWindowMarkup(){
  if(!visibleDeskWindow())return ''
  const sample=deskWindow(),frame=sample.state==='maximized'?'maximized':layouts[deskLayout()].toLowerCase()
  const circles=windowValue('button_face_px',stockApplied)>0,maximized=sample.state==='maximized'
  const controls=[['visit','visor',spatialAction()],['minimized',circles?'window_minimize':'minus','Minimize'],
    [maximized?'open':'maximized',maximized?'window_restore':'window_maximize',maximized?'Restore window':'Maximize window'],
    ['closed','close','Close app']]
  const header=controls.map(([action,symbol,label])=>round(`data-desktop-window="${action}"${action==='visit'?'':' data-window-control'}`,label,symbol)).join('')
  const app=screens.get(launcherRoutes[deskTask()]||deskTask())
  const margin=appliedStock('desktop.layout.margin_px')
  const border=appliedStock('desktop.windows.show_border')?appliedStock('desktop.windows.border_width_px'):0
  const radius=appliedStock('desktop.windows.corner_radius_px')
  const borderColor=resolveStockColor(stockByPath.get('desktop.windows.border_color'),appliedStock('desktop.windows.border_color'))
  const shadow=appliedStock('desktop.windows.show_shadow')?' data-shadow':''
  const title=appliedStock('desktop.windows.show_title_bar')?'':' no-title'
  return `<section class="desktop-sample-window ${frame}${title}"${shadow} style="--desktop-margin:${margin}px;--desktop-frame-width:${border}px;--desktop-frame-radius:${radius}px;--desktop-window-border:${borderColor}" aria-label="${esc(deskTaskName())}">
    <header>${badge(shortcutIcon(deskTask()))}<b>${esc(deskTaskName())}</b>${header}</header>
    <div class="desktop-sample-content">${app?.draw?.()||''}</div></section>`
}
