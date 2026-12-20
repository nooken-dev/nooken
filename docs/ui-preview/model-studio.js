const studioGlazes=['Lagoon','Papaya','Marigold','Periwinkle','Orchid','Porcelain']
const studioUnits=[['mm',1],['cm',10],['in',25.4],['m',1000]]
const studioCamera={yaw:-.56,pitch:.39,zoom:1,x:0,y:0}
const studioState={...studioCamera,glaze:0,unit:0,spin:false,smooth:true,edges:false,stand:true,yUp:false,measure:false,points:[]}
const studioProfile=[[23,0],[26,2],[24,6],[32,15],[38.3,29],[39.1,36],[38,43],[34,57],[25,65],[19.8,75],
  [19.6,79],[22.5,81],[23,84],[18,84],[16.5,81],[16.5,76],[17,68],[24,60],[32,46],[35,36],[28,20],[16,8]]
let studioFrame=0,studioObserver=null
const studioFigure=(value,suffix)=>Number(value.toPrecision(5)).toLocaleString('en',{maximumFractionDigits:4})+' '+suffix
const studioOption=(label,action,icon='',on=false,description='')=>button(label,
  `data-act="${action}" aria-pressed="${on}"${description?' data-tooltip="'+esc(description)+'"':''}`,icon,on?'primary':'')
function studioMeasureText(){
  const [from,to]=studioState.points
  return !studioState.measure?'Point to point':!from?'Pick a point':!to?'Pick a second point':
    studioFigure(Math.hypot(to[0]-from[0],to[1]-from[1])*84*studioUnits[studioState.unit][1]/studioState.zoom,'mm')
}
function studioMarkup(toolpath){
  const state=studioState,unit=studioUnits[state.unit][1]
  const stage=`<div class="model-stage" data-glaze="${studioGlazes[state.glaze].toLowerCase()}">
    <canvas aria-label="${toolpath?'Sample G-code toolpath':'Sample ceramic on a turntable'}"></canvas>
    ${toolpath?'':`<div class="model-format">OBJ</div><div class="model-lens">
      ${round('data-act="studioZoom:0.8" data-tooltip="Zoom out"','Zoom out','minus')}<span data-model-zoom>${Math.round(state.zoom*100)}%</span>
      ${round('data-act="studioZoom:1.25" data-tooltip="Zoom in"','Zoom in','plus')}</div>`}
    <div class="model-axis" aria-hidden="true"><span>X</span><span>Y</span><span>Z</span></div>
    <p class="model-orbit-help">Drag to orbit · Right-drag to pan · Scroll to zoom</p></div>`
  const angles=[['Reset','Studio','reload'],...(toolpath?[['Top','Top','']]:[['Front','Front',''],['Side','Side',''],['Top','Top','']])]
  const tools=actions(...angles.map(([label,preset,symbol])=>act(label,'studioPreset:'+preset,symbol)),...(toolpath?[]:[
    studioOption(state.spin?'Pause':'Spin','studioToggle:spin',state.spin?'pause':'play',state.spin),
    studioOption('Smooth','studioToggle:smooth','sun',state.smooth,'Blend the light across gentle curves'),
    studioOption('Edges','studioToggle:edges','grid',state.edges,'Show each triangle edge'),
    studioOption('Stand','studioToggle:stand','eye',state.stand,'Show the turntable base')]))
  if(toolpath)return `<div class="model-toolpath">${stage}${tools}${hint('78.2 × 78.2 × 84.0 mm')}</div>`
  const measurements=card('Measurements',sub('File units','',studioUnits.map(([label],i)=>studioOption(label,'studioUnit:'+i,'',state.unit===i,
    'This file has no units. Read each unit as 1 '+label+'.')).join('')),
    ...[81.89,81.89,84.0].map((value,i)=>sub('XYZ'[i],'',`<strong>${studioFigure(value*unit,'mm')}</strong>`)),
    `<div class="model-measure row">${studioOption(state.measure?'Done':'Measure','studioMeasure','move',state.measure,'Pick two points on the model. Nearby corners snap into place.')}
      <span data-model-measure>${studioMeasureText()}</span></div>`,
    sub('Surface area','',`<strong>${studioFigure(379.77*unit**2,'cm²')}</strong>`),
    sub('Volume','',`<strong data-tooltip="Signed volume of the closed mesh">${studioFigure(89.63*unit**3,'cm³')}</strong>`))
  const geometry=card('Geometry',`<span class="sink-tag ready" data-tooltip="All edges are paired.">Closed mesh</span>`,
    rows(sub('3,648','Triangles'),sub('1,826','Vertices')),
    sub('Upright axis','',studioOption('Z up','studioAxis:z','',!state.yUp)+studioOption('Y up','studioAxis:y','',state.yUp)))
  const glazes=card('Glaze',hint(studioGlazes[state.glaze]),`<div class="model-glazes">${studioGlazes.map((name,i)=>
    round(`data-act="studioGlaze:${i}" data-glaze="${name.toLowerCase()}" data-tooltip="${name}" aria-pressed="${state.glaze===i}"`,name,state.glaze===i?'check':'')).join('')}</div>`)
  return actions(button('Set miniature','data-act="studioMiniature" data-tooltip="Use this glaze and orientation on the file prop"','pin'),
    button('Take photo','data-act="studioPhoto" data-tooltip="Save a clean image of this view to Pockets"','camera','primary'))+
    `<div class="model-studio"><div>${stage}${tools}</div><aside>${measurements}${geometry}${glazes}</aside></div>`
}
commands.studioPreset=preset=>{
  const views={Studio:studioCamera,Front:{yaw:0,pitch:0},Side:{yaw:-Math.PI/2,pitch:0},Top:{yaw:0,pitch:Math.PI/2}}
  Object.assign(studioState,studioCamera,views[preset],{spin:false})
  redraw()
}
commands.studioToggle=key=>{studioState[key]=!studioState[key];redraw()}
commands.studioAxis=axis=>{studioState.yUp=axis==='y';redraw()}
commands.studioGlaze=index=>{studioState.glaze=Number(index);redraw()}
commands.studioUnit=index=>{studioState.unit=Number(index);redraw()}
commands.studioMeasure=()=>{studioState.measure=!studioState.measure;studioState.points=[];redraw()}
commands.studioZoom=factor=>{studioState.zoom=Math.max(.45,Math.min(3,studioState.zoom*factor));redraw()}
commands.studioMiniature=()=>{studioState.spin=false;redraw();toast('Miniature updated')}
commands.studioPhoto=()=>{
  const stage=content.querySelector('.model-stage canvas')
  const image=document.createElement('canvas')
  image.width=stage.width;image.height=stage.height
  const context=image.getContext('2d'),paint=getComputedStyle(stage)
  const backdrop=context.createLinearGradient(0,0,0,image.height)
  backdrop.addColorStop(0,paint.getPropertyValue('--model-top').trim())
  backdrop.addColorStop(1,paint.getPropertyValue('--model-bottom').trim())
  context.fillStyle=backdrop
  context.fillRect(0,0,image.width,image.height)
  context.drawImage(stage,0,0)
  const id='model-photo-'+photoNames.length,label='Model Studio '+(photoNames.length+1)+'.png'
  if(!takeToPockets(id))return
  importedFiles.set(id,label)
  gameData.album.push([label,image.toDataURL(),pocketLocation(id)])
  photoNames.push(label)
  toast('Model Studio photo added to Pockets')
}

