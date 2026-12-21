const computers=['Work','Home','Personal']
const desktopIndex=()=>routeAvailable('projects')?values.desk:computers.length
const desktopTitle=()=>computers[desktopIndex()]||'Desktop'
const workspaceNumbers=[1,1,1,1],lastWorkspace=[1,1,1,1]
const workspaceNames=workspaceNumbers.map(()=>['']),maxWorkspaces=10
const deskWindows=['t3','browser','','t3'].map(app=>({app,title:'',workspace:1,state:app?'open':'closed'}))
const deskWindow=()=>deskWindows[desktopIndex()]
const deskTask=()=>deskWindow().app
const deskTaskName=()=>deskWindow().title||name(deskTask())
const deskLayoutKey=()=>`deskLayout${desktopIndex()}`
const deskLayout=()=>values[deskLayoutKey()]?values[deskLayoutKey()]-1:values.defaultLayout
const workspaceNumber=()=>workspaceNumbers[desktopIndex()]
const workspaceName=number=>workspaceNames[desktopIndex()][number-1]||''
const workspaceTitle=number=>workspaceName(number)||'Workspace '+number
const workspaceDisplayName=number=>workspaceName(number)||String(number)
const dockSymbols={projects:'desktop',launcher:'plus',system_panel:'sliders',
  sound_sources:'volume',stats:'clock',pip_activity:'agent',focus_mode:'moon'}
let workFocus=true

function ensureWorkspaces(number){
  const names=workspaceNames[desktopIndex()]
  while(names.length<number)names.push('')
}

function switchWorkspace(number){
  const desk=desktopIndex()
  ensureWorkspaces(number)
  if(workspaceNumbers[desk]===number)return
  lastWorkspace[desk]=workspaceNumbers[desk]
  workspaceNumbers[desk]=number
}

