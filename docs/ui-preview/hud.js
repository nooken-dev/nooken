// Camera and island hotspots share the same 16:9 crop at every window size.
const points=[
  [25,37,21,27,'projects','Enter Seaside Studio'],[18,61,14,15,'cinema','Tape deck TV'],
  [34,64,8,11,'storage','Open chest'],[39,53,6,15,'codex','Open conversation'],
  [50,57,7,20,'style','Change outfit'],[59,69,6,8,'tuner','Tune Cove Radio'],
  [62,49,15,18,'computer','Use desk'],[77,51,7,14,'device_detail','Snapmaker U1'],
  [73,58,5,14,'help','Skipper · Island guide'],[82,64,7,10,'bag','Woven basket'],
  [48,32,9,11,'build','Build'],[4,60,6,10,'browser','Browser']
]
const floorFile=()=>storedIn('floor_notes')||archiveEntries.has('floor_notes')?'':
  `<button class="bay-hit bay-floor-file" data-act="openDefaultFile:floor_notes" data-floor-file="floor_notes"
    aria-label="${esc('Open '+pocketTitle('floor_notes'))}" style="left:68%;top:70%">
    ${pocketArt('floor_notes')}<span class="world-action" aria-hidden="true"><kbd>E</kbd>${esc('Open '+pocketTitle('floor_notes'))}</span></button>`
const hitTargets=()=>`<div class="hit-map">${points.filter(p=>routeAvailable(p[4])&&(p[4]!=='codex'||!workerState.archived)).map(([x,y,w,h,id,label])=>`<button class="bay-hit" data-go="${id}" ${id==='codex'?'data-world-worker':''} aria-label="${esc(label)}" style="left:${x}%;top:${y}%;width:${w}%;height:${h}%"><span aria-hidden="true" class="world-action"><kbd>E</kbd>${esc(label)}</span></button>`).join('')}${floorFile()}</div>`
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
  const file=event.target.closest('[data-floor-file]')
  if(view==='hud'&&file){
    event.preventDefault()
    commands.item(file.dataset.floorFile)
    return
  }
  if(view!=='hud'||!event.target.closest('[data-world-worker]'))return
  event.preventDefault()
  workerPointer=[event.clientX,event.clientY]
  go('worker_menu')
  world.querySelector('.worker-menu button')?.focus({preventScroll:true})
})
const tooltipAttr=label=>`data-tooltip="${esc(label)}"`
const editShortcutTip='Right-click to edit HUD shortcuts'
function openHudContext(event){
  if(event.defaultPrevented||view!=='hud'||guide||!closed||modal.open||flyout)return
  const shortcut=event.target.closest('.hud-corner [data-go]')
  const card=event.target.closest('.hud-left [data-widget]')
  if(!shortcut&&!card)return
  event.preventDefault()
  values.corner=card?2:shortcut.closest('.hud-corner').classList.contains('top')?0:1
  hudEditorFocus=shortcut?.dataset.go||''
  go('hud_shortcuts')
}
document.addEventListener('contextmenu',openHudContext)