function setupModelStudio(){
  cancelAnimationFrame(studioFrame)
  studioObserver?.disconnect()
  const canvas=content.querySelector('.model-stage canvas')
  if(!canvas)return
  let pointer=null
  const repaint=()=>drawStudio(canvas,view==='toolpath')
  canvas.oncontextmenu=event=>event.preventDefault()
  canvas.onpointerdown=event=>{
    pointer={id:event.pointerId,x:event.offsetX,y:event.offsetY,travel:0,button:event.button}
    canvas.setPointerCapture(event.pointerId)
  }
  canvas.onpointermove=event=>{
    if(!pointer)return
    const dx=event.offsetX-pointer.x,dy=event.offsetY-pointer.y
    pointer.travel+=Math.abs(dx)+Math.abs(dy)
    if(pointer.button===2){studioState.x+=dx/canvas.clientWidth;studioState.y+=dy/canvas.clientHeight}
    else{
      studioState.yaw+=dx*.009
      studioState.pitch=Math.max(-Math.PI/2,Math.min(Math.PI/2,studioState.pitch+dy*.009))
    }
    Object.assign(pointer,{x:event.offsetX,y:event.offsetY})
    repaint()
  }
  canvas.onpointerup=event=>{
    if(pointer&&pointer.travel<6&&pointer.button===0&&studioState.measure&&view==='model'){
      if(studioState.points.length===2)studioState.points=[]
      studioState.points.push([event.offsetX/canvas.clientWidth,event.offsetY/canvas.clientHeight])
      content.querySelector('[data-model-measure]').textContent=studioMeasureText()
      repaint()
    }
    pointer=null
  }
  canvas.onpointercancel=()=>{pointer=null}
  canvas.onwheel=event=>{
    event.preventDefault()
    studioState.zoom=Math.max(.45,Math.min(3,studioState.zoom*(event.deltaY<0?1.12:1/1.12)))
    const label=content.querySelector('[data-model-zoom]')
    if(label)label.textContent=Math.round(studioState.zoom*100)+'%'
    repaint()
  }
  studioObserver=new ResizeObserver(repaint)
  studioObserver.observe(canvas)
  repaint()
  if(view==='model'&&studioState.spin&&!values.motion){
    let previous=performance.now()
    const spin=time=>{
      if(!canvas.isConnected)return
      studioState.yaw+=(time-previous)*.0006
      previous=time
      repaint()
      studioFrame=requestAnimationFrame(spin)
    }
    studioFrame=requestAnimationFrame(spin)
  }
}
function drawStudio(canvas,toolpath){
  const width=canvas.clientWidth,height=canvas.clientHeight
  if(!width||!height)return
  if(width!==canvas.width||height!==canvas.height){canvas.width=width;canvas.height=height}
  const ctx=canvas.getContext('2d'),state=studioState
  const style=getComputedStyle(canvas)
  const color=key=>style.getPropertyValue(key).trim()
  const unit=Math.min(width,height)*.0065*state.zoom
  const centerX=width*(.5+state.x),centerY=height*(.54+state.y)
  const yaw=state.yaw,pitch=state.pitch
  const project=(radius,angle,height)=>{
    const x=Math.cos(angle+yaw)*radius,z=Math.sin(angle+yaw)*radius
    const y=height-38
    const [h,d]=state.yUp?[z,-y]:[y,z]
    return [centerX+x*unit,centerY+(d*Math.sin(pitch)-h*Math.cos(pitch))*unit,d*Math.cos(pitch)+h*Math.sin(pitch)]
  }
  ctx.clearRect(0,0,width,height)
  if(!toolpath&&state.stand){
    const [x,y]=project(0,0,0)
    ctx.beginPath();ctx.ellipse(x,y,53*unit,Math.max(12,Math.abs(Math.sin(pitch))*54)*unit,0,0,2*Math.PI)
    ctx.fillStyle=color('--model-stand');ctx.fill()
    ctx.strokeStyle=color('--model-shadow');ctx.lineWidth=3;ctx.stroke()
  }
  const segments=42,facets=[]
  const profile=toolpath?studioProfile.slice(0,13):studioProfile
  const layers=profile.map(([radius,y])=>Array.from({length:segments},(_,i)=>{
    const angle=i*2*Math.PI/segments
    const ripple=2.4*Math.sin(angle*12+y*.1)*(radius/40)**3
    return project(radius+ripple,angle,y)
  }))
  const paint=points=>{ctx.beginPath();ctx.moveTo(...points[0].slice(0,2));for(const point of points.slice(1))ctx.lineTo(...point.slice(0,2));ctx.closePath()}
  if(toolpath){
    ctx.strokeStyle=color('--model-toolpath');ctx.lineWidth=1.1
    for(const ring of layers){paint(ring);ctx.stroke()}
    return
  }
  for(let row=0;row<layers.length-1;row++){
    for(let i=0;i<segments;i++){
      const next=(i+1)%segments
      const points=[layers[row][i],layers[row][next],layers[row+1][next],layers[row+1][i]]
      const shade=Math.round((.55+.45*Math.sin((i+.5)*2*Math.PI/segments+yaw))*(state.smooth?8:5))
      facets.push({points,shade,depth:points.reduce((total,p)=>total+p[2],0)})
    }
  }
  const pigment=color('--glaze')
  const palette=Array.from({length:9},(_,i)=>`color-mix(in srgb, ${pigment} ${64+i*4}%, ${i>4?color('--model-stand'):color('--model-shadow')})`)
  for(const face of facets.sort((a,b)=>a.depth-b.depth)){
    paint(face.points)
    ctx.fillStyle=palette[face.shade];ctx.fill()
    ctx.strokeStyle=state.edges?color('--model-shadow'):ctx.fillStyle
    ctx.lineWidth=state.edges?.8:1.2;ctx.stroke()
  }
  if(state.points.length){
    ctx.strokeStyle=ctx.fillStyle=color('--sea');ctx.lineWidth=2
    paint(state.points.map(([x,y])=>[x*width,y*height]));ctx.stroke()
    for(const [x,y] of state.points){ctx.beginPath();ctx.arc(x*width,y*height,5,0,2*Math.PI);ctx.fill()}
  }
}
