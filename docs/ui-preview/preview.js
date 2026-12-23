const $=s=>document.querySelector(s),all=s=>Array.from(document.querySelectorAll(s)),body=document.body,content=$('#content'),modal=$('dialog')
function icon(k){
  const symbol=Object.hasOwn(paths,k)?k:'help'
  const alternates=Object.entries(interfaceThemes).flatMap(([id,theme])=>{
    if(!theme.icons[k])return []
    const {icon_grid=24,icon_fill=false}=theme.layout.controls??{}
    return [`<path class="interface-ink" data-ink-theme="${id}" transform="scale(${24/icon_grid})"${icon_fill?' fill="currentColor" stroke="none"':''} d="${theme.icons[k]}"/>`]
  })
  return '<svg class="sym" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="'+(strokeWidths[k]??defaultStroke)+'" stroke-linejoin="round" stroke-linecap="round" aria-hidden="true">'+
    '<path class="stock-ink" d="'+paths[symbol]+'"/>'+alternates.join('')+'</svg>'
}
all('[data-i]').forEach(n=>n.innerHTML=icon(n.dataset.i))
const mark='<span class="mark">'+icon('check')+'</span>'
let tileId=0
function stamp(i){
  const id='stamp-'+(++tileId)
  return settingArt[['day','sunset','night','local'][i]].replaceAll('stamp',id)
}
const weather=i=>settingArt[['clear','rain','snow'][i]]

