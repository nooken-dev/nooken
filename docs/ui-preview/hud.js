// Camera and island hotspots share the same 16:9 crop at every window size.
const points=[
  [25,37,21,27,'projects','Seaside Studio'],[18,61,14,15,'cinema','Tape deck TV'],
  [34,64,8,11,'storage','Open chest'],[39,53,6,15,'worker_menu','Talk to Milo'],
  [50,57,7,20,'style','Change outfit'],[59,69,6,8,'tuner','Cove Radio'],
  [62,49,15,18,'computer','Use desk'],[77,51,7,14,'device_detail','Snapmaker U1'],
  [73,58,5,14,'help','Talk to Skipper'],[82,64,7,10,'bag','Woven basket'],
  [48,32,9,11,'build','Build'],[4,60,6,10,'browser','Browser']
]
const hitTargets=()=>`<div class="hit-map">${points.filter(p=>routeAvailable(p[4])).map(([x,y,w,h,id,label])=>`<button class="bay-hit" data-go="${id}" aria-label="${label}" style="left:${x}%;top:${y}%;width:${w}%;height:${h}%"><span>${label}</span></button>`).join('')}</div>`
const tooltip=label=>`<span aria-hidden="true" class="hud-tip">${esc(label)}</span>`

const notice=$('#notice')
const toastControls=['#book .sheet','#book .rail','#brand','#resume','#dock','#hints','dialog[open]',
  '.flyout:popover-open','#sink-tip','.hud-home','.reference-row','.hud-corner','.widget-column',
  '.app-dock','.held-slot button','.inventory-row','.inventory-row kbd','.hud-tip','.bay-hit span',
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
  const x=innerWidth/2-width/2,y=shelf?.height?shelf.top-height-gap:bottom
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
function showToast(message){
  dismissToast()
  const now=Date.now(),last=recentNotices[0]
  if(last?.message!==message||now-last.time>=appliedStock('ui.phone.duplicate_notice_ms')){
    recentNotices.unshift({message,time:now})
    if(recentNotices.length>appliedStock('ui.phone.notice_limit'))recentNotices.pop()
    if(view==='phone'&&values.phoneTab===2)redraw()
  }
  notice.innerHTML=icon('check')+'<span>'+esc(message)+'</span>'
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

function tileButton(id,keyHint='',css=''){
  const label=shortcutName(id)
  return `<button class="hud-key ${css}" data-go="${id}" aria-label="${esc(label)}">${badge(shortcutIcon(id))}${keyHint?'<kbd>'+keyHint+'</kbd>':''}${tooltip(label)}</button>`
}
// Read the applied profile only. Draft changes stay in the Stock settings editor.
function fitHudSpacing(){
  const hud=key=>appliedStock('ui.hud.'+key+'_px')
  const scale=appliedStock('ui.sizing.spacing_scale')
  const spacing=n=>Math.round(n*scale)
  const gap=(key,metric)=>spacing(hud(key)<0?appliedStock('ui.metrics.space_'+metric):hud(key))
  const automatic=Math.min(hud('bottom_shortcut_margin'),Math.round(innerWidth*.02))
  const below=world.querySelector('.app-dock.below')
  const setPx=(key,n)=>body.style.setProperty('--'+key,n+'px')
  for(const [group,edges] of [['phone',['top','left']],['top_shortcut',['top','right']],
    ['widget',['left','bottom']],['bottom_shortcut',['right','bottom']],['quickbar',['bottom']]]){
    for(const edge of edges){
      const n=hud(group+'_margin_'+edge)
      const inset=edge==='bottom'&&below?Math.max(0,automatic-11):automatic
      setPx(group.replace('_','-')+'-'+edge,n<0?inset:spacing(n))
    }
  }
  setPx('phone-gap',gap('phone_gap','lg'))
  setPx('top-shortcut-gap',gap('top_shortcut_gap','md'))
  setPx('bottom-shortcut-gap',spacing(hud('bottom_shortcut_gap')))
  setPx('widget-gap',gap('widget_gap','gap'))
  setPx('widget-compact-gap',gap('widget_gap','snug'))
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
function pocketsRow(){
  return `<div class="inventory-row" role="group" aria-label="Pockets" style="--count:${values.pocket_slots}">${pockets.slice(0,values.pocket_slots).map((id,i)=>`<button class="hud-key pocket" aria-label="${esc(itemTitle(id))}" data-act="equip:${i}" aria-pressed="${held===i}">${artTile(id)}<kbd>${(i+1)%10}</kbd>${tooltip(itemTitle(id))}</button>`).join('')}</div>`
}
function equip(i){
  if(i>=values.pocket_slots)return
  if(held===i){go('item');return}
  held=i;selectedItem=pockets[i]
  const strip=world.querySelector('.inventory-row')
  if(strip)strip.outerHTML=pocketsRow()
  const heldChip=world.querySelector('.held-slot')
  if(heldChip)heldChip.innerHTML=inHand()
}
commands.equip=i=>equip(+i)
const inHand=()=>held<0?'':`<button class="hud-pill" data-go="item">${icon('pointer')}${esc(itemTitle(selectedItem))}<kbd>${(held+1)%10}</kbd></button>`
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
  }
  world.querySelector('.pocket-grid').hidden=false
  world.insertAdjacentHTML('beforeend',`<div class="pocket-drop" data-blocked>
    <div class="pocket-ghost" aria-hidden="true">${artTile(pocketDrag.item)}</div>
    <div class="pocket-drop-card"><b>${esc(itemTitle(pocketDrag.item))}</b><strong role="status"></strong><small>R rotates · Esc cancels</small></div>
  </div>`)
  pocketDrag.preview=world.lastElementChild
}
function aimPocketDrop(x,y){
  const {preview}=pocketDrag
  const valid=document.elementFromPoint(x,y)?.classList.contains('pocket-grid')===true
  preview.toggleAttribute('data-blocked',!valid)
  preview.style.setProperty('--drop-x',x+'px')
  preview.style.setProperty('--drop-y',y+'px')
  const status=preview.querySelector('[role=status]')
  const message=valid?'Place on ground':'Keep the full footprint inside the build area.'
  if(status.textContent!==message)status.textContent=message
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
  const tile=view==='bag'?e.target.closest('.item-grid [data-act^="item:"]'):null
  const item=slot?pockets[+slot.dataset.act.split(':')[1]]:tile?.dataset.act.slice(5)
  if(item)pocketDrag={pointer:e.pointerId,x:e.clientX,y:e.clientY,item,turn:0}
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
  const item=pocketDrag.item
  cancelPocketDrop()
  if(valid){
    if(view==='bag')go('hud')
    toast(itemTitle(item)+' placed on the ground')
  }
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
  return `<div class="hud-corner ${k} dir-${values[k+'Direction']}" style="--keys:${buttons.length};--zoom:${values.iconSize/100}">${buttons.map(id=>tileButton(id,hotKeys[id])).join('')}</div>`
}

function islandHUD(){
  const label=desks[values.selectedDesk]
  return '<div class="pocket-grid" hidden aria-hidden="true"></div>'+appDock()+hitTargets()+
    `<div class="hud-home">${tileButton('phone','Tab','home-phone')}${routeAvailable('projects')?'<button class="hud-pill location" data-go="projects">'+icon('work')+'<span>'+esc(label)+'</span>'+icon('down')+'</button>':''}</div>
    <div class="reference-row"><button class="hud-pill" data-go="index">${icon('grid')}All screens</button><button class="hud-pill" data-go="guide" aria-label="UI guide">${icon('bookmark')}<span>UI guide</span></button></div>
    ${corner('top')}${corner('bottom')}
    ${widgetColumn()}
    <div class="held-slot">${inHand()}</div>${pocketsRow()}
    ${values.show_fps?'<button data-go="stats" class="fps-chip hud-pill">60 FPS</button>':''}`
}
Object.assign(values,{lens:0,spin:0})
function cameraHUD(){
  return `<div class="camera-mask ${values.capGrid?'grid':''}"><i></i><i></i><i></i><i></i></div>
  <div class="camera-head">${to('hud','Done','close')}${act(values.capGrid?'Hide grid':'Show grid','grid','grid')}${round('data-act="resetCam"','Reset view','undo')}${to('album','Album','photos')}</div>
  <div class="camera-controls">
    <div class="lens-picker">${['0.6×','1×','2×','3×'].map((n,i)=>act(n,'lens:'+i,'',values.lens===i?'primary':'')).join('')}</div>
    <button class="shutter" data-act="capture" aria-label="Take photo">${icon('camera')}</button>
    <div class="lens-picker">${demo('Wave','heart')}${demo('Hide me','eye')}</div>
  </div>`
}
commands.grid=()=>{values.capGrid=!values.capGrid;redraw()}
commands.lens=n=>{values.lens=+n;redraw()}
commands.resetCam=()=>{values.lens=0;values.capGrid=false;redraw()}
const buildSample=()=>`<div class="build-stage ${values.grid?'with-grid':''}">
  <div class="build-preview" style="--turn:${values.spin*90}deg">${artTile(selectedItem)}</div>
  <div class="camera-head">${to('hud','Done','check','primary')}${to('build','Catalog','build')}${round('data-act="buildToggle:grid" aria-pressed="'+values.grid+'"','Grid','grid')}${round('data-act="buildToggle:roofs" aria-pressed="'+values.roofs+'"','Roofs','home')}${round('data-go="build_tools"','Build tools','sliders')}</div>
  <div class="build-bar"><strong>${esc(itemTitle(selectedItem))}</strong><div>${act('Rotate','rotate','rotate')}${to('customize','Color','paint')}${demo('Move','move')}${demo('Place','check','primary')}</div></div>
  </div>`
commands.buildToggle=k=>{values[k]=!values[k];redraw()}
commands.rotate=()=>{values.spin=(values.spin+1)%4;redraw()}
commands.capture=()=>{photo=values.time===3?body.classList.contains('night')?2:body.classList.contains('sunset')?1:0:values.time;go('photo');toast('Photo preview')}
const desktopHUD=()=>appDock()+'<div class="desk-world" aria-hidden="true"></div>'
const worldView=()=>view==='camera'?cameraHUD():view==='builder'?buildSample():view==='desktop'?desktopHUD():view==='loading'?`<div class="loading-bay"><div>${badge('game')}<h1>Puffin Bay</h1>${progress(84)}<p>Preparing Seaside Studio…</p>${to('hud','Enter island','island','primary')}</div></div>`:islandHUD()
if(!guide&&startAt){
  if(cats.includes(startAt))cat=cats.indexOf(startAt)
  else if(screens.has(startAt))view=startAt==='confirm_quit'?'system_panel':startAt
  closed=fieldModes.includes(view)
}
beginMenu()
return {go,manual,category,back,layout,changed,turn,key,workCornerShortcut,launcherShortcut,isSettings,panel,openNavigation,toast:showToast,unmute:()=>muted.clear(),ids:[...screens.keys()]}
})()
