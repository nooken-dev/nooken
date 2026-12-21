// Camera and island hotspots share the same 16:9 crop at every window size.
const points=[
  [25,37,21,27,'projects','Enter Seaside Studio','house'],[18,61,14,15,'cinema','Tape deck TV','tv'],
  [34,64,8,11,'storage','Open chest','trunk'],[39,53,6,15,'codex','Open conversation'],
  [50,57,7,20,'style','Change outfit'],[61,56,8,19,'hermes','Open Hermes dashboard'],[59,69,6,8,'tuner','Tune Cove Radio','tuner'],
  [62,49,15,18,'computer','Use desk','shore'],[77,51,7,14,'device_detail','Snapmaker U1','printer'],
  [73,58,5,14,'help','Skipper · Island guide'],[82,64,7,10,'storage','Open basket','basket'],
  [48,32,9,11,'build','Build'],[4,60,6,10,'browser','Browser','link']
]
const moonPoints=()=>values.lunar==='cabin'?[
  [50,17,16,20,'computer','Use desk'],[50,61,8,22,'style','Change outfit'],
  [88,60,14,22,'storage','Open shelf'],[50,89,20,12,'hud','Leave habitat','','moonLanding']
]:values.lunar==='far'?[[50,60,8,22,'style','Change outfit'],[75,48,19,24,'hud','Enter lunar habitat','','moonEnter']]:[
  [50,60,8,22,'style','Change outfit'],[34,45,21,26,'hud','Enter lunar habitat','','moonEnter'],
  [72,53,15,16,'build','Lunar rover'],[86,56,9,22,'islands','Moon directory']
]
const floorFile=()=>awayFromIsland()||storedIn('floor_notes')||archiveEntries.has('floor_notes')?'':
  `<button class="bay-hit bay-floor-file" data-act="openDefaultFile:floor_notes" data-inspect-item="floor_notes"
    aria-label="${esc('Open '+pocketTitle('floor_notes'))}" style="left:68%;top:70%">
    ${pocketArt('floor_notes')}<span class="world-action" aria-hidden="true"><kbd>E</kbd>${esc('Open '+pocketTitle('floor_notes'))}</span></button>`
