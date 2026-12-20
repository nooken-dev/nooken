// Keep the shared desktop's sample windows and layout across islands.
const computers=['Work','Home']
const desktopIndex=()=>routeAvailable('projects')?values.desk:computers.length
const desktopTitle=()=>computers[desktopIndex()]||'Desktop'
const deskTask=()=>desktopIndex()===1?'browser':'t3'
const windowNames=['','','']
const workspaceNumbers=[1,1,1]
const deskTaskName=()=>windowNames[desktopIndex()]||name(deskTask())
const deskLayoutKey=()=>routeAvailable('projects')?'deskLayout':'sharedDeskLayout'
const deskLayout=()=>values[deskLayoutKey()]?values[deskLayoutKey()]-1:values.defaultLayout
const dockSymbols={projects:'desktop',launcher:'plus',system_panel:'sliders',
  sound_sources:'volume',stats:'clock',pip_activity:'agent',focus_mode:'moon'}

function dockButton(id,title='',art='',kind=''){
  const menu=['projects','window_settings','more'].includes(id)
  const current=id==='hud'&&view==='hud'
  const label=id==='projects'?desktopTitle()+' · '+dockName(id):
    id==='more'?'More shortcuts':current?'On the island':dockName(id)
  const action=menu?'aria-haspopup="listbox" aria-expanded="false"':'data-go="'+id+'"'
  return `<button class="dock-control ${kind}" data-dock="${id}" ${action} aria-label="${esc(label)}"
    ${current?'aria-current="location" aria-disabled="true" tabindex="-1"':''}>
    ${art||glyph(dockSymbols[id]||shortcutIcon(id))}
    ${title?'<span class="dock-label">'+esc(title)+'</span>':''}
    ${id==='projects'?icon(values.dockposition?'up':'down'):''}
    ${tooltip(label)}</button>`
}

function appDock(){
  if(!values.showDock)return ''
  const island=view==='hud'
  const items=lists.dock.flatMap(id=>{
    if(island&&['sound_sources','pip_activity','stats','focus_mode'].includes(id))return []
    if(id==='windows')return lists.dock.includes(deskTask())?[]:[deskTask()]
    return id==='projects'||available(id)?[id]:[]
  })
  if(!items.some(id=>id!=='divider'))return ''
  const controls=items.map((id,i)=>{
    if(id==='divider')return i&&i<items.length-1&&items[i-1]!=='divider'?'<i class="dock-rule" aria-hidden="true"></i>':''
    if(id==='projects')return dockButton(id,desktopTitle(),icon('desktop'),'dock-work')
    if(id==='hud')return dockButton(id,'Island',badge('dock_island'),'dock-island')
    if(id==='window_settings')return dockButton(id,'',icon(layouts[deskLayout()].toLowerCase()))
    if(id==='launcher')return dockButton(id,'',icon('plus'),'dock-new')
    if(!dockSymbols[id])return dockButton(id,id===deskTask()?deskTaskName():name(id),badge(shortcutIcon(id)),'dock-task')
    return dockButton(id)
  })
  const mode=island?'island':['reserved','overlay','auto-hide'][values.dockvisibility]
  const more=dockButton('more','',icon('more'),'dock-more')
  controls.splice(items.at(-1)==='hud'?-1:items.length,0,more)
  return `<nav aria-label="Desktop dock" class="app-dock ${values.dockposition?'below':'above'} ${mode}">
    ${controls.join('')}</nav>`
}

