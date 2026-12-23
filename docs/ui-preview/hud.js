// Camera and island hotspots share the same 16:9 crop at every window size.
const points=[
  [25,37,21,27,'islands','Enter Seaside Studio','house'],[18,61,14,15,'cinema','Tape deck TV','tv'],
  [34,64,8,11,'storage','Open chest','trunk'],[40,51,6,15,'worker_menu','View agent'],
  [61,56,8,19,'hermes','Open Hermes dashboard'],
  [63,50,15,19,'computer','Use desk','shore'],[75,50,7,13,'device_detail','Snapmaker U1','printer'],
  [75,62,6,10,'help','Nooken · Island guide'],[82,64,7,10,'storage','Open basket','basket'],
  [50,32,9,11,'build','Build'],[7,55,8,13,'browser','Browser','link']
]
const roverBindings=['walk_forward','walk_left','walk_backward','walk_right','arrow_forward','arrow_left','arrow_backward','arrow_right']
const moonPoints=()=>values.lunar==='rover'?[[50,62,19,31,'hud',gameData.moon.rover.exit,'','leaveRover']]:values.lunar==='cabin'?[
  [50,17,16,20,'computer','Use desk'],
  [88,60,14,22,'storage','Open shelf'],[50,89,20,12,'hud','Leave habitat','','moonLanding']
]:values.lunar==='far'?[[75,48,19,24,'hud','Enter lunar habitat','','moonEnter']]:[
  [34,45,21,26,'hud','Enter lunar habitat','','moonEnter'],
  [72,53,15,16,'hud',gameData.moon.rover.board,'','boardRover'],[86,56,9,22,'islands','Moon directory']
]
commands.previewMoonRover=()=>{
  if(!values.moonPlugin){go('moon_settings');return}
  $('.location-flight')?.remove()
  switchLocation('moon',values.officeFloor,'landing')
  go('hud')
  world.querySelector('[data-act="boardRover"]')?.focus({preventScroll:true,focusVisible:true})
}
commands.boardRover=()=>{
  if($('.location-flight'))return
  values.lunar='rover'
  redraw()
  const movement=roverBindings.slice(0,4).map(desktopBinding).filter(key=>key!=='off').join(' / ')
  const arrows=roverBindings.slice(4).map(desktopBinding).filter(key=>key!=='off')
  const arrowKeys=arrows.join(' ')==='Up Left Down Right'?'arrow keys':arrows.join(' / ')
  const keys=[movement,arrowKeys].filter(Boolean).join(' or ')
  if(keys)showToast(gameData.moon.rover.controls.replace('%s',keys),'location')
}
commands.leaveRover=()=>{
  values.lunar='landing'
  dismissToast()
  redraw()
}
function roverShortcut(assigned){
  if(assigned('interact')||assigned('use')&&held<0){
    commands.leaveRover()
    return true
  }
  if(!roverBindings.some(assigned))return false
  const scene=$('#scene')
  if(values.motion||systemMotion.matches||scene.querySelector('.lunar-drive'))return true
  const clip=document.createElement('video')
  clip.className='lunar-drive'
  clip.muted=clip.playsInline=true
  clip.setAttribute('aria-hidden','true')
  clip.src=gameData.moon.rover.drive
  clip.onended=clip.onerror=()=>clip.remove()
  scene.append(clip)
  clip.play().catch(()=>clip.remove())
  return true
}
const worldKeycap=()=>hudKeycap(desktopKeyHint('interact'),Infinity)
const floorFile=()=>awayFromIsland()||storedIn('floor_notes')||archiveEntries.has('floor_notes')?'':
  `<button class="bay-hit bay-floor-file" data-act="openDefaultFile:floor_notes" data-inspect-item="floor_notes"
    aria-label="${esc('Open '+pocketTitle('floor_notes'))}" style="left:68%;top:70%">
    ${pocketArt('floor_notes')}<span class="world-action" aria-hidden="true">${worldKeycap()}${esc('Open '+pocketTitle('floor_notes'))}</span></button>`
const officePoints=()=>values.officeFloor===1?[
  [26,13,15,20,'computer','Use desk'],[74,13,15,20,'computer','Use desk'],
  [50,35,24,18,'islands','Office directory'],
  [10,65,17,36,'islands','Elevator to 2 · Studio','',2],[90,65,17,36,'islands','Elevator to 2 · Studio','',2]
]:[
  [42,29,16,20,'computer','Use desk'],
  [77,32,16,21,'storage','Open shelf'],[82,68,20,21,'islands','Office directory'],
  [58,96,18,8,'islands','Elevator to 1 · Reception','',1]
]
let hermesActivity='idle',hermesSampleTimer
const hermesLabel=activity=>activity==='setup'?'Set up Hermes':activity==='attention'?'Respond to Hermes':'Open Hermes dashboard'
const hermesPortrait=activity=>gameData.hermes.portraits[activity==='setup'?'attention':activity]
const hermesStatus={idle:['Ready','agent'],thinking:['Thinking','agent'],working:['Using a tool','work'],speaking:['Writing a reply','edit'],setup:['Set up Hermes','help'],attention:['Respond to Hermes','help']}
const hermesHasHelpers=activity=>['thinking','working'].includes(activity)
const hermesMotion=()=>values.motion?' still':''
const hermesBadge=(activity,helper=false)=>{
  const [label,symbol]=hermesStatus[activity]
  return `<span class="hermes-status" aria-hidden="true">${icon(symbol)}<span><b>${helper?'Subagent · Hermes':'Hermes'}</b><small>${label}</small></span></span>`
}
const hermesHelpers=()=>hermesHasHelpers(hermesActivity)&&values.hermesPlugin?[[72,54],[50,69]].map(([x,y])=>
  `<button class="bay-hit hermes-visitor hermes-helper${hermesMotion()}" data-act="openHermesDashboard"
    aria-label="Open Hermes dashboard · Subagent" style="left:${x}%;top:${y}%;width:7.5%;height:18%">
    <img src="${hermesPortrait(hermesActivity)}" alt="">${hermesBadge(hermesActivity,true)}<span class="world-action" aria-hidden="true">${worldKeycap()}Open Hermes dashboard · Subagent</span></button>`).join(''):''
function showHermesActivity(activity){
  hermesActivity=activity
  const visitor=world.querySelector('.hermes-visitor:not(.hermes-helper)')
  if(!visitor)return
  const label=hermesLabel(activity)
  visitor.classList.toggle('hermes-setup',activity==='setup')
  visitor.classList.toggle('hermes-attention',activity==='attention')
  visitor.setAttribute('aria-label',label)
  visitor.querySelector('.world-action').lastChild.textContent=label
  visitor.querySelector('img').src=hermesPortrait(activity)
  visitor.querySelector('.hermes-status').outerHTML=hermesBadge(activity)
  const helpers=world.querySelector('.hermes-helpers')
  if(hermesHasHelpers(activity)){
    if(!helpers.querySelector('button:not(.departing)'))helpers.innerHTML=hermesHelpers()
    else helpers.querySelectorAll('button').forEach(child=>{
      child.querySelector('img').src=hermesPortrait(activity)
      child.querySelector('.hermes-status').outerHTML=hermesBadge(activity,true)
    })
  }else helpers.querySelectorAll('button:not(.departing)').forEach(child=>{
    if(values.motion||matchMedia('(prefers-reduced-motion:reduce)').matches){child.remove();return}
    child.disabled=true
    child.classList.add('departing')
    child.addEventListener('animationend',()=>child.remove(),{once:true})
  })
}
commands.openHermesDashboard=()=>toast('The official Hermes Webapp opens in Nooken’s hosted browser.')
function showHermesVisitor(){
  if(!values.hermesPlugin){go('hermes_settings');return false}
  if(awayFromIsland())switchLocation('island')
  go('hud')
  clearTimeout(hermesSampleTimer)
  return true
}
commands.hermesSetup=()=>{
  if(!showHermesVisitor())return
  showHermesActivity('setup')
}
commands.hermesActivity=()=>{
  if(!showHermesVisitor())return
  showHermesActivity('thinking')
  hermesSampleTimer=setTimeout(()=>{
    showHermesActivity('working')
    hermesSampleTimer=setTimeout(()=>{
      showHermesActivity('attention')
      toast('Hermes needs your attention in her dashboard.')
      hermesSampleTimer=setTimeout(()=>{
        showHermesActivity('speaking')
        toast('Hermes · The morning ferry is on time.')
        hermesSampleTimer=setTimeout(()=>showHermesActivity('idle'),3600)
      },2300)
    },1800)
  },1400)
}
const islandPoints=()=>onMoon()?moonPoints():inOffice()?[
  ...officePoints(), ...(hermesActivity==='idle'?[]:[[60,64,8,19,'hermes','Open Hermes dashboard']])
]:points
const hitTargets=()=>`<div class="hit-map">${islandPoints().filter(p=>routeAvailable(p[4])&&(p[4]!=='worker_menu'||!workerState.archived)&&(p[4]!=='hermes'||values.hermesPlugin)).map(([x,y,w,h,id,label,item,floor])=>{
  const hermes=id==='hermes', setup=hermes&&hermesActivity==='setup'
  const attention=hermes&&hermesActivity==='attention'
  if(hermes)label=hermesLabel(hermesActivity)
  const key=worldKeycap()
  return `<button class="bay-hit${hermes?' hermes-visitor'+hermesMotion():''}${setup?' hermes-setup':''}${attention?' hermes-attention':''}" ${floor?`data-act="${onMoon()?floor:'officeFloor:'+floor}"`:item==='basket'?'data-act="openStorage:basket"':hermes?'data-act="openHermesDashboard"':`data-go="${id}"`} ${id==='worker_menu'?'data-world-worker':''} ${item?`data-inspect-item="${item}"`:''} aria-label="${esc(label)}" style="left:${x}%;top:${y}%;width:${w}%;height:${h}%">${hermes?`<img src="${hermesPortrait(hermesActivity)}" alt="">${hermesBadge(hermesActivity)}`:''}<span aria-hidden="true" class="world-action">${key} ${esc(label)}</span></button>`
}).join('')}<div class="hermes-helpers">${hermesHelpers()}</div>${floorFile()}</div>`
function placeWorldHint(event){
  const target=event.target.closest('.bay-hit')
  if(!target)return
  const label=target.querySelector('.world-action')
  const {left,top,width}=target.getBoundingClientRect()
  const inset=parseFloat(token('tooltip-inset'))
  const center=bound(left+width/2,inset+label.offsetWidth/2,innerWidth-inset-label.offsetWidth/2)
  label.style.left=center-left+'px'
  label.classList.toggle('below',top<label.offsetHeight+inset)
}
document.addEventListener('pointerover',placeWorldHint)
document.addEventListener('focusin',placeWorldHint)
document.addEventListener('contextmenu',event=>{
  if(view!=='hud')return
  if(event.target.closest('.hermes-visitor')){event.preventDefault();commands.openHermesDashboard();return}
  const item=event.target.closest('[data-inspect-item]')
  if(item){
    event.preventDefault()
    const id=item.dataset.inspectItem
    if(inventoryBoxes.has(id)&&!groundItems.get(id)?.packed&&
      (['usb','shelf','basket','case','tea_table','workbench','book_divider','nas','sorter'].includes(inventoryKind(id))||inventorySpec(id).storage_fixture))
      commands.openStorage(id)
    else commands.item(id)
    return
  }
  if(!event.target.closest('[data-world-worker]'))return
  event.preventDefault()
  workerPointer=[event.clientX,event.clientY]
  go('worker_menu')
  world.querySelector('.worker-menu button')?.focus({preventScroll:true})
})
const tooltipAttr=label=>`data-tooltip="${esc(label)}"`
const editShortcutTip='Right-click or Shift + F10 to edit HUD shortcuts'
function openHudShortcutEditor(corner,id){
  values.corner=corner
  hudEditorFocus=id
  go('hud_shortcuts')
}
function openHudContext(event){
  if(event.defaultPrevented||view!=='hud'||guide||!closed||modal.open||flyout)return
  const shortcut=event.target.closest?.('.hud-corner [data-go],.hud-corner [data-more-hud],.hud-overflow [data-go]')
  const card=event.target.closest?.('.hud-left [data-widget]')
  if(!shortcut&&!card)return
  event.preventDefault()
  const corner=card?2:shortcut.closest('[data-hud-corner]').dataset.hudCorner==='top'?0:1
  const id=shortcut?.dataset.go||''
  if(shortcut?.hasAttribute('data-app-shortcut')){
    editAppKey(id,shortcutName(id),hudShortcutIcon(id),{corner,id})
    return
  }
  openHudShortcutEditor(corner,id)
}
document.addEventListener('contextmenu',openHudContext)
document.addEventListener('keydown',event=>{
  if(appContextKey(event)&&!event.repeat)openHudContext(event)
})

