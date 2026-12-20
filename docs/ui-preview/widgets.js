// The host owns the column width and order. Each widget lays itself out in its own container.
const widgetDefault=gameData.widgetDefaults.width_px,[widgetMin,widgetMax]=gameData.widgetBounds
Object.assign(values,{widgetWidth:widgetDefault,gameWidgets:gameData.widgetDefaults.game_style,showWidgets:gameData.widgetDefaults.show_widgets})
const filament=['#11141c','#999eab','#445a76','#080a0e']
function printerArt(){
  const reel=(x,y,c)=>`<g transform="translate(${x} ${y}) skewY(10)">
    <ellipse rx="24" ry="53" cx="10" fill="#111520" stroke="#8193aa" stroke-width="2"/>
    <rect x="0" y="-49" width="11" height="98" fill="${c}"/>
    <ellipse rx="23" ry="52" fill="${c}" stroke="#0b111d" stroke-width="2"/>
    <ellipse rx="20" ry="49" fill="none" stroke="#fff" stroke-opacity=".23" stroke-width="2"/>
    <ellipse rx="9" ry="17" fill="#d7deed"/><ellipse rx="6" ry="12" fill="#273445"/>
    <path d="M-13 -35L-6 -19M7 18L13 35" stroke="#fff" stroke-opacity=".75" stroke-width="3"/>
    </g>`
  return `<svg class="u1-art" viewBox="0 0 360 432" aria-hidden="true">
    <image href="${badges.snapmaker_u1}" width="360" height="432"/>
    ${reel(58,321,filament[1])}${reel(46,217,filament[0])}
    ${filament.map((c,i)=>`<circle cx="${94+i*36}" cy="${147-i*5}" r="7" fill="${c}" stroke="#a5b5cb" stroke-width="2"/>`).join('')}
    <circle cx="216" cy="253" r="5" fill="#ffa833"/></svg>`
}
const watchMetrics=gameData.watchMetrics
let savedWatchMetrics
const watchSamples={
  cpu:['2%',2],gpu:['18%',18],ram:['12%',12,'23 / 192 GiB'],disk_free:['542 GiB',54],
  gpu_temperature:['56 °C'],vram:['2.3 GiB',19],disk_used:['46%',46],
  ram_available:['28.5 GiB'],logical_cpus:['16']
}
const watchActivity=[[2,18],[14,42],[6,28],[12,51]]
let watchSampleIndex=0
function watchReadout(){
  return 'System monitor. '+values.watchMetricIds.map(id=>
    [watchMetrics[id].label,...watchSamples[id].filter(value=>typeof value==='string')].join(' ')
  ).join(', ')
}
function advanceWatchSample(){
  const panels=[...all('.w-watch .widget-face')].filter(panel=>panel.offsetWidth&&!panel.closest('.is-collapsed'))
  if(!panels.length)return
  watchSampleIndex=(watchSampleIndex+1)%watchActivity.length
  const [cpu,gpu]=watchActivity[watchSampleIndex]
  for(const [id,level] of [['cpu',cpu],['gpu',gpu]]){
    const sample=[level+'%',level]
    watchSamples[id]=sample
    for(const panel of panels){
      const reading=panel.querySelector(`[data-metric="${id}"]`)
      if(!reading)continue
      reading.querySelector('b').textContent=sample[0]
      reading.querySelector('.watch-meter > span').style.width=sample[0]
      panel.querySelector(`[data-watch-ring="${id}"]`)?.setAttribute('stroke-dasharray',level+' 100')
    }
  }
  for(const panel of panels)panel.setAttribute('aria-label',watchReadout())
}
setInterval(advanceWatchSample,1600)
function setWatchMetrics(selection){
  values.watchMetricIds=[...new Set(selection.filter(id=>Object.hasOwn(watchMetrics,id)))]
  for(const id of Object.keys(watchMetrics))values['watchMetric_'+id]=values.watchMetricIds.includes(id)
}
setWatchMetrics(gameData.watchDefaultMetrics)
function watchMetricsManaged(){
  const policy=stockByPath.get('profile.override_saved_preferences')
  return stockApplied.get(policy.i)??policy.initial
}
function applyWatchMetricPreferences(){
  const preference=stockByPath.get('preferences.watch.hud_metrics')
  const configured=stockApplied.get(preference.i)??preference.initial
  setWatchMetrics(watchMetricsManaged()||!savedWatchMetrics?configured:savedWatchMetrics)
}
function changeWatchMetric(id,on){
  savedWatchMetrics=on?[...values.watchMetricIds,id]:values.watchMetricIds.filter(item=>item!==id)
  applyWatchMetricPreferences()
}
function watchMetricSettings(){
  const managed=watchMetricsManaged()
  return card('HUD readings',...Object.entries(watchMetrics).map(([id,metric])=>
    set('watchMetric_'+id,metric.label,metric.detail+(managed?' Managed by your configuration file.':''),managed)))
}
function rings(ids=['cpu','ram','disk_free'],monitor=false){
  const ordered=monitor?[...new Set(['cpu','ram','gpu',...ids])].filter(id=>ids.includes(id)):ids
  const drawn=ordered.filter(id=>watchMetrics[id].ring).slice(0,4)
  const stroke=monitor?5.46:6
  if(!drawn.length)return ''
  return `<svg class="system-rings" viewBox="0 0 84 84" aria-hidden="true" fill="none">
    ${drawn.map((id,i)=>{
      const {accent}=watchMetrics[id],level=watchSamples[id][1]
      const radius=monitor?(42-stroke/2)*(1-i*(drawn.length===4?.19:.23)):38-i*(drawn.length===4?7.2:8.7)
      const track=monitor?'--watch-widget-track':`--watch-${accent}-track`
      const ink=monitor?`--watch-widget-${accent}`:`--watch-${accent}`
      return `<g stroke-width="${stroke}"><circle cx="42" cy="42" r="${radius}" stroke="var(${track})"/>
        <circle ${monitor?`data-watch-ring="${id}" `:''}cx="42" cy="42" r="${radius}" stroke="var(${ink})" stroke-dasharray="${level} 100" pathLength="100" stroke-linecap="round" transform="rotate(-90 42 42)"/></g>`
    }).join('')}
    <path d="${monitor?'M31 42h5.8l3-6.7 4.4 13.4 3-6.7H53':'M31 42h6l3-8 5 16 3-8h5'}"
      stroke="var(${monitor?'--watch-widget-ink':'--watch-foreground'})" stroke-width="${monitor?2.25:3}" stroke-linejoin="round" stroke-linecap="round"/></svg>`
}
function monitorMarkup(){
  const ids=values.watchMetricIds
  const gauge=rings(ids,true)
  const readings=ids.map(id=>{
    const {icon,caption,label,accent,ring}=watchMetrics[id]
    const [value,level,detail]=watchSamples[id]
    const bar=ring?`<span class="watch-meter" aria-hidden="true"><span style="width:${level}%"></span></span>`:''
    const capacity=detail?`<span class="watch-capacity">${esc(detail)}</span>`:''
    return `<span data-metric="${id}" title="${esc(label)}" style="--metric:var(--watch-widget-${accent})">
      ${glyph(icon)}<span class="watch-metric-copy"><small>${esc(caption.toUpperCase())}</small>${bar}${capacity}</span>
      <b>${esc(value)}</b></span>`
  }).join('')
  return `${gauge}${gauge?'<span class="watch-divider" aria-hidden="true"></span>':''}<span class="metrics-values">${readings}</span>`
}
const widgetMarkup={
  printer_camera:()=>`${printerArt()}<span class="printer-body"><span class="machine-name">${esc(values.printerName||'Printer')}</span>
    <span class="machine-state">Ready</span><span class="material-row">${filament.map(c=>`<i style="--spool:${c}"></i>`).join('')}<span>PLA</span></span>
    <small class="machine-extra">Nozzle 24 °C &nbsp;·&nbsp; Bed 22 °C</small></span>
    <span class="printer-video"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><rect x="2" y="6" width="13" height="12" rx="2"/><path d="M15 10l6-4v12l-6-4z" stroke-linejoin="round"/></svg></span>`,
  watch:monitorMarkup,
  environment:()=>`<span class="clock-readout"><span><b data-clock></b>${values.weather?weather(values.weather):glyph(body.classList.contains('night')?'moon':'sun')}</span>
    <span data-dayline></span></span><span class="clock-details">${['Clear','Rain','Snow'][values.weather]}<small>${['Seaside Studio','Harbor Landing','Lighthouse Lookout'][values.spot]}</small></span>`,
  tailscale:()=>`${glyph('link')} Tailscale <b>${values.tailscale?'Linked':'Offline'}</b>`
}
const activeWidgets=()=>lists.widgets.filter(id=>available(id)&&({printer_camera:values.printer,watch:values.watch&&values.watchMetricIds.length,environment:true,tailscale:values.pendant})[id])
let widgetsCollapsed=false
function widgetColumn(sample=false){
  const ids=activeWidgets()
  if(!values.showWidgets||!ids.length)return sample?hint('Enable a widget below to see it here.'):''
  const items=ids.map(id=>{
    const label={
      printer_camera:'Printer, ready. Open camera',
      watch:watchReadout(),
      environment:'Clock and weather. Open Environment settings.'
    }[id]||widgetLabels[id]
    return `<div class="widget-shell w-${id}" data-widget="${id}">
      <button class="widget-face" aria-keyshortcuts="Alt+ArrowUp Alt+ArrowDown" aria-label="${esc(label)}" data-go="${id}">${widgetMarkup[id]()}</button>

    </div>`
  }).join('')
  const collapsed=!sample&&widgetsCollapsed
  const motion=stockByPath.get('ui.motion.duration_scale')
  const motionScale=bound(stockApplied.get(motion.i)??motion.initial,0,4)
  return `<aside aria-label="Island widgets" class="widget-column ${sample?'widget-sample':'hud-left'} ${values.gameWidgets?'widget-themed':''} ${collapsed?'is-collapsed':''}" style="--widget-width:${values.widgetWidth}px;--zoom:${values.iconSize/100};--watch-motion-scale:${motionScale}">
    <div class="widget-stack" ${sample?'':'id="hud-widget-stack"'} ${collapsed?'inert':''}>${items}</div>
    <div class="widget-edge" role="slider" tabindex="0" aria-label="Widget width" aria-valuemin="${widgetMin}" aria-valuemax="${widgetMax}" aria-valuenow="${values.widgetWidth}" aria-description="Drag to resize · Double-click to reset">
      <span></span><output>${values.widgetWidth} px</output>
    </div>${sample?'':`<button type="button" class="round widget-collapse" data-act="toggleWidgetColumn" aria-controls="hud-widget-stack" aria-expanded="true" aria-label="Collapse widgets" title="Collapse widgets">${glyph('collapse')}</button>
      <button type="button" class="hud-key widget-restore" data-act="toggleWidgetColumn" aria-controls="hud-widget-stack" aria-expanded="false" aria-label="Expand widgets" title="Expand widgets" ${collapsed?'':'inert'}>${glyph('widget_stack')}</button>`}</aside>`
}
commands.toggleWidgetColumn=()=>{
  const col=world.querySelector('.widget-column')
  const collapse=col.querySelector('.widget-collapse'),restore=col.querySelector('.widget-restore')
  const keepFocus=[collapse,restore].includes(document.activeElement)
  widgetsCollapsed=!widgetsCollapsed
  col.classList.toggle('is-collapsed',widgetsCollapsed)
  col.querySelector('.widget-stack').inert=widgetsCollapsed
  restore.inert=!widgetsCollapsed
  sizeWidgetColumn()
  if(keepFocus)(widgetsCollapsed?restore:collapse).focus({preventScroll:true})
}
function widgetSettings(){
  return card('Widget area',range('widgetWidth','Column width',widgetMin,widgetMax,' px'),set('gameWidgets','Use game styling','Give every widget the current menu colors and outlines.'),
    hint('Drag the right edge on the island to resize. Double-click to reset. Drag any widget to reorder it, or use Alt + Up or Down.'),
    values.showWidgets?`<div class="widget-stage scene-live">${widgetColumn(true)}</div>`:'',
    actions(act('Reset width','widgetDefault','reload'),to('hud','See on island','eye','primary')))+title('Widget order')
}
commands.widgetDefault=()=>{values.widgetWidth=widgetDefault;redraw()}
function refreshClock(){
  const now=new Date()
  const time=now.toLocaleTimeString('en-GB',{hour:'2-digit',minute:'2-digit',hour12:false})
  const date=now.toLocaleDateString('en-US',{weekday:'short',month:'short',day:'numeric'}).replace(',','  ·  ')
  for(const [selector,text] of [['[data-clock]',time],['[data-dayline]',date]])
    document.querySelectorAll(selector).forEach(el=>{if(el.textContent!==text)el.textContent=text})
}
setInterval(refreshClock,10000)
const bound=(n,min,max)=>Math.max(min,Math.min(max,n))
function sizeWidgetColumn(){
  const col=document.querySelector('.widget-column')
  if(!col||col.classList.contains('is-collapsed'))return
  const edge=col.querySelector('.widget-edge')
  let limit=widgetMax
  if(col.classList.contains('hud-left')){
    const gutter=col.offsetLeft, bottom=innerHeight-col.offsetTop-col.offsetHeight
    const right=world.querySelector('.hud-corner.bottom'),bar=world.querySelector('.inventory-row')
    const stop=bar&&bar.offsetTop<innerHeight-bottom?Math.round((innerWidth-bar.offsetWidth)/2):Math.min(innerWidth-gutter,right.offsetLeft+26,...[...right.children].map(button=>right.offsetLeft+button.offsetLeft))
    limit=Math.min(widgetMax,Math.max(112,stop-gutter-32))
    const top=world.querySelector('.reference-row')
    const height=innerHeight-bottom-top.offsetTop-top.offsetHeight-12-col.querySelector('.widget-collapse').offsetHeight
    col.style.setProperty('--widget-space',Math.max(110,height)+'px')
    col.classList.toggle('widget-short',height<438)
    col.classList.toggle('widget-compact',height<326)
  }else limit=Math.min(widgetMax,Math.max(112,col.parentElement.clientWidth-56))
  const min=Math.min(limit,widgetMin),w=bound(values.widgetWidth,min,limit)
  col.style.setProperty('--widget-width',w+'px')
  const monitor=col.querySelector('.w-watch')
  if(monitor)fitWatchMonitor(monitor,w,col.classList.contains('widget-compact'))
  edge.setAttribute('aria-valuenow',w);edge.setAttribute('aria-valuetext',w+' pixels')
  edge.setAttribute('aria-valuemin',min);edge.setAttribute('aria-valuemax',limit)
  edge.querySelector('output').textContent=w+' px'
  const rect=edge.getBoundingClientRect(),readout=edge.querySelector('output')
  edge.classList.toggle('flip',rect.right+readout.offsetWidth+16>innerWidth)
  edge.classList.toggle('low',rect.top<readout.offsetHeight+16)
}
function fitWatchMonitor(monitor,width,compact){
  const style=getComputedStyle(monitor)
  const measure=name=>parseFloat(style.getPropertyValue('--watch-'+name))
  const narrow=compact||width<measure('wide-layout')
  monitor.toggleAttribute('data-narrow',narrow)
  monitor.toggleAttribute('data-wide',!narrow&&width>=measure('illustrated-width')+measure('value-rail-wide'))
}
document.addEventListener('input',e=>{if(e.target.id==='widgetWidth'){values.widgetWidth=+e.target.value;sizeWidgetColumn()}})
function changeWidth(edge,next){
  values.widgetWidth=bound(Math.round(next),+edge.ariaValueMin,+edge.ariaValueMax)
  const slider=content.querySelector('#widgetWidth')
  if(slider){slider.value=values.widgetWidth;slider.dispatchEvent(new Event('input',{bubbles:true}))}
  else sizeWidgetColumn()
}
const widgetMotion=()=>!values.motion&&!matchMedia('(prefers-reduced-motion:reduce)').matches
function shiftWidget(item,index){
  const stack=item.parentNode, others=[...stack.children].filter(n=>n!==item)
  const positions=others.map(el=>el.getBoundingClientRect().top)
  stack.insertBefore(item,others[index]||null)
  others.forEach((el,i)=>{
    const top=positions[i]
    el.slide?.cancel()
    const delta=top-el.getBoundingClientRect().top
    if(delta&&widgetMotion())el.slide=el.animate([{transform:`translateY(${delta}px)`},{transform:'none'}],{duration:175,easing:'cubic-bezier(.22,1,.36,1)'})
  })
}
function storeWidgetOrder(item){
  const ids=[...item.parentNode.children].map(n=>n.dataset.widget)
  const remaining=ids.slice()
  lists.widgets=lists.widgets.map(id=>ids.includes(id)?remaining.shift():id)
  if(item.closest('.widget-sample'))redraw()
}
document.addEventListener('dblclick',e=>{
  const edge=e.target.closest('.widget-edge')
  if(edge){values.widgetWidth=widgetDefault;if(edge.closest('.widget-sample'))redraw();else sizeWidgetColumn()}
})
let dragWidget=null
document.addEventListener('keydown',e=>{
  if(dragWidget&&e.key==='Escape'){
    dragWidget.cancel();e.stopImmediatePropagation();e.preventDefault();return
  }
  const edge=e.target.closest('.widget-edge'),el=e.target.closest('.widget-shell')
  if(edge){
    const step=e.shiftKey?32:8
    const x={ArrowLeft:-step,ArrowRight:step,ArrowDown:-step,ArrowUp:step,Home:-1000,End:1000}[e.key]
    if(!x)return
    e.stopImmediatePropagation();e.preventDefault()
    changeWidth(edge,+edge.ariaValueNow+x)
  }else if(el&&e.altKey&&['ArrowUp','ArrowDown'].includes(e.key)){
    e.stopImmediatePropagation();e.preventDefault()
    const idx=[...el.parentNode.children].indexOf(el)+(e.key==='ArrowUp'?-1:1)
    if(!el.parentNode.children[idx])return
    shiftWidget(el,idx);storeWidgetOrder(el)
    document.querySelector('[data-widget="'+el.dataset.widget+'"] .widget-face')?.focus({preventScroll:true})
  }
},true)
document.addEventListener('pointerdown',e=>{
  const edge=e.target.closest('.widget-edge')
  if(edge&&e.button===0&&e.isPrimary&&!dragWidget){
    const col=edge.closest('.widget-column'),start=+edge.ariaValueNow
    const events=new AbortController(),opts={signal:events.signal}
    const end=cancel=>{
      events.abort()
      if(edge.hasPointerCapture(e.pointerId))edge.releasePointerCapture(e.pointerId)
      col.classList.remove('is-sizing')
      edge.blur()
      dragWidget=null
      if(cancel)changeWidth(edge,start)
    }
    dragWidget={cancel:()=>end(true)}
    edge.setPointerCapture(e.pointerId)
    col.classList.add('is-sizing')
    edge.addEventListener('pointermove',p=>{if(p.pointerId===e.pointerId)changeWidth(edge,start+p.clientX-e.clientX)},opts)
    edge.addEventListener('pointerup',p=>{if(p.pointerId===e.pointerId)end(false)},opts)
    for(const event of ['pointercancel','lostpointercapture']){
      edge.addEventListener(event,p=>{if(p.pointerId===e.pointerId)end(true)},opts)
    }
    addEventListener('blur',dragWidget.cancel,opts)
    return
  }
  const item=e.target.closest('.widget-shell')
  if(!item||e.button!==0||dragWidget||!e.isPrimary)return
  const stack=item.parentElement,col=stack.closest('.widget-column'),items=[...stack.children]
  if(items.length<=1)return
  const origin=items.indexOf(item),box=item.getBoundingClientRect()
  // Fixed thresholds prevent a tall card displacing a shorter neighbour back and forth.
  const centers=items.map(el=>{const rect=el.getBoundingClientRect();return (rect.top+rect.bottom)/2})
  const events=new AbortController(),opts={signal:events.signal,capture:true}
  let floating,slot=origin,scroll=stack.scrollTop
  const move=p=>{
    if(p.pointerId!==e.pointerId)return
    const dx=p.clientX-e.clientX,dy=p.clientY-e.clientY
    if(!floating){
      if(Math.hypot(dx,dy)<6)return
      col.setPointerCapture(e.pointerId)
      floating=document.createElement('div')
      floating.className='widget-column widget-floating'+(values.gameWidgets?' widget-themed':'')+(col.classList.contains('widget-short')?' widget-short':'')+(col.classList.contains('widget-compact')?' widget-compact':'')
      floating.setAttribute('aria-hidden','true');floating.inert=true
      floating.style.cssText=`left:${box.left}px;top:${box.top}px;--widget-width:${box.width}px`
      const clone=item.cloneNode(true);clone.removeAttribute('data-widget')
      floating.append(clone);body.append(floating)
      item.classList.add('is-ghost');col.classList.add('is-sorting')
      document.addEventListener('click',preventClick,true)
    }
    floating.style.transform=`translate3d(${dx}px,${dy}px,0) scale(1.025)`
    if(stack.scrollHeight>stack.clientHeight){
      const rect=stack.getBoundingClientRect()
      stack.scrollTop+=p.clientY<rect.top+32?-14:p.clientY>rect.bottom-32?14:0
    }
    const y=centers[origin]+dy+stack.scrollTop-scroll
    const next=centers.slice(1).filter((c,i)=>y>(c+centers[i])/2+(i<slot?-5:5)).length
    if(next!==slot){slot=next;shiftWidget(item,slot)}
  }
  function preventClick(ev){ev.preventDefault();ev.stopImmediatePropagation()}
  function end(cancel){
    events.abort();dragWidget=null
    if(!floating)return
    if(col.hasPointerCapture(e.pointerId))col.releasePointerCapture(e.pointerId)
    setTimeout(()=>document.removeEventListener('click',preventClick,true),0)
    if(cancel)shiftWidget(item,origin)
    const from=floating.getBoundingClientRect(),to=item.getBoundingClientRect()
    item.classList.remove('is-ghost');col.classList.remove('is-sorting');floating.remove()
    if(!cancel&&slot!==origin)storeWidgetOrder(item)
    const target=document.querySelector('[data-widget="'+item.dataset.widget+'"]')
    if(target&&widgetMotion())target.animate([{transform:`translate(${from.left-to.left}px,${from.top-to.top}px) scale(1.025)`,transformOrigin:'0 0'},{transform:'none',transformOrigin:'0 0'}],{duration:185,easing:'cubic-bezier(.16,1,.3,1)'})
  }
  dragWidget={cancel:()=>end(true)}
  addEventListener('pointermove',move,opts)
  addEventListener('pointerup',p=>{if(p.pointerId===e.pointerId)end(false)},opts)
  addEventListener('pointercancel',p=>{if(p.pointerId===e.pointerId)end(true)},opts)
  addEventListener('blur',dragWidget.cancel,{signal:events.signal})
})
