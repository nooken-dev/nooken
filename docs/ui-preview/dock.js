// The briefcase selects a project. This switcher selects a computer.
const computers=['Work','Home']
const deskLayout=()=>values.deskLayout?values.deskLayout-1:values.defaultLayout
const dockSymbols={projects:'desktop',launcher:'plus',quick_find:'find',system_panel:'sliders',
  sound_sources:'volume',stats:'clock',pip_activity:'agent',focus_mode:'moon'}
const dockPalm=`<svg class="dock-palm" aria-hidden="true" viewBox="0 0 56 46" stroke="#203c41" stroke-width="2.25" stroke-linejoin="round" stroke-linecap="round">
  <circle cx="42" cy="13" r="9" fill="#ffcf54"/>
  <path fill="#52cbd1" d="M2 36Q10 31 29 31T54 36Q53 43 28 44T2 36Z"/>
  <path fill="#ffdb81" d="M7 35Q11 26 26 26T47 35Q29 39 7 35Z"/>
  <path fill="#cc8243" d="M22 12Q31 20 30 30L23 31Q25 19 18 13Z"/>
  <path fill="#6fd760" d="M20 10Q9 -1 3 12Q12 10 18 14Q7 12 7 24Q15 18 22 15Q29 12 38 17Q38 7 24 10Q25 3 32 2Q22 0 20 10Z"/>
  <path fill="#37b680" d="M21 12Q14 16 18 24L22 16Q29 21 32 21Q32 13 21 12Z"/>
  <path fill="none" stroke="#fff7dc" stroke-width="2.5" d="M10 38L16 39M32 40L40 39"/>
</svg>`

function dockButton(id,title='',art='',kind=''){
  const menu=['projects','window_settings','more'].includes(id)
  const current=id==='hud'&&view==='hud'
  const label=id==='projects'?computers[values.desk]+' · '+dockName(id):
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
  // The island sample has one running app. Work Focus also has active status tools.
  const tasks=island?[values.desk?'browser':'t3']:['editor','browser']
  const items=lists.dock.flatMap(id=>{
    if(island&&['sound_sources','pip_activity','stats','focus_mode'].includes(id))return []
    if(id==='windows')return tasks.filter(task=>!lists.dock.includes(task))
    return available(id)?[id]:[]
  })
  if(!items.some(id=>id!=='divider'))return ''
  const controls=items.map((id,i)=>{
    if(id==='divider')return i&&i<items.length-1&&items[i-1]!=='divider'?'<i class="dock-rule" aria-hidden="true"></i>':''
    if(id==='projects')return dockButton(id,computers[values.desk],icon('desktop'),'dock-work')
    if(id==='hud')return dockButton(id,'Island',dockPalm,'dock-island')
    if(id==='window_settings')return dockButton(id,'',icon(layouts[deskLayout()].toLowerCase()))
    if(id==='launcher')return dockButton(id,'',icon('plus'),'dock-new')
    if(!dockSymbols[id])return dockButton(id,name(id),badge(shortcutIcon(id)),'dock-task')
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
    const destinations=['desktop','windows','projects','dock_settings']
    openOptions(button,'Computers & workspaces',[...computers,...destinations.map(name)],values.desk,i=>{
      if(i>=computers.length)return go(destinations[i-computers.length])
      values.desk=i
      render(false,'[data-dock="projects"]')
    },['desktop','desktop','work','grid','folder','sliders'].map(icon))
  }else if(id==='window_settings'){
    const destinations=['focus_mode','keys','dock_settings','window_settings']
    openOptions(button,'Window layout',[...layouts,...destinations.map(name)],deskLayout(),i=>{
      if(i>=layouts.length)return go(destinations[i-layouts.length])
      values.deskLayout=i+1
      render(false,'[data-dock="window_settings"]')
    },[...layouts.map(label=>label.toLowerCase()),'moon','keyboard','sliders','settings'].map(icon))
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
  if(view==='desktop')highlightWindow()
  for(const button of dock.querySelectorAll('button:not([hidden])')){
    const tip=button.querySelector('.hud-tip'),x=button.getBoundingClientRect().left+button.offsetWidth/2
    const margin=tip.offsetWidth/2+8
    tip.style.setProperty('--tip-shift',bound(x,margin,innerWidth-margin)-x+'px')
  }
}
function highlightWindow(){
  for(const task of world.querySelectorAll('.app-dock .dock-task')){
    if(task.dataset.go===(values.focusedApp||'editor'))task.setAttribute('aria-current','true')
    else task.removeAttribute('aria-current')
  }
}
function selectWindow(event){
  const pane=event.target.closest('.desk-window')
  if(!pane)return
  values.focusedApp=pane.querySelector('.window-bar [data-go]').dataset.go
  highlightWindow()
}
world.addEventListener('focusin',selectWindow)
world.addEventListener('pointerdown',selectWindow)