const notice=$('#notice')
const toastControls=['#book .sheet','#book .rail','#brand','#resume','#dock','#hints','dialog[open]',
  '.flyout:popover-open','.hud-overflow[open]','#sink-tip','.reference-row','.hud-corner','.widget-column',
  '.app-dock','.held-slot button','.inventory-row','.inventory-row kbd','#control-tooltip:popover-open','.world-action','.addon-status',
  '.fps-chip','.build-bar','.pocket-drop-card','.launcher-app-background','.sharing-indicator','.removable-drive'].join(',')
let toastFrame,toastTimer,toastAnimation
function dismissToast(){
  clearTimeout(toastTimer)
  cancelAnimationFrame(toastFrame)
  toastAnimation?.cancel()
  notice.hidden=true
}
function visibleOverlayRects(selector){
  return Array.from(document.querySelectorAll(selector),el=>
    getComputedStyle(el).visibility==='visible'?el.getBoundingClientRect():null)
    .filter(rect=>rect?.width&&rect.height)
}
function clearOverlayPosition(x,y,{width,height},rects,gap){
  const right=innerWidth-gap-width,bottom=innerHeight-gap-height
  if(right<gap||bottom<gap)return
  const origin=[bound(x,gap,right),bound(y,gap,bottom)]
  const xs=[origin[0]],ys=[origin[1]],obstacles=[]
  for(const rect of rects){
    const box={left:rect.left-gap,right:rect.right+gap,top:rect.top-gap,bottom:rect.bottom+gap}
    obstacles.push(box)
    for(const edge of [box.left-width,box.right])if(edge>=gap&&edge<=right)xs.push(edge)
    for(const edge of [box.top-height,box.bottom])if(edge>=gap&&edge<=bottom)ys.push(edge)
  }
  let best, distance=Infinity
  for(const top of ys)for(const left of xs){
    const score=(left-origin[0])**2+(top-origin[1])**2
    if(score>=distance||obstacles.some(box=>left<box.right&&left+width>box.left&&top<box.bottom&&top+height>box.top))continue
    best=[left,top]
    distance=score
  }
  return best
}
function placeToast(){
  const gap=parseFloat(token('toast-clearance'))
  const frame=book.getBoundingClientRect()
  const beside=Math.max(frame.left,innerWidth-frame.right)-2*gap
  const chrome=2*parseFloat(token('toast-inset'))+parseFloat(token('toast-gap'))+parseFloat(token('toast-icon'))
  const limit=2*parseFloat(token('toast-width'))+chrome
  const sideWidth=book.hasAttribute('data-native-book')&&beside>=paintMetric('PICKER')+chrome&&beside<limit?
    Math.floor(beside)+'px':''
  if(notice.style.maxWidth!==sideWidth)notice.style.maxWidth=sideWidth
  const size=notice.getBoundingClientRect()
  const pockets=world.querySelector('.held-slot button,.inventory-row')
  const shelf=pockets?.getBoundingClientRect()
  const x=innerWidth/2-size.width/2
  const y=(shelf?.height&&!pocketsOnTop()?shelf.top:innerHeight)-size.height-gap
  const best=clearOverlayPosition(x,y,size,visibleOverlayRects(toastControls),gap)
  if(!best)return false
  notice.style.left=best[0]+'px'
  notice.style.top=best[1]+'px'
  return true
}
function followToast(){
  notice.style.visibility=placeToast()?'visible':'hidden'
  toastFrame=requestAnimationFrame(followToast)
}
function showToast(message,symbol='check'){
  dismissToast()
  notice.innerHTML=glyph(symbol)+'<span>'+esc(message)+'</span>'
  notice.hidden=false
  followToast()
  const scale=values.motion||matchMedia('(prefers-reduced-motion: reduce)').matches?0:appliedStock('ui.motion.duration_scale')
  if(scale)toastAnimation=notice.animate([{opacity:0},{opacity:1}],{duration:170*scale,easing:token('expo')})
  const hold=message.length>55?'long_toast_seconds':'toast_seconds'
  toastTimer=setTimeout(()=>{
    const fade=1000*appliedStock('ui.motion.toast_fade_seconds')*scale
    if(fade){
      toastAnimation=notice.animate([{opacity:1},{opacity:0}],{duration:fade,easing:token('quart'),fill:'forwards'})
      toastAnimation.onfinish=dismissToast
    }else dismissToast()
  },1000*appliedStock('ui.motion.'+hold))
}

const hudKeycap=(key,limit=3)=>key&&key.length<=limit?'<kbd>'+esc(key)+'</kbd>':''
function tileButton(id,showKey=false,labelled=false){
  const label=shortcutName(id)
  const titles={help:'Controls and shortcuts',
    system_panel:'System tray and controls',build:'Arrange and build',t3:'T3 Code'}
  const app=['calculator','t3'].includes(id)
  const hotkey=app?appKey(id):desktopKeyHint(id)
  const tip=[titles[id]||label,hotkey].filter(Boolean).join(' · ')+'\n'+(app?appShortcutHelp:editShortcutTip)
  const key=hudShortcutIcon(id)
  const control=key!=='selected_agent'&&(gameData.hudControlSymbols[key]||!badges[key])?' data-control-symbol':''
  const art=hudShortcutArt(key)
  return `<button class="hud-key" data-go="${id}"${control}${app?' data-app-shortcut':''}
    aria-label="${esc((titles[id]||label)+(app?appKeyTip(id):''))}" ${tooltipAttr(tip)}>${art}
    ${labelled?`<span>${esc(label)}</span>`:''}${app?appKeycap(id):!labelled&&showKey?hudKeycap(hotkey):''}</button>`
}
// Read the applied profile only. Draft changes stay in the Stock settings editor.
function shortcutTileSize(kind){
  const canvas=nativeCanvasScale()||1
  const compact=body.hasAttribute('data-compact-hud')
  const scale=(compact?1:bound(innerWidth/canvas/1920,.8,1))*values.iconSize/100
  const key='ui.hud.'+kind+'_shortcut_size_px'
  const size=compact&&!stockApplied.has(stockByPath.get(key).i)?paintMetric('ACTION'):appliedStock(key)
  const base=Math.round(size*scale)
  return Math.round(base*appliedStock('ui.sizing.control_scale'))*canvas
}
function fitHudSpacing(){
  const hud=key=>appliedStock('ui.hud.'+key+'_px')
  const scale=appliedStock('ui.sizing.spacing_scale')
  const spacing=n=>Math.round(n*scale)
  const gap=(key,metric)=>spacing(hud(key)<0?paintMetric(metric):hud(key))
  const automatic=Math.min(hud('bottom_shortcut_margin'),Math.round(innerWidth*.02))
  const setPx=(key,n)=>body.style.setProperty('--'+key,n+'px')
  const canvas=nativeCanvasScale()||1
  const compact=body.hasAttribute('data-compact-hud')
  const symbolSize=Math.round(paintMetric(compact?'ICON':'ICON_LG')*appliedStock('ui.sizing.icon_scale'))
  const symbolScale=(compact?1:bound(innerWidth/canvas/1920,.8,1))*values.iconSize/100
  setPx('hud-control-icon',Math.round(symbolSize*symbolScale)*canvas)
  setPx('hud-shortcut-corner',Math.round(paintMetric('R_CARD')*appliedStock('ui.sizing.corner_scale'))*canvas)
  setPx('bottom-shortcut-size',shortcutTileSize('bottom'))
  setPx('settings-shortcut-size',shortcutTileSize('large'))
  for(const [group,edges] of [['top_shortcut',['top','right']],
    ['widget',['left','bottom']],['bottom_shortcut',['right','bottom']],['quickbar',['top','bottom']]]){
    for(const edge of edges){
      const n=hud(group+'_margin_'+edge)
      setPx(group.replace('_','-')+'-'+edge,n<0?automatic:spacing(n))
    }
  }
  setPx('top-shortcut-gap',gap('top_shortcut_gap','MD'))
  setPx('bottom-shortcut-gap',spacing(hud('bottom_shortcut_gap')))
  setPx('widget-gap',gap('widget_gap','GAP'))
  setPx('widget-compact-gap',gap('widget_gap','SNUG'))
  const count=values.pocket_slots
  const value=hud(count>8?'quickbar_dense_gap':'quickbar_gap')
  const requested=spacing(value<0?Math.min(count>8?9:13,Math.round(innerWidth*.007)):value)
  const width=Math.min(hud('quickbar_width'),innerWidth*(innerWidth<=940 ? .92 : .44))
  // The guide can be narrower than the game's minimum canvas.
  const fit=Math.max(0,Math.floor((width-count*28)/(count-1)))
  const separation=Math.min(requested,fit)
  setPx('quickbar-gap',separation)
  const slotKey='ui.hud.quickbar_slot_size_px'
  const maxSlot=compact&&!stockApplied.has(stockByPath.get(slotKey).i)?paintMetric('ACTION')+paintMetric('SM'):hud('quickbar_slot_size')
  const pocketSize=Math.min(maxSlot,Math.max(56,Math.round(innerWidth*.0415)),
    Math.floor((width+separation)/count)-separation)
  setPx('pocket-size',pocketSize)
  setPx('pocket-art-size',pocketSize-2*Math.min(pocketSize*.2,hud('quickbar_icon_padding')*canvas))
  body.style.setProperty('--pocket-curve',50*appliedStock('ui.sizing.corner_scale')+'%')
}
function fitShortcutTiles(sizes, corner, direction, alignment, bounds, edge, gap){
  const top=corner==='top', placed=[]
  function line(area, vertical, align, limit){
    const start=placed.length
    let width=0,height=0,end=start
    for(const [w,h] of sizes.slice(start,start+limit)){
      const space=end===start?0:gap
      const nextWidth=vertical?Math.max(width,w):width+space+w
      const nextHeight=vertical?height+space+h:Math.max(height,h)
      if(nextWidth>area.right-area.left||nextHeight>area.bottom-area.top)break
      width=nextWidth;height=nextHeight;end++
    }
    if(end===start)return null
    const x=align==='right'?area.right-width:align==='center'?(area.left+area.right-width)/2:area.left
    const y=top?area.top:area.bottom-height
    let cursor=vertical?(top?y:y+height):x
    for(const [w,h] of sizes.slice(start,end)){
      placed.push(vertical?[align==='right'?x+width-w:x,top?cursor:cursor-h,w,h]:[cursor,y+(height-h)/2,w,h])
      cursor+=vertical?(h+gap)*(top?1:-1):w+gap
    }
    return {left:x,top:y,right:x+width,bottom:y+height}
  }
  const columns={...edge}
  if(direction!==1){
    const row=line(bounds,false,alignment,direction===2?(top?4:6):sizes.length)
    if(direction===0||placed.length===sizes.length)return placed
    if(row){
      if(top)columns.top=Math.max(columns.top,row.bottom+gap)
      else columns.bottom=Math.min(columns.bottom,row.top-gap)
    }
  }
  const start=placed.length
  const align=alignment==='right'?'right':'left'
  while(placed.length<sizes.length){
    const column=line(columns,true,align,sizes.length)
    if(!column||direction===1)break
    if(align==='right')columns.right=column.left-gap
    else columns.left=column.right+gap
  }
  if(alignment==='center'&&placed.length>start){
    const right=Math.max(...placed.slice(start).map(([x,,w])=>x+w))
    for(const tile of placed.slice(start))tile[0]+=(edge.right-right)/2
  }
  return placed
}