const categories=Object.values(nativeTabs).map(([label])=>label)
const guidePages={
  guide:['Color & materials','paint'],
  'guide-composition':['Screen patterns','tiled'],
  'guide-type':['Type & spacing','edit'],
  'guide-buttons':['Buttons & states','pointer'],
  'guide-fields':['Fields & choices','sliders'],
  'guide-navigation':['Navigation','list'],
  'guide-symbols':['Symbols & lists','grid'],
  'guide-hud':['HUD & feedback','bag'],
  'guide-plugins':['Plugins','group'],
  'guide-hermes':['Hermes Agent','agent'],
  'guide-gnome-ui':['GNOME UI','paint'],
  'guide-variables':['Variables','find'],
  'kitchen-sink':['Kitchen sink','build']
}
const chapterIds=Object.keys(guidePages)
const chapters=Object.values(guidePages).map(([name])=>name)
const kitchenChapter=chapterIds.indexOf('kitchen-sink')
const guideChapter=id=>id==='kitchen'||id==='motion-states'?kitchenChapter:chapterIds.indexOf(id)
const kitchen = $('#sink-template').content.firstElementChild.cloneNode(true)
const sample = selector => kitchen.querySelector(selector)
for (const slot of kitchen.querySelectorAll('[data-i]')) slot.innerHTML = icon(slot.dataset.i)
for (const slot of kitchen.querySelectorAll('[data-stamp]')) slot.outerHTML = stamp(Number(slot.dataset.stamp))
sample('.bookmark').textContent = (kitchenChapter + 1) + ' / ' + chapters.length
const systemMotion=matchMedia('(prefers-reduced-motion: reduce)')
const values={time:0,weather:0,wildlife:true,theme:1,motion:systemMotion.matches,quality:2,render:90,fps:2,vsync:true,volume:80,effects:65,ambience:50,hud:true,side:1,cursor:1,wifi:true,bluetooth:false,watch:true,visor:false,backup:true,directional:true}
const activeInterfaceId=()=>interfacePlugins.find(plugin=>values[plugin.key])?.themeId??null
const activeInterface=()=>interfaceThemes[activeInterfaceId()]??null
const requestRoute=location.hash.slice(1)||body.dataset.start||'hud'
const previewWsl=new URLSearchParams(location.search).get('platform')==='wsl'
const initialRoute=Object.hasOwn(routeAliases,requestRoute)?routeAliases[requestRoute]:requestRoute
const startAt=previewWsl&&initialRoute==='system_panel'?'system':initialRoute
let cat=0,guide=guideChapter(startAt)>=0,page=Math.max(0,guideChapter(startAt)),detail='',closed=false,savedScroll=0
const names=()=>guide?chapters:categories,index=()=>guide?page:cat
const note=t=>'<p class="tip">'+icon('help')+'<span>'+t+'</span></p>'
const block=(s,c='')=>'<div class="block '+c+'">'+s+'</div>'
const title=s=>'<h2>'+s+'</h2>'
const choiceSymbols={
  time:['time_day','time_sunset','time_night','time_local'],
  weather:['weather_clear','weather_rain','weather_snow'],
}
function choices(key, label, list) {
  const artwork = key === 'time' ? stamp : key === 'weather' ? weather : null
  const buttonClass = key === 'time' ? ' stamp paint-choice' : key === 'weather' ? ' weather paint-choice' : ''
  const groupClass = artwork ? 'choices' : 'choices choices-text'
  const buttons = list.map((name, index) => {
    const symbol=choiceSymbols[key]?.[index]
    const themed=symbol&&activeInterface()?.icons[symbol]
    return '<button type="button" data-key="' + key + '" data-val="' + index + '" class="choice' + buttonClass +
      (themed?' interface-choice':'') + '" aria-pressed="' + (values[key] === index) + '">' +
      (themed?icon(symbol):artwork?artwork(index):'') +
      '<span class="choice-label">' + name + '</span>' + (values[key] === index ? mark : '') + '</button>'
  }).join('')
  return title(label) + '<div class="' + groupClass + '" style="--n:' + list.length + '" role="group" aria-label="' + label + '">' + buttons + '</div>'
}
const toggle=(key,label,hint,locked=false)=>'<div class="row"><div><h3>'+label+'</h3><p>'+hint+'</p></div><button class="switch" data-key="'+key+'" role="switch" aria-label="'+label+'" aria-checked="'+values[key]+'" '+(locked?'disabled':'')+'>'+(values[key]?'On':'Off')+'</button></div>'
const action=(label,k,i='',css='')=>'<button class="chunk '+css+'" data-do="'+k+'">'+(i?icon(i):'')+label+'</button>'
const cancelAction=action('Cancel','cancel','','cancel')
const link=(label,i)=>'<button class="entry" data-link="'+label+'">'+icon(i)+label+'<span class="trail">'+icon('right')+'</span></button>'
const level=(k,l,min=0)=>block('<div class="row"><h3>'+l+'</h3><output for="'+k+'">'+values[k]+'%</output></div><div class="range" style="--fraction:'+((values[k]-min)/(100-min))+'"><input type="range" id="'+k+'" aria-label="'+l+'" min="'+min+'" max="100" value="'+values[k]+'"></div>','level')
const limits=['Automatic','30 FPS','60 FPS','90 FPS','120 FPS','144 FPS','165 FPS','240 FPS']
const fps=()=>'<div class="row"><h3>Frame rate limit</h3><button class="field" aria-label="Frame rate limit, '+limits[values.fps]+'" aria-controls="option-list" aria-expanded="false" aria-haspopup="listbox" data-do="fps">'+limits[values.fps]+icon('down')+'</button></div>'
const mock=t=>note(t||'These example settings only last until you reload the preview.')
function connectionStatus(key) {
  if (key === 'wifi') return values.wifi ? title('Nooken') + '<p>Connected · Sample network</p>' : '<p>Wi-Fi is off.</p>'
  return values.bluetooth ? title('Cove headphones') + '<p>Paired · Sample device</p>' : '<p>Bluetooth is off.</p>'
}
const connectionExample=(key,label,help)=>block(toggle(key,label,help))+
  '<div class="block" id="connection-status" role="status">'+connectionStatus(key)+'</div>'