const officePoints=()=>values.officeFloor===1?[
  [26,13,15,20,'computer','Use desk'],[74,13,15,20,'computer','Use desk'],
  [50,35,24,18,'islands','Office directory'],[50,59,8,20,'style','Change outfit'],
  [10,65,17,36,'islands','Elevator to 2 · Studio','',2],[90,65,17,36,'islands','Elevator to 2 · Studio','',2]
]:[
  [42,29,16,20,'computer','Use desk'],[50,59,8,20,'style','Change outfit'],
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
    <img src="${hermesPortrait(hermesActivity)}" alt="">${hermesBadge(hermesActivity,true)}<span class="world-action" aria-hidden="true"><kbd>E</kbd>Open Hermes dashboard · Subagent</span></button>`).join(''):''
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
commands.openHermesDashboard=()=>toast('The official Hermes Webapp opens in Puffin Bay’s hosted browser.')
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
const hitTargets=()=>`<div class="hit-map">${islandPoints().filter(p=>routeAvailable(p[4])&&(p[4]!=='codex'||!workerState.archived)&&(p[4]!=='hermes'||values.hermesPlugin)).map(([x,y,w,h,id,label,item,floor])=>{
  const hermes=id==='hermes', setup=hermes&&hermesActivity==='setup'
  const attention=hermes&&hermesActivity==='attention'
  if(hermes)label=hermesLabel(hermesActivity)
  return `<button class="bay-hit${hermes?' hermes-visitor'+hermesMotion():''}${setup?' hermes-setup':''}${attention?' hermes-attention':''}" ${floor?`data-act="${onMoon()?floor:'officeFloor:'+floor}"`:item==='basket'?'data-act="openStorage:basket"':hermes?'data-act="openHermesDashboard"':`data-go="${id}"`} ${id==='codex'?'data-world-worker':''} ${item?`data-inspect-item="${item}"`:''} aria-label="${esc(label)}" style="left:${x}%;top:${y}%;width:${w}%;height:${h}%">${hermes?`<img src="${hermesPortrait(hermesActivity)}" alt="">${hermesBadge(hermesActivity)}`:''}<span aria-hidden="true" class="world-action"><kbd>E</kbd>${esc(label)}</span></button>`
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
const editShortcutTip='Right-click to edit HUD shortcuts'
function openHudShortcutEditor(corner,id){
  values.corner=corner
  hudEditorFocus=id
  go('hud_shortcuts')
}
function openHudContext(event){
  if(event.defaultPrevented||view!=='hud'||guide||!closed||modal.open||flyout)return
  const shortcut=event.target.closest('.hud-corner [data-go],.hud-corner [data-more-hud],.hud-overflow [data-go]')
  const card=event.target.closest('.hud-left [data-widget]')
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
  if(appContextKey(event)&&event.target.closest?.('[data-app-shortcut]'))openHudContext(event)
})

const notice=$('#notice')
const toastControls=['#book .sheet','#book .rail','#brand','#resume','#dock','#hints','dialog[open]',
  '.flyout:popover-open','.hud-overflow[open]','#sink-tip','.hud-home','.reference-row','.hud-corner','.widget-column',
  '.app-dock','.held-slot button','.inventory-row','.inventory-row kbd','#control-tooltip:popover-open','.world-action','.addon-status',
  '.fps-chip','.camera-head','.camera-controls','.build-bar','.pocket-drop-card','.launcher-app-background'].join(',')
let toastFrame,toastTimer,toastAnimation
function dismissToast(){
  clearTimeout(toastTimer)
  cancelAnimationFrame(toastFrame)
  toastAnimation?.cancel()
  notice.hidden=true
}
function placeToast(){
  const gap=parseFloat(token('toast-clearance'))
  const {width,height}=notice.getBoundingClientRect()
  const right=innerWidth-gap-width,bottom=innerHeight-gap-height
  if(right<gap||bottom<gap)return false
  const pockets=world.querySelector('.held-slot button,.inventory-row')
  const shelf=pockets?.getBoundingClientRect()
  const x=innerWidth/2-width/2,y=shelf?.height&&!pocketsOnTop()?shelf.top-height-gap:bottom
  const origin=[bound(x,gap,right),bound(y,gap,bottom)]
  const xs=[origin[0]],ys=[origin[1]],obstacles=[]
  for(const el of document.querySelectorAll(toastControls)){
    const rect=el.getBoundingClientRect()
    if(!rect.width||!rect.height||getComputedStyle(el).visibility!=='visible')continue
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
  addPhoneNotice(message,symbol)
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

function tileButton(id,keyHint='',css='',labelled=false){
  const label=shortcutName(id)
  const titles={phone:'Open your phone',camera:'Take a picture',help:'Controls and shortcuts',
    system_panel:'System tray and controls',build:'Arrange and build',codex:'Pip chat',t3:'T3 Code'}
  const app=['calculator','t3'].includes(id)
  if(desktopShortcuts.has(id)&&desktopBinding(id)==='off')keyHint=''
  const hotkey=app?appKey(id):keyHint||({launcher:'Super + Space',codex:'Ctrl + J'})[id]
  const tip=[titles[id]||label,hotkey].filter(Boolean).join(' · ')+(css?'':'\n'+(app?appShortcutHelp:editShortcutTip))
  const key=hudShortcutIcon(id)
  const control=gameData.hudControlSymbols[key]||!badges[key]?' data-control-symbol':''
  const art=hudShortcutArt(key)
  return `<button class="hud-key ${css}" data-go="${id}"${control}${app?' data-app-shortcut':''}
    aria-label="${esc((titles[id]||label)+(app?appKeyTip(id):''))}" ${tooltipAttr(tip)}>${art}
    ${labelled?`<span>${esc(label)}</span>`:''}${app?appKeycap(id):!labelled&&keyHint?'<kbd>'+keyHint+'</kbd>':''}</button>`
}
// Read the applied profile only. Draft changes stay in the Stock settings editor.
function shortcutTileSize(kind){
  const canvas=nativeCanvasScale()||1
  const scale=bound(innerWidth/canvas/1920,.8,1)*values.iconSize/100
  const base=Math.round(appliedStock('ui.hud.'+kind+'_shortcut_size_px')*scale)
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
  const symbolSize=Math.round(paintMetric('ICON_LG')*appliedStock('ui.sizing.icon_scale'))
  const symbolScale=bound(innerWidth/canvas/1920,.8,1)*values.iconSize/100
  setPx('hud-control-icon',Math.round(symbolSize*symbolScale)*canvas)
  setPx('hud-shortcut-corner',Math.round(paintMetric('R_CARD')*appliedStock('ui.sizing.corner_scale'))*canvas)
  setPx('bottom-shortcut-size',shortcutTileSize('bottom'))
  setPx('settings-shortcut-size',shortcutTileSize('large'))
  for(const [group,edges] of [['phone',['top','left']],['top_shortcut',['top','right']],
    ['widget',['left','bottom']],['bottom_shortcut',['right','bottom']],['quickbar',['top','bottom']]]){
    for(const edge of edges){
      const n=hud(group+'_margin_'+edge)
      setPx(group.replace('_','-')+'-'+edge,n<0?automatic:spacing(n))
    }
  }
  setPx('phone-gap',gap('phone_gap','LG'))
  setPx('top-shortcut-gap',gap('top_shortcut_gap','MD'))
  setPx('bottom-shortcut-gap',spacing(hud('bottom_shortcut_gap')))
  setPx('widget-gap',gap('widget_gap','GAP'))
  setPx('widget-compact-gap',gap('widget_gap','SNUG'))
  const count=values.pocket_slots
  const value=hud(count>8?'quickbar_dense_gap':'quickbar_gap')
  const requested=spacing(value<0?Math.min(count>8?9:13,Math.round(innerWidth*.007)):value)
  const width=Math.min(hud('quickbar_width'),innerWidth*(innerWidth<=940 ? .92 : .44))
  // A phone-sized preview can be narrower than the game's minimum canvas.
  const fit=Math.max(0,Math.floor((width-count*28)/(count-1)))
  const separation=Math.min(requested,fit)
  setPx('quickbar-gap',separation)
  setPx('pocket-size',Math.min(hud('quickbar_slot_size'),Math.max(56,Math.round(innerWidth*.0415)),
    Math.floor((width+separation)/count)-separation))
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
  if(!top)return
  const snug=paintMetric('SNUG'),dock=world.querySelector('.app-dock.above.island')
  let y=parseFloat(token('quickbar-top'))||0
  // A top dock that would touch the row keeps its edge and the pockets sit below it.
  if(dock?.offsetHeight){
    const left=(innerWidth-row.offsetWidth)/2,dockLeft=(innerWidth-dock.offsetWidth)/2
    if(dockLeft-snug<left+row.offsetWidth&&dockLeft+dock.offsetWidth+snug>left&&dock.offsetTop-snug<y+row.offsetHeight)
      y=Math.max(y,dock.offsetTop+dock.offsetHeight+snug)
  }
  // On narrow windows the row moves below the phone, work corner or Settings it would touch.
  const gap=paintMetric('MD'),left=(innerWidth-row.offsetWidth)/2
  for(const control of all('#world-hud .hud-home,#world-hud .reference-row,#resume').filter(el=>el.offsetHeight)){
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
  const phone=world.querySelector('.hud-home')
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
    Math.min(spacing('phone-top'),spacing('top-shortcut-top'))):0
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
      bounds={left:Math.max(rightOf(phone)+gap,below?0:shelfRight+gap),right:shown(settings)?settings.offsetLeft-separation:right,top:y,bottom}
      edge={left:inset,right,top:afterSettings,bottom}
      // The column below Settings passes beside top pockets, or below them when they reach the corner.
      if(!below&&shelfRight>right-paintMetric('PICKER')-gap)edge.top=Math.max(edge.top,shelfBottom+gap)
      else if(!below)edge.left=Math.max(edge.left,shelfRight+gap)
      if(alignment==='left'){
        const yStart=Math.max(y,bottomOf(phone)+gap,shown(settings)?bottomOf(settings)+gap:y,below?y:shelfBottom+gap)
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
    const shortcut=(i+1)%10
    const tip=id?`${label}   ·   ${shortcut}\nDrag to place or store`:label
    return `<button class="hud-key pocket" aria-label="${esc(label)}" data-act="${id?'equip':'pocketImport'}:${i}" aria-pressed="${held===i}" ${tooltipAttr(tip)}>${id?pocketArt(id):icon('plus')}<kbd>${shortcut}</kbd></button>`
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
const inHand=()=>held<0||!pockets[held]?'':`<button class="hud-pill" data-go="item" ${tooltipAttr(`Open ${pocketTitle(pockets[held])}    ${(held+1)%10}\nPlace item    X`)}>${icon('pointer')}${esc(pocketTitle(pockets[held]))}<kbd>${(held+1)%10}</kbd></button>`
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
      ${packed?parcelArt:pocketArt(id)}<span class="world-action" aria-hidden="true"><kbd>E</kbd>${esc(label)}</span></button>`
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
const hotKeys={bag:'I',camera:'C',build:'B',phone:'Tab',projects:'M',watch:'H',visor:'V',islands:'T',help:'F1'}
function corner(k){
  const buttons=lists[k].filter(available)
  const labelled=activeInterface()?.layout.hud?.labels
  const title=`Show all ${k} HUD shortcuts`
  return `<div class="hud-corner ${k}" data-hud-corner="${k}" style="--shortcut-size:${shortcutTileSize(k==='top'?'large':'bottom')}px;--shortcut-compact-size:${shortcutTileSize('compact')}px">
    ${buttons.map(id=>tileButton(id,hotKeys[id],'',labelled)).join('')}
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
  const side=Math.max(...buttons.map(button=>parseFloat(getComputedStyle(button).width)))
  grid.style.setProperty('--hud-overflow-cell',side+'px')
  const style=getComputedStyle(panel)
  const inset=spacing('MD'), gap=parseFloat(getComputedStyle(grid).gap)
  const padX=parseFloat(style.paddingLeft)+parseFloat(style.paddingRight)+parseFloat(style.borderLeftWidth)+parseFloat(style.borderRightWidth)
  const padY=parseFloat(style.paddingTop)+parseFloat(style.paddingBottom)+parseFloat(style.borderTopWidth)+parseFloat(style.borderBottomWidth)
  const width=innerWidth-2*inset-padX
  let height=innerHeight-2*inset-padY
  let rows=Math.max(1,Math.floor((height+gap)/(side+gap)))
  const columns=bound(Math.max(Math.ceil(Math.sqrt(buttons.length)),Math.ceil(buttons.length/rows)),1,
    Math.max(1,Math.floor((width+gap)/(side+gap))))
  if(buttons.length>rows*columns){
    height-=footer.offsetHeight+parseFloat(style.gap)
    rows=Math.max(1,Math.floor((height+gap)/(side+gap)))
  }
  grid.style.setProperty('--hud-overflow-columns',columns)
  hudOverflow={panel,trigger,buttons,footer,previous,next,inset,columns,perPage:rows*columns,page:0}
  commands.hudOverflowPage(0)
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
  const left=activeInterface()?.layout.hud?.[corner+'_anchor']==='top_left'
  const gap=parseFloat(getComputedStyle(panel).getPropertyValue('--hud-overflow-gap'))
  panel.style.left=bound(left?anchor.right+gap:anchor.left-gap-panel.offsetWidth,inset,Math.max(inset,innerWidth-inset-panel.offsetWidth))+'px'
  panel.style.top=bound(corner==='top'?anchor.top:anchor.bottom-panel.offsetHeight,inset,Math.max(inset,innerHeight-inset-panel.offsetHeight))+'px'
  buttons[start].focus({preventScroll:true})
}
function hudOverflowKey(key,pad){
  if(key==='Escape'){closeHudOverflow();return true}
  if(key==='Enter'&&pad){document.activeElement.click();return true}
  if(!['ArrowUp','ArrowDown','ArrowLeft','ArrowRight','Home','End'].includes(key))return false
  const {panel,columns}=hudOverflow
  const buttons=[...panel.querySelectorAll('button:not([hidden],:disabled)')]
  const current=buttons.indexOf(document.activeElement)
  const step={ArrowUp:-columns,ArrowDown:columns,ArrowLeft:-1,ArrowRight:1}[key]
  const index=key==='Home'?0:key==='End'?buttons.length-1:(current+step+buttons.length)%buttons.length
  buttons[index].focus({preventScroll:true})
  return true
}

function islandHUD(showReference=true){
  const label=desks[values.selectedDesk]
  return '<div class="pocket-grid" hidden aria-hidden="true"></div>'+terrainArt()+appDock(false,view==='hud'||!showReference)+hitTargets()+groundButtons()+
    `<div class="hud-home">${routeAvailable('phone')?tileButton('phone','Tab','home-phone'):''}${routeAvailable('projects')?
      `<button class="hud-pill location" data-go="projects" ${tooltipAttr('Switch work corners · '+label+'   M\nResume this corner   Ctrl + Space')}>${icon('work')}<span>${esc(label)}</span>${icon('down')}</button>`:''}</div>
    ${showReference?`<div class="reference-row"><button class="hud-pill" data-go="index">${icon('grid')}All screens</button><button class="hud-pill" data-go="guide" aria-label="UI guide">${icon('bookmark')}<span>UI guide</span></button></div>`:''}
    ${renderPluginStatus()}
    ${corner('top')}${corner('bottom')}
    ${widgetColumn()}
    <div class="held-slot">${inHand()}</div>${pocketsRow()}
    ${values.show_fps?'<button data-go="stats" class="fps-chip hud-pill">60 FPS</button>':''}`
}
Object.assign(values,{lens:1,capGrid:false})
const cameraPoses=['Wave','Wave','Joy','Thinking','Sleepy']
let photoPose=0,photoHidden=false,photoSaving=false,photoPan=[0,0]
const lensDistances=()=>['wide_distance','standard_distance','zoom_in_distance','close_distance'].map(key=>appliedStock('photo.camera.'+key))
function cameraScale(index){const presets=lensDistances();return presets[1]/presets[index]}
function resetCamera(){values.lens=1;values.capGrid=false;photoPose=0;photoHidden=false;photoPan=[0,0]}
function cameraHUD(){
  const styles=`--photo-grid:${gameplayColor('camera_overlay.grid')};--photo-shutter:${gameplayColor('camera_overlay.shutter_normal')};--photo-shutter-hover:${gameplayColor('camera_overlay.shutter_hover')};--photo-shutter-down:${gameplayColor('camera_overlay.shutter_pressed')};--photo-shutter-edge:${gameplayColor('camera_overlay.shutter_border')};--photo-selected:${gameplayColor('camera_overlay.tool_selected')};--photo-selected-hover:${gameplayColor('camera_overlay.tool_selected_hover')};--photo-selected-ink:${gameplayColor('camera_overlay.tool_selected_text')}`
  return `<div class="camera-overlay" style="${styles}"><div class="camera-pan" aria-hidden="true"></div><div class="camera-mask ${values.capGrid?'grid':''}"><i></i><i></i><i></i><i></i></div>
  <div class="camera-head">${gameAction('Done','leaveCamera','close','','Leave camera    Esc')}${gameAction(values.capGrid?'Hide grid':'Show grid','grid','grid','','Rule of thirds    G')}${gameIcon('Reset view    Middle click','resetCam','undo')}${to('album','Album','photos')}</div>
  <div class="camera-controls">
    <div class="lens-picker" role="group" aria-label="Lens">${lensDistances().map((_,i)=>gameAction(Number(cameraScale(i).toFixed(1))+'×','lens:'+i,'',values.lens===i?'primary':'','',`aria-pressed="${values.lens===i}"`)).join('')}</div>
    <button class="chunk shutter" data-act="capture" aria-label="Take photo" ${tooltipAttr('Take photo    Space')} ${photoSaving?'disabled':''}>${icon('camera')}</button>
    <div class="lens-picker">${gameAction(cameraPoses[photoPose],'cameraPose','heart',photoPose?'primary':'','Cycle through poses for the camera',`aria-pressed="${photoPose>0}" ${photoHidden?'disabled':''}`)}${gameAction(photoHidden?'Show me':'Hide me','poseVisible','eye',photoHidden?'primary':'','',`aria-pressed="${photoHidden}"`)}</div>
  </div></div>`
}
commands.grid=()=>{values.capGrid=!values.capGrid;redraw()}
commands.lens=n=>{values.lens=+n;redraw()}
commands.resetCam=()=>{values.lens=1;values.capGrid=false;photoPan=[0,0];redraw()}
commands.leaveCamera=()=>{if(history.length)back();else go('hud')}
commands.cameraPose=()=>{if(!photoHidden){photoPose=(photoPose+1)%cameraPoses.length;redraw()}}
commands.poseVisible=()=>{photoHidden=!photoHidden;if(photoHidden)photoPose=0;redraw()}
function applyCameraPan(){
  body.style.setProperty('--photo-x',photoPan[0]+'px')
  body.style.setProperty('--photo-y',photoPan[1]+'px')
}
world.addEventListener('pointerdown',e=>{
  const target=e.target
  if(!target.matches('.camera-pan'))return
  if(e.button===1){e.preventDefault();commands.resetCam();return}
  if(e.button!==0)return
  target.setPointerCapture(e.pointerId)
  target.onpointermove=move=>{
    if(!move.buttons)return
    photoPan[0]=Math.min(innerWidth*.22,Math.max(-innerWidth*.22,photoPan[0]+move.movementX))
    photoPan[1]=Math.min(innerHeight*.22,Math.max(-innerHeight*.22,photoPan[1]+move.movementY))
    applyCameraPan()
  }
  target.onlostpointercapture=()=>{target.onpointermove=null}
})
commands.capture=()=>{
  if(photoSaving)return
  photoSaving=true
  const png='Puffin Bay '+new Date().toISOString().slice(0,19).replace('T',' ').replaceAll(':','.')+'.png'
  const background=getComputedStyle($('#scene')).backgroundImage.match(/^url\("?([^"\)]+)"?\)$/)?.[1]||''
  const empty=pockets.slice(0,values.pocket_slots).indexOf(null),id='album-photo-'+photoNames.length
  importedFiles.set(id,png)
  if(empty<0)lockerItems.push(id)
  else pockets[empty]=id
  gameData.album.push([png,background,pocketLocation(id)])
  photoNames.push(png)
  redraw()
  world.querySelector('.camera-overlay')?.animate([{background:gameplayColor('camera_overlay.flash')},{background:'transparent'}],{duration:values.motion?0:gameplayStock('photo.camera.flash_seconds')*1000})
  setTimeout(()=>{
    photoSaving=false
    if(view==='camera')redraw()
    toast(`${png}   ·   ${pocketLocation(id)}`)
  },Math.max(100,gameplayStock('photo.camera.flash_seconds')*1000))
}
const builderModes=[['select','pointer','Select · Shift-drag to add'],['move','move','Move a selected piece · M'],['paint','paint','Paint furniture and buildings'],['lift','bag','Put objects in your pockets'],['scrub','grid','Lift a path or floor'],['erase','trash','Remove scenery and empty furniture']]
const buildInstructions={select:'Drag open ground to select   ·   Drag a piece to move   ·   Shift-drag to add   ·   Shift-click to toggle',
  place:'Click to place   ·   R to rotate   ·   Shift for fine placement',move:'Click to set it down   ·   R to rotate   ·   Esc to cancel',
  room:'Point at clear ground to preview your room   ·   R to rotate',erase:'Click to remove empty furniture or scenery',
  paint:'Choose a swatch, then click an object to repaint it',lift:'Click a prop to put it in your pockets',
  brush:'Drag to paint   ·   Hold Shift for a rectangle',scrub:'Drag across tiles to remove them'}
function builderInstruction(){
  return builderState.parcel?'Click to place   ·   R to rotate   ·   Esc to cancel':buildInstructions[builderState.mode]
}
function finishSwatches(key,selected,command,outdoor=false,builder=false){
  const palette=outdoor?'outdoor_finish_':'furniture_finish_'
  return `<div class="finish-swatches" role="group" aria-label="${esc(key)}">${gameData.finishes.map((name,i)=>
    `<button class="round" data-act="${command}:${i}" ${tooltipAttr(builder?'Finish '+(i+1):name)} aria-label="${esc(builder?'Finish '+(i+1):name)}" aria-pressed="${selected===i}" style="--finish:${gameplayColor('catalog.'+palette+(i+1))}">${selected===i?icon('check'):''}</button>`).join('')}</div>`
}
function buildAdjust(label,value,down,up,small='Smaller',large='Larger',icons=['minus','plus']){
  return `<div class="build-adjust" role="group" aria-label="${label}">${gameIcon(small,down,icons[0])}<output>${esc(value)}</output>${gameIcon(large,up,icons[1])}</div>`
}
function buildPlacement(){
  const {mode,piece,angle,width,depth,roof,lift,brush,finish,selection,homePlan,homePlot,plan,planFinish,groupSelection}=builderState
  if(mode==='select'&&selection)return `<aside class="builder-panel"><div>${buildArt(selection.id)}<h3>${esc(groupSelection.length>1?`${groupSelection.length} selected`:buildTitle(selection.id))}</h3></div>
    ${act('Move   M','builderTool:move','move','primary')}${!inventorySpec(selection.id).file?actions(gameAction('Copy','place:'+selection.id,'copy','','Duplicate   Ctrl + D'),gameAction('Save set','saveSelectedLayout','folder','','Save a layout   Ctrl + S')):''}
    ${act('Details','item:'+selection.id,'more')}${act('Pocket','buildPocket','bag')}${act('Remove','builderRemove','trash','danger')}${act('Clear selection','buildCancel')}</aside>`
  if(!['place','move','room','brush','scrub','paint'].includes(mode))return ''
  const home=piece==='project_home',room=mode==='room',brushMode=mode==='brush'||mode==='scrub',name=piece?buildTitle(piece):mode==='paint'?'Repaint':'Lift tiles'
  const [homeName,info,art]=gameData.homePlans[homePlan]
  const planOptions=home?buildAdjust('Project home layout',homeName,'buildHomePlan:-1','buildHomePlan:1','Previous layout','Next layout',['left','right'])+
    `<div class="home-plan-image" role="img" aria-label="${esc(homeName)}" style="background-image:url(${art});background-position:${finish%3*50}% ${finish<3?0:100}%" ${tooltipAttr(info)}></div><strong>${esc(desks[values.selectedDesk])}</strong>${hint(info)}`:''
  const findPlot=home?actions(gameAction(homePlot?'Next plot':'Find plot','buildFindPlot','location','','Find clear ground and leave room for the front door'),gameAction('Build here','buildAtCenter','check','primary','Build at the center of the view. Click on the ground to place elsewhere.')):''
  return `<aside class="builder-panel placement-panel" ${home?'data-home-plan':''}><h3>${esc(name)}</h3>
    ${['place','move','room'].includes(mode)?buildAdjust('Rotation',angle+'°','buildAngle:-90','buildAngle:90','Rotate left','Rotate   R · Shift + R for 15°',['left','rotate']):''}
    ${room?buildAdjust('Width','W '+width+' m','buildSize:width:-2','buildSize:width:2')+buildAdjust('Depth','D '+depth+' m','buildSize:depth:-2','buildSize:depth:2')+(awayFromIsland()?'':act(roof?'Roof included':'Open top','buildRoomRoof','home')):''}
    ${!room&&['usb','link','photo','paper','lamp_desk','printer','frame','tuner'].includes(piece)?buildAdjust('Height',lift.toFixed(2)+' m','buildLift:-5','buildLift:5','Lower   [','Raise   ]',['down','up']):''}
    ${brushMode?act([1,3,5][brush]+' × '+[1,3,5][brush]+' brush','buildBrush','paint'):''}
    ${planOptions}${plan?hint(plan.pieces.length+' pieces')+act('Original finishes','originalFinishes','paint'):''}${mode==='scrub'||piece.startsWith('shared.')?'':finishSwatches('Finish',plan?planFinish:finish,'buildFinish',home||room,true)}
    ${findPlot}${act('Cancel','buildCancel','close','cancel')}</aside>`
}
function buildTray(){
  const {group,open,query,only,piece}=builderState
  if(only)return `<div class="builder-tray" data-collapsed>${buildArt(piece)}<h3>${esc(buildTitle(piece))}</h3>${hint('Aim at a surface to set it down')}${act('Cancel','buildDone','','cancel')}</div>`
  const tabs=group==='Find'?gameIcon('Back to categories','builderGroup:'+builderState.formerGroup,'back')+search('Find something to build…','buildTray',query)+hint('Enter to place    ·    Right-click to pin'):
    '<div class="builder-categories" role="group" aria-label="Build categories">'+
    buildGroups().map(id=>gameAction(groupTitle(id),'builderGroup:'+id,'',id===group?'primary':'','',`aria-pressed="${id===group}"`)).join('')+'</div>'+
    gameIcon('Open build catalog','openBuildCatalog','build')+gameIcon('Search everything    Ctrl + F','builderGroup:Find','find')
  return `<div class="builder-tray" ${open?'':'data-collapsed'}><div class="builder-tabs">${tabs}
    ${gameIcon('Pinned pieces    ·    Right-click a piece to pin it','builderGroup:Pins','pin',`aria-pressed="${group==='Pins'}"`)}
    ${round(`data-go="my_layouts" ${tooltipAttr('My layouts')}`,'My layouts','folder')}
    ${gameIcon(open?'Collapse':'Expand','buildFold',open?'down':'up',`aria-expanded="${open}"`)}</div>
    ${open?`<div class="builder-pieces">${buildEntries(group).map(buildTile).join('')}<p class="bay-empty" ${buildEntries(group).length?'hidden':''}>${group==='Pins'?'Right-click a piece in the catalog to keep it here.':'No matches here. Try a shorter name.'}</p></div>`:''}</div>`
}
function buildSample(){
  const {mode,only,piece,angle,hideRoofs,paint,open,target,targetSurface,groupSelection,undo,redo}=builderState
  const step=['coarse_spacing','normal_spacing','fine_spacing'][values.snap]
  const spacing=gameplayStock('builder.grid.'+step)
  const fine=values.snap===2,base=gameplayStock('builder.grid.minimum_guide_spacing')
  const tip=(fine?`Furniture snaps to ${spacing*100} cm. Grid lines stay ${base*100} cm apart.\n`:'')+`Change snap size   G\nHold Shift for ${gameplayStock('builder.grid.shift_spacing')*100} cm furniture placement.`
  const [x,y]=target||[50,53]
  const issue=target?builderIssue(x,y,targetSurface):''
  return `<div class="build-stage with-grid" ${open&&!only?'':'data-collapsed'}>
    <button class="builder-ground" aria-label="${piece?'Place '+esc(buildTitle(piece)):'Island building area'}"></button>
    ${terrainArt()}
    ${paint.map(({id,x,y,angle,finish,backdrop,terrain},i)=>terrain?'':`<button class="builder-object" data-act="builderSelect:${i}" aria-label="${esc(buildTitle(id))}" aria-pressed="${groupSelection.includes(paint[i])}" style="--object-x:${x}%;--object-y:${y}%;--turn:${angle}deg;--object-tone:${finish*25}deg" ${backdrop?'data-backdrop':''} ${inventorySpec(id).surface?'data-surface="tabletop"':''}>${backdrop?'':buildArt(id)}</button>`).join('')}
    ${piece?`<div class="build-preview" ${issue?'data-blocked':''} style="--turn:${angle}deg;--target-x:${x}%;--target-y:${y}%">${buildArt(piece)}</div>`:''}
    <header class="builder-head">${badge('build')}<h2>Builder</h2>
    ${only?'':gameIcon('Undo   Ctrl + Z','buildHistory:undo','undo',undo.length?'':'disabled')+gameIcon('Redo   Ctrl + Y','buildHistory:redo','redo',redo.length?'':'disabled')}
    ${gameAction(fine?'Fine · '+spacing*100+' cm':spacing.toFixed(2)+' m','buildSnap','grid','',tip)}${awayFromIsland()?'':gameAction(hideRoofs?'Show roofs':'Hide roofs','builderRoofs','eye','','Toggle roof cutaway   H')}
    ${only?'':round(`data-go="islands" ${tooltipAttr('Visit or create an island')}`,'Visit or create an island','location')}</header>
    <div class="builder-done">${act('Done','buildDone','check','primary')}</div>
    ${only?'':`<nav class="builder-tools" aria-label="Builder tools">${builderModes.map(([id,symbol,label])=>gameIcon(label,'builderTool:'+id,symbol,`aria-pressed="${mode===id}" ${id==='move'&&!groupSelection.length?'disabled':''}`)).join('')}</nav>`}
    ${buildPlacement()}<p class="builder-instruction" role="status" ${issue?'data-blocked':''}>${esc(issue||builderInstruction())}</p>${buildTray()}</div>`
}
commands.buildPocket=()=>{
  const id=builderState.selection?.id
  if(!id)return
  const previous=builderSnapshot()
  if(!takeToPockets(id))return
  builderState.undo.push(previous)
  builderState.redo.length=0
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
  ['walk','Welcome to Puffin Bay','Left-click the golden pin. Walk into its ring to finish this step.','Walk to pin'],
  ['orbit','Turn with the mouse','Hold the right mouse button and drag sideways through 45°. Then release.'],
  ['keys','Turn with the keyboard',''],
  ['zoom','Zoom in and out',''],
  ['bag','Look in your pockets','Open the highlighted bag to see what you brought to the island.','Open Pockets','bag'],
  ['file','Drop a practice file','Hold the left mouse button on Pip.txt. Drag it to open ground and release when the base turns mint.'],
  ['parcel','Drop a piece of furniture','Drag the chair onto open ground and release. It lands in a box. This practice chair is temporary.'],
  ['phone','Take out your phone','Open the phone at the top left to find your island tools.','Open phone','phone'],
  ['build','Build on your island','Open Builder to place a real plant. It will stay on your island. Choose Skip step to leave the island as it is.','Open Builder','build'],
  ['projects','Meet your work corners','Open the project at the top left to see how you can switch between workspaces.','Work corners','work'],
  ['app_library','Use your computer here','Open All apps to see what’s installed on your computer. After the tour, click a desk to work there, too.','All apps','all_apps'],
  ...Object.entries(gameData.tourWindows).map(([id,item])=>[id,...item]),
  ['settings','Open Settings','Press Esc on the island or click the gear to find your controls and preferences.','Open Settings','settings'],
  ['agent_setup','Connect an agent','An agent can help you explore, build, change settings and work with apps. Pick the one you want to use.','','agent'],
  ['agent_build','Build your starter village','Open your agent, paste the prompt and send it. Return to the island to see what it builds.','','house'],
  ['visor','Try virtual screens','Click the headset to see app windows around you, or finish the tour without wearing it.','Finish','visor']
]
const tutorialPanels={
  bag:['Carry items and files','Use Import files to copy files into Pockets. Close Pockets to try dragging a sample onto the island.'],
  phone:['Your island tools','The Island tab holds Build, Camera and Travel. Close the phone to try building.'],
  projects:['A desk for each project','Each corner keeps its files and apps together. Close this window to find your apps.'],
  app_library:['Your real apps','Search here to open an app inside the game. Close All apps to try working in two windows.'],
  settings:['Make it yours','Change the look, sound and controls here. Find Replay tutorial under Controls. Close Settings to continue.']
}
const tourSequence=()=>tutorialLessons.filter(([id])=>['projects','phone'].includes(id)?routeAvailable(id):id==='keys'?tourKeys().length:id!=='visor'||values.visorPlugin)
let tutorialStep=0,tutorialBuilding=false,tourDrag=null,tourLayout='dwindle',tourFocus=1
const tourId=()=>tourSequence()[tutorialStep]?.[0]
const tourPanel=()=>history.at(-1)?.view==='tutorial'
const tourKeys=()=>['orbit_left','orbit_right'].filter(k=>desktopBinding(k)!=='off')
let tourSuccess='',tourTurn=0,tourKey=0,tourHold=null,tourZoom=0,tourDrop=null
let tourAgent='',tourAgentSession='',tourAgentMessage='',tourVillage=false
let chosenIslandAgent=''
const signedTourAgents=new Set()
const installedTourAgents=new Set(['codex','opencode'])
let installingTourAgent=''
const tourAgentName=()=>gameData.tourProviders[tourAgent]?.[0]||''
const tourAgentRequest=()=>tourAgent==='t3'?gameData.tourT3Request:gameData.tourRequest
function resetPractice(){
  if(tutorialBuilding)clearBuild()
  tutorialBuilding=false;tourDrag=null;tourSuccess='';tourTurn=0;tourKey=0;tourHold=null;tourZoom=0;tourDrop=null
}
function resetTutorial(){
  resetPractice();tutorialStep=0;tourLayout='dwindle';tourFocus=1
  tourAgent='';tourAgentSession='';tourAgentMessage='';tourVillage=false;signedTourAgents.clear()
  installingTourAgent=''
}
function tourDone(words){
  tourSuccess=words;tourDrag=null;tourHold=null;redraw()
}
function advanceTutorial(){
  resetPractice()
  tutorialStep++
  if(!tourId()){commands.skipTutorial();toast('The island is yours. Replay the tour in Settings → Controls.');return}
  if(view==='tutorial')redraw()
  else go('tutorial',true)
}
commands.skipTutorial=()=>{resetTutorial();history.length=0;go('hud')}
commands.passLesson=advanceTutorial
commands.skipWindows=()=>{tutorialStep=tourSequence().findIndex(([id])=>id==='settings');redraw()}
commands.chooseTourAgent=id=>{
  if(installingTourAgent||!Object.hasOwn(gameData.tourProviders,id))return
  tourAgent=id;tourAgentMessage='';redraw()
}
commands.skipTourAgents=()=>{
  tutorialStep=tourSequence().findIndex(([id])=>id==='agent_build')
  tourAgentSession=''
  advanceTutorial()
}
commands.returnFromTourAgent=()=>{tourAgentSession='';redraw()}
commands.confirmSampleAgent=()=>{
  if(tourAgentSession!=='signin')return
  signedTourAgents.add(tourAgent);commands.returnFromTourAgent()
}
commands.copyTourRequest=()=>{
  tourAgentMessage='Prompt copied in the preview.';redraw()
}
commands.buildSampleVillage=()=>{
  if(tourAgentSession!=='chat'||!signedTourAgents.has(tourAgent))return
  tourVillage=true;tourAgentSession=''
  tourDone('Your furnished cottage is ready. It stays on the island after the tour.')
}
commands.tutorialTarget=()=>{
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
    if(signedTourAgents.has(tourAgent)){chosenIslandAgent=tourAgent;tourAgentMessage='';advanceTutorial()}
    else{tourAgentSession='signin';redraw()}
    return
  }
  if(id==='agent_build'){
    if(signedTourAgents.has(tourAgent)){tourAgentSession='chat';redraw()}
    return
  }
  if(id==='walk'){tourDone('You reached the pin. You can also walk with the movement keys.');return}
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
    if(tourSuccess){e.preventDefault();return true}
    if(key==='Escape'&&tourDrag){tourDrag=null;redraw()}
    else if(id==='phone'&&matches(id)||id==='settings'&&key==='Escape')commands.tutorialAction()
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
  return `<div class="tour-desktop ${tourLayout}">${sample(0,'Web browser','browser',screens.get('browser')?.draw?.()||'')}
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
      signedTourAgents.has(tourAgent)?(tourAgent==='t3'?'Your T3 Code agent is connected to Puffin Bay.':`${name} is signed in on this computer.`):
      !installedTourAgents.has(tourAgent)?`Install ${name} for your Linux account to continue.`:
      tourAgent==='t3'?gameData.tourT3Signin:
      'Finish sign-in in the provider’s terminal or browser, then return here.'
    return `<div class="tour-agent-extra"><div class="tour-provider-picks">${choices}</div>${status?`<p role="status">${esc(status)}</p>`:''}
      ${installingTourAgent?'<div class="tour-install-progress" role="progressbar" aria-label="Agent installation progress"></div>':''}</div>`
  }
  if(id==='agent_build'&&!tourSuccess){
    return `<div class="tour-agent-extra"><blockquote>${esc(tourAgentRequest())}</blockquote>
      <p role="status">${esc(tourAgentMessage||'Waiting for your agent to place the cottage.')}</p>
      ${act('Copy prompt','copyTourRequest','copy')}</div>`
  }
  return ''
}
function tourAgentWindow(){
  const signin=tourAgentSession==='signin'
  const t3=tourAgent==='t3'
  return `<section class="tour-agent-window chunk" role="dialog" aria-label="${esc(tourAgentName())}">
    <h2>${esc(tourAgentName())}</h2>
    <p>${signin?(t3?'Choose a provider in T3 Code, sign in, and send the copied connection message. This offline preview uses a sample account.':'Your provider displays its own sign-in prompt here. This offline preview uses a sample account.'):esc(tourAgentRequest())}</p>
    ${act('Return to island','returnFromTourAgent')}
    ${signin?act(t3?'Send sample connection message':'Finish sample sign-in','confirmSampleAgent','','primary'):act('Run sample build','buildSampleVillage','','primary')}
    </section>`
}
function tutorialHUD(panel=false){
  const lessons=tourSequence()
  let [id,title,words,action='',art]=lessons[tutorialStep]
  const exercise=['file','parcel'].includes(id)
  const gesture=['walk','orbit','keys','zoom'].includes(id)
  const practice=gesture||exercise||id==='build'
  const agentStep=['agent_setup','agent_build'].includes(id)
  let key=gesture||exercise?'':id==='settings'?'Esc':desktopKeyLabel(tourWindowKeys[id]||id)
  if(panel){[title,words]=tutorialPanels[id]||['Back to the tour','Return to the island to pick up where you left off.'];action='Continue';key=''}
  if(id==='keys'){
    const binding=tourKeys()[tourKey]
    words='Hold '+desktopKeyLabel(binding)+' to turn '+(binding==='orbit_left'?'left':'right')+' through 30°. Release when the bar fills.'
  }
  if(id==='zoom')words=tourZoom<2?'Scroll up twice over the island. Then you’ll scroll back.':'Now scroll down to return to your starting view.'
  if(id==='agent_setup'&&tourAgent&&!installingTourAgent){
    action=signedTourAgents.has(tourAgent)?'Continue':
      (installedTourAgents.has(tourAgent)?(tourAgent==='t3'?'Open ':'Sign in to '):'Install ')+tourAgentName()
  }
  if(id==='agent_build')action='Open '+tourAgentName()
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
  if(id==='visor'&&values.visor)words='Click the headset to take it off, or finish the tour to keep wearing it.'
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
  else if(!panel&&!gesture&&!exercise&&!agentStep&&!tourSuccess&&!tourWindowKeys[id]){
    const direction=['phone','projects','settings'].includes(id)?'left':'right'
    target=`<button class="tutorial-target chunk" data-act="tutorialTarget" aria-label="${esc(action)}">${picture}<span>${esc(id==='settings'?'Settings':action)}</span>${tourArrow(direction)}</button>`
  }
  const tile=exercise&&!tourDrop
  const diagram=id==='keys'?tourKeyboard():
    gesture?tourGesture(id):tile?`<button class="tour-sample chunk" type="button">${buildArt(id==='file'?'paper':'chair')}${id==='file'?'Pip.txt':'Chair'}</button>`:panel?'':picture
  const amount=id==='zoom'?tourZoom:Math.floor(Math.min(Math.abs(tourTurn),id==='keys'?30:45)),goal=id==='zoom'?4:id==='keys'?30:45
  const unit=id==='zoom'?'':'°'
  const status=tourSuccess||gesture&&id!=='walk'?`<div class="tour-meter"><i style="--done:${tourSuccess?100:amount/goal*100}%"></i><b>${tourSuccess?'Done':amount+unit+' / '+goal+unit}</b></div>`:''
  if(tourAgentSession)return `<div class="tutorial-demo" data-lesson="${id}">${tourAgentWindow()}</div>`
  return `<div class="tutorial-demo" data-lesson="${id}" style="${paints}">
    ${tourDesktop(id)}${target}${tourVillage?`<div class="tour-built-home">${buildArt('house')}</div>`:''}
    <section class="tour-card ${panel?'side':gesture||tile||id==='file'||desktop||agentStep?'wide':''}" aria-live="polite">
      <svg class="tour-puffin" viewBox="-4 0 118 66" aria-hidden="true">${$('#puff').innerHTML}</svg>
      <header><strong>${esc(title)}</strong><span>${tutorialStep+1} of ${lessons.length}</span></header>
      <div class="tutorial-dots">${lessons.map((_,i)=>`<i data-dot="${i===tutorialStep?'current':i<tutorialStep?'complete':'pending'}"></i>`).join('')}</div>
      <div class="tour-lesson ${gesture||tile||id==='file'?'inset':''}">${diagram}<span class="tour-cue">${esc(words)}</span></div>
      ${tourAgentPanel(id)}
      ${status}
      <footer>${act('Skip tutorial','skipTutorial')}${practice&&!tourSuccess&&id!=='walk'?act('Skip step','passLesson'):''}${agentStep&&!tourSuccess?act(id==='agent_setup'?'Set up later':'Skip build','skipTourAgents'):''}${desktop?act('Skip windows','skipWindows'):''}<i></i>${key&&key!=='Unassigned'&&!agentStep?`<kbd>${esc(key)}</kbd>`:''}${action?act(action,'tutorialAction','','primary'):''}</footer>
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
world.addEventListener('wheel',e=>{
  if(view!=='tutorial')return
  if(tourId()==='zoom'&&!tourSuccess){
    e.preventDefault()
    if(Math.sign(e.deltaY)!==(tourZoom<2?-1:1))return
    if(++tourZoom===4)tourDone('You zoomed in and out. Scroll either way to adjust your view.')
    else redraw()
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
  if(view==='camera')return cameraHUD()
  if(view==='builder')return buildSample()
  if(view==='wire')return wireWorld()
  if(view==='tutorial')return tutorialHUD()
  if(view==='desktop'||view==='stats')return desktopHUD()
  if(view==='install_choice')return installPreview()
  if(view==='loading'||view==='loading_failed')return launchPreview(view==='loading_failed')
  return islandHUD()
}
if(!guide&&startAt){
  if(cats.includes(startAt))cat=cats.indexOf(startAt)
  else if(screens.has(startAt))view=startAt==='confirm_quit'?'system_panel':startAt
  closed=fieldModes.includes(view)
}
beginMenu()
return {go,manual,category,back,layout,changed,turn,stepCategory,key,tutorialKey,workCornerShortcut,launcherShortcut,isSettings,panel,openNavigation,nativeCanvasScale,hudOverflowOpen:()=>!!hudOverflow,hudOverflowKey,currentView:()=>guide?'guide':view,puffinArt:()=>artTile('puffin'),toast:showToast,unmute:()=>muted.clear(),ids:[...screens.keys()]}
})()