// Auto puts the numbered pockets on the edge opposite the dock, as in the game.
function pocketsOnTop(){
  return values.pockets===1||(values.pockets===0&&values.dockposition===1)
}
function fitPockets(){
  const row=world.querySelector('.inventory-row'),chip=world.querySelector('.held-slot')
  if(!row)return
  const top=pocketsOnTop()
  body.dataset.pockets=top?'top':'bottom'
  const status=world.querySelector('.addon-status')
  for(const el of [row,chip,status])if(el)el.style.top=''
  const snug=paintMetric('SNUG'),dock=world.querySelector('.app-dock.above.island')
  // The game clears a centred status line below the dock even with bottom pockets.
  if(status&&dock?.offsetHeight)status.style.top=Math.max(status.offsetTop,dock.offsetTop+dock.offsetHeight+snug)+'px'
  if(!top)return
  let y=parseFloat(token('quickbar-top'))||0
  // A top dock that would touch the row keeps its edge and the pockets sit below it.
  if(dock?.offsetHeight){
    const left=(innerWidth-row.offsetWidth)/2,dockLeft=(innerWidth-dock.offsetWidth)/2
    if(dockLeft-snug<left+row.offsetWidth&&dockLeft+dock.offsetWidth+snug>left&&dock.offsetTop-snug<y+row.offsetHeight)
      y=Math.max(y,dock.offsetTop+dock.offsetHeight+snug)
  }
  // On narrow windows the row moves below the Settings button it would touch.
  const gap=paintMetric('MD'),left=(innerWidth-row.offsetWidth)/2
  for(const control of all('#world-hud .reference-row,#resume').filter(el=>el.offsetHeight)){
    const box=control.getBoundingClientRect()
    if(box.left-gap<left+row.offsetWidth&&box.right+gap>left&&box.top-gap<y+row.offsetHeight&&box.bottom+gap>y)y=box.bottom+gap
  }
  row.style.top=y+'px'
  if(chip)chip.style.top=(y+row.offsetHeight+paintMetric('XXL'))+'px'
  // Plugin status lines share the top centre and start below the pockets.
  const end=Math.max(y+row.offsetHeight,chip?.offsetHeight?chip.offsetTop+chip.offsetHeight:0)
  if(status)status.style.top=Math.max(status.offsetTop,end+paintMetric('MD'))+'px'
}
function fitHudShortcuts(){
  fitPockets()
  const rails=world.querySelectorAll('.hud-corner')
  if(!rails.length)return
  const layout=activeInterface()?.layout.hud
  const spacing=key=>parseFloat(token(key))||0
  const gap=paintMetric('MD')
  const settings=$('#resume')
  const pockets=world.querySelector('.inventory-row')
  const heldChip=world.querySelector('.held-slot')
  const widgets=world.querySelector('.widget-column')
  const dock=world.querySelector('.app-dock')
  const shelfLeft=(innerWidth-pockets.offsetWidth)/2
  const shelfRight=shelfLeft+pockets.offsetWidth
  const below=!pocketsOnTop()
  const shelfBottom=Math.max(pockets.offsetTop+pockets.offsetHeight,heldChip?.offsetHeight?heldChip.offsetTop+heldChip.offsetHeight:0)
  const dockHeight=dock?.offsetHeight?spacing('dock-clearance'):0
  const dockTop=dock?.classList.contains('above')?dockHeight:0
  const dockBottom=dock?.classList.contains('below')?dockHeight:0
  const dockShift=dock?.classList.contains('own-row')?Math.max(0,dockTop+spacing('library-tight')-
    spacing('top-shortcut-top')):0
  const rightOf=el=>el.offsetLeft+el.offsetWidth
  const bottomOf=el=>el.offsetTop+el.offsetHeight
  const shown=el=>el?.offsetHeight>0
  let fpsY=shown(settings)?bottomOf(settings)+gap:spacing('top-shortcut-top')+dockShift
  for(const rail of rails){
    const corner=rail.dataset.hudCorner,top=corner==='top'
    const alignment=(layout?.[corner+'_anchor']||corner+'_right').split('_')[1]
    const direction=layout?.labels&&values[corner+'Direction']===2?0:values[corner+'Direction']
    const buttons=[...rail.querySelectorAll('[data-go]')],more=rail.querySelector('[data-more-hud]')
    rail.hidden=!buttons.length
    if(rail.hidden)continue
    const measure=button=>{button.hidden=false;return [button.offsetWidth,button.offsetHeight]}
    const sizes=buttons.map(measure),moreSize=measure(more)
    const inset=spacing(corner+'-shortcut-right'),right=innerWidth-inset
    const separation=spacing(corner+'-shortcut-gap')
    let bounds,edge
    if(top){
      const y=spacing('top-shortcut-top')+dockShift
      const bottom=innerHeight/2-paintMetric('DENSE')-Math.max(0,dockTop-dockShift)
      const afterSettings=shown(settings)?Math.max(y,bottomOf(settings)+separation):y
      bounds={left:below?0:shelfRight+gap,right:shown(settings)?settings.offsetLeft-separation:right,top:y,bottom}
      edge={left:inset,right,top:afterSettings,bottom}
      // The column below Settings passes beside top pockets, or below them when they reach the corner.
      if(!below&&shelfRight>right-paintMetric('PICKER')-gap)edge.top=Math.max(edge.top,shelfBottom+gap)
      else if(!below)edge.left=Math.max(edge.left,shelfRight+gap)
      if(alignment==='left'){
        const yStart=Math.max(y,shown(settings)?bottomOf(settings)+gap:y,below?y:shelfBottom+gap)
        if(bottom-yStart>=paintMetric('ROW_SM'))bounds=edge={left:inset,right,top:yStart,bottom}
        else edge=bounds
      }else if(innerWidth<gameData.menu.minimumWindow[0]&&bounds.right-bounds.left<sizes[0][0]&&direction!==1){
        bounds=edge
      }
    }else{
      const y=innerHeight-spacing('bottom-shortcut-bottom')
      const dockRight=dockBottom?(innerWidth+dock.offsetWidth)/2+gap:0
      const stack=alignment!=='right'||(below&&shelfLeft<inset+paintMetric('PICKER')+gap)
      const needsAbove=below&&direction===0&&sizes.reduce((sum,[w])=>sum+w+separation,-separation)>right-shelfRight-gap
      const above=stack||needsAbove||(below&&sizes[0][0]>right-shelfRight-gap)
      const besideDock=dockBottom&&right-dockRight>=sizes[0][0]
      const left=Math.max(inset,shown(widgets)?rightOf(widgets)+gap:0,besideDock?dockRight:0,above||besideDock||!below?0:shelfRight+gap)
      const bottom=!besideDock&&(above||dockBottom)?Math.min(y-dockBottom,below?pockets.offsetTop-gap:y,below&&shown(heldChip)?heldChip.offsetTop-gap:y):y
      bounds=edge={left,right,top:innerHeight/2,bottom}
    }
    const insetX=layout?.labels?spacing('icon-gap'):0,insetY=layout?.labels?spacing('picker-gap'):0
    const padded=area=>({left:area.left+insetX,right:area.right-insetX,top:area.top+insetY,bottom:area.bottom-insetY})
    function place(tiles){return fitShortcutTiles(tiles,corner,direction,alignment,padded(bounds),padded(edge),separation)}
    let tiles=place(sizes), count=tiles.length
    more.hidden=count===sizes.length
    if(!more.hidden){
      tiles=place([...sizes.slice(0,count),moreSize])
      while(tiles.length<=count&&count>0)tiles=place([...sizes.slice(0,--count),moreSize])
      if(!tiles.length){
        const [w,h]=moreSize
        tiles=[[bound(edge.right-w,0,innerWidth-w),bound(top?edge.top:edge.bottom-h,0,innerHeight-h),w,h]]
      }
    }
    for(const [i,button] of buttons.entries())button.hidden=i>=count
    const x=Math.min(...tiles.map(([left])=>left))-insetX,y=Math.min(...tiles.map(([,top])=>top))-insetY
    const endX=Math.max(...tiles.map(([left,,w])=>left+w))+insetX,endY=Math.max(...tiles.map(([,top,,h])=>top+h))+insetY
    Object.assign(rail.style,{left:x+'px',top:y+'px',width:(endX-x)+'px',height:(endY-y)+'px'})
    for(const [i,button] of [...buttons.slice(0,count),...(!more.hidden?[more]:[])].entries()){
      button.style.left=(tiles[i][0]-x)+'px'
      button.style.top=(tiles[i][1]-y)+'px'
    }
    if(top&&alignment==='right')fpsY=Math.max(fpsY,endY+gap)
  }
  const fps=world.querySelector('.fps-chip')
  if(fps)fps.style.top=fpsY+'px'
}
function pocketsRow(){
  return `<div class="inventory-row" role="group" aria-label="Pockets" style="--count:${values.pocket_slots}">${pockets.slice(0,values.pocket_slots).map((id,i)=>{
    if(id&&!compatiblePiece(id))return reservedPocket()
    const label=id?pocketTitle(id):`Import a file into pocket ${i+1}`
    const shortcut=desktopKeyHint('slot'+(i+1))
    const tip=id?[label,shortcut].filter(Boolean).join('   ·   ')+'\nDrag to place or store':label
    const photo=id&&albumFile(id)?.[1]
    const art=id?`<span class="pocket-art" aria-hidden="true">${photo?`<img src="${esc(photo)}" alt="">`:pocketArt(id)}</span>`:icon('plus')
    return `<button class="hud-key pocket" aria-label="${esc(label)}" data-act="${id?'equip':'pocketImport'}:${i}" aria-pressed="${held===i}" ${tooltipAttr(tip)}>${art}${hudKeycap(shortcut)}</button>`
  }).join('')}</div>`
}
function equip(i){
  if(i>=values.pocket_slots||pockets[i]&&!compatiblePiece(pockets[i]))return
  if(!pockets[i]){commands.pocketImport(i);return}
  if(held===i){go('item');return}
  held=i;selectedItem=pockets[i]
  const strip=world.querySelector('.inventory-row')
  if(strip)strip.outerHTML=pocketsRow()
  const heldChip=world.querySelector('.held-slot')
  if(heldChip)heldChip.innerHTML=inHand()
  fitHudShortcuts()
}
commands.equip=i=>equip(+i)
function inHand(){
  if(held<0||!pockets[held])return ''
  const title=pocketTitle(pockets[held]),slot=desktopKeyHint('slot'+(held+1)),place=desktopKeyHint('place')
  const tip='Open '+title+(slot?'    '+slot:'')+(place?'\nPlace item    '+place:'')
  return `<button class="hud-pill" data-go="item" ${tooltipAttr(tip)}>${icon('pointer')}${esc(title)}${hudKeycap(slot,4)}</button>`
}
const packsOnGround=id=>!inventorySpec(id).file&&!['case','basket','usb','link','code_pin'].includes(inventoryKind(id))
const parcelArt='<span class="pocket-parcel" aria-hidden="true"></span>'
function groundButtons(){
  const dropped=[...groundItems].map(([id,position])=>({id,...position}))
  const built=builderState.paint.filter(item=>item.fromParcel)
  return [...dropped,...built].map(({id,x,y,angle,packed,fromParcel})=>{
    const file=inventorySpec(id).file
    const action=packed?'buildParcel':file?'openDefaultFile':'item'
    const label=(packed?'Build ':file?'Open ':'')+pocketTitle(id)
    return `<button class="bay-hit ground-item" data-act="${action}:${esc(id)}" data-inspect-item="${esc(id)}" ${fromParcel?'data-built':''}
      aria-label="${esc(label)}" style="left:${x}%;top:${y}%;--drop-turn:${angle}deg">
      ${packed?parcelArt:pocketArt(id)}<span class="world-action" aria-hidden="true">${worldKeycap()}${esc(label)}</span></button>`
  }).join('')
}
let pocketDrag=null
function beginPocketDrop(){
  body.setPointerCapture(pocketDrag.pointer)
  body.classList.add('pocket-dragging')
  dismissToast()
  if(!closed){
    world.hidden=false
    world.innerHTML=islandHUD()
    fitHudSpacing()
    fitDock()
    sizeWidgetColumn()
    fitHudShortcuts()
  }
  world.querySelector('.pocket-grid').hidden=false
  world.insertAdjacentHTML('beforeend',`<div class="pocket-drop" data-blocked>
    <div class="pocket-ghost" aria-hidden="true">${pocketDrag.packed?parcelArt:pocketArt(pocketDrag.item)}</div>
    <div class="pocket-drop-card"><b>${esc(pocketTitle(pocketDrag.item))}</b><strong role="status"></strong><small>R rotates · Esc cancels</small></div>
  </div>`)
  pocketDrag.preview=world.lastElementChild
}
function aimPocketDrop(x,y){
  const {preview,item,packed,turn}=pocketDrag
  const grid=document.elementFromPoint(x,y)?.classList.contains('pocket-grid')
  const issue=grid?samplePlacementIssue({id:item,x:x/innerWidth*100,y:y/innerHeight*100,angle:turn,packed}):'Keep the full footprint inside the build area.'
  const valid=!issue
  preview.toggleAttribute('data-blocked',!valid)
  preview.style.setProperty('--drop-x',x+'px')
  preview.style.setProperty('--drop-y',y+'px')
  const status=preview.querySelector('[role=status]')
  const message=issue||(packed?'Drop packed item':'Place on ground')
  if(status.textContent!==message)status.textContent=message
  preview.querySelector('small').textContent=valid?'R rotates · Esc cancels':'Release to cancel'
  return valid
}
function cancelPocketDrop(){
  if(!pocketDrag)return
  const {preview}=pocketDrag
  pocketDrag=null
  if(!preview)return
  body.classList.remove('pocket-dragging')
  world.querySelector('.pocket-grid').hidden=true
  preview.remove()
  if(!closed){
    world.hidden=true
    world.replaceChildren()
  }
}
document.addEventListener('pointerdown',e=>{
  if(!e.isPrimary||e.button!==0||guide||modal.open||flyout)return
  const slot=e.target.closest('.inventory-row [data-act^="equip:"]')
  const tile=view==='bag'?e.target.closest('.gameplay-grid [data-act^="item:"]'):null
  const item=slot?pockets[+slot.dataset.act.split(':')[1]]:tile?.dataset.act.slice(5)
  if(item)pocketDrag={pointer:e.pointerId,x:e.clientX,y:e.clientY,item,turn:0,packed:packsOnGround(item)}
})
document.addEventListener('pointermove',e=>{
  if(pocketDrag?.pointer!==e.pointerId)return
  if(!pocketDrag.preview){
    if(Math.hypot(e.clientX-pocketDrag.x,e.clientY-pocketDrag.y)<9)return
    beginPocketDrop()
  }
  aimPocketDrop(e.clientX,e.clientY)
})
document.addEventListener('pointerup',e=>{
  if(pocketDrag?.pointer!==e.pointerId||e.button!==0)return
  const valid=pocketDrag.preview&&aimPocketDrop(e.clientX,e.clientY)
  const {item,turn,packed,preview}=pocketDrag
  const issue=preview?.querySelector('[role=status]').textContent
  cancelPocketDrop()
  if(valid){
    detachInventory(item)
    groundItems.set(item,{x:e.clientX/innerWidth*100,y:e.clientY/innerHeight*100,angle:turn,packed})
    if(view==='bag')go('hud')
    else redraw()
    toast(pocketTitle(item)+(packed?' · Click to build':' placed on the ground'))
  }else if(issue)toast(issue)
})
document.addEventListener('dragstart',e=>{if(pocketDrag)e.preventDefault()})
document.addEventListener('pointercancel',cancelPocketDrop)
addEventListener('blur',cancelPocketDrop)
document.addEventListener('contextmenu',e=>{
  if(pocketDrag?.preview){e.preventDefault();cancelPocketDrop()}
})
document.addEventListener('keydown',e=>{
  if(!pocketDrag?.preview)return
  e.preventDefault()
  e.stopImmediatePropagation()
  if(e.key==='Escape')cancelPocketDrop()
  else if(e.key.toLowerCase()==='r'&&!e.repeat){
    pocketDrag.turn-=e.shiftKey?15:90
    pocketDrag.preview.style.setProperty('--drop-turn',pocketDrag.turn+'deg')
  }
},true)
function corner(k){
  const buttons=lists[k].filter(available)
  const labelled=activeInterface()?.layout.hud?.labels
  const title=`Show all ${k} HUD shortcuts`
  return `<div class="hud-corner ${k}" data-hud-corner="${k}" style="--shortcut-size:${shortcutTileSize(k==='top'?'large':'bottom')}px;--shortcut-compact-size:${shortcutTileSize('compact')}px">
    ${buttons.map(id=>tileButton(id,true,labelled)).join('')}
    <button class="hud-key" data-more-hud data-control-symbol data-act="openHudOverflow:${k}" aria-label="${title}"
      aria-haspopup="dialog" aria-expanded="false" ${tooltipAttr(title+'\n'+editShortcutTip)} hidden>${glyph('more')}</button></div>`
}