function settings(){return bay.panel()}
const systemDark=matchMedia('(prefers-color-scheme: dark)')
function syncInterface(){
  const layout=activeInterface()?.layout
  const inherited=bay.settingsMenu()?layout?.pages?.settings:null
  const menu={...layout?.menu,...inherited,...layout?.pages?.[bay.currentView()]},chrome=layout?.window
  const windowFace=windowValue('button_face_px',stockApplied)
  const windowTarget=windowValue('button_width_px',stockApplied)
  const attrs={interfaceTheme:activeInterfaceId(),menuAnchor:menu.anchor,menuAlign:menu.align,
    menuNavigation:menu.navigation,menuChrome:menu.chrome==='preferences'?'plain':menu.chrome,
    settingsLayout:menu.chrome==='preferences'?'preferences':null,menuWidth:menu.width,hudTop:layout?.hud?.top_anchor,
    hudBottom:layout?.hud?.bottom_anchor,hudLabels:layout?.hud?.labels,pocketShape:layout?.hud?.pocket_shape,
    compactHud:layout?.hud?.compact?'':null,
    controlBevels:layout?.controls?.bevels,controlShadows:layout?.controls?.shadows,iconCorners:layout?.controls?.icon_corners,
    toggleLabels:layout?.controls?.toggle_labels,
    windowActions:chrome?.action_side,windowTitle:chrome?.title_alignment,windowShadows:chrome?.show_shadow,
    windowControls:windowFace?'':null}
  for(const [key,value] of Object.entries(attrs)){
    if(value==null)delete body.dataset[key]
    else body.dataset[key]=value
  }
  const styles={'--interface-icon-stroke':layout?.controls?.icon_stroke,
    '--interface-title-height':chrome?windowValue('title_height_px',stockApplied)+'px':null,
    '--window-control-target':windowTarget+'px',
    '--window-control-face':Math.min(windowTarget,windowFace)+'px',
    '--window-control-icon':windowValue('button_icon_px',stockApplied)+'px',
    '--window-control-gap':windowValue('button_gap_px',stockApplied)+'px',
    '--interface-frame-width':chrome?.border_width_px!=null?chrome.border_width_px+'px':null}
  for(const [key,value] of Object.entries(styles)){
    if(value==null)body.style.removeProperty(key)
    else body.style.setProperty(key,value)
  }
}
function scene(){
const h=new Date().getHours()
const time=values.time===3?(h<6||h>=20?2:h>=17?1:0):values.time
body.classList.toggle('night',time===2);body.classList.toggle('sunset',time===1)
$('#sky').className='light '+['clear','rain','snow'][values.weather]
const dark=values.theme===0||values.theme===2&&systemDark.matches
body.classList.toggle('dark',dark);body.classList.toggle('reduce',values.motion)
body.dataset.accent=gameData.settingChoices.accent.ids[values.accent]??'yellow'
syncInterface()
$('#theme').innerHTML=icon(dark?'sun':'moon')+'<span>'+(dark?'Light':'Dark')+'</span>'
$('#theme').setAttribute('aria-label',dark?'Switch to light appearance':'Switch to dark appearance')
paint()
}
const ctx=$('#fx').getContext('2d')
let anim=0
function paint(){
cancelAnimationFrame(anim)
const w=innerWidth,h=innerHeight
if(ctx.canvas.width!==w||ctx.canvas.height!==h){ctx.canvas.width=w;ctx.canvas.height=h}
ctx.clearRect(0,0,w,h)
const t=values.motion?0:performance.now()/1000
if(values.wildlife && !body.classList.contains('cinematic')){
ctx.strokeStyle=body.classList.contains('night')?'#fce9be':'#314957';ctx.lineWidth=2.7;ctx.lineCap='round'
for(let i=0;i<3;i++){
const x=w*.17+i*33+Math.sin(t*.28)*26,y=h*.21+(i===1?-14:i*3),a=Math.sin(t*2+i)*3+4
ctx.beginPath();ctx.moveTo(x-9,y-a);ctx.quadraticCurveTo(x-4,y-a,x,y);ctx.quadraticCurveTo(x+4,y-a,x+9,y-a);ctx.stroke()
}}
if(values.weather){
const rain=values.weather===1
ctx.strokeStyle='#e1f6ffc9';ctx.lineWidth=1.6;ctx.fillStyle='#fffef8db'
for(let i=1;i<=w*h/3200;i++){
const x=((i*423.71-t*(rain?140:18))%w+w)%w,y=(i*113.3+t*(rain?650:50))%h
ctx.beginPath()
if(rain){ctx.moveTo(x,y);ctx.lineTo(x-4,y+17);ctx.stroke()}else{ctx.arc(x+Math.sin(i+t)*10,y,i%3+1,0,Math.PI*2);ctx.fill()}
}}
if(!values.motion&&values.weather)anim=requestAnimationFrame(paint)
}
const pageTurns=new WeakMap()
function revealPage(surface=content){
  const previous=pageTurns.get(surface)
  const opacity=previous?.playState==='running'?getComputedStyle(surface).opacity:.35
  previous?.cancel()
  const scale=values.motion||values.hudStyle===4||systemMotion.matches?0:appliedStock('ui.motion.duration_scale')
  const duration=Math.min(parseFloat(token('page-time')),values.returnMs)*scale
  if(duration>0)pageTurns.set(surface,surface.animate([{opacity},{opacity:1}],{duration,easing:token('quart')}))
}
function render(reset=true,focus=''){
const scroll=content.scrollTop
const wasOpen=!$('#book').hidden && !!$('#heading').textContent
closeFlyout(false)
hideTip()
hideControlTip()
scene()
body.classList.toggle('closed',closed);body.classList.toggle('guide',guide)
$('#book').hidden=$('#hints').hidden=closed;$('#resume').hidden=!closed
$('#resume').innerHTML=icon('settings')+'Settings'
$('#brand').innerHTML=icon('grid')+'<b>All screens</b>'
$('#brand').style.left=closed&&values.hud&&values.side?'auto':''
$('#brand').style.right=closed&&values.hud&&values.side?'3vw':''
$('.ribbon').innerHTML=icon(guide?'bookmark':'settings')+'<span>'+(guide?'UI guide':'Settings')+'</span>'
$('.sheet').setAttribute('aria-label',guide?'UI guide':'Settings')
$('#close').setAttribute('aria-label',guide?'Close guide':'Close settings')
$('#flip').innerHTML=icon(guide?'settings':'bookmark')+(guide?'Settings':'UI guide')
$('#heading').innerHTML=(guide?'':detail)||names()[index()]
$('#heading').innerHTML+=icon('down')
$('#find-controls').hidden = !(guide && page === kitchenChapter)
if (guide && page === kitchenChapter) {
  if (kitchen.parentElement !== content) content.replaceChildren(kitchen)
  syncMotion()
} else {
  stopPlayback()
  content.innerHTML = guide ? bay.manual() : settings()
}
content.scrollTop=reset?0:scroll
if(reset && wasOpen && !closed)revealPage()
else if(reset || values.motion)pageTurns.get(content)?.cancel()
bay.layout()
if(focus)$(focus)?.focus({preventScroll:true})
}
const token = name => getComputedStyle(body).getPropertyValue('--' + name).trim()
function toast(t){bay.toast(t)}
function navigate(i,keepSidebarFocus=false){
  if(guide)page=i
  else{bay.category(i);detail='';cat=i}
  render(true,keepSidebarFocus||settingsPreferences()&&book.hasAttribute('data-leading-rail')?'.rail [data-nav="'+i+'"]':'#heading')
}
function turnChapter(dir){navigate(bay.stepCategory(index(),dir))}
function previewBack(keyboard=false){
if(flyout){closeFlyout();return}
if(!tip.hidden){hideTip();return}
if(modal.open){modal.close();return}
bay.back(keyboard)
}
function island(){bay.go('hud')}
function openDialog(heading, markup, initialFocus = '.picked', variant = '') {
  closeFlyout()
  hideTip()
  modal.style.removeProperty('zoom')
  modal.className = variant
  modal.innerHTML = '<div class="strip"><h2 id="modalTitle">' + heading + '</h2><button class="round" aria-label="Dismiss" data-do="cancel">' + icon('close') + '</button></div>' + markup
  modal.showModal()
  modal.scrollTop = 0
  const initial = modal.querySelector(initialFocus) || modal.querySelector('button')
  initial.focus()
}
function trialApps() {
  const content = '<p>This demo can’t open or manage your Windows or Mac apps. To use the window manager, install Nooken on a Linux computer or in a Linux virtual machine.*</p>' +
    '<p class="muted">* WSL 2 and UTM can only manage apps installed inside Linux. Shortcuts may conflict and graphics can be slower.</p>' +
    '<div class="actions">' + action('Got it','cancel','check','primary') + '</div>'
  openDialog('Apps need the Linux edition',content,'.actions button','confirmation')
}
function confirmAction(heading, description, button) {
  const markup = '<p>' + description + '</p><div class="actions">' + cancelAction + button + '</div>'
  openDialog(heading, markup, '.actions .cancel', 'confirmation')
}
const portableTrialWarning='Quitting this trial deletes your island and its saves.'
function dialog(type, release){
  const busy=type==='quit_busy'
  const update=type==='update'
  const language=type==='language'
  if(type!=='quit'&&!busy&&!update&&!language)return
  const warning=busy?'<div class="quit-warnings">'+icon('computer')+
    '<p>Save your Linux work. Closing this session disconnects Wayland apps.</p></div>':''
  const quitLabel=busy?'Quit anyway':values.portableTrial?'Quit trial':'Save and quit'
  const accept=language?act('Save and reload','applyLanguage:'+release,'','primary'):
    update?action('Save and restart','restart_game','','primary'):action(quitLabel,'island','','danger')
  const choices=action('Stay here','cancel','','cancel')+accept
  const message=update?'Nooken will save your island and open '+release.version+'. Save any work in your open apps first.':
    language?'Nooken will save and reload your island to apply the language. Save any work in your open apps first.':
    values.portableTrial?portableTrialWarning:'Your island saves automatically.'
  const title=language?'Change language?':update?'Restart Nooken?':'Leave Nooken?'
  openDialog(title,'<p class="quit-copy">'+message+'</p>'+warning+'<div class="actions">'+choices+'</div>',
    '.actions .cancel','confirmation game-quit')
  const header=modal.querySelector('.strip'),copy=document.createElement('div')
  copy.append(header.querySelector('#modalTitle'),modal.querySelector('.quit-copy'))
  header.innerHTML='<img class="quit-mark" alt="" src="'+gameData.nookenMark+'">'
  header.append(copy)
  modal.style.zoom=bay.nativeCanvasScale()||1
  if(update)modal.querySelector('[data-do=restart_game]').onclick=()=>{
    modal.close()
    release.restart()
  }
}
$('#close').onclick=e=>guide||e.currentTarget.hasAttribute('data-return')?previewBack():island()
$('#back').onclick=()=>handle('Escape')
$('#resume').onclick=()=>bay.go('settings')
$('#heading').onclick=e=>bay.openNavigation(e.currentTarget)
$('#theme').onclick=()=>{values.theme=body.classList.contains('dark')?1:0;render(false)}
$('#flip').onclick=()=>guide?bay.go('settings'):bay.go('guide')
document.addEventListener('input',e=>{
const n=e.target;if(n.type!=='range'||n.hasAttribute('data-stock-slider'))return
if(n.id==='curve-time'){stopPlayback();drawCurves(+n.value);return}
const output=n.closest('.level')?.querySelector('output')
if(!output)return
if (Object.hasOwn(values,n.id)) values[n.id]=+n.value
output.textContent=n.value+(n.dataset.unit??'%')
n.parentElement.style.setProperty('--fraction',(n.value-n.min)/(n.max-n.min))
})
document.addEventListener('click',e=>{
const b=e.target.closest('button');if(!b||b.disabled)return
const {nav,key,val,link,do:task}=b.dataset
if(nav!=null)navigate(+nav,e.detail===0&&b===document.activeElement&&!!b.closest('#book:is([data-sidebar],[data-leading-rail]) .rail'))
if(link&&!b.dataset.go)bay.go(link)
if(key){
  values[key]=val==null?!values[key]:+val
  if(val==null) {
    b.setAttribute('aria-checked',String(values[key]))
    b.textContent=values[key]?'On':'Off'
    if((key==='wifi'||key==='bluetooth')&&$('#connection-status')) $('#connection-status').innerHTML=connectionStatus(key)
  } else {
    for(const option of b.closest('.choices').querySelectorAll('[data-val]')) setExampleChoice(option,option===b)
  }
  scene()
  bay.changed(key,b)
}
if(task){
if(task==='quit')dialog('quit')
if(task==='quit_busy')dialog('quit_busy')
if(task==='chapters')bay.openNavigation(b)
if(task==='fps')openOptions(b,'Frame rate limit',limits,values.fps,i=>{values.fps=i;render(false,'[data-do="fps"]')})
if(task==='cancel')modal.close()
if(task==='island'){modal.close();island()}
if(task==='kitchen')navigate(kitchenChapter)
if(task==='prev'||task==='next')turnChapter(task==='next'?1:-1)
if(task==='try')toast('Preview updated')
if(task==='trial_apps')trialApps()
if(task==='reset'){Object.assign(values,{volume:100,effects:73,ambience:57,footsteps:100,typing:66});bay.unmute();render(false,'[data-do="reset"]');toast('Volume levels reset')}
}
})
function move(dir){
const scope=body.matches('[data-item-details],[data-inventory-window]')?'#book .sheet':'main'
const controls=all(modal.open?'dialog button,dialog input':`${scope} :is(button,input,textarea,[tabindex="0"])`).filter(b=>b.offsetWidth&&!b.disabled&&b.tabIndex>=0&&!b.closest('[hidden],[inert],.flyout:not(:popover-open)'))
controls[(controls.indexOf(document.activeElement)+dir+controls.length)%controls.length]?.focus()
}
function handle(k,pad=false){
if(bay.hudOverflowOpen())return bay.hudOverflowKey(k,pad)
const a=document.activeElement
if(k==='Escape'){
  if(!modal.open&&!flyout&&guide&&(a.closest('.pattern-pages')||a.id==='back')){
    const exit=$('.pattern-pages>section:not([inert]) :is([data-act="patternPage:cancel"],[data-act="patternPage:back"])')
    if(exit){exit.click();return true}
  }
  if(!modal.open&&!flyout&&!guide&&bay.key(k))return true
  previewBack(true);return true
}
if(a.matches('[data-day]') && moveDate(k))return true
if(modal.open && modal.classList.contains('finder') && a.id==='find-query'){
  if(k==='ArrowDown'||k==='ArrowUp'){moveResult(k==='ArrowDown'?1:-1);return true}
  if(k==='Enter'){$('.matches [aria-selected=true]')?.click();return true}
}
if (!pad && k !== 'Escape' && a.matches('textarea,input:not([type=range])')) return false
if(!modal.open&&!flyout&&!guide&&bay.key(k))return true
if(guide && page===kitchenChapter && !modal.open && k==='/'){findComponent();return true}
if(flyout){
  if((flyout===optionList||flyout.matches('[role=menu]')) && ['ArrowUp','ArrowDown','Home','End'].includes(k)){
    cycleFocus(flyout.querySelectorAll('button:enabled'),k);return true
  }
  if(k==='Tab' && flyout.classList.contains('dock-desktop-menu'))return false
  if(k==='Tab' && (flyout===optionList||flyout.matches('[role=menu]'))){closeFlyout();return false}
  if(flyout===optionList && (k==='Enter'||k===' ')){a.click();return true}
  if(flyout===optionList && k.length===1 && /[a-z0-9]/i.test(k)){focusOption(k);return true}
  if(k==='Enter'&&pad){a.click();return true}
  return false
}
if(a.matches('[aria-haspopup=listbox],[data-dock=projects]')&&['ArrowDown','ArrowUp'].includes(k)){a.click();return true}
if(a.closest('#book:is([data-leading-rail],[data-sidebar]) .rail')&&['ArrowUp','ArrowDown','Home','End'].includes(k)){
  cycleFocus(a.closest('.rail').querySelectorAll('.rail-slot:not([hidden]) button'),k);return true
}
if(a.closest('.timetable') && k.startsWith('Arrow')){
  if(!pad)return false
  if(k==='ArrowUp'||k==='ArrowDown'){a.scrollBy(0,k==='ArrowUp'?-46:46);return true}
}
if(a.closest('.album') && (k==='ArrowRight'||k==='ArrowLeft')){
  slideAlbum(k==='ArrowRight'?1:-1,true);return true
}
if(a.matches('[role=tab]') && ['ArrowLeft','ArrowRight','Home','End'].includes(k)){
  cycleFocus(kitchen.querySelectorAll('[role=tab]'),k).click();return true
}
if(a.matches('.folds button') && ['ArrowUp','ArrowDown','Home','End'].includes(k)){
  cycleFocus(kitchen.querySelectorAll('.folds button'),k);return true
}
if(a.id==='open-mail-menu' && (k==='ArrowDown'||k==='ArrowUp')){openFlyout(a,k==='ArrowUp');return true}
if(modal.open && modal.classList.contains('album-view') && ['ArrowLeft','ArrowRight'].includes(k)){
  changePhoto(k==='ArrowRight'?1:-1);return true
}
if(k==='Enter'&&pad)a.click()
else if(guide&&!modal.open&&!closed&&(k==='q'||k==='e'))turnChapter(k==='q'?-1:1)
else if(k==='ArrowUp'||k==='ArrowDown'){
if(!pad&&a.type==='range')return false
move(k==='ArrowUp'?-1:1)
}else if(k==='ArrowLeft'||k==='ArrowRight'){
const dir=k==='ArrowLeft'?-1:1
if(a.type==='range'){if(!pad)return false;dir>0?a.stepUp():a.stepDown();a.dispatchEvent(new Event('input',{bubbles:true}))}
else if(a.matches('.choices .choice,[data-choose] .choice')||(!modal.open&&!closed&&(a.id==='heading'||a===body)&&$('.choices'))){
const group=a.closest('.choices,[data-choose]')||$('.choices'),items=Array.from(group.querySelectorAll('button[aria-pressed]:enabled')),i=items.indexOf(group.querySelector('[aria-pressed=true]'))
const next=items[(i+dir+items.length)%items.length];next.click();if(next.isConnected)next.focus()
}else move(dir)
}else return false
return true
}
document.addEventListener('keydown',e=>{
  if(settingsSidebarKey(e)){e.preventDefault();return}
  if(bay.tutorialKey(e))return
  if(e.key==='Enter'&&!e.isComposing&&e.target.matches('[data-filter]')&&['plugins','plugin_catalog'].includes(bay.currentView())){
    const first=content.querySelector('.directory-list .plugin-row:not([hidden]):not(:disabled)')
    if(first){e.preventDefault();first.focus();first.click()}
    return
  }
  if(bay.hudOverflowOpen()){
    if(handle(e.key))e.preventDefault()
    return
  }
  if(e.key==='Tab'&&!e.ctrlKey&&!e.metaKey&&!e.altKey&&!modal.open&&!flyout&&body.matches('[data-item-details],[data-inventory-window]')){
    move(e.shiftKey?-1:1)
    e.preventDefault()
    return
  }
  if(bay.launcherShortcut(e)||(!e.ctrlKey&&!e.metaKey&&!e.altKey&&handle(e.key.length===1?e.key.toLowerCase():e.key)))e.preventDefault()
})
let pressed=[],gamepadFrame=0
function padLoop(){
gamepadFrame=0
const gamepad=Array.from(navigator.getGamepads?.()||[]).find(g=>g&&g.mapping==='standard')
if(!gamepad){pressed=[];return}
const keys={0:'Enter',1:'Escape',4:'q',5:'e',12:'ArrowUp',13:'ArrowDown',14:'ArrowLeft',15:'ArrowRight'}
for(let id in keys){const on=gamepad.buttons[id]?.pressed;if(on&&!pressed[id]){
if(document.activeElement===body)$('#heading').focus()
handle(keys[id],true);all('.padfocus').forEach(n=>n.classList.remove('padfocus'));document.activeElement.classList.add('padfocus')
}pressed[id]=on}
gamepadFrame=requestAnimationFrame(padLoop)
}
addEventListener('gamepadconnected',()=>{if(!gamepadFrame)gamepadFrame=requestAnimationFrame(padLoop)})
for(const ev of ['pointerdown','keydown'])addEventListener(ev,()=>all('.padfocus').forEach(n=>n.classList.remove('padfocus')),true)
systemDark.addEventListener('change',()=>render(false))
systemMotion.addEventListener('change',()=>{values.motion=systemMotion.matches;scene();syncMotion()})
addEventListener('resize',paint)
setInterval(()=>{if(values.time===3)scene();if(closed&&values.hud)render(false)},60000)
