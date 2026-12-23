// Scene coordinates and layout descriptions come from the game's preview.
const example=document.createElement('aside')
example.className='window-example'
example.setAttribute('aria-label','Window preview')
example.innerHTML=`<header>${icon('desktop')}<div><strong aria-live="polite"></strong></div>${button('Layout','data-preview-layout hidden aria-haspopup="listbox" aria-expanded="false"')}${button('Windows','data-choose-window hidden aria-haspopup="dialog" aria-expanded="false"')}${round('data-zoom-window hidden','Fit entire window','full')}${round('data-replay','Replay window layout','reload')}</header>
  <div class="sample-screen"><div class="sample-desktop"></div><div class="sample-dock"><i></i><i></i><i></i><i></i></div><div class="sample-snap" hidden></div></div><p></p>`
const sampleDesk=example.querySelector('.sample-desktop'),replay=example.querySelector('[data-replay]')
sampleDesk.setAttribute('aria-label','Preview desktop')
const snapPreview=example.querySelector('.sample-snap')
let demoMode='',demoTimer,exampleView='',showDeskLayout=false
// Each selected window owns its video, so changing layout or editing a field
// never starts another capture or replaces a stream that is already playing.
const chooseWindow=example.querySelector('[data-choose-window]'),zoomWindow=example.querySelector('[data-zoom-window]')
const layoutButton=example.querySelector('[data-preview-layout]')
const sourceList=stockPopup('preview-sources','dialog')
sourceList.setAttribute('aria-label','Preview windows')
const panes=new Map()
let requestId=0,actualPixels=true,previewMode='',activePane,dragPane,shareId=0

const windowMark=key=>`<span class="window-control">${icon(key)}</span>`
function addPane(id,title,markup,stream){
  const pane=document.createElement('div')
  pane.className='sample-window live-window'
  pane.dataset.pane=id
  const minimize=example.hasAttribute('data-window-controls')?'window_minimize':'minus'
  const symbols=['visor','minus','window_maximize','close']
  pane.innerHTML=`<div>${icon('grid')}<b></b>${icon('visor')}${windowMark(minimize)}${windowMark('window_maximize')}${windowMark('close')}</div>
    ${stream?'<video muted autoplay playsinline></video>':'<section inert>'+markup+'</section>'}
    <aside class="window-edge-actions" aria-label="Window controls">
      ${round('data-edge-action="minimize"','Minimize to dock','minus')}
      ${round('data-edge-action="maximize"','Maximize window','window_maximize')}
      ${round('data-edge-action="close"','Close app','close')}
    </aside>`
  pane.querySelector('b').textContent=title
  for(const control of pane.querySelectorAll('[data-edge-action]'))control.onclick=()=>edgeAction(id,control.dataset.edgeAction)
  if(stream){
    pane.querySelector('video').srcObject=stream
    stream.getVideoTracks()[0].addEventListener('ended',()=>{if(panes.has(id))dropPane(id)},{once:true})
  }
  panes.set(id,{pane,title,stream})
  sampleDesk.append(pane)
  activePane=id
}
function addBuiltin(id){
  if(id==='map'){
    const map=commands.previewMap()
    addPane(id,map.name+' · Island map',map.html)
    const chart=panes.get(id).pane.querySelector('.region-chart')
    chart.parentElement.style.backgroundColor=chart.style.getPropertyValue('--water')
  }else addPane(id,'Island camera','<div class="bay-picture scene-live"></div>')
}
function releasePane({pane,stream,motion}){
  motion?.cancel()
  if(stream){
    stream.getTracks().forEach(track=>track.stop())
    pane.querySelector('video').srcObject=null
  }
  pane.remove()
}
function dropPane(id){
  const item=panes.get(id)
  panes.delete(id)
  releasePane(item)
  if(!panes.size)addBuiltin('map')
  if(!panes.has(activePane))activePane=[...panes.keys()].at(-1)
  updateWindows()
  if(flyout===sourceList)listWindows()
}
function stopPreview(){
  requestId++
  if(flyout===sourceList)closeFlyout(false)
  for(const item of panes.values())releasePane(item)
  panes.clear()
  dragPane=null
  snapPreview.hidden=true
  actualPixels=true
  previewMode=''
}
addEventListener('pagehide',stopPreview)