let hudOverflow=null
function closeHudOverflow(restoreFocus=true){
  if(!hudOverflow)return
  const {panel,trigger}=hudOverflow
  hudOverflow=null
  trigger.setAttribute('aria-expanded','false')
  panel.close()
  const exit=panel.getAnimations()
  if(exit.length)Promise.allSettled(exit.map(animation=>animation.finished)).then(()=>panel.remove())
  else panel.remove()
  if(restoreFocus)trigger.focus({preventScroll:true})
}
commands.openHudOverflow=corner=>{
  closeHudOverflow(false)
  const rail=world.querySelector(`[data-hud-corner="${corner}"]`)
  const trigger=rail.querySelector('[data-more-hud]')
  const panel=document.createElement('dialog')
  panel.className='hud-overflow'
  panel.dataset.hudCorner=corner
  panel.setAttribute('aria-label',corner[0].toUpperCase()+corner.slice(1)+' HUD shortcuts')
  panel.innerHTML=`<div class="hud-overflow-grid">${[...rail.querySelectorAll('[data-go]')].map(button=>tileButton(button.dataset.go)).join('')}</div>
    <footer>${round('data-act="hudOverflowPage:-1"','Previous page','left')}<span></span>${round('data-act="hudOverflowPage:1"','Next page','right')}</footer>`
  document.body.append(panel)
  const motion=values.motion||values.hudStyle===4?0:appliedStock('ui.motion.duration_scale')
  panel.style.setProperty('--enter-time',values.returnMs*motion+'ms')
  panel.style.setProperty('--exit-time',values.exitMs*motion+'ms')
  if(values.hudStyle===3)panel.style.setProperty('--rest','none')
  const canvas=nativeCanvasScale()||1
  const spacing=metric=>Math.round(paintMetric(metric)*appliedStock('ui.sizing.spacing_scale'))*canvas
  panel.style.setProperty('--hud-overflow-inset',spacing('XL')+'px')
  panel.style.setProperty('--hud-overflow-gap',spacing('SM')+'px')
  for(const token of ['--shortcut-size','--shortcut-compact-size'])panel.style.setProperty(token,rail.style.getPropertyValue(token))
  panel.addEventListener('click',event=>{
    if(event.target===panel){
      const bounds=panel.getBoundingClientRect()
      if(event.clientX<bounds.left||event.clientX>bounds.right||event.clientY<bounds.top||event.clientY>bounds.bottom)closeHudOverflow()
    }
  })
  panel.showModal()
  trigger.setAttribute('aria-expanded','true')
  const grid=panel.querySelector('.hud-overflow-grid'), footer=panel.querySelector('footer')
  const buttons=[...grid.querySelectorAll('button')]
  const previous=footer.firstElementChild, next=footer.lastElementChild
  const side=Math.max(...buttons.map(button=>button.offsetWidth))
  const widthFor=metric=>Math.round(paintMetric(metric)*appliedStock('ui.sizing.control_scale'))*canvas
  footer.querySelector('span').style.minWidth=widthFor('SHORT')+'px'
  grid.style.setProperty('--hud-overflow-side',side+'px')
  grid.style.setProperty('--hud-overflow-font',Math.round(paintMetric('SMALL')*appliedStock('ui.sizing.font_scale'))*canvas+'px')
  for(const button of buttons){
    const caption=document.createElement('span')
    caption.className='hud-shortcut-label'
    caption.setAttribute('aria-hidden','true')
    caption.textContent=shortcutName(button.dataset.go)
    button.append(caption)
  }
  const titleWidth=Math.max(...buttons.map(button=>button.querySelector('.hud-shortcut-label').scrollWidth))+spacing('XXS')
  const cellWidth=Math.max(side,widthFor('NORMAL'),Math.min(titleWidth,widthFor('WIDE')))
  grid.style.setProperty('--hud-overflow-width',cellWidth+'px')
  const style=getComputedStyle(panel)
  const inset=spacing('MD'),gap=spacing('SM')
  const captionHeight=buttons[0].querySelector('.hud-shortcut-label').offsetHeight+gap
  grid.style.setProperty('--hud-overflow-caption',captionHeight+'px')
  const padX=parseFloat(style.paddingLeft)+parseFloat(style.paddingRight)+parseFloat(style.borderLeftWidth)+parseFloat(style.borderRightWidth)
  const padY=parseFloat(style.paddingTop)+parseFloat(style.paddingBottom)+parseFloat(style.borderTopWidth)+parseFloat(style.borderBottomWidth)
  const width=innerWidth-2*inset-padX
  let height=innerHeight-2*inset-padY
  const rowHeight=side+captionHeight+gap
  let rows=Math.max(1,Math.floor((height+gap)/rowHeight))
  const columns=bound(Math.max(Math.ceil(Math.sqrt(buttons.length)),Math.ceil(buttons.length/rows)),1,
    Math.max(1,Math.floor((width+gap)/(cellWidth+gap))))
  if(buttons.length>rows*columns){
    height-=footer.offsetHeight+parseFloat(style.gap)
    rows=Math.max(1,Math.floor((height+gap)/rowHeight))
  }
  grid.style.setProperty('--hud-overflow-columns',columns)
  grid.style.setProperty('--hud-overflow-rows',Math.min(rows,Math.ceil(buttons.length/columns)))
  hudOverflow={panel,trigger,buttons,footer,previous,next,inset,columns,perPage:rows*columns,page:0}
  commands.hudOverflowPage(0)
  // A dialog initially auto-focuses its first control before it is positioned.
  hideControlTip()
}
commands.hudOverflowPage=step=>{
  const {panel,trigger,buttons,footer,previous,next,inset,perPage}=hudOverflow
  const pages=Math.ceil(buttons.length/perPage)
  const page=hudOverflow.page=bound(hudOverflow.page+Number(step),0,pages-1)
  const start=page*perPage
  for(const [i,button] of buttons.entries())button.hidden=i<start||i>=start+perPage
  footer.hidden=pages===1
  previous.disabled=page===0
  next.disabled=page+1===pages
  footer.querySelector('span').textContent=`${page+1} / ${pages}`
  const anchor=trigger.getBoundingClientRect(), corner=panel.dataset.hudCorner
  const left=activeInterface()?.layout.hud?.[corner+'_anchor']===corner+'_left'
  const gap=parseFloat(getComputedStyle(panel).getPropertyValue('--hud-overflow-gap'))
  panel.style.left=bound(left?anchor.right+gap:anchor.left-gap-panel.offsetWidth,inset,Math.max(inset,innerWidth-inset-panel.offsetWidth))+'px'
  panel.style.top=bound(corner==='top'?anchor.top:anchor.bottom-panel.offsetHeight,inset,Math.max(inset,innerHeight-inset-panel.offsetHeight))+'px'
  buttons[start].focus({preventScroll:true})
}
function hudOverflowKey(key,pad){
  if(key==='Escape'){closeHudOverflow();return true}
  if(key==='Enter'&&pad){document.activeElement.click();return true}
  const {panel,columns,footer}=hudOverflow
  if(!footer.hidden&&['PageUp','PageDown'].includes(key)){
    commands.hudOverflowPage(key==='PageUp'?-1:1)
    return true
  }
  if(!['ArrowUp','ArrowDown','ArrowLeft','ArrowRight','Home','End'].includes(key))return false
  const buttons=[...panel.querySelectorAll('.hud-key:not([hidden])')]
  const count=buttons.length
  if(!footer.hidden)buttons.push(...footer.querySelectorAll('button:enabled'))
  const current=buttons.indexOf(document.activeElement)
  const column=current%columns
  const bottom=count-1-(count-1-column)%columns
  const index={
    Home:0,End:count-1,
    ArrowUp:current>=count?count-1:current>=columns?current-columns:bottom,
    ArrowDown:current>=count?0:current+columns<count?current+columns:column,
    ArrowLeft:(current+buttons.length-1)%buttons.length,
    ArrowRight:(current+1)%buttons.length
  }[key]
  buttons[index].focus({preventScroll:true})
  return true
}