const notice=$('#notice')
const toastControls=['#book .sheet','#book .rail','#brand','#resume','#dock','#hints','dialog[open]',
  '.flyout:popover-open','#sink-tip','.hud-home','.reference-row','.hud-corner','.widget-column',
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
  const hotkey=keyHint||({launcher:'Super + Space',codex:'Ctrl + J',t3:'Ctrl + T'})[id]
  const tip=[titles[id]||label,hotkey].filter(Boolean).join(' · ')+(css?'':'\n'+editShortcutTip)
  const key=shortcutIcon(id)
  const control=gameData.hudControlSymbols[key]?' data-control-symbol':''
  return `<button class="hud-key ${css}" data-go="${id}"${control} aria-label="${esc(titles[id]||label)}" ${tooltipAttr(tip)}>${hudShortcutArt(key)}${labelled?`<span>${esc(label)}</span>`:keyHint?'<kbd>'+keyHint+'</kbd>':''}</button>`
}
// Read the applied profile only. Draft changes stay in the Stock settings editor.
function fitHudSpacing(){
  const hud=key=>appliedStock('ui.hud.'+key+'_px')
  const scale=appliedStock('ui.sizing.spacing_scale')
  const spacing=n=>Math.round(n*scale)
  const gap=(key,metric)=>spacing(hud(key)<0?paintMetric(metric):hud(key))
  const automatic=Math.min(hud('bottom_shortcut_margin'),Math.round(innerWidth*.02))
  const below=world.querySelector('.app-dock.below')
  const setPx=(key,n)=>body.style.setProperty('--'+key,n+'px')
  const symbolScale=Math.max(.8,Math.min(innerWidth/1920,1))*values.iconSize/100*appliedStock('ui.sizing.icon_scale')
  setPx('hud-control-icon',Math.round(paintMetric('ICON_LG')*symbolScale))
  for(const [group,edges] of [['phone',['top','left']],['top_shortcut',['top','right']],
    ['widget',['left','bottom']],['bottom_shortcut',['right','bottom']],['quickbar',['bottom']]]){
    for(const edge of edges){
      const n=hud(group+'_margin_'+edge)
      const inset=edge==='bottom'&&below?Math.max(0,automatic-11):automatic
      setPx(group.replace('_','-')+'-'+edge,n<0?inset:spacing(n))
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
function fitInterfaceHud(){
  const layout=activeInterface()?.layout.hud
  if(!layout)return
  const gap=paintMetric('MD')
  const inset=name=>parseFloat(token(name))||0
  const visible=selector=>[...document.querySelectorAll(selector)].filter(el=>el.getClientRects().length)
  const top=world.querySelector('.hud-corner.top')
  if(top&&layout.top_anchor==='top_left'){
    const left=inset('top-shortcut-right')
    const below=visible('.hud-home,.reference-row,#resume,.app-dock.above')
    const y=Math.max(inset('top-shortcut-top'),...below.map(el=>el.offsetTop+el.offsetHeight+gap))
    top.style.top=y+'px'
    top.style.maxWidth=Math.max(0,innerWidth-2*left)+'px'
  }
  const bottom=world.querySelector('.hud-corner.bottom')
  if(bottom&&layout.bottom_anchor==='bottom_center'){
    const edge=inset('bottom-shortcut-right')
    const pockets=visible('.inventory-row,.held-slot:has(button),.app-dock.below')
    const y=Math.min(innerHeight-inset('bottom-shortcut-bottom'),...pockets.map(el=>el.getBoundingClientRect().top-gap))
    const widgets=world.querySelector('.widget-column.hud-left')
    const right=innerWidth-edge
    const left=Math.min(right-paintMetric('NORMAL'),Math.max(edge,(widgets?.getBoundingClientRect().right||0)+gap))
    bottom.style.bottom=Math.max(0,innerHeight-y)+'px'
    bottom.style.maxWidth=Math.max(0,right-left)+'px'
    bottom.style.left=bound((innerWidth-bottom.offsetWidth)/2,left,right-bottom.offsetWidth)+'px'
  }
}
function pocketsRow(){
  return `<div class="inventory-row" role="group" aria-label="Pockets" style="--count:${values.pocket_slots}">${pockets.slice(0,values.pocket_slots).map((id,i)=>{
    const label=id?pocketTitle(id):`Import a file into pocket ${i+1}`
    const shortcut=(i+1)%10
    const tip=id?`${label}   ·   ${shortcut}\nDrag to place or store`:label
    return `<button class="hud-key pocket" aria-label="${esc(label)}" data-act="${id?'equip':'pocketImport'}:${i}" aria-pressed="${held===i}" ${tooltipAttr(tip)}>${id?pocketArt(id):icon('plus')}<kbd>${shortcut}</kbd></button>`
  }).join('')}</div>`
}
function equip(i){
  if(i>=values.pocket_slots)return
  if(!pockets[i]){commands.pocketImport(i);return}
  if(held===i){go('item');return}
  held=i;selectedItem=pockets[i]
  const strip=world.querySelector('.inventory-row')
  if(strip)strip.outerHTML=pocketsRow()
  const heldChip=world.querySelector('.held-slot')
  if(heldChip)heldChip.innerHTML=inHand()
}
commands.equip=i=>equip(+i)
const inHand=()=>held<0||!pockets[held]?'':`<button class="hud-pill" data-go="item" ${tooltipAttr(`Open ${pocketTitle(pockets[held])}    ${(held+1)%10}\nPlace item    X`)}>${icon('pointer')}${esc(pocketTitle(pockets[held]))}<kbd>${(held+1)%10}</kbd></button>`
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
  const tile=view==='bag'?e.target.closest('.gameplay-grid [data-act^="item:"]'):null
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
    const slot=pockets.indexOf(item)
    if(slot>=0){pockets[slot]=null;if(held===slot)held=-1}
    const stored=lockerItems.indexOf(item)
    if(stored>=0)lockerItems.splice(stored,1)
    if(view==='bag')go('hud')
    else redraw()
    toast(pocketTitle(item)+' placed on the ground')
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
  const labelled=activeInterface()?.layout.hud?.labels
  return `<div class="hud-corner ${k} dir-${values[k+'Direction']}" style="--keys:${buttons.length};--zoom:${values.iconSize/100}">${buttons.map(id=>tileButton(id,hotKeys[id],'',labelled)).join('')}</div>`
}

function islandHUD(showReference=true){
  const label=desks[values.selectedDesk]
  return '<div class="pocket-grid" hidden aria-hidden="true"></div>'+appDock(false,view==='hud'||!showReference)+hitTargets()+
    `<div class="hud-home">${tileButton('phone','Tab','home-phone')}${routeAvailable('projects')?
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
    ${room?buildAdjust('Width','W '+width+' m','buildSize:width:-2','buildSize:width:2')+buildAdjust('Depth','D '+depth+' m','buildSize:depth:-2','buildSize:depth:2')+act(roof?'Roof included':'Open top','buildRoomRoof','home'):''}
    ${!room&&['usb','link','photo','paper','lamp_desk','printer','frame','tuner'].includes(piece)?buildAdjust('Height',lift.toFixed(2)+' m','buildLift:-5','buildLift:5','Lower   [','Raise   ]',['down','up']):''}
    ${brushMode?act([1,3,5][brush]+' × '+[1,3,5][brush]+' brush','buildBrush','paint'):''}
    ${planOptions}${plan?hint(plan.pieces.length+' pieces')+act('Original finishes','originalFinishes','paint'):''}${mode==='scrub'?'':finishSwatches('Finish',plan?planFinish:finish,'buildFinish',home||room,true)}
    ${findPlot}${act('Cancel','buildCancel','close','cancel')}</aside>`
}
function buildTray(){
  const {group,open,query,only,piece}=builderState
  if(only)return `<div class="builder-tray" data-collapsed>${buildArt(piece)}<h3>${esc(buildTitle(piece))}</h3>${hint('Aim at a surface to set it down')}${act('Cancel','buildDone','','cancel')}</div>`
  const tabs=group==='Find'?gameIcon('Back to categories','builderGroup:'+builderState.formerGroup,'back')+search('Find something to build…','buildTray',query)+hint('Enter to place    ·    Right-click to pin'):
    buildGroups().map(id=>gameAction(id,'builderGroup:'+id,'',id===group?'primary':'','',`aria-pressed="${id===group}"`)).join('')+
    gameIcon('Open build catalog','openBuildCatalog','build')+gameIcon('Search everything    Ctrl + F','builderGroup:Find','find')
  return `<div class="builder-tray" ${open?'':'data-collapsed'}><div class="builder-tabs">${tabs}
    ${gameIcon('Pinned pieces    ·    Right-click a piece to pin it','builderGroup:Pins','pin',`aria-pressed="${group==='Pins'}"`)}
    ${round(`data-go="my_layouts" ${tooltipAttr('My layouts')}`,'My layouts','folder')}
    ${gameIcon(open?'Collapse':'Expand','buildFold',open?'down':'up',`aria-expanded="${open}"`)}</div>
    ${open?`<div class="builder-pieces">${buildEntries(group).map(buildTile).join('')}<p class="bay-empty" ${buildEntries(group).length?'hidden':''}>${group==='Pins'?'Right-click a piece in the catalog to keep it here.':'No matches here. Try a shorter name.'}</p></div>`:''}</div>`
}
function buildSample(){
  const {mode,only,piece,angle,hideRoofs,paint,open,target,groupSelection,undo,redo}=builderState
  const step=['coarse_spacing','normal_spacing','fine_spacing'][values.snap]
  const spacing=gameplayStock('builder.grid.'+step)
  const fine=values.snap===2,base=gameplayStock('builder.grid.minimum_guide_spacing')
  const tip=(fine?`Furniture snaps to ${spacing*100} cm. Grid lines stay ${base*100} cm apart.\n`:'')+`Change snap size   G\nHold Shift for ${gameplayStock('builder.grid.shift_spacing')*100} cm furniture placement.`
  const instruction=buildInstructions[mode]
  return `<div class="build-stage with-grid" ${open&&!only?'':'data-collapsed'}>
    <button class="builder-ground" aria-label="${piece?'Place '+esc(buildTitle(piece)):'Island building area'}"></button>
    ${paint.map(({id,x,y,angle,finish,backdrop},i)=>`<button class="builder-object" data-act="builderSelect:${i}" aria-label="${esc(buildTitle(id))}" aria-pressed="${groupSelection.includes(paint[i])}" style="--object-x:${x}%;--object-y:${y}%;--turn:${angle}deg;--object-tone:${finish*25}deg" ${backdrop?'data-backdrop':''}>${backdrop?'':buildArt(id)}</button>`).join('')}
    ${piece?`<div class="build-preview" style="--turn:${angle}deg;--target-x:${target?.[0]??50}%;--target-y:${target?.[1]??53}%">${buildArt(piece)}</div>`:''}
    <header class="builder-head">${badge('build')}<h2>Builder</h2>
    ${only?'':gameIcon('Undo   Ctrl + Z','buildHistory:undo','undo',undo.length?'':'disabled')+gameIcon('Redo   Ctrl + Y','buildHistory:redo','redo',redo.length?'':'disabled')}
    ${gameAction(fine?'Fine · '+spacing*100+' cm':spacing.toFixed(2)+' m','buildSnap','grid','',tip)}${gameAction(hideRoofs?'Show roofs':'Hide roofs','builderRoofs','eye','','Toggle roof cutaway   H')}
    ${only?'':round(`data-go="islands" ${tooltipAttr('Visit or create an island')}`,'Visit or create an island','location')}</header>
    <div class="builder-done">${act('Done','buildDone','check','primary')}</div>
    ${only?'':`<nav class="builder-tools" aria-label="Builder tools">${builderModes.map(([id,symbol,label])=>gameIcon(label,'builderTool:'+id,symbol,`aria-pressed="${mode===id}" ${id==='move'&&!groupSelection.length?'disabled':''}`)).join('')}</nav>`}
    ${buildPlacement()}<p class="builder-instruction">${esc(instruction)}</p>${buildTray()}</div>`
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
const tutorialLessons=[['walk','Click the marked ground to walk.','pointer',''],['orbit','Drag with the right mouse button to turn the camera.','rotate',''],
  ['zoom','Scroll to zoom.','find',''],['bag','Open Pockets, then return to the island.','bag','I'],
  ['phone','Open the phone, then return to the island.','phone','Tab'],['projects','Open Work corners, then return to the island.','work','M'],
  ['visor','Put on the VR headset.','eye','V']]
let tutorialStep=0
function advanceTutorial(){
  tutorialStep++
  if(tutorialStep===5&&!routeAvailable('projects'))tutorialStep++
  if(tutorialStep===6&&!values.visorPlugin)tutorialStep++
  if(tutorialStep>=tutorialLessons.length){commands.skipTutorial();return}
  redraw()
}
commands.skipTutorial=()=>{tutorialStep=0;go('hud')}
commands.tutorialAction=()=>{
  const [id]=tutorialLessons[tutorialStep]
  if(tutorialStep<3){advanceTutorial();return}
  if(id==='visor'){values.visor=true;advanceTutorial();return}
  go(id)
}
function returnToTutorial(){
  if(history.at(-1)?.view!=='tutorial'||view!==tutorialLessons[tutorialStep][0])return false
  history.pop()
  go('tutorial',true)
  advanceTutorial()
  return true
}
function tutorialKey(key){
  const [id,, ,shortcut]=tutorialLessons[tutorialStep]
  if(key.toLowerCase()===shortcut.toLowerCase()&&shortcut||id==='walk'&&['w','a','s','d','ArrowUp','ArrowDown','ArrowLeft','ArrowRight'].includes(key)){
    commands.tutorialAction();return true
  }
  return false
}
function tutorialHUD(){
  const [id,label,symbol,shortcut]=tutorialLessons[tutorialStep]
  const modes=['current_dot','complete_dot','pending_dot','pointer','hint_background','mouse_background','key_hint']
  const paints=modes.map(role=>`--tutorial-${role.replaceAll('_','-')}:${gameplayColor('tutorial.'+role)}`).join(';')
  return `<div class="tutorial-demo" data-lesson="${id}" style="${paints}"><div class="tutorial-progress">${act('Skip tutorial','skipTutorial','next')}
    <span class="tutorial-dots" role="status" aria-label="Step ${tutorialStep+1} of ${tutorialLessons.length}">${tutorialLessons.map((_,i)=>`<i data-dot="${i===tutorialStep?'current':i<tutorialStep?'complete':'pending'}"></i>`).join('')}</span></div>
    <button class="tutorial-target" data-act="tutorialAction" aria-label="${esc(label)}" ${tooltipAttr(label)}>${tutorialStep<3?'<span class="tutorial-mouse"><i></i></span>':badge(symbol)}${id==='walk'?'<span class="tutorial-ground-marker"></span>':''}${shortcut?`<kbd>${shortcut}</kbd>`:''}</button></div>`
}
commands.replayTutorial=()=>{tutorialStep=0;go('tutorial')}
register('tutorial','Island tutorial','help',null,'first launch onboarding walking orbit zoom')
world.addEventListener('contextmenu',e=>{
  if(view==='tutorial'&&tutorialStep===1){e.preventDefault();advanceTutorial()}
})
world.addEventListener('wheel',e=>{
  if(view==='tutorial'&&tutorialStep===2){e.preventDefault();advanceTutorial()}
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
  if(view==='desktop')return desktopHUD()
  if(view==='loading'||view==='loading_failed')return launchPreview(view==='loading_failed')
  return islandHUD()
}
if(!guide&&startAt){
  if(cats.includes(startAt))cat=cats.indexOf(startAt)
  else if(screens.has(startAt))view=startAt==='confirm_quit'?'system_panel':startAt
  closed=fieldModes.includes(view)
}
beginMenu()
return {go,manual,category,back,layout,changed,turn,stepCategory,key,workCornerShortcut,launcherShortcut,isSettings,panel,openNavigation,nativeCanvasScale,currentView:()=>guide?'guide':view,puffinArt:()=>artTile('puffin'),toast:showToast,unmute:()=>muted.clear(),ids:[...screens.keys()]}
})()