async function addSharedWindow(){
  closeFlyout()
  const token=++requestId
  try{
    const stream=await navigator.mediaDevices.getDisplayMedia({
      video:{displaySurface:'window'},audio:false,selfBrowserSurface:'exclude',monitorTypeSurfaces:'exclude'
    })
    const track=stream.getVideoTracks()[0],surface=track?.getSettings().displaySurface
    if(token!==requestId||!track||track.readyState==='ended'||surface&&surface!=='window'){
      stream.getTracks().forEach(t=>t.stop())
      if(token===requestId)example.querySelector('p').textContent='Select a single app window to preview it.'
      return
    }
    addPane('shared'+ ++shareId,track.label||'Shared window','',stream)
    updateWindows()
  }catch{
    if(token===requestId)example.querySelector('p').textContent='No window added. Your selection is unchanged.'
  }
}

function listWindows(){
  const builtins=[['map','Island map'],['camera','Island camera']]
  const apps=[...panes].filter(([,p])=>p.stream).map(([id,item])=>[id,item.title])
  sourceList.innerHTML=`<div class="source-heading"><b>Preview windows</b>${round('data-dismiss-sources','Close preview windows list','close')}</div>`+
    [...apps,...builtins].map(([id,title])=>{
      const locked=!id.startsWith('shared')&&panes.size===1&&panes.has(id)
      return `<div class="source-line" ${locked?'data-tooltip="Keep at least one window open."':''}>
      ${icon(id==='map'?'island':id==='camera'?'camera':'desktop')}<span>${esc(title)}</span>
      <button type="button" class="switch" data-source="${id}" role="switch" aria-checked="${panes.has(id)}" aria-label="${esc(title)}"
        ${locked?'disabled':''}>${panes.has(id)?'On':'Off'}</button></div>`
    }).join('')+(navigator.mediaDevices?.getDisplayMedia?button('Add window','data-add-window','plus'):'')
  sourceList.querySelector('[data-dismiss-sources]').onclick=()=>closeFlyout()
  sourceList.querySelector('[data-add-window]')?.addEventListener('click',addSharedWindow)
  for(const control of sourceList.querySelectorAll('[data-source]'))control.onclick=()=>{
    const id=control.dataset.source
    if(panes.get(id)?.pane.hidden){panes.get(id).pane.hidden=false;activePane=id;updateWindows();listWindows()}
    else if(panes.has(id))dropPane(id)
    else{addBuiltin(id);updateWindows();listWindows()}
    const next=sourceList.querySelector('[data-source="'+id+'"]:enabled')||sourceList.querySelector('button')
    next.focus({preventScroll:true})
  }
  if(flyout===sourceList)placeNear(sourceList,chooseWindow)
}
chooseWindow.onclick=()=>{
  if(flyout===sourceList)return closeFlyout()
  listWindows()
  attachStockPopup(sourceList,chooseWindow)
  sourceList.querySelector('button').focus({preventScroll:true})
}
zoomWindow.onclick=()=>{actualPixels=!actualPixels;updateWindows()}
layoutButton.onclick=()=>openOptions(layoutButton,'Preview layout',layouts,layouts.indexOf(previewMode),index=>{
  previewMode=layouts[index]
  dragPane=null
  snapPreview.hidden=true
  updateWindows()
})
function updateWindows(){
  if(!panes.size){addBuiltin('map');addBuiltin('camera')}
  if(!previewMode)previewMode=layouts[values.defaultLayout]
  layoutButton.innerHTML=esc(previewMode)+icon('down')
  chooseWindow.innerHTML=icon('window_restore')+'Windows · '+panes.size
  zoomWindow.hidden=![...panes.values()].some(item=>item.stream)
  zoomWindow.setAttribute('aria-label',actualPixels?'Fit entire window':'Show actual pixels')
  zoomWindow.innerHTML=icon(actualPixels?'full':'find')
  example.dataset.arrange=previewMode
  placeWindows()
}
function placeWindows(animate=true){
  if(!panes.size||!sampleDesk.clientWidth)return
  const area=sampleDesk.getBoundingClientRect(),density=area.width/sampleDesk.offsetWidth
  const visible=[...panes].filter(([,item])=>!item.pane.hidden)
  const w=Math.floor(area.width),h=Math.floor(area.height),n=visible.length
  if(!n)return
  const gap=Math.min(windowValue('tile_gap_px'),Math.floor(Math.min(w,h)/Math.max(1,n)))
  const split=bound(windowValue('initial_split_fraction'),.2,.8)
  const focus=visible.findIndex(([id])=>id===activePane)
  const rects=[]
  if(previewMode==='Floating'){
    for(const [i,[,item]] of visible.entries()){
      const t=(i+1)/(n+1)
      rects.push(item.snap?snapRect(item.snap,w,h,gap):item.floating||[w*.32*t,h*.26*t,w*.68,h*.74])
    }
  }else if(previewMode==='Niri'){
    const preferred=windowValue('preferred_tile_size_px')[0]
    const width=bound(Math.round((w-gap)/2),Math.min(preferred,w),w)
    const stripWidth=n*(width+gap)-gap
    const offset=bound((focus+1)*(width+gap)-gap-w,0,Math.max(0,stripWidth-w))
    for(let i=0;i<n;i++)rects.push([i*(width+gap)-offset,0,width,h])
  }else if(previewMode==='Tiled'&&n>=4){
    const cols=Math.ceil(Math.sqrt(n)),rows=Math.ceil(n/cols)
    for(let i=0;i<n;i++){
      const y=Math.floor(i/cols),count=Math.min(cols,n-y*cols)
      rects.push([(i%cols)*(w+gap)/count,y*(h+gap)/rows,(w+gap)/count-gap,(h+gap)/rows-gap])
    }
  }else{
    rects.push([0,0,w,h])
    for(let i=1;i<n;i++){
      const r=rects[i-1],preferred=windowValue('preferred_tile_size_px')
      let axis=r[2]>=r[3]?0:1
      if(previewMode==='Dwindle'){
        const need=preferred.map((side,i)=>(side+gap)/(r[i+2]+gap))
        const primary=Math.max(2*need[axis],need[1-axis]),alternate=Math.max(need[axis],2*need[1-axis])
        if(2*need[axis]>1&&alternate<primary)axis=1-axis
      }
      const free=r[axis+2]-gap,half=Math.round(free*(i===1?split:.5))
      r[axis+2]=half
      const next=[...r];next[axis]+=half+gap;next[axis+2]=free-half
      rects.push(next)
    }
  }
  // Read the displayed geometry before changing any pane, including when a
  // previous transition is still running. Keep the stream at its final size.
  const previous=animate?visible.map(([,item])=>item.frame&&item.pane.getBoundingClientRect()):[]
  const moved=[]
  for(const [i,[id,item]] of visible.entries()){
    const {pane}=item
    let [x,y,width,height]=rects[i]
    if(item.maximized)[x,y,width,height]=[0,0,w,h]
    const field=example.dataset.field
    if(id===activePane&&['agent_window_fraction','preferred_tile_size_px'].includes(field)){
      const [a,b]=windowValue(field)
      width=field==='agent_window_fraction'?w*bound(a,.3,1):Math.min(w,bound(a,160,640))
      height=field==='agent_window_fraction'?h*bound(b,.3,1):Math.min(h,bound(b,96,480))
      x=(w-width)/2;y=(h-height)/2
    }
    width=bound(width,1,w);height=bound(height,1,h)
    if(previewMode==='Floating'){x=bound(x,0,w-width);y=bound(y,0,h-height)}
    const frame=[x,y,width,height].map(Math.round)
    if(previous[i]&&frame.some((value,index)=>value!==item.frame[index]))moved.push([item,previous[i]])
    item.frame=frame
    const [left,top,wide,tall]=frame.map(value=>value/density+'px')
    Object.assign(pane.style,{left,top,width:wide,height:tall})
    pane.classList.toggle('focused',id===activePane)
    if(item.stream)pane.querySelector('video').style.objectFit=actualPixels?'none':'contain'
  }
  for(const [item,first] of moved)settlePane(item,first,density)
}
new ResizeObserver(()=>placeWindows(false)).observe(sampleDesk)
sampleDesk.onwheel=e=>{
  if(previewMode!=='Niri'||!panes.size)return
  e.preventDefault()
  const ids=[...panes.keys()].filter(id=>!panes.get(id).pane.hidden)
  activePane=ids[bound(ids.indexOf(activePane)+Math.sign(e.deltaX||e.deltaY),0,ids.length-1)]
  placeWindows()
}
sampleDesk.onpointerdown=e=>{
  const pane=e.target.closest('.live-window')
  if(!pane||e.button!==0||e.target.closest('[data-edge-action]'))return
  activePane=pane.dataset.pane
  placeWindows()
  if(previewMode!=='Floating')return
  const item=panes.get(activePane)
  const base=sampleDesk.getBoundingClientRect()
  const box=pane.getBoundingClientRect()
  const size=[box.width,box.height]
  const offset=[e.clientX-box.left,e.clientY-box.top]
  const previous=item.snap?item.floating:[box.left-base.left,box.top-base.top,...size]
  if(!item.snap&&item.motion?.playState==='running'){
    item.floating=previous
    item.motion.cancel()
    placeWindows(false)
  }
  dragPane={item,pointer:e.pointerId,start:[e.clientX,e.clientY],offset,size,previous}
  sampleDesk.focus({preventScroll:true})
  sampleDesk.setPointerCapture(e.pointerId)
}
function edgeAction(id,action){
  const item=panes.get(id),pane=item.pane
  pane.removeAttribute('data-edge-open')
  if(action==='close'){dropPane(id);return}
  if(action==='minimize'){
    item.motion?.cancel()
    pane.hidden=true
    activePane=[...panes].find(([,entry])=>!entry.pane.hidden)?.[0]
    placeWindows()
    return
  }
  const previous=pane.getBoundingClientRect()
  if(previewMode==='Floating'){
    if(item.snap?.every(axis=>axis===.5)){restoreSample(item);return}
    const base=sampleDesk.getBoundingClientRect()
    if(!item.snap)item.floating=[previous.left-base.left,previous.top-base.top,previous.width,previous.height]
    item.snap=[.5,.5]
  }else item.maximized=!item.maximized
  const button=pane.querySelector('[data-edge-action="maximize"]')
  const maximized=item.maximized||item.snap?.every(axis=>axis===.5)
  button.innerHTML=icon(maximized?'window_restore':'window_maximize')
  button.setAttribute('aria-label',maximized?'Restore window':'Maximize window')
  placeWindows()
}
document.addEventListener('pointermove',event=>{
  if(dragPane||!example.isConnected||!example.classList.contains('no-title'))return
  const active=panes.get(activePane)?.pane
  if(!active||active.hidden||panes.get(activePane).motion?.playState==='running')return
  const frame=active.getBoundingClientRect(),actions=active.querySelector('.window-edge-actions').getBoundingClientRect()
  const inColumn=event.clientX>=actions.left&&event.clientX<=actions.right
  const onEdge=event.clientY>=frame.top&&event.clientY<=actions.top+4
  const overActions=active.hasAttribute('data-edge-open')&&event.clientY>=actions.top&&event.clientY<=actions.bottom
  active.toggleAttribute('data-edge-open',inColumn&&(onEdge||overActions))
})
function snapRect([x,y],w,h,gap){
  return [x===1?(w+gap)/2:0,y===1?(h+gap)/2:0,x===.5?w:(w-gap)/2,y===.5?h:(h-gap)/2]
}
function settlePane(item,first,density=1){
  item.motion?.cancel()
  item.pane.removeAttribute('data-edge-open')
  const duration=values.returnMs*appliedStock('ui.motion.duration_scale')
  if(values.motion||systemMotion.matches||values.hudStyle===4||duration<=0||!first.width||!first.height)return
  const last=item.pane.getBoundingClientRect()
  if(!last.width||!last.height)return
  const transform=`translate(${(first.left-last.left)/density}px,${(first.top-last.top)/density}px) scale(${first.width/last.width},${first.height/last.height})`
  item.motion=item.pane.animate([{transform,transformOrigin:'top left'},{transform:'none',transformOrigin:'top left'}],
    {duration,easing:'cubic-bezier(.333333,1,.666667,1)'})
}
function restoreSample(item){
  if(previewMode!=='Floating'||!item?.snap)return false
  item.snap=null
  placeWindows()
  return true
}
sampleDesk.onkeydown=e=>{
  const item=panes.get(activePane)
  if(e.key!=='Escape'||!e.shiftKey||!(e.metaKey||e.ctrlKey&&e.altKey)||!item?.snap?.every(axis=>axis===.5))return
  if(!restoreSample(item))return
  e.preventDefault()
  e.stopPropagation()
}
document.addEventListener('pointermove',e=>{
  if(dragPane?.pointer!==e.pointerId)return
  const {item,start,offset,size,previous}=dragPane,base=sampleDesk.getBoundingClientRect()
  if(!dragPane.moved&&Math.hypot(e.clientX-start[0],e.clientY-start[1])<3)return
  dragPane.moved=true
  let restoredFrom
  if(item.snap){
    const box=item.pane.getBoundingClientRect()
    restoredFrom={left:box.left+e.clientX-start[0],top:box.top+e.clientY-start[1],width:box.width,height:box.height}
    offset[0]*=previous[2]/size[0]
    offset[1]*=previous[3]/size[1]
    size.splice(0,2,previous[2],previous[3])
    item.snap=null
  }
  const a=e.clientX-base.left,b=e.clientY-base.top
  item.floating=[a-offset[0],b-offset[1],...size]
  dragPane.snap=null
  const {width:w,height:h}=base,d=windowValue('snap_distance_px'),g=windowValue('tile_gap_px')
  if(windowValue('snap_windows')&&a>=-d&&a<=w+d&&b>=-d&&b<=h+d){
    const side=a<=d||a>=w-d,edge=b<=d||b>=h-d
    if(side||edge)dragPane.snap=[side?Number(a>w/2):.5,edge&&(side||b>h/2)?Number(b>h/2):.5]
  }
  snapPreview.hidden=!dragPane.snap
  if(dragPane.snap){
    const [left,top,width,height]=snapRect(dragPane.snap,w,h,g)
    const scale=base.width/sampleDesk.offsetWidth
    Object.assign(snapPreview.style,{left:(left/scale+sampleDesk.offsetLeft)+'px',top:(top/scale+sampleDesk.offsetTop)+'px',width:width/scale+'px',height:height/scale+'px'})
  }
  placeWindows(false)
  if(restoredFrom)settlePane(item,restoredFrom,base.width/sampleDesk.offsetWidth)
})
document.addEventListener('pointerup',e=>{
  if(dragPane?.pointer!==e.pointerId)return
  if(dragPane.snap){
    const {item,snap,previous}=dragPane
    item.snap=snap
    item.floating=previous
    placeWindows()
  }
  dragPane=null
  snapPreview.hidden=true
})
sampleDesk.onlostpointercapture=e=>{
  if(dragPane?.pointer!==e.pointerId)return
  dragPane=null
  snapPreview.hidden=true
}