// Keep the departing controls in their original positions while the desktop
// and its launcher take focus. Replacing the scene also removes this layer.
function departingHud(){
  const {hudStyle,exitMs,staggerMs}=values
  const scale=appliedStock('ui.motion.duration_scale')
  if(view!=='hud'||guide||values.motion||systemMotion.matches||hudStyle===4||!scale)return
  const layer=document.createElement('div')
  layer.className='departing-hud'
  layer.inert=true
  layer.setAttribute('aria-hidden','true')
  const items=[]
  const remember=(button,source=button)=>{
    const box=source.getBoundingClientRect()
    if(!box.width||!box.height)return
    const distance=Math.abs(box.left+box.width/2-innerWidth/2)
    const travel=box.top+box.height/2<innerHeight/2?-box.bottom:innerHeight-box.top
    items.push({button,distance,travel})
  }
  const groups=world.querySelectorAll('.hud-corner,.inventory-row,.held-slot,.widget-column')
  for(const group of groups){
    const controls=group.querySelectorAll('.hud-key')
    if(controls.length)controls.forEach(button=>remember(button))
    else remember(group)
  }
  const settings=$('#resume')
  if(!settings.hidden){
    const icon=settings.cloneNode(true)
    icon.removeAttribute('id')
    icon.className='hud-key'
    const box=settings.getBoundingClientRect()
    Object.assign(icon.style,{position:'absolute',left:box.left+'px',top:box.top+'px',width:box.width+'px',height:box.height+'px'})
    remember(icon,settings)
    layer.append(icon)
  }
  if(!items.length)return
  const near=Math.min(...items.map(item=>item.distance)),far=Math.max(...items.map(item=>item.distance))
  const stagger=staggeredHud(hudStyle)?staggerMs:0
  return ()=>{
    layer.append(...groups)
    world.append(layer)
    const animations=items.map(({button,distance,travel})=>{
      const order=near===far ? .5 : (distance-near)/(far-near)
      const delay=stagger*scale*(hudStyle===2?1-order:order)
      const shift=hudStyle===3?0:travel
      return button.animate([{opacity:1,translate:'0 0'},{opacity:0,translate:'0 '+shift+'px'}],
        {duration:exitMs*scale,delay,easing:token('quart'),fill:'both'}).finished
    })
    Promise.allSettled(animations).then(()=>layer.remove())
  }
}

function islandHUD(showReference=true){
  return '<div class="pocket-grid" hidden aria-hidden="true"></div>'+terrainArt()+appDock(false,view==='hud'||!showReference)+hitTargets()+groundButtons()+
    `${showReference?`<div class="reference-row"><button class="hud-pill" data-go="index">${icon('grid')}All screens</button><button class="hud-pill" data-go="guide" aria-label="UI guide">${icon('bookmark')}<span>UI guide</span></button></div>`:''}
    ${renderPluginStatus()}
    ${corner('top')}${corner('bottom')}
    ${widgetColumn()}
    <div class="held-slot">${inHand()}</div>${pocketsRow()}
    ${values.show_fps?'<button data-go="stats" class="fps-chip hud-pill">60 FPS</button>':''}`
}
const buildHint=(label,id,separator='   ')=>[label,desktopKeyHint('build_'+id)].filter(Boolean).join(separator)
const builderModes=()=>[['select','pointer','Select'],['move','move',buildHint('Move a selected piece','move',' · ')],['paint','paint','Paint furniture and buildings'],['lift','bag','Put objects in your pockets'],['scrub','grid','Lift a path or floor'],['erase','trash','Remove scenery and empty furniture']]
const buildInstructions={select:'Drag open ground to select   ·   Hold Shift to extend the selection',
  erase:'Click to remove empty furniture or scenery',
  paint:'Choose a swatch, then click an object to repaint it',lift:'Click a prop to put it in your pockets',
  brush:'Drag to paint   ·   Hold Shift for a rectangle',scrub:'Drag across tiles to remove them'}
