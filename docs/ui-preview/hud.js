// Camera and island hotspots share the same 16:9 crop at every window size.
const points=[
  [25,37,21,27,'projects','Seaside Studio'],[18,61,14,15,'cinema','Tape deck TV'],
  [34,64,8,11,'storage','Open chest'],[39,53,6,15,'worker_menu','Talk to Milo'],
  [50,57,7,20,'style','Change outfit'],[59,69,6,8,'tuner','Cove Radio'],
  [62,49,15,18,'computer','Use desk'],[77,51,7,14,'printer_camera','Snapmaker U1'],
  [73,58,5,14,'help','Talk to Skipper'],[82,64,7,10,'bag','Woven basket'],
  [48,32,9,11,'build','Build'],[4,60,6,10,'browser','Browser']
]
const hitTargets=()=>`<div class="hit-map">${points.map(([x,y,w,h,id,label])=>`<button class="bay-hit" data-go="${id}" aria-label="${label}" style="left:${x}%;top:${y}%;width:${w}%;height:${h}%"><span>${label}</span></button>`).join('')}</div>`
const tooltip=label=>`<span aria-hidden="true" class="hud-tip">${esc(label)}</span>`
function tileButton(id,keyHint='',css=''){
  const label=css==='dock-key'?dockName(id):shortcutName(id)
  if(id==='divider')return '<i class="dock-rule"></i>'
  return `<button class="hud-key ${css}" data-go="${id}" aria-label="${esc(label)}">${badge(shortcutIcon(id))}${keyHint?'<kbd>'+keyHint+'</kbd>':''}${tooltip(label)}</button>`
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
const hotKeys={bag:'I',camera:'C',build:'B',phone:'Tab',projects:'M',watch:'H',visor:'V',islands:'T',help:'F1'}
function corner(k){
  const buttons=lists[k].filter(available)
  return `<div class="hud-corner ${k} dir-${values[k+'Direction']}" style="--keys:${buttons.length};--zoom:${values.iconSize/100}">${buttons.map(id=>tileButton(id,hotKeys[id])).join('')}</div>`
}

function islandHUD(){
  const label=['Seaside Studio','Harbor Landing','Lighthouse Lookout'][values.spot]
  return hitTargets()+
    `<div class="hud-home">${tileButton('phone','Tab','home-phone')}<button class="hud-pill location" data-go="projects">${icon('work')}<span>${label}</span>${icon('down')}</button></div>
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
const windowBar=(name,id)=>`<div class="window-bar"><b>${name}</b>${round('data-go="'+id+'"','Open '+name,'window_maximize')}${round('data-go="hud"','Return to island','close')}</div>`
function desktopHUD(){
  const visible=values.showDock?lists.dock:['launcher']
  return `<div class="desk-world pos-${values.dockposition} layout-${values.defaultLayout}">
    <div class="desk-head">${to('hud','Island','island','primary')}${to('projects',desks[values.selectedDesk],'work')}${to('window_settings','Layout','tiled')}${round('data-go="system_panel"','Computer settings','sliders')}</div>
    <div class="desk-windows"><section class="desk-window">${windowBar('Workbench','editor')}<div class="desk-inner">${input('welcome.md','editorText','Welcome to the island!\n\nThe boat leaves at sunset.\nMeet us by the green door.','',true)}${actions(demo('Save','check','primary'),to('drawer','Files','folder'),to('codex','Ask Pip','agent'))}</div></section>
    <section class="desk-window">${windowBar('Island journal','browser')}<div class="desk-inner">${preview(0)}${title('A new studio by the sea')}${hint('Look for the teal door across from the radio.')}${actions(to('reader','Read field notes','file'))}</div></section></div>
    <div aria-label="Desktop dock" class="app-dock ${values.dockvisibility===2?'auto-hide':''}">${visible.map(id=>tileButton(id,'','dock-key')).join('')||tileButton('launcher')}</div>
  </div>`
}
const worldView=()=>view==='camera'?cameraHUD():view==='builder'?buildSample():view==='desktop'?desktopHUD():view==='loading'?`<div class="loading-bay"><div>${badge('game')}<h1>Puffin Bay</h1>${progress(84)}<p>Preparing Seaside Studio…</p>${to('hud','Enter island','island','primary')}</div></div>`:islandHUD()
if(!guide&&startAt){
  if(cats.includes(startAt))cat=cats.indexOf(startAt)
  else if(screens.has(startAt))view=startAt==='confirm_quit'?'system_panel':startAt
  closed=fieldModes.includes(view)
}
beginMenu()
return {go,category,back,layout,changed,turn,key,isSettings,panel,openNavigation,unmute:()=>muted.clear(),ids:[...screens.keys()]}
})()
