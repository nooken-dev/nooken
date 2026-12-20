// Scene coordinates and layout descriptions come from the game's preview.
const example=document.createElement('aside')
example.className='window-example'
example.setAttribute('aria-label','Window preview')
example.innerHTML=`<header>${icon('desktop')}<strong aria-live="polite"></strong>${round('data-replay','Replay window layout','reload')}</header>
  <div class="sample-screen"><div class="sample-desktop"></div><div class="sample-dock"><i></i><i></i><i></i><i></i></div></div><p></p>`
const sampleDesk=example.querySelector('.sample-desktop'),replay=example.querySelector('[data-replay]')
let demoMode='',demoTimer,exampleView=''
function fitExample(){
  if(!example.isConnected)return
  const w=innerWidth-book.offsetLeft-book.offsetWidth-64
  const inline=w<532
  example.classList.toggle('inline',inline)
  if(inline){
    if(example.nextElementSibling!==content)content.before(example)
    example.style.width=''
    example.style.height=''
  }else{
    if(example.parentNode!==book)book.append(example)
    const width=Math.min(w,book.offsetHeight*1.9)
    example.style.width=width+'px'
    example.style.height=Math.min(book.offsetHeight,width*.58+96)+'px'
  }
}
function previewPage(){
  clearTimeout(demoTimer)
  if(guide||!['window_settings','window_style'].includes(view)){
    example.remove()
    demoMode=exampleView=''
    return
  }
  if(!example.isConnected)book.append(example)
  fitExample()
  if(view!==exampleView)demoMode=''
  exampleView=view
  runExample(demoMode||(view==='window_settings'?layouts[values.defaultLayout].toLowerCase():'frame'))
}
function previewChange(key){
  if(!example.isConnected)return
  if(view==='window_settings'){
    if(key==='defaultLayout')runExample(layouts[values.defaultLayout].toLowerCase())
    else if(key===deskLayoutKey())runExample(layouts[deskLayout()].toLowerCase())
    else if(['dockposition','dockvisibility'].includes(key))runExample(demoMode)
  }else{
    const mode=['desktopMargin','tileGap'].includes(key)?'spacing':['snapWindows','snapDistance'].includes(key)?'snap':'frame'
    runExample(mode)
  }
}
const windowValue=key=>currentValue(stockByPath.get('desktop.windows.'+key)||stockByPath.get('desktop.layout.'+key))
function previewField(r){
  const mode=r.key==='default_window_layout'?currentValue(r):r.key==='initial_split_fraction'?'dwindle':'frame'
  runExample(mode,r.key)
}
function runExample(mode,field=''){
  clearTimeout(demoTimer)
  const scenes=gameData.windowScenes[mode],demo=scenes.length>1
  if(demoMode!==mode||demo||field||example.dataset.field)sampleDesk.replaceChildren()
  example.dataset.field=field
  demoMode=mode
  example.querySelector('strong').textContent=demo?mode[0].toUpperCase()+mode.slice(1)+'  ·  Layout preview':'Window preview'
  example.querySelector('p').textContent=demo?gameData.layoutChoices[mode][1]:mode==='snap'&&!values.snapWindows?'Snapping is off. Move windows freely up to the edge.':gameData.windowNotes[mode]
  replay.hidden=!demo||values.motion
  example.dataset.dock=demo?['top','bottom'][values.dockposition]:'none'
  example.dataset.mode=mode
  example.dataset.visibility=values.dockvisibility
  const css=example.style
  const gap=['tiled','niri','dwindle','spacing'].includes(mode)?values.tileGap:0
  css.setProperty('--space',values.desktopMargin-gap/2+'px')
  css.setProperty('--tile',gap+'px')
  const barHeight=field==='max_title_height_px'?Math.max(windowValue('max_title_height_px'),windowValue('title_height_px')):windowValue('title_height_px')
  css.setProperty('--bar-height',barHeight+'px')
  css.setProperty('--caption-size',windowValue('title_text_px')+'px')
  css.setProperty('--mark-size',windowValue('button_icon_px')+'px')
  css.setProperty('--mark-space',windowValue('button_width_px')+'px')
  css.setProperty('--mark-inset',windowValue('button_inset_px')+'px')
  css.setProperty('--grip',windowValue('resize_grip_px')+'px')
  css.setProperty('--radius',(field==='corner_radius_fraction'?barHeight*windowValue('corner_radius_fraction'):values.windowRadius)+'px')
  css.setProperty('--border-paint',resolveStockColor(stockByPath.get('desktop.windows.border_color')))
  css.setProperty('--border',values.windowBorder?values.borderWidth+'px':'0')
  css.setProperty('--snap',mode==='snap'&&values.snapWindows?values.snapDistance+'px':'0px')
  css.setProperty('--size',values.windowShadow&&values.windowShadowSize?values.windowShadowSize+'px':'0px')
  css.setProperty('--alpha',values.windowShadowOpacity/100)
  css.setProperty('--blur',[.7,1,.8][values.shadowQuality])
  css.setProperty('--spread',[.07,0,-.14][values.shadowQuality])
  example.classList.toggle('no-title',!values.titleBar)
  const sampleNotes={
    preferred_tile_size_px:'Preferred tile size. The layout can shrink it to fit.',
    agent_window_fraction:'A focused agent opens centered on the desktop.',
    resize_grip_px:'Drag the highlighted area to resize a floating window.',
    default_browser:windowValue('default_browser')+' opens new links when available.',
    max_title_height_px:'Title bars at high display density.',
    corner_radius_fraction:'Captured windows use the title height to round their corners.'
  }
  if(sampleNotes[field])example.querySelector('p').textContent=sampleNotes[field]
  function step(i){
    example.classList.toggle('hidden-dock',values.dockvisibility===2&&i>0)
    scenes[i].forEach(([x,y,w,h],j)=>{
      if(mode==='dwindle'&&w<100){
        const split=bound(windowValue('initial_split_fraction'),.2,.8)
        if(!x)w=100*split
        else{x=100*split+(x-50)*2*(1-split);w*=2*(1-split)}
      }
      if(field==='agent_window_fraction'||field==='preferred_tile_size_px'){
        if(j)return
        const [a,b]=windowValue(field)
        w=field==='agent_window_fraction'?100*bound(a,.3,1):Math.min(100,100*bound(a,160,640)/Math.max(1,sampleDesk.clientWidth))
        h=field==='agent_window_fraction'?100*bound(b,.3,1):Math.min(100,100*bound(b,96,480)/Math.max(1,sampleDesk.clientHeight))
        x=(100-w)/2;y=(100-h)/2
      }
      let pane=sampleDesk.children[j]
      if(!pane){
        pane=document.createElement('div')
        pane.className='sample-window'
        pane.innerHTML=`<div><b>${['Photos','Cove Radio','Postcards','Clock'][j]}</b>${icon('close')}</div>${stamp(j)}`
        if(field==='default_browser'&&j===1)pane.querySelector('b').textContent=windowValue(field)
        if(field==='agent_window_fraction')pane.querySelector('b').textContent='Agent'
        sampleDesk.append(pane)
        if(i&&!values.motion)pane.animate([{scale:0},{scale:1}],{duration:530,easing:'cubic-bezier(0.22,1,0.36,1)'})
      }
      Object.assign(pane.style,{left:x+'%',top:y+'%',width:'calc('+w+'% - var(--tile))',height:'calc('+h+'% - var(--tile))'})
    })
    if(i<scenes.length-1)demoTimer=setTimeout(()=>step(i+1),i?780:250)
  }
  step(values.motion?scenes.length-1:0)
}
replay.onclick=()=>runExample(demoMode)
addEventListener('resize',fitExample)
document.addEventListener('input',e=>{
  if(example.isConnected&&e.target.type==='range')previewChange(e.target.id)
})