function dockMenu(button){
  const id=button.dataset.dock
  if(id==='projects'){
    const links=[['Focus mode','focus_mode','moon'],['Keyboard shortcuts','keys','keyboard'],
      ['Customize dock','dock_settings','sliders'],['Window layout','window_settings','settings']]
    const profiles=routeAvailable('projects')?computers:[]
    const pages=Array.from({length:10},(_,i)=>String(i+1))
    if(profiles.length)links.unshift(['Corners','projects','work'])
    const endOfProfiles=pages.length+profiles.length
    openOptions(button,dockName(id),[...pages,...profiles,...links.map(([label])=>label)],
      workspaceNumbers[desktopIndex()]-1,i=>{
        if(i<pages.length)workspaceNumbers[desktopIndex()]=i+1
        else if(i<endOfProfiles)values.desk=i-pages.length
        else return go(links[i-endOfProfiles][1])
        render(false,'[data-dock="projects"]')
      },[...pages.map(()=>''),...profiles.map(()=>icon('desktop')),...links.map(([, ,art])=>icon(art))],menu=>{
        const buttons=[...menu.querySelectorAll('button')]
        menu.insertAdjacentHTML('afterbegin',`<div class="dock-menu-heading" aria-hidden="true"><strong>Workspaces</strong><span>${esc(desktopTitle())}</span></div><div class="dock-pages" role="group" aria-label="Workspaces"></div>`)
        const grid=menu.querySelector('.dock-pages')
        for(const [i,tile] of buttons.slice(0,pages.length).entries()){
          tile.setAttribute('aria-label','Workspace '+pages[i])
          tile.querySelector('.mark')?.remove()
          grid.append(tile)
        }
        if(profiles.length){
          grid.insertAdjacentHTML('afterend','<div class="dock-menu-heading" aria-hidden="true"><strong>Computers</strong></div>')
        }
      })
  }else if(id==='window_settings'){
    openOptions(button,'Window layout',layouts,deskLayout(),i=>{
      values[deskLayoutKey()]=i+1
      render(false,'[data-dock="window_settings"]')
    },layouts.map(label=>icon(label.toLowerCase())))
  }else if(id==='more'){
    const extra=[...button.parentNode.querySelectorAll('[data-dock][hidden]')]
    openOptions(button,'More shortcuts',extra.map(b=>b.getAttribute('aria-label')),-1,
      i=>go(extra[i].dataset.go),extra.map(b=>b.firstElementChild.outerHTML))
  }
}
world.addEventListener('click',event=>{
  const button=event.target.closest('[data-dock][aria-haspopup]')
  if(button)dockMenu(button)
})

// Fit the space between the actual HUD corners, including customized shortcuts.
// Keep full-size targets. Shed labels first, then move extra tools into More.
function fitDock(){
  const dock=world.querySelector('.app-dock')
  if(!dock)return
  const edge=appliedStock('desktop.dock.edge_margin_px')
  dock.style.setProperty('--edge-space',edge+'px')
  let width=innerWidth-24
  if(view==='hud'&&!values.dockposition){
    const left=world.querySelector('.hud-home').getBoundingClientRect().right
    const right=world.querySelector('.hud-corner.top').getBoundingClientRect().left
    const slot=innerWidth-2*Math.max(left,innerWidth-right)-22
    dock.classList.toggle('own-row',slot<350)
    if(slot>=350)width=slot
  }
  const more=dock.querySelector('.dock-more')
  for(const item of dock.children)item.hidden=item===more
  dock.classList.remove('short','compact','overflow')
  if(dock.offsetWidth>width)dock.classList.add('short')
  if(dock.offsetWidth>width)dock.classList.add('compact')
  if(dock.offsetWidth>width){
    dock.classList.add('overflow')
    more.hidden=false
    const extras=[...dock.querySelectorAll('[data-go]:not(.dock-new,.dock-island)')].reverse()
    while(dock.offsetWidth>width&&extras.length)extras.shift().hidden=true
  }
  body.style.setProperty('--dock-clearance',edge+dock.offsetHeight+'px')
  for(const button of dock.querySelectorAll('button:not([hidden])')){
    const tip=button.querySelector('.hud-tip'),x=button.getBoundingClientRect().left+button.offsetWidth/2
    const margin=tip.offsetWidth/2+8
    tip.style.setProperty('--tip-shift',bound(x,margin,innerWidth-margin)-x+'px')
  }
}