function remapWorkspaces(position,previous=position){
  const desk=desktopIndex()
  workspaceNumbers[desk]=position(workspaceNumbers[desk])
  lastWorkspace[desk]=previous(lastWorkspace[desk])
  const window=deskWindow()
  window.workspace=position(window.workspace)
  if(window.previous)window.previous.workspace=position(window.previous.workspace)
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

function changeDeskWindow(action){
  const sample=deskWindow()
  if(action==='visit'){go('hud');return}
  if(action==='raise'){
    switchWorkspace(sample.workspace)
    if(sample.state==='minimized')sample.state='open'
  }else if(action==='closed'&&sample.previous){
    Object.assign(sample,sample.previous)
    delete sample.previous
  }else sample.state=action
  if(view!=='desktop')go('desktop')
  else render(false,'[data-window-task]')
}
commands.raiseDeskWindow=()=>changeDeskWindow('raise')
function openSampleWindow(app,title){
  const sample=deskWindow()
  sample.previous ||= {...sample}
  Object.assign(sample,{app,title,workspace:workspaceNumber(),state:'open'})
  go('desktop')
}
function restoreSampleApp(id){
  const app=deskTask()==='browser'?'chrome':deskTask()
  if(id!==app)return false
  if(deskWindow().state==='closed')deskWindow().state='open'
  changeDeskWindow('raise')
  return true
}

function dockButton(id,title='',art='',kind=''){
  const menu=['projects','window_settings'].includes(id)
  const current=id==='hud'&&view==='hud'
  const label={projects:dockName(id)+' · '+desktopTitle()+' · '+workspaceTitle(workspaceNumber()),
    window_settings:'Window layout · '+layouts[deskLayout()]+' · '+desktopKeyLabel('layout'),
    launcher:'Launcher · '+desktopKeyLabel('launcher'),
    focus_mode:'Resume the island · '+desktopKeyLabel('focus'),
    hud:current?'You are on the island':'Return to the island · '+desktopKeyLabel('back'),
    system_panel:'Open the system tray and controls'}[id]||dockName(id)
  const action=menu?'aria-haspopup="'+(id==='projects'?'dialog':'listbox')+'" aria-expanded="false"':id==='focus_mode'?'data-act="toggleWorkFocus"':'data-go="'+id+'"'
  return `<button class="dock-control ${kind}" data-dock="${id}" ${action} aria-label="${esc(label)}" data-tooltip="${esc(label)}"
    ${current?'aria-current="location" aria-disabled="true" tabindex="-1"':''}>
    ${art||glyph(dockSymbols[id]||shortcutIcon(id))}
    ${title?'<span class="dock-label">'+esc(title)+'</span>':''}
    ${id==='projects'?icon(values.dockposition?'up':'down'):''}
    </button>`
}

function dockTask(island){
  const sample=deskWindow()
  const active=!island&&visibleDeskWindow(),minimized=sample.state==='minimized'
  const id=dockTaskApp()
  const label=(minimized?'Restore ':active?'Minimize ':'Focus ')+deskTaskName()+' · '+workspaceTitle(sample.workspace)+appKeyTip(id)
  return `<button type="button" class="dock-control dock-task" data-dock="${esc(deskTask())}" data-window-task
    aria-label="${esc(label)}" data-tooltip="${esc(label+'\nRight-click for window actions')}" aria-haspopup="listbox" aria-expanded="false" ${active?'aria-current="true"':''} ${minimized?'data-minimized':''}>
    ${appIconWithKey(badge(shortcutIcon(deskTask())),id)}<span class="dock-label">${esc(deskTaskName())}</span>
    ${sample.workspace!==workspaceNumber()?`<small class="dock-window-workspace">${sample.workspace}</small>`:''}</button>`
}
const dockTaskApp=()=>deskTask()==='browser'?'chrome':deskTask()

function appDock(editing=false,island=view==='hud'){
  if(!values.showDock&&!editing)return ''
  const sample=deskWindow(),task=sample.state==='closed'?'':deskTask()
  const controls=lists.dock.flatMap(id=>{
    if(island&&['sound_sources','pip_activity','stats'].includes(id))return []
    if(editing&&(id==='focus_mode'&&history.at(-1)?.view!=='desktop'||id==='stats'&&!(values.watch&&values.watchPlugin)))return []
    if(id==='focus_mode'&&(island||!workFocus))return []
    if(id==='windows')return task&&!lists.dock.includes(task)&&!hiddenDockApps.has(task)?[dockTask(island)]:[]
    if(id===task)return [dockTask(island)]
    if(id==='divider')return ['<i class="dock-rule" aria-hidden="true"></i>']
    if(id==='projects')return [dockButton(id,workspaceDisplayName(workspaceNumber()),icon(desktopTitle()==='Personal'?'phone':'desktop'),'dock-work')]
    if(id==='hud')return [dockButton(id,'Island',badge('dock_island'),'dock-island')]
    if(id==='window_settings')return [dockButton(id,'',icon(layouts[deskLayout()].toLowerCase()))]
    if(id==='launcher')return [dockButton(id,'',icon('plus'),'dock-new')]
    if(!available(id))return []
    if(!dockSymbols[id])return [dockButton(id,name(id),badge(shortcutIcon(id)),'dock-shortcut')]
    return [dockButton(id)]
  })
  const divider=markup=>markup.includes('dock-rule')
  const standard=!editing&&JSON.stringify(lists.dock)===JSON.stringify(originalLists.dock)
  const items=standard?controls.filter((item,i)=>!divider(item)||i&&i<controls.length-1&&!divider(controls[i-1])):controls
  if(!items.length)return ''
  const mode=editing?'editor-preview':island?'island':['reserved','overlay','auto-hide'][values.dockvisibility]
  return `<nav aria-label="Desktop dock" class="app-dock ${values.dockposition?'below':'above'} ${mode}">
    <div class="dock-strip">${items.join('')}</div></nav>`
}

function dockMenu(trigger,focus=''){
  const id=trigger.dataset.dock
  if(id==='projects'){
    const links=[['Focus mode',toggleWorkFocus,'moon',desktopKeyLabel('focus')],
      ['Keyboard shortcuts',()=>go('keys'),'keyboard',desktopKeyLabel('keys')],
      ['Customize dock',()=>go('dock_settings'),'sliders',''],
      ['Window layout',()=>go('window_settings'),'settings',layouts[values.defaultLayout]]]
    const profiles=routeAvailable('projects')?[2,0,1].filter(i=>i===2||i===desktopIndex()||deskWindows[i].state!=='closed'):[]
    const names=workspaceNames[desktopIndex()]
    const pages=names.map((_,i)=>workspaceTitle(i+1))
    const add=pages.length<maxWorkspaces
    const profileStart=pages.length+Number(add)
    const endOfProfiles=profileStart+profiles.length
    openOptions(trigger,dockName(id),[...pages,...(add?['']:[]),...profiles.map(i=>computers[i]),...links.map(([label])=>label)],
      workspaceNumber()-1,i=>{
        if(i<pages.length){
          switchWorkspace(i+1)
          if(view==='desktop'&&!visibleDeskWindow())return go('launcher')
        }
        else if(add&&i===pages.length){
          ensureWorkspaces(pages.length+1)
          dockMenu(trigger,pages.length+1<maxWorkspaces?'[data-add-workspace]':'[data-workspace="10"]')
          return
        }else if(i<endOfProfiles)values.desk=profiles[i-profileStart]
        else return links[i-endOfProfiles][1]()
        render(false,'[data-dock="projects"]')
      },[...pages.map(()=>''),...(add?[icon('plus')]:[]),...profiles.map(i=>icon(i===2?'phone':'laptop')),
        ...links.map(([, ,art])=>icon(art))],menu=>{
        const dock=trigger.closest('.app-dock').getBoundingClientRect()
        menu.style.maxHeight=Math.max(dock.top,innerHeight-dock.bottom)-24+'px'
        const buttons=[...menu.querySelectorAll('button')]
        menu.insertAdjacentHTML('afterbegin',`<div class="dock-menu-heading"><strong>Workspaces</strong><span>${esc(desktopTitle())}</span></div><div class="dock-pages" role="group" aria-label="Workspaces"></div>`)
        const heading=menu.querySelector('.dock-menu-heading'),rows=menu.querySelector('.dock-pages')
        for(const [i,tile] of buttons.slice(0,pages.length).entries()){
          const number=i+1,sample=deskWindow(),count=sample.state!=='closed'&&sample.workspace===number?1:0
          const label=pages[i],key=desktopKeyLabel('page'+number)
          tile.setAttribute('aria-label',label)
          tile.dataset.workspace=number
          tile.dataset.tooltip=`${label}\n${count} window${count===1?'':'s'} · ${key}\nMove here · ${desktopKeyLabel('move'+number)}`
          if(count)tile.dataset.occupied=''
          tile.querySelector('.option-check,.mark')?.remove()
          tile.querySelector('span').innerHTML=`<strong>${esc(workspaceDisplayName(number))}</strong><small>${esc(key)}</small>`
          const row=document.createElement('div')
          row.className='dock-page-row'
          row.append(tile,
            workspaceAction('edit','Rename '+label,()=>renameWorkspace(trigger,number)),
            workspaceAction('up','Move '+label+' up',()=>moveWorkspace(number,-1),number===1),
            workspaceAction('down','Move '+label+' down',()=>moveWorkspace(number,1),number===pages.length),
            workspaceAction('trash','Remove '+label,()=>confirmRemoveWorkspace(trigger,number),pages.length===1))
          if(pages.length===1)row.lastElementChild.dataset.tooltip='Keep at least one workspace'
          rows.append(row)
        }
        if(add){
          const button=buttons[pages.length]
          button.setAttribute('aria-label','Add workspace')
          button.dataset.addWorkspace=''
          button.querySelector('.option-check')?.remove()
          button.lastElementChild.remove()
          heading.append(button)
        }
        if(profiles.length){
          rows.insertAdjacentHTML('afterend',`<div class="dock-menu-heading"><strong>Computers</strong>${button('Corners','data-dock-corners','work')}</div>`)
          menu.querySelector('[data-dock-corners]').onclick=()=>go('projects')
          buttons.slice(profileStart,endOfProfiles).forEach((row,index)=>{
            const profile=profiles[index],label=computers[profile],location=profile===2?'Personal desktop':'Seaside Studio',sample=deskWindows[profile]
            row.dataset.tooltip=label+'\n'+location
            row.setAttribute('aria-label','Switch to '+label)
            row.setAttribute('aria-selected',String(profile===desktopIndex()))
            row.querySelector(':scope > span:not(.option-check)').innerHTML=`<b>${esc(label)}</b><small>${esc(location)}</small>`
            row.insertAdjacentHTML('beforeend',`<small>${sample.state==='closed'?0:1}</small>`)
          })
        }
        buttons.slice(endOfProfiles).forEach((row,index)=>{
          if(links[index][3])row.insertAdjacentHTML('beforeend',`<small>${esc(links[index][3])}</small>`)
          if(index===0){
            row.dataset.tooltip=view==='desktop'&&workFocus?'Resume the island and game audio':'Pause the island and mute game audio'
            row.setAttribute('aria-selected',String(view==='desktop'&&workFocus))
          }
        })
        for(const button of menu.querySelectorAll('button')){
          button.tabIndex=0
          button.removeAttribute('role')
          if(button.getAttribute('aria-selected')==='true')button.setAttribute('aria-current','true')
          button.removeAttribute('aria-selected')
        }
      })
    if(focus&&flyout===optionList)optionList.querySelector(focus)?.focus()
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

function workspaceAction(symbol,label,action,disabled=false){
  const button=document.createElement('button')
  button.type='button'
  button.className='round'
  button.dataset.workspaceAction=symbol
  button.setAttribute('aria-label',label)
  button.innerHTML=icon(symbol)
  button.disabled=disabled
  button.onclick=action
  return button
}

function moveWorkspace(number,step){
  const names=workspaceNames[desktopIndex()],target=number+step
  const title=names[number-1]
  names[number-1]=names[target-1]
  names[target-1]=title
  remapWorkspaces(position=>position===number?target:position===target?number:position)
  returnToWorkspaces(target,target+step>0&&target+step<=names.length?(step<0?'up':'down'):'')
}

function returnToWorkspaces(number,action=''){
  closeFlyout(false)
  render(false,'[data-dock="projects"]')
  const row=`[data-workspace="${number}"]`
  dockMenu($('[data-dock="projects"]'),action?`${row} ~ [data-workspace-action="${action}"]`:row)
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

function confirmRemoveWorkspace(trigger,number){
  const names=workspaceNames[desktopIndex()]
  const neighbor=number<names.length?number+1:number-1
  const panel=$('#workspace-remove'),sample=deskWindow()
  const cancel=panel.querySelector('[data-workspace-cancel]')
  const message=`Remove “${workspaceTitle(number)}”?`
  panel.querySelector('p').textContent=message+(sample.workspace===number&&sample.state!=='closed'
    ?` Its open apps will move to “${workspaceTitle(neighbor)}”.`:'')
  cancel.onclick=()=>returnToWorkspaces(number,'trash')
  panel.querySelector('[data-workspace-confirm]').onclick=()=>{
    names.splice(number-1,1)
    const shift=position=>position>number?position-1:position
    remapWorkspaces(position=>shift(position===number?neighbor:position),position=>position===number?1:shift(position))
    returnToWorkspaces(Math.min(number,names.length))
  }
  openWorkspaceDialog(trigger,panel,cancel)
}

function renameWorkspace(trigger,number){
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
  const {state}=deskWindow(),maximized=state==='maximized'
  const items=state==='minimized'?[['Restore','up','raise','']]:[
    [maximized?'Restore layout':'Maximize',maximized?'collapse':'full',maximized?'open':'maximized',desktopKeyLabel('maximize')],
    ['Minimize','minus','minimized',desktopKeyLabel('minimize')],['View on the island','island','visit','']]
  items.push(['Close app','close','closed',desktopKeyLabel('close')])
  items.push(['App keyboard shortcut','keyboard','shortcut',appKey(dockTaskApp())])
  openOptions(button,'Window actions',items.map(([label])=>label),-1,
    index=>{
      const action=items[index][2]
      if(action==='shortcut'){
        const id=dockTaskApp()
        editAppKey(id,id==='chrome'?'Google Chrome':name(deskTask()),gameData.launcher.badges[id]||shortcutIcon(deskTask()))
      }else changeDeskWindow(action)
    },items.map(([,symbol])=>icon(symbol)))
  if(flyout!==optionList)return
  optionList.querySelectorAll('[role=option]').forEach((row,index)=>{
    const shortcut=items[index][3]
    if(shortcut)row.insertAdjacentHTML('beforeend',`<small>${esc(shortcut)}</small>`)
  })
  placeNear(optionList,button)
}

world.addEventListener('click',event=>{
  const control=event.target.closest('[data-dock][aria-haspopup]')
  if(control?.hasAttribute('data-window-task')){
    closeFlyout(false)
    changeDeskWindow(view==='desktop'&&visibleDeskWindow()?'minimized':'raise')
  }else if(control)dockMenu(control)
  const windowControl=event.target.closest('[data-desktop-window]')
  if(windowControl)changeDeskWindow(windowControl.dataset.desktopWindow)
})
world.addEventListener('contextmenu',event=>{
  const task=event.target.closest('[data-window-task]')
  if(!task)return
  event.preventDefault()
  dockWindowMenu(task)
})
world.addEventListener('keydown',event=>{
  const task=event.target.closest('[data-window-task]')
  if(!task||!(event.key==='ContextMenu'||event.shiftKey&&event.key==='F10'))return
  event.preventDefault()
  dockWindowMenu(task)
})
document.addEventListener('keydown',event=>{
  if(event.defaultPrevented||view!=='desktop'||flyout||modal.open||event.target.closest?.('input,textarea,[contenteditable],.desktop-window'))return
  const id=appForKey(event)
  if(!id)return
  event.preventDefault()
  if(!restoreSampleApp(id))showDemo(launcherEntries().find(item=>item.app===id)?.label||id)
})
world.addEventListener('pointermove',event=>{
  const dock=world.querySelector('.app-dock.auto-hide')
  if(!dock)return
  const edge=values.dockposition?innerHeight-event.clientY:event.clientY
  dock.classList.toggle('edge-reveal',edge<=gameData.desktopDock.revealEdge)
})
world.addEventListener('pointerleave',()=>world.querySelector('.app-dock.edge-reveal')?.classList.remove('edge-reveal'))

function fitDock(){
  const dock=world.querySelector('.app-dock')
  if(!dock)return
  const edge=appliedStock('desktop.dock.edge_margin_px')
  const cell=appliedStock('desktop.dock.item_size_px')
  const measure={
    '--edge-space':edge,'--cell':cell,'--art':Math.min(cell-4,appliedStock('desktop.dock.app_icon_px')),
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
  const controls=[['visit','visor','View on the island'],['minimized','minus','Minimize'],
    [sample.state==='maximized'?'open':'maximized',sample.state==='maximized'?'collapse':'full',sample.state==='maximized'?'Restore layout':'Maximize'],['closed','close','Close app']]
  const header=controls.map(([action,symbol,label])=>round(`data-desktop-window="${action}"`,label,symbol)).join('')
  const app=screens.get(deskTask())
  const margin=appliedStock('desktop.layout.margin_px')
  const border=appliedStock('desktop.windows.show_border')?appliedStock('desktop.windows.border_width_px'):0
  const radius=appliedStock('desktop.windows.corner_radius_px')
  return `<section class="desktop-sample-window ${frame}" style="--desktop-margin:${margin}px;--desktop-frame-width:${border}px;--desktop-frame-radius:${radius}px" aria-label="${esc(deskTaskName())}">
    <header>${badge(shortcutIcon(deskTask()))}<b>${esc(deskTaskName())}</b>${header}</header>
    <div class="desktop-sample-content">${app?.draw?.()||''}</div></section>`
}