function builderInstruction(snapped=false){
  if(snapped)return 'Snapped to wall   ·   Hold Alt for free placement'
  const {mode,parcel}=builderState
  if(!parcel&&buildInstructions[mode])return buildInstructions[mode]
  const rotate=desktopKeyHint('build_rotate')
  const place=mode==='room'?'Point at clear ground to preview your room':mode==='move'?'Click to set it down':'Click to place'
  const extra=parcel||mode==='move'?'Esc to cancel':mode==='place'?'Shift for fine placement':''
  return [place,rotate&&rotate+' to rotate',extra].filter(Boolean).join('   ·   ')
}
function finishSwatches(key,selected,command,outdoor=false,builder=false){
  const palette=outdoor?'outdoor_finish_':'furniture_finish_'
  const swatches=gameData.finishes.map((name,i)=>
    `<button class="round" data-act="${command}:${i}" ${tooltipAttr(builder?'Finish '+(i+1):name)} aria-label="${esc(builder?'Finish '+(i+1):name)}" aria-pressed="${selected===i}" style="--finish:${gameplayColor('catalog.'+palette+(i+1))}">${selected===i?icon('check'):''}</button>`)
  // Keep two equal groups when the editor wraps. Builder has its own compact grid.
  const middle=Math.ceil(swatches.length/2)
  const colors=builder?swatches.join(''):`<span>${swatches.slice(0,middle).join('')}</span><span>${swatches.slice(middle).join('')}</span>`
  return `<div class="finish-swatches" role="group" aria-label="${esc(key)}">${colors}</div>`
}
function buildAdjust(label,value,down,up,small='Smaller',large='Larger',icons=['minus','plus']){
  return `<div class="build-adjust" role="group" aria-label="${label}">${gameIcon(small,down,icons[0])}<output>${esc(value)}</output>${gameIcon(large,up,icons[1])}</div>`
}
function builderSelection(){
  const {groupSelection:pieces,selection}=builderState
  const single=pieces.length===1
  const title=single?buildTitle(selection.id):pieces.length+' selected'
  const group=pieces[0].group
  const grouped=group&&pieces.every(piece=>piece.group===group)
  const finishes=buildFinishTargets()
  const finishTitle=pieces.length===finishes.length?'Finish':`Finish · ${finishes.length} pieces`
  const palette=finishes.every(piece=>inventorySpec(piece.id).yard)?'outdoor_finish_':'furniture_finish_'
  const swatches=finishes.length?`<div class="builder-selection-finishes"><strong>${finishTitle}</strong>
    <div class="builder-selection-palette" role="group" aria-label="${finishTitle}">${gameData.finishes.map((name,i)=>{
      const label='Finish '+(i+1),active=finishes.every(piece=>piece.finish===i)
      return `<button class="round" type="button" data-act="repaintBuildSelection:${i}" aria-pressed="${active}" aria-label="${label}" ${tooltipAttr(label)}>
        <span style="--finish:${gameplayColor('catalog.'+palette+(i+1))}" aria-hidden="true"></span>${active?icon('check'):''}
      </button>`
    }).join('')}</div></div>`:''
  const copyable=pieces.some(piece=>!inventorySpec(piece.id).file&&!['link','code_pin'].includes(inventoryKind(piece.id)))
  const packable=pieces.every(piece=>{const spec=inventorySpec(piece.id);return !spec.room&&!spec.wall&&!spec.segment&&!spec.roof})
  return `<aside class="builder-panel builder-selection" aria-label="Builder selection">
    <header>${single?buildArt(selection.id):''}<h3 title="${esc(title)}">${esc(title)}</h3>${gameIcon('Clear selection','buildCancel','close')}</header>
    <div class="builder-selection-actions">${swatches}
      ${gameAction('Move','builderTool:move','move','primary',buildHint('Move a selected piece','move',' · '))}
      ${copyable?actions(gameAction('Copy','copyBuildSelection','copy','',buildHint('Duplicate','copy')),gameAction('Save set','saveSelectedLayout','folder','',buildHint('Save a layout','save'))):''}
      ${actions(single?act('Details','item:'+selection.id,'more'):act(grouped?'Ungroup':'Group','groupBuildSelection','group'),
        packable?act('Pocket','buildPocket','bag'):'')}
      ${pieces.some(piece=>inventorySpec(piece.id).file)?'':act('Remove','builderRemove','trash','danger')}
    </div></aside>`
}
function buildPlacement(angle){
  const {mode,piece,width,depth,roof,lift,brush,finish,selection,homePlan,homePlot,plan,planFinish,groupSelection,only}=builderState
  if(mode==='select'&&selection)return builderSelection()
  if(!['place','move','room','brush','scrub','paint'].includes(mode))return ''
  const home=piece==='project_home',room=mode==='room',brushMode=mode==='brush'||mode==='scrub',name=piece?buildTitle(piece):mode==='paint'?'Repaint':'Lift tiles'
  const [homeName,info,art]=gameData.homePlans[homePlan]
  const fineTurn=desktopKeyHint('build_reverse_rotate')
  const rotationTip=buildHint('Rotate','rotate')+(fineTurn?' · '+fineTurn+' for '+gameplayStock('builder.grid.fine_rotation_degrees')+'°':'')
  const planOptions=home?buildAdjust('Project home layout',homeName,'buildHomePlan:-1','buildHomePlan:1','Previous layout','Next layout',['left','right'])+
    `<div class="home-plan-image" role="img" aria-label="${esc(homeName)}" style="background-image:url(${art});background-position:${finish%3*50}% ${finish<3?0:100}%" ${tooltipAttr(info)}></div><strong>${esc(desks[values.selectedDesk])}</strong>${hint(info)}`:''
  const findPlot=home?actions(gameAction(homePlot?'Next plot':'Find plot','buildFindPlot','location','','Find clear ground and leave room for the front door'),gameAction('Build here','buildAtCenter','check','primary','Build at the center of the view. Click on the ground to place elsewhere.')):''
  return `<aside class="builder-panel placement-panel" ${home?'data-home-plan':''}>${only?buildArt(piece):''}<h3 title="${esc(name)}">${esc(name)}</h3>
    ${['place','move','room'].includes(mode)?buildAdjust('Rotation',angle+'°','buildAngle:-90','buildAngle:90','Rotate left',rotationTip,['left','rotate']):''}
    ${room?buildAdjust('Width','W '+width+' m','buildSize:width:-2','buildSize:width:2')+buildAdjust('Depth','D '+depth+' m','buildSize:depth:-2','buildSize:depth:2')+(awayFromIsland()?'':act(roof?'Roof included':'Open top','buildRoomRoof','home')):''}
    ${!room&&['usb','link','photo','paper','lamp_desk','printer','frame','tuner'].includes(piece)?buildAdjust('Height',lift.toFixed(2)+' m','buildLift:-5','buildLift:5',buildHint('Lower','lower'),buildHint('Raise','raise'),['down','up']):''}
    ${brushMode?act([1,3,5][brush]+' × '+[1,3,5][brush]+' brush','buildBrush','paint'):''}
    ${planOptions}${plan?hint(plan.pieces.length+' pieces')+act('Original finishes','originalFinishes','paint'):''}${mode==='scrub'||piece.startsWith('shared.')?'':finishSwatches('Finish',plan?planFinish:finish,'buildFinish',home||room,true)}
    ${findPlot}${only?'':act('Cancel','buildCancel','close','cancel')}</aside>`
}
function buildTray(){
  const {group,open,query,only}=builderState
  if(only)return ''
  const tabs=group==='Find'?gameIcon('Back to categories','builderGroup:'+builderState.formerGroup,'back')+search('Find something to build…','buildTray',query)+hint('Enter to place   ·   Shift + F10 to pin'):
    '<div class="builder-categories" role="group" aria-label="Build categories">'+
    buildGroups().map(id=>gameAction(groupTitle(id),'builderGroup:'+id,'',id===group?'primary':'','',`aria-pressed="${id===group}"`)).join('')+'</div>'+
    gameIcon('Open build catalog','openBuildCatalog','build')+gameIcon(buildHint('Search everything','find'),'builderGroup:Find','find')
  return `<div class="builder-tray" ${open?'':'data-collapsed'}><div class="builder-tabs">${tabs}
    ${gameIcon('Pins\nRight-click a piece or press Shift + F10 to pin it.','builderGroup:Pins','pin',`aria-pressed="${group==='Pins'}"`)}
    ${round(`data-go="my_layouts" ${tooltipAttr('My layouts')}`,'My layouts','folder')}
    ${gameIcon(open?'Collapse':'Expand','buildFold',open?'down':'up',`aria-expanded="${open}"`)}</div>
    ${open?`<div class="builder-pieces">${buildEntries(group).map(buildTile).join('')}<p class="bay-empty" ${buildEntries(group).length?'hidden':''}>${group==='Pins'?'Right-click a piece or press Shift + F10 to pin it.':'No matches here. Try a shorter name.'}</p></div>`:''}</div>`
}
function buildSample(){
  const {mode,only,piece,hideRoofs,paint,open,target,targetSurface,groupSelection,undo,redo}=builderState
  const step=['coarse_spacing','normal_spacing','fine_spacing'][values.snap]
  const spacing=gameplayStock('builder.grid.'+step)
  const fine=values.snap===2,base=gameplayStock('builder.grid.minimum_guide_spacing')
  const tip=(fine?`Furniture snaps to ${spacing*100} cm. Grid lines stay ${base*100} cm apart.\n`:'')+buildHint('Change snap size','grid')+`\nHold Shift for ${gameplayStock('builder.grid.shift_spacing')*100} cm furniture placement.`
  const {x,y,angle,snapped}=builderTarget()
  const issue=target?builderIssue(x,y,targetSurface,angle):''
  return `<div class="build-stage with-grid" ${only?'data-placement':open?'':'data-collapsed'}>
    <button class="builder-ground" aria-label="${piece?'Place '+esc(buildTitle(piece)):'Island building area'}"></button>
    ${terrainArt()}
    ${paint.map(({id,x,y,angle,finish,backdrop,terrain},i)=>terrain?'':`<button class="builder-object" data-act="builderSelect:${i}" aria-label="${esc(buildTitle(id))}" aria-pressed="${groupSelection.includes(paint[i])}" style="--object-x:${x}%;--object-y:${y}%;--turn:${angle}deg;--object-tone:${finish*25}deg" ${backdrop?'data-backdrop':''} ${inventorySpec(id).surface?'data-surface="tabletop"':''} ${builderWallFace(id)?'data-wall-face':''}>${backdrop?'':buildArt(id)}</button>`).join('')}
    ${piece?`<div class="build-preview" ${issue?'data-blocked':''} style="--turn:${angle}deg;--target-x:${x}%;--target-y:${y}%">${buildArt(piece)}</div>`:''}
    <header class="builder-head">${badge('build')}<h2>Builder</h2>
    ${only?'':gameIcon(buildHint('Undo','undo'),'buildHistory:undo','undo',undo.length?'':'disabled')+gameIcon(buildHint('Redo','redo'),'buildHistory:redo','redo',redo.length?'':'disabled')}
    ${gameAction(fine?'Fine · '+spacing*100+' cm':spacing.toFixed(2)+' m','buildSnap','grid','',tip)}${awayFromIsland()?'':gameAction(hideRoofs?'Show roofs':'Hide roofs','builderRoofs','eye','',buildHint('Toggle roof cutaway','roofs'))}
    ${only?'':round(`data-go="islands" ${tooltipAttr('Open Travel')}`,'Open Travel','location')}</header>
    <div class="builder-done">${only?act('Cancel','buildDone','close','cancel'):act('Done','buildDone','check','primary')}</div>
    ${only?'':`<nav class="builder-tools" aria-label="Builder tools">${builderModes().map(([id,symbol,label])=>gameIcon(id==='select'&&desktopBinding('build_select_all')!=='off'?`${label}\nSelect all · ${desktopKeyLabel('build_select_all')}`:label,'builderTool:'+id,symbol,`aria-pressed="${mode===id}" ${id==='move'&&!groupSelection.length?'disabled':''}`)).join('')}</nav>`}
    ${buildPlacement(angle)}<p class="builder-instruction" role="status" ${issue?'data-blocked':''}>${esc(issue||builderInstruction(snapped))}</p>${buildTray()}</div>`
}
commands.buildPocket=()=>{
  const selected=builderState.groupSelection
  const supports=new Set(selected.map(piece=>piece.id))
  const pieces=builderState.paint.filter(piece=>selected.includes(piece)||supports.has(piece.on))
  if(!pieces.length)return
  if(pockets.slice(0,values.pocket_slots).filter(slot=>!slot).length<pieces.length){
    toast('Numbered pocket slots are full. Free a slot or add one.');return
  }
  rememberBuild()
  for(const piece of pieces){
    let id=piece.id
    if(storedIn(id)){
      id='packed-tabletop-'+ ++packedTabletopSerial
      inventoryRecords.set(id,{kind:inventoryKind(piece.id),name:pocketTitle(piece.id)})
    }
    moveInventory(id,'bag',true)
  }
  builderState.groupSelection=pieces
  commands.builderRemove(false)
}
commands.placeHeld=()=>{
  if(held<0||!pockets[held])return
  clearBuild()
  Object.assign(builderState,{only:true,piece:pockets[held],mode:'move'})
  history.length=0
  go('builder',true)
}
const tourWindowKeys={browser:'browser',calculator:'calculator',tiled:'layout',niri:'layout',switch:'next',return:'back'}
const tutorialLessons=[
  ['walk','Welcome to Nooken','Use WASD or the arrow keys to walk into the golden ring.','Walk to pin'],
  ['orbit','Turn with the mouse','Hold the right mouse button and drag sideways through 45°. Then release.'],
  ['keys','Turn with the keyboard',''],
  ['zoom','Zoom in and out',''],
  ['bag','Look in your pockets','Open the highlighted bag to see what you brought to the island.','Open Pockets','bag'],
  ['file','Drop a practice file','Hold the left mouse button on Pip.txt. Drag it to open ground and release when the base turns mint.'],
  ['parcel','Drop a piece of furniture','Drag the chair onto open ground and release. It lands in a box. This practice chair is temporary.'],
  ['build','Try Builder','Open Builder and place a plant on a patch of open ground.','Open Builder','build'],
  ['app_library','Use your computer here','Open All apps to see what’s installed on your computer. After the tour, click a desk to work there, too.','All apps','all_apps'],
  ...Object.entries(gameData.tourWindows).map(([id,item])=>[id,...item]),
  ['settings','Open Settings','Press Esc on the island or click the gear to find your controls and preferences.','Open Settings','settings'],
  ['visor','Try virtual screens','Use the headset shortcut to see app windows around you, or choose Continue.','Continue','visor'],
  ['agent_setup','Connect an agent','An agent can help you explore, build, change settings and work with apps. Pick the one you want to use.','','agent']
]
const tutorialPanels={
  bag:['Carry items and files','Use Import files to copy files into Pockets. Press Esc or choose Continue to return to the island.'],
  app_library:['Your real apps','Search here to open an app inside the game. Close All apps to try working in two windows.'],
  settings:['Make it yours','Change the look, sound and controls here. Find Replay tutorial under Controls. Close Settings to continue.']
}
const tourSequence=()=>tutorialLessons.filter(([id])=>{
  if(['orbit','file','parcel','build'].includes(id))return tourMouse
  if(id==='keys')return tourKeys().length
  return id!=='visor'||values.visorPlugin
})
let tutorialStep=0,tutorialBuilding=false,tourDrag=null,tourLayout='dwindle',tourFocus=1
const tourId=()=>tourSequence()[tutorialStep]?.[0]
const tourPanel=()=>history.at(-1)?.view==='tutorial'
const tourKeys=()=>['orbit_left','orbit_right'].filter(k=>desktopBinding(k)!=='off')
let tourSuccess='',tourTurn=0,tourKey=0,tourHold=null,tourZoom=0,tourDrop=null
let tourAgent='',tourAgentSession='',tourMouse=false
let chosenIslandAgent=''
const signedTourAgents=new Set()
const installedTourAgents=new Set(['codex','opencode'])
let installingTourAgent=''
const tourAgentName=()=>gameData.tourProviders[tourAgent]?.[0]||''
function resetPractice(){
  if(tutorialBuilding)clearBuild()
  tutorialBuilding=false;tourDrag=null;tourSuccess='';tourTurn=0;tourKey=0;tourHold=null;tourZoom=0;tourDrop=null
}
function resetTutorial(){
  resetPractice();tutorialStep=0;tourLayout='dwindle';tourFocus=1
  tourAgent='';tourAgentSession='';tourMouse=false;signedTourAgents.clear()
  installingTourAgent=''
}
function tourDone(words){
  tourSuccess=words;tourDrag=null;tourHold=null;redraw()
}
function advanceTutorial(){
  resetPractice()
  tutorialStep++
  if(!tourId()){history.length=0;go('tour_plugins',true);return}
  if(view==='tutorial')redraw()
  else go('tutorial',true)
}
commands.skipTutorial=()=>{
  resetPractice()
  tutorialStep=tourSequence().findIndex(([id])=>id==='agent_setup')
  history.length=0
  if(view==='tutorial')redraw()
  else go('tutorial',true)
}
commands.passLesson=advanceTutorial
commands.skipWindows=()=>{tutorialStep=tourSequence().findIndex(([id])=>id==='settings');redraw()}
commands.chooseTourAgent=id=>{
  if(installingTourAgent||!Object.hasOwn(gameData.tourProviders,id))return
  tourAgent=id;redraw()
}
commands.skipTourAgents=()=>{
  tourAgentSession=''
  advanceTutorial()
}
commands.returnFromTourAgent=()=>{tourAgentSession='';redraw()}
commands.confirmSampleAgent=()=>{
  if(tourAgentSession!=='signin')return
  signedTourAgents.add(tourAgent);commands.returnFromTourAgent()
}
commands.tutorialTarget=()=>{
  if(tourId()==='walk')tourMouse=true
  if(tourId()==='visor')values.visor=!values.visor
  commands.tutorialAction()
}
commands.tutorialAction=()=>{
  if(returnToTutorial())return
  const id=tourId()
  if(tourSuccess){advanceTutorial();return}
  if(id==='agent_setup'){
    if(!tourAgent||installingTourAgent)return
    if(!installedTourAgents.has(tourAgent)){
      const installing=tourAgent
      installingTourAgent=installing
      redraw()
      setTimeout(function finishTourAgentInstall(){
        installedTourAgents.add(installing)
        if(installingTourAgent===installing){installingTourAgent='';redraw()}
      },650)
      return
    }
    if(signedTourAgents.has(tourAgent)){chosenIslandAgent=tourAgent;advanceTutorial()}
    else{tourAgentSession='signin';redraw()}
    return
  }
  if(id==='walk'){
    tourDone('You reached the pin.')
    return
  }
  if(tutorialBuilding){clearBuild();tutorialBuilding=false;redraw();return}
  if(id==='build'||id==='parcel'&&tourDrop){
    clearBuild();Object.assign(builderState,{piece:id==='parcel'?'chair':'flowers',mode:'place'})
    tutorialBuilding=true;redraw();return
  }
  if(['orbit','keys','zoom','file','parcel'].includes(id))return
  if(id==='tiled'||id==='niri')tourLayout=id
  if(id==='switch')tourFocus=1-tourFocus
  if(id in tutorialPanels)go(id==='settings'?'controls':id)
  else advanceTutorial()
}
function returnToTutorial(){
  if(!tourPanel())return false
  history.pop()
  advanceTutorial()
  return true
}
function layoutTutorial(){
  body.querySelector(':scope > .tutorial-demo')?.remove()
  body.toggleAttribute('data-touring',view==='tutorial'||tourPanel())
  body.toggleAttribute('data-tour-panel',tourPanel())
  if(tourPanel())body.insertAdjacentHTML('beforeend',tutorialHUD(true))
}
function tutorialKey(e){
  if(!(view==='tutorial'||tourPanel())||modal.open||flyout)return false
  const id=tourId(),key=e.key,chord=eventDesktopChord(e,eventShortcutKey(e))
  const matches=k=>translateDesktopChord(desktopBinding(k))===chord
  if(tourPanel()){
    if(key==='Escape'||e.target.matches('input,textarea,select')||key==='Tab'||key==='Enter'||key.startsWith('Arrow'))return false
    if(view==='bag'&&matches('bag')){e.preventDefault();returnToTutorial();return true}
  }else if(!e.repeat){
    if(key==='Tab'&&!e.altKey&&!e.ctrlKey&&!e.metaKey||key==='Enter'&&e.target.matches('button'))return true
    if(key==='Escape'&&tourAgentSession){commands.returnFromTourAgent();e.preventDefault();return true}
    if(tourSuccess){
      if(key==='Enter'||key===' ')advanceTutorial()
      e.preventDefault()
      return true
    }
    if(!e.ctrlKey&&!e.altKey&&!e.metaKey){
      if(id==='walk'&&['w','a','s','d','ArrowUp','ArrowDown','ArrowLeft','ArrowRight'].includes(key)){
        tourDone('You reached the pin.')
        e.preventDefault()
        return true
      }
      if(id==='zoom'&&['+','=','-'].includes(key)){
        tourZoomBy(key==='-'?1:-1)
        e.preventDefault()
        return true
      }
    }
    if(key==='Escape'&&tourDrag){tourDrag=null;redraw()}
    else if(id==='settings'&&key==='Escape')commands.tutorialAction()
    else if(key==='Escape'&&tutorialBuilding)commands.tutorialAction()
    else if(key==='Escape'&&id in tourWindowKeys)commands.skipWindows()
    else if(id==='keys'&&!tourHold&&tourKeys().some(matches)){
      const index=tourKeys().findIndex(matches),correct=index===tourKey
      const cap=world.querySelectorAll('.tour-keys .tour-cap')[index]
      cap.classList.add('held')
      tourHold={key,start:e.timeStamp,base:tourTurn,correct}
      if(!correct){
        world.querySelector('.tour-cue').textContent='Try the gold key. '+world.querySelector('.tour-cue').textContent
        e.preventDefault();return true
      }
      const animate=()=>{
        if(!tourHold||view!=='tutorial')return
        turnProgress(tourHold.base+(performance.now()-tourHold.start)*.11,30)
        requestAnimationFrame(animate)
      }
      requestAnimationFrame(animate)
    }
    else if(id==='tiled'||id==='niri'){
      if(matches('layout')||matches('layout_prev')){
        const modes=['dwindle','floating','tiled','niri']
        tourLayout=modes[(modes.indexOf(tourLayout)+(matches('layout')?1:3))%4]
        if(tourLayout===id)advanceTutorial()
        else redraw()
      }
    }else if(id==='switch'&&['next','prev','cycle','reverse','focus_left','focus_right'].some(matches)||
        id==='browser'&&matches('browser_enter')||id==='app_library'&&matches('all_apps')||
        id!=='build'&&!['walk','orbit','keys','zoom','file','parcel'].includes(id)&&matches(tourWindowKeys[id]||id)||id==='build'&&!tutorialBuilding&&matches('build'))commands.tutorialTarget()
  }
  e.preventDefault();return true
}
function tourArt(name,id){
  const paint={left:id==='walk'?'lit':'porcelain',right:id==='orbit'?'lit':'porcelain',wheel:gameplayColor(id==='zoom'?'tutorial.enamel':'tutorial.inlay')}
  if(name==='KEYCAP'){
    const active=id==='active'
    paint.top=gameplayColor(active?'tutorial.pointer':'tutorial.highlight')
    paint.bottom=gameplayColor(active?'tutorial.enamel':'tutorial.mouse_background')
    paint.edge=gameplayColor(active?'tutorial.enamel_edge':'tutorial.mouse_shade')
    return gameData.tourArt[name].replace(/\{(\w+)\}/g,(_,role)=>paint[role]||gameplayColor('tutorial.'+role))
      .replaceAll('face',id+'-face').replaceAll('wall',id+'-wall').replace('<svg ','<svg preserveAspectRatio="none" ')
  }
  return gameData.tourArt[name].replace(/\{(\w+)\}/g,(_,role)=>paint[role]||gameplayColor('tutorial.'+role))
}
function tourArrow(direction){
  return tourArt('ARROW_'+direction.toUpperCase()).replace('<svg ',`<svg aria-hidden="true" data-direction="${direction}" `)
}
function tourCap(binding,active){
  return `<kbd class="tour-cap ${active?'demo':''}" style="color:${gameplayColor('tutorial.mouse_detail')}">
    ${tourArt('SOCKET')}
    <span>${tourArt('KEYCAP',active?'active':'idle')}<b>${esc(desktopKeyLabel(binding))}</b></span>
    ${active?`<img src="${gameData.gloveCursor.hand}" alt="">${tourArrow(binding==='orbit_left'?'left':'right')}`:''}</kbd>`
}
function tourKeyboard(){
  return `<div class="tour-keys">${tourKeys().map((k,i)=>tourCap(k,!tourSuccess&&i===tourKey)).join('')}</div>`
}
function tourGesture(id){
  const arrows=id==='zoom'?['up','down']:['left','right']
  return `<div class="tour-gesture ${id}" aria-hidden="true">
    ${id==='walk'?`<span class="tour-mini-trail">${tourArt('PRINT').repeat(4)}${tourArt('PIN')}</span>`:`<span class="tour-directions">${arrows.map(tourArrow).join('')}</span>`}
    <span class="tour-mouse">${tourArt('MOUSE',id)}</span></div>`
}
function tourDesktop(id){
  if(!(id in tourWindowKeys)||id==='browser')return ''
  const pair=id!=='calculator'
  const sample=(i,title,art,draw)=>`<section class="tour-window" data-focused="${i===(pair?tourFocus:0)}"><header>${badge(art)}<b>${title}</b>${glyph('minus')}${glyph('window_maximize')}${glyph('close')}</header><section inert>${draw}</section></section>`
  return `<div class="tour-desktop ${tourLayout}">${sample(0,'Web browser','browser','<div class="tour-calculator"><output>New tab</output></div>')}
    ${pair?sample(1,'Calculator','calculator',`<div class="tour-calculator"><output>0</output>${'789÷456×123−0.=+'.split('').map(k=>`<b>${k}</b>`).join('')}</div>`):''}</div>`
}
function tourAgentPanel(id){
  const name=tourAgentName()
  if(id==='agent_setup'){
    const choices=Object.entries(gameData.tourProviders).map(([key,[provider,caption]])=>
      `<button type="button" class="chunk tour-provider-icon" title="${esc(provider)}" aria-label="${esc(provider)}"
        aria-pressed="${key===tourAgent}" data-act="chooseTourAgent:${key}" ${installingTourAgent?'disabled':''}>
        <img src="${gameData.tourProviderIcons[key]}" alt=""><span>${esc(caption)}</span></button>`).join('')
    const status=!name?'':installingTourAgent?`Installing ${name}…`:
      signedTourAgents.has(tourAgent)?(tourAgent==='t3'?'Your T3 Code agent is connected to Nooken.':`${name} is signed in on this computer.`):
      !installedTourAgents.has(tourAgent)?`Install ${name} for your Linux account to continue.`:
      tourAgent==='t3'?gameData.tourT3Signin:
      'Finish sign-in in the provider’s terminal or browser, then return here.'
    return `<div class="tour-agent-extra"><div class="tour-provider-picks">${choices}</div>${status?`<p role="status">${esc(status)}</p>`:''}
      ${installingTourAgent?'<div class="tour-install-progress" role="progressbar" aria-label="Agent installation progress"></div>':''}</div>`
  }
  return ''
}
function tourAgentWindow(){
  const t3=tourAgent==='t3'
  return `<section class="tour-agent-window chunk" role="dialog" aria-label="${esc(tourAgentName())}">
    <h2>${esc(tourAgentName())}</h2>
    <p>${t3?'Choose a provider in T3 Code, sign in, and send the copied connection message. This offline preview uses a sample account.':'Your provider displays its own sign-in prompt here. This offline preview uses a sample account.'}</p>
    ${act('Return to island','returnFromTourAgent')}
    ${act(t3?'Send sample connection message':'Finish sample sign-in','confirmSampleAgent','','primary')}
    </section>`
}
function tutorialHUD(panel=false){
  const lessons=tourSequence()
  let [id,title,words,action='',art]=lessons[tutorialStep]
  const exercise=['file','parcel'].includes(id)
  const gesture=id==='keys'||id==='orbit'||tourMouse&&['walk','zoom'].includes(id)
  const practice=gesture||exercise||['build','zoom'].includes(id)
  const agentStep=id==='agent_setup'
  let key=gesture||exercise?'':id==='settings'?'Esc':desktopKeyLabel(tourWindowKeys[id]||id)
  if(panel){[title,words]=tutorialPanels[id]||['Back to the tour','Return to the island to pick up where you left off.'];action='Continue';key=''}
  if(id==='keys'){
    const binding=tourKeys()[tourKey]
    words='Hold '+desktopKeyLabel(binding)+' to turn '+(binding==='orbit_left'?'left':'right')+' through 30°. Release when the bar fills.'
  }
  if(id==='zoom')words=tourZoom<2?'Zoom in twice. Each time, press + or = or scroll up with two fingers.':'Zoom out to return to your starting view. Press − or scroll down.'
  if(id==='agent_setup'&&tourAgent&&!installingTourAgent){
    action=signedTourAgents.has(tourAgent)?'Continue':
      (installedTourAgents.has(tourAgent)?(tourAgent==='t3'?'Open ':'Sign in to '):'Install ')+tourAgentName()
  }
  if(id==='parcel'&&tourDrop){
    title='Unpack the chair';words='Furniture lands in a box. Click the box on the island to open Builder and try placing the chair.'
    action='Unpack chair';art='chair'
  }
  if(tutorialBuilding){
    title=id==='parcel'?'Place the chair':'Plant some flowers'
    words='Move the preview over open ground. When the base turns mint, left-click to place it.'
    action='Try again';key='Esc';art=id==='parcel'?'chair':'flowers'
  }
  if(tourSuccess){words=tourSuccess;action=exercise?'Put away':'Continue';key=''}
  if(id==='switch'&&desktopBinding('cycle')!=='off')words+=` You can also use ${desktopKeyLabel('cycle')}.`
  if(id==='tiled'&&tourLayout!=='dwindle'||id==='niri'&&tourLayout!=='tiled')title+=' · '+tourLayout[0].toUpperCase()+tourLayout.slice(1)
  if(id==='visor'&&values.visor)words='Use the headset shortcut to take it off, or choose Continue.'
  const desktop=id in tourWindowKeys&&id!=='return'
  const picture=['flowers','chair','house'].includes(art)?artTile(art):art?badge(art.replace(/^app_/,'')):''
  const roles=['current_dot','complete_dot','pending_dot','pointer','hint_background','key_hint','ground_outline','ground_fill','target_border']
  const paints=roles.map(role=>`--tutorial-${role.replaceAll('_','-')}:${gameplayColor('tutorial.'+role)}`).join(';')
  let target=''
  if(id==='walk'&&!tourSuccess)target=`<button class="tour-destination" data-act="tutorialTarget" aria-label="Walk to the golden pin"><span>${tourArt('PIN')}</span><i>${tourArt('PRINT').repeat(6)}</i></button>`
  if(tourDrop){
    const tag=id==='parcel'&&!tourSuccess?'button':'div'
    target=`<${tag} class="tour-drop" style="left:${tourDrop.x}%;top:${tourDrop.y}%"${tag==='button'?' data-act="tutorialAction" aria-label="Unpack chair"':''}>${tag==='button'?tourArrow('down')+glyph('cube'):buildArt(id==='file'?'paper':'chair')}</${tag}>`
  }
  if(tutorialBuilding)target=`<div class="build-stage with-grid"><button class="builder-ground" aria-label="Place flowers"></button><div class="build-preview" style="--turn:0deg;--target-x:59%;--target-y:59%">${buildArt(art)}</div></div>`
  else if(id!=='walk'&&!panel&&!gesture&&!exercise&&!agentStep&&!tourSuccess&&!tourWindowKeys[id]&&action){
    const direction=id==='settings'?'left':'right'
    target=`<button class="tutorial-target chunk" data-act="tutorialTarget" aria-label="${esc(action)}">${picture}<span>${esc(id==='settings'?'Settings':action)}</span>${tourArrow(direction)}</button>`
  }
  const tile=exercise&&!tourDrop
  const diagram=id==='keys'?tourKeyboard():
    gesture?tourGesture(id):tile?`<button class="tour-sample chunk" type="button">${buildArt(id==='file'?'paper':'chair')}${id==='file'?'Pip.txt':'Chair'}</button>`:panel?'':picture
  const amount=id==='zoom'?tourZoom:Math.floor(Math.min(Math.abs(tourTurn),id==='keys'?30:45)),goal=id==='zoom'?4:id==='keys'?30:45
  const unit=id==='zoom'?'':'°'
  const status=tourSuccess||id==='zoom'||gesture&&id!=='walk'?`<div class="tour-meter"><i style="--done:${tourSuccess?100:amount/goal*100}%"></i><b>${tourSuccess?'Done':amount+unit+' / '+goal+unit}</b></div>`:''
  if(tourAgentSession)return `<div class="tutorial-demo" data-lesson="${id}">${tourAgentWindow()}</div>`
  return `<div class="tutorial-demo" data-lesson="${id}" style="${paints}">
    ${tourDesktop(id)}${target}
    <section class="tour-card ${panel?'side':gesture||tile||id==='file'||desktop||agentStep?'wide':''}" aria-live="polite">
      <img class="tour-mark" src="${gameData.nookenMark}" alt="">
      <header><strong>${esc(title)}</strong><span>${tutorialStep+1} of ${lessons.length+1}</span></header>
      <div class="tutorial-dots">${[...lessons,'plugins'].map((_,i)=>`<i data-dot="${i===tutorialStep?'current':i<tutorialStep?'complete':'pending'}"></i>`).join('')}</div>
      <div class="tour-lesson ${gesture||tile||id==='file'?'inset':''}">${diagram}<span class="tour-cue">${esc(words)}</span></div>
      ${tourAgentPanel(id)}
      ${status}
      <footer>${agentStep?act('Set up later','skipTourAgents'):act('Skip tutorial','skipTutorial')}${practice&&!tourSuccess&&id!=='walk'?act('Skip step','passLesson'):''}${desktop?act('Skip windows','skipWindows'):''}<i></i>${key&&key!=='Unassigned'&&!agentStep?`<kbd>${esc(key)}</kbd>`:''}${action?act(action,'tutorialAction','','primary'):''}</footer>
    </section></div>`
}
register('tutorial','Island tutorial','help',null,'first launch onboarding walking orbit zoom build apps browser windows niri tiled')
world.addEventListener('contextmenu',e=>{if(view==='tutorial')e.preventDefault()})
function turnProgress(turn,goal){
  const value=Math.min(goal,Math.floor(Math.abs(turn)))
  const meter=world.querySelector('.tour-meter')
  if(!meter)return
  meter.querySelector('i').style.setProperty('--done',value/goal*100+'%')
  meter.querySelector('b').textContent=value+'° / '+goal+'°'
  const cue=world.querySelector('.tour-cue')
  if(goal===45)cue.textContent=value===goal?'That’s it! Release the right mouse button.':'Keep dragging sideways with the right mouse button until the bar fills.'
  else if(value===goal)cue.textContent='Release '+desktopKeyLabel(tourKeys()[tourKey])+'.'
}
document.addEventListener('keyup',e=>{
  if(!tourHold||tourHold.key!==e.key||view!=='tutorial'||tourId()!=='keys')return
  if(!tourHold.correct){tourHold=null;redraw();return}
  tourTurn=tourHold.base+(e.timeStamp-tourHold.start)*.11;tourHold=null
  if(tourTurn>=30){
    if(tourKey+1===tourKeys().length){tourDone('You can now turn the camera with the keyboard.');return}
    tourKey++;tourTurn=0
  }
  redraw()
})
window.addEventListener('blur',()=>{
  if((tourHold||tourDrag)&&view==='tutorial'){tourHold=null;tourDrag=null;redraw()}
})
world.addEventListener('click',e=>{
  if(view==='tutorial'&&tourId()==='walk'&&!tourSuccess&&e.target.closest('.tour-lesson.inset'))commands.tutorialAction()
})
function tourSpot(e){
  const rect=world.querySelector('.tutorial-demo').getBoundingClientRect()
  const x=(e.clientX-rect.left)*100/rect.width,y=(e.clientY-rect.top)*100/rect.height
  return {x,y,valid:x>18&&x<82&&y>20&&y<80&&e.clientY<world.querySelector('.tour-card').getBoundingClientRect().top}
}
world.addEventListener('pointerdown',e=>{
  if(view!=='tutorial'||tourSuccess)return
  if(tourId()==='orbit'&&e.button===2)tourDrag={x:e.clientX,base:tourTurn}
  else if(e.button===0&&e.target.closest('.tour-sample')){
    tourDrag={x:e.clientX,y:e.clientY,item:tourId()==='file'?'paper':'chair'}
    world.querySelector('.tutorial-demo').insertAdjacentHTML('afterbegin',`<div class="tour-cargo build-stage with-grid" hidden><div class="tour-drop">${buildArt(tourDrag.item)}<b></b></div></div>`)
  }else return
  if(world.hasPointerCapture(e.pointerId)||e.isTrusted)world.setPointerCapture(e.pointerId)
  e.preventDefault()
})
world.addEventListener('pointermove',e=>{
  if(view!=='tutorial')return
  if(tutorialBuilding&&e.target.matches('.builder-ground')){
    world.querySelector('.tour-cue').textContent=tourSpot(e).valid?
      (tourId()==='parcel'?'This spot fits. Left-click to place the practice chair.':'This spot fits. Left-click to keep the plant here.'):'Move the preview to open ground.'
  }
  if(!tourDrag)return
  const dx=e.clientX-tourDrag.x
  if(tourDrag.item){
    if(Math.hypot(dx,e.clientY-tourDrag.y)<9)return
    const spot=tourSpot(e),cargo=world.querySelector('.tour-cargo'),ghost=cargo.querySelector('.tour-drop')
    cargo.hidden=false;tourDrag.moved=true
    ghost.style.left=spot.x+'%';ghost.style.top=spot.y+'%'
    ghost.querySelector('b').textContent=spot.valid?'Release to drop':'Move to open ground'
    ghost.classList.toggle('blocked',!spot.valid)
    return
  }
  tourTurn=tourDrag.base+dx*.0063*180/Math.PI
  const mouse=world.querySelector('.tour-mouse')
  mouse.style.animation='none';mouse.style.transform=`translateX(${Math.max(-55,Math.min(55,tourTurn*55/45))}px)`
  turnProgress(tourTurn,45)
})
world.addEventListener('pointerup',e=>{
  if(!tourDrag||view!=='tutorial')return
  const drag=tourDrag;tourDrag=null
  if(drag.item){
    const spot=tourSpot(e)
    if(!drag.moved||!spot.valid){redraw();toast('Hold the left mouse button and drag onto open ground.');return}
    tourDrop=spot
    if(drag.item==='paper'){tourDone('Your file landed. Drag a file from an app and release at “Copy here” to leave the original in place.');return}
  }else if(Math.abs(tourTurn)>=45){
    tourDone('You turned the camera with a right drag. Next, try the keys.');return
  }
  redraw()
})
world.addEventListener('lostpointercapture',()=>{if(tourDrag){tourDrag=null;redraw()}})
function tourZoomBy(direction){
  if(direction!==(tourZoom<2?-1:1))return
  if(++tourZoom===4)tourDone('Use + and − or two-finger scrolling to adjust your view.')
  else redraw()
}
world.addEventListener('wheel',e=>{
  if(view!=='tutorial')return
  if(tourId()==='zoom'&&!tourSuccess){
    e.preventDefault()
    tourZoomBy(Math.sign(e.deltaY))
  }
  if(tourLayout==='niri'&&e.shiftKey)world.querySelector('.tour-desktop')?.scrollBy(e.deltaY,0)
},{passive:false})
function refreshGameplay(){
  const [width,height]=gameData.menu.canvas
  const factor=Math.min(innerWidth/width,innerHeight/height)
  body.style.setProperty('--gameplay-scale',factor)
  const catalogSearch=content.querySelector('input[data-filter=buildCatalog]')
  if(catalogSearch&&view==='build')filterBuild(catalogSearch)
  const traySearch=world.querySelector('input[data-filter=buildTray]')
  if(traySearch)filterBuild(traySearch)
}
addEventListener('resize',refreshGameplay)
const desktopHUD=(withWindow=true)=>appDock()+`<div class="desk-world${workFocus?' work-focus':''}" aria-hidden="true"></div>`+(withWindow?desktopWindowMarkup():'')
const worldView=()=>{
  if(view==='builder')return buildSample()
  if(view==='wire')return wireWorld()
  if(view==='tutorial')return tutorialHUD()
  if(view==='desktop'||view==='stats')return desktopHUD()
  if(setupViews.includes(view))return installPreview()
  if(view==='loading'||view==='loading_failed')return launchPreview(view==='loading_failed')
  return islandHUD()
}