function fitExample(){
  if(!example.isConnected)return
  const box=book.getBoundingClientRect(),scale=box.width/book.offsetWidth
  example.style.setProperty('--preview-density',scale)
  const available=companionWidth()
  const inline=available<paintMetric('LIMIT')+paintMetric('NORMAL')
  example.classList.toggle('inline',inline)
  if(inline){
    // In a small browser the fixed header, preview and pager can consume
    // the whole book. Let the sample scroll with the fields in that case.
    const fields=isWindowStock()&&!book.hasAttribute('data-native-book')?$('#desktop-stock-scroll #stock-results'):null
    const anchor=fields||content
    if(example.nextElementSibling!==anchor)anchor.before(example)
    example.style.width=''
    example.style.height=''
  }else{
    if(example.parentNode!==book)book.append(example)
    example.style.width=available+'px'
    example.style.height=book.offsetHeight+'px'
  }
}
function previewPage(){
  clearTimeout(demoTimer)
  if(guide||view!=='window_settings'&&!isWindowStock()){
    stopPreview()
    example.remove()
    demoMode=exampleView=''
    return
  }
  if(!example.isConnected)book.append(example)
  fitExample()
  if(view!==exampleView){demoMode='';showDeskLayout=false;stopPreview()}
  exampleView=view
  const mode=view==='window_settings'?layouts[showDeskLayout?deskLayout():values.defaultLayout].toLowerCase():demoMode||'frame'
  runExample(mode)
}
function previewChange(key){
  if(!example.isConnected||view!=='window_settings')return
  if(key==='defaultLayout'||key===deskLayoutKey()){
    showDeskLayout=key===deskLayoutKey()
    runExample(layouts[showDeskLayout?deskLayout():values.defaultLayout].toLowerCase())
  }
  else if(['dockposition','dockvisibility'].includes(key))runExample(demoMode)
}
function previewField(r){
  const mode=['margin_px','tile_gap_px'].includes(r.key)?'spacing':['snap_windows','snap_distance_px'].includes(r.key)?'snap':'frame'
  runExample(mode,r.key)
}
function runExample(mode,field=''){
  if(!example.isConnected)return
  clearTimeout(demoTimer)
  const scenes=gameData.windowScenes[mode],demo=scenes.length>1
  const live=isWindowStock()
  const snap=windowValue('snap_windows')
  example.classList.toggle('live-desktop',live)
  sampleDesk.tabIndex=live?0:-1
  layoutButton.hidden=chooseWindow.hidden=!live
  if(live){
    if(!previewMode||field==='default_window_layout')previewMode=String(windowValue('default_window_layout'))
    previewMode=previewMode[0].toUpperCase()+previewMode.slice(1)
    if(field!==example.dataset.field){
      if(mode==='snap'||['resize_grip_px','agent_window_fraction'].includes(field))previewMode='Floating'
      if((field==='tile_gap_px'||field==='preferred_tile_size_px')&&previewMode==='Floating')previewMode='Tiled'
      if(field==='initial_split_fraction')previewMode='Dwindle'
    }
  }
  if(!live){
    stopPreview()
    chooseWindow.hidden=zoomWindow.hidden=true
    sampleDesk.replaceChildren()
  }
  example.dataset.field=field
  demoMode=mode
  example.querySelector('strong').textContent=demo?mode[0].toUpperCase()+mode.slice(1)+'  ·  Layout preview':live?'Live preview':'Window preview'
  example.querySelector('p').textContent=demo?gameData.layoutChoices[mode][1]:mode==='snap'&&!snap?'Snapping is off. Move windows freely up to the edge.':gameData.windowNotes[mode]
  replay.hidden=!demo||values.motion
  example.dataset.dock=demo?['top','bottom'][values.dockposition]:'none'
  example.dataset.mode=mode
  example.dataset.visibility=values.dockvisibility
  const css=example.style
  const gap=!live&&['tiled','niri','dwindle'].includes(mode)?windowValue('tile_gap_px'):0
  const margin=windowValue('margin_px')
  css.setProperty('--margin',margin+'px')
  css.setProperty('--space',margin-gap/2+'px')
  css.setProperty('--tile',gap+'px')
  const barHeight=field==='max_title_height_px'?Math.max(windowValue('max_title_height_px'),windowValue('title_height_px')):windowValue('title_height_px')
  css.setProperty('--bar-height',barHeight+'px')
  css.setProperty('--caption-size',windowValue('title_text_px')+'px')
  css.setProperty('--mark-size',windowValue('button_icon_px')+'px')
  css.setProperty('--mark-space',windowValue('button_width_px')+'px')
  css.setProperty('--mark-inset',windowValue('button_inset_px')+'px')
  const face=Math.min(windowValue('button_face_px'),windowValue('button_width_px'))
  css.setProperty('--window-control-face',face+'px')
  css.setProperty('--window-control-gap',windowValue('button_gap_px')+'px')
  example.toggleAttribute('data-window-controls',face>0)
  for(const mark of example.querySelectorAll('[data-preview-minimize]')){
    const key=face?'window_minimize':'minus'
    if(mark.dataset.symbol!==key){mark.dataset.symbol=key;mark.innerHTML=icon(key)}
  }
  css.setProperty('--grip',windowValue('resize_grip_px')+'px')
  css.setProperty('--radius',(field==='corner_radius_fraction'?barHeight*windowValue('corner_radius_fraction'):windowValue('corner_radius_px'))+'px')
  const borderColor=stockByPath.get('desktop.windows.border_color')
  css.setProperty('--border-paint',resolveStockColor(borderColor)||resolveStockColor(borderColor,'palette'))
  css.setProperty('--border',windowValue('show_border')?windowValue('border_width_px')+'px':'0')
  css.setProperty('--snap',mode==='snap'&&snap?windowValue('snap_distance_px')+'px':'0px')
  css.setProperty('--size',windowValue('show_shadow')?windowValue('shadow_size_px')+'px':'0px')
  css.setProperty('--alpha',windowValue('shadow_opacity'))
  const quality=windowValue('shadow_quality')
  css.setProperty('--blur',({low:.7,medium:1,high:.8})[quality])
  css.setProperty('--spread',({low:.07,medium:0,high:-.14})[quality])
  example.toggleAttribute('data-shadow',windowValue('show_shadow'))
  example.classList.toggle('no-title',!windowValue('show_title_bar'))
  if(windowValue('show_title_bar'))for(const {pane} of panes.values())pane.removeAttribute('data-edge-open')
  const sampleNotes={
    preferred_tile_size_px:'Preferred tile size. The layout can shrink it to fit.',
    agent_window_fraction:'A focused agent opens centered on the desktop.',
    resize_grip_px:'The highlight shows the resize area around a floating window.',
    default_browser:(windowValue('default_browser')==='system'?'System default':windowValue('default_browser'))+' opens new links when available.',
    max_title_height_px:'Title bars at high display density.',
    corner_radius_px:'Corner radius shapes the Nooken frame around the app.',
    corner_radius_fraction:'Captured windows use the title height to round their corners.'
  }
  if(sampleNotes[field])example.querySelector('p').textContent=sampleNotes[field]
  if(live){
    if(!panes.size)sampleDesk.replaceChildren()
    for(const [property,role] of [['--frame-fill','window_active_frame'],['--frame-ink','window_title_text']]){
      css.setProperty(property,gameplayColor('desktop.'+role))
    }
    updateWindows()
    return
  }
  function step(i){
    example.classList.toggle('hidden-dock',values.dockvisibility===2&&i>0)
    scenes[i].forEach(([x,y,w,h],j)=>{
      if(mode==='dwindle'&&w<100){
        const split=bound(windowValue('initial_split_fraction'),.2,.8)
        if(!x)w=100*split
        else{x=100*split+(x-50)*2*(1-split);w*=2*(1-split)}
      }
      let pane=sampleDesk.children[j]
      if(!pane){
        pane=document.createElement('div')
        pane.className='sample-window'
        pane.innerHTML=`<div><b>${['Photos','Now playing','Postcards','Clock'][j]}</b>${windowMark('close')}</div>${stamp(j)}`
        sampleDesk.append(pane)
        if(i&&!values.motion)pane.animate([{scale:0},{scale:1}],{duration:530,easing:'cubic-bezier(0.22,1,0.36,1)'})
      }
      pane.classList.toggle('focused',j===scenes[i].length-1)
      Object.assign(pane.style,{left:x+'%',top:y+'%',width:'calc('+w+'% - var(--tile))',height:'calc('+h+'% - var(--tile))'})
    })
    if(i<scenes.length-1)demoTimer=setTimeout(()=>step(i+1),i?780:250)
  }
  step(values.motion?scenes.length-1:0)
}
replay.onclick=()=>runExample(demoMode)
addEventListener('resize',fitExample)
