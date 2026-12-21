register('stats','Performance','sliders',null,'game FPS frame time CPU GPU video memory app capture desktop statistics')

const performancePanel=$('#desktop-performance')
performancePanel.innerHTML=`<header title="Drag to move the performance panel">${icon('move')}<h2 id="performance-title">Performance</h2><span>WSL</span></header>
  <div class="performance-data"></div>`
const performanceHeader=performancePanel.querySelector('header')
const performanceData=performancePanel.querySelector('.performance-data')
let performanceVisible=false
let performancePosition=null, performanceGrab=null

function togglePerformance(){
  if(view==='stats'){
    performanceVisible=false
    back()
    return
  }
  performanceVisible=!performanceVisible
  syncPerformance()
}

function syncPerformance(){
  performancePanel.hidden=view!=='stats'&&!performanceVisible
  if(performancePanel.hidden){
    if(performanceGrab)performancePanel.releasePointerCapture(performanceGrab.id)
    performanceGrab=null
    return
  }
  const desktop=view==='desktop'||view==='stats'
  const readings=(className,values)=>`<dl class="${className}">${values.map(([label,value])=>
    `<div><dt>${label}</dt><dd>${value}</dd></div>`).join('')}</dl>`
  const shortcut=['desktop_stats','stats'].find(id=>desktopBinding(id)!=='off')
  performanceData.innerHTML=`${readings('performance-summary',[['Game FPS','60'],['Mean frame time','16.7 ms']])}
    <section><h3>Hardware</h3>${readings('performance-hardware',[['Game CPU','18.2%'],['Device GPU','34.8%'],['Video memory','2108 MiB']])}</section>
    <section><h3>App capture</h3>${readings('performance-capture',[
      ['Capture processing',desktop?'0.38 ms':'0.03 ms'],['Transfer time',desktop?'0.21 ms':'—'],
      ['Estimated delay',desktop?'9.4 ms':'—'],['Data rate',desktop?'22 MiB/s':'0 MiB/s'],['Dropped frames','0']])}</section>
    <section><h3>Screens</h3>${desktop?`<div class="performance-screen">
      <div><strong>Screen 1</strong><span>1920 × 1080</span><span>Received 60/s</span></div>
      <div><strong>Live</strong><span>Wayland SHM</span><span>Shown 58/s</span></div>
    </div>`:'<p>No app screens connected.</p>'}</section>
    ${shortcut?`<footer>${esc(desktopKeyLabel(shortcut))} to hide</footer>`:''}`
  fitPerformance()
}

function fitPerformance(){
  if(performancePanel.hidden)return
  const style=getComputedStyle(performancePanel), scale=Number(style.zoom)
  const inset=parseFloat(style.getPropertyValue('--book-edge'))
  const rect=performancePanel.getBoundingClientRect()
  const [x,y]=performancePosition||[inset,parseFloat(style.getPropertyValue('--book-margin'))]
  const fit=(position,room)=>Math.max(inset,Math.min(position,room/scale-inset))
  performancePanel.style.left=`${fit(x,innerWidth-rect.width)}px`
  performancePanel.style.top=`${fit(y,innerHeight-rect.height)}px`
  performanceData.classList.toggle('can-scroll',performanceData.scrollHeight>performanceData.clientHeight)
}

performanceHeader.addEventListener('pointerdown',event=>{
  if(event.button!==0)return
  const rect=performancePanel.getBoundingClientRect()
  performanceGrab={id:event.pointerId,x:event.clientX-rect.left,y:event.clientY-rect.top}
  performancePanel.setPointerCapture(event.pointerId)
  event.preventDefault()
})
performancePanel.addEventListener('pointermove',event=>{
  if(performanceGrab?.id!==event.pointerId)return
  const scale=Number(getComputedStyle(performancePanel).zoom)
  performancePosition=[(event.clientX-performanceGrab.x)/scale,(event.clientY-performanceGrab.y)/scale]
  fitPerformance()
  performancePosition=[parseFloat(performancePanel.style.left),parseFloat(performancePanel.style.top)]
})
performancePanel.addEventListener('lostpointercapture',()=>{performanceGrab=null})
new ResizeObserver(fitPerformance).observe(performancePanel)
addEventListener('resize',fitPerformance)
