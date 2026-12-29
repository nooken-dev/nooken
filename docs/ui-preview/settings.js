group('Settings','settings')
register('settings','Settings','settings',null,'options preferences')
const terms={
  environment:'time day night sunset weather snow wildlife',
  appearance:'light dark theme color accent yellow orange coral blue teal green pink violet slate motion',
  graphics:'resolution render vsync battery fps ultra cinematic effects displays monitors',
  audio:'volume mute directional sound effects ambience footsteps grass boards snow',
  desktop_hud:'window layout dock shortcuts screen sharing banner',
  island_hud:'edit HUD animation widgets shortcuts pockets position',
  controls:'mouse pointer glove keyboard replay tutorial',
  connectivity:'wifi bluetooth network',
  integrations:'plugins devices home',
  agents:'agent access permissions engine logs model character assignment rules runtime',
  system:'shutdown restart resources power backup update git build version',
}
cats.forEach(id=>register(id,...nativeTabs[id],null,terms[id]))
const settingsRule='<hr class="settings-rule">'
const settingsResources=()=>`<section class="bay-card settings-resources" aria-label="Resources">
  ${title('Resources')}${sub('Island save drive','218 GB free of 512 GB')}
  ${progress(57,'Island save drive used')}
  ${hint('Engine memory 836 MiB · Video memory 2,108 MiB · Sample')}
</section>`
function settingsLink(id,copy,label=name(id),symbol=screens.get(id)?.ico,external=false){
  return `<button class="entry bay-entry settings-link" data-go="${id}" aria-label="${esc(label)}" aria-description="${esc(copy)}">${glyph(symbol)}<span><b>${esc(label)}</b><small>${esc(copy)}</small></span>${icon(external?'launch':'right')}</button>`
}
function settingsLevel(key,label,min=0,max=100,unit='%',step=1,tip='',disabled=false){
  return range(key,label,min,max,unit,step).replace('<input ',`<input ${tip?`data-tooltip="${esc(tip)}" `:''}${disabled?'disabled ':''}`)
}
const soundChannels=[['volume','Master volume'],['ambience','Ambience'],['effects','Sound effects'],['footsteps','Footsteps']]
const soundSamples={volume:'click',effects:'click',ambience:'bird0',footsteps:'grass',radio:'success'}
const footstepSamples=()=>[['Grass','grass'],['Boards','wood'],['Snow','snow']].map(([label,surface])=>
  button(label,`data-act="auditionStep:${surface}" aria-label="Play footsteps on ${label}"`,'play','audio-tool')).join('')
const themeTip='Sets the theme for Nooken and supported apps. System follows the operating system’s appearance.'
const {quality:graphicsQuality,time:timeChoices,weather:weatherChoices}=gameData.settingChoices
const graphicsReadout=()=>{
  const [width,height]=[innerWidth,innerHeight].map(size=>Math.round(size*values.render/100))
  return `60 FPS     16.7 ms/frame     ${width} × ${height} px`
}
addEventListener('resize',()=>{
  const readout=$('#settings-graphics-readout')
  if(readout)readout.textContent=graphicsReadout()
})
for(const [part,image] of Object.entries(gameData.gloveCursor)){
  body.style.setProperty(`--glove-${part}`,`url("${image}") ${part==='arrow'?'5 3':'13 2'}`)
}
document.addEventListener('click',event=>{
  const choice=event.target.closest('[data-key=cursor]')
  if(choice)body.classList.toggle('glove-pointer',choice.dataset.val==='1')
})
let settingsSound
function playSettingsSound(sample,gain){
  if(gain<=0)return
  settingsSound?.pause()
  settingsSound=new Audio(gameData.audioSamples[sample])
  settingsSound.volume=gain
  settingsSound.play().catch(()=>{})
}
function auditionChannel(channel){
  if(channel==='footsteps')return commands.auditionStep(soundSamples[channel])
  const gain=values.volume*(channel==='volume'?100:values[channel])/10000
  playSettingsSound(soundSamples[channel],gain)
}
const graphicsEffect=(key,label,copy,available)=>available?set(key,label,copy):
  set(key,label,copy,true).replace('aria-checked="true"','aria-checked="false"').replace('>On</button>','>Off</button>')
values.fullscreen=false
const settingsPages={
  environment:()=>block(choices('time','Time of day',timeChoices)+hint('Local time follows this computer’s clock.'))+
    groupRow('weather','Weather',weatherChoices)+
    settingsRule+set('wildlife','Wildlife','Show birds, fish and insects around the island.'),
  appearance:()=>block(preferenceChoices('theme',gameData.settingChoices.theme.choices.map(()=>themeTip))+
    hint('System follows the operating system’s light or dark appearance. Changes also apply to supported apps.'))+
    block(preferenceChoices('accent',[],gameData.settingChoices.accent.ids))+
    settingsRule+set('motion','Reduce motion','Limit animated decorations, launch indicators and flashes.'),
  graphics:()=>rows(settingsLink('displays','Choose the game display and check connected monitors.'),
      set('fullscreen','Full screen','Shortcut  '+desktopKeyLabel('fullscreen')))+
    block(title(graphicsQuality.label)+`<p id="settings-graphics-readout">${graphicsReadout()}</p>`+
      settingsChoices('quality',graphicsQuality.label,graphicsQuality.choices)+hint(graphicsQuality.details[values.quality]))+
    block(level('render','3D render scale',50)+hint('Lower values reduce GPU load. Apps and the HUD stay sharp.'))+
    rows(fps().replace('<h3>Frame rate limit</h3>','<div><h3>Frame rate limit</h3><p>Choose 30 FPS to save power on the desktop.</p></div>'),
      set('show_fps','Show frame rate','Display a counter on the island.'),set('vsync','VSync','Sync frames with the display to prevent tearing.'),
      set('battery_saver','Battery saver','Limit island FPS while running on battery power.'))+
    block(title('Effects')+rows(graphicsEffect('focus','Distance blur','Soften distant scenery at High or Ultra quality.',values.quality>=2),
      graphicsEffect('cinematic','Cinematic effects','Extra lighting and lens effects require Ultra and Forward+.',values.quality===3))),
  audio:()=>`<section class="settings-audio">${title('Volume')}
    ${hint('Release a slider to hear a sample. Speaker buttons mute each channel.')}
    ${rows(...soundChannels.map(pair=>speaker(...pair)))}
    ${hint('Footstep volume follows the Sound effects level.')}
    <div class="audio-actions">${footstepSamples()}</div></section>`+
    settingsRule+set('directional','Directional sound','Hear nearby sounds from their position on the island.')+
    act('Reset volume levels','resetAudio','reload','audio-tool'),
  desktop_hud:()=>rows(settingsLink('window_settings','Set how new windows and the dock share space.'),
      settingsLink('dock_settings','Move the dock and arrange its shortcuts.'),
      settingsLink('app_shortcuts','Manage shortcuts for Linux programs without a menu entry.'))+
    block(preferenceChoices('sharing',gameData.settingChoices.sharing.tips)+hint(gameData.settingChoices.sharing.hint)),
  island_hud:()=>rows(settingsLink('hud_shortcuts','Arrange shortcuts and widgets on the island.'),
      settingsLink('hud_animation','Preview transitions for the HUD, dock and windows.'))+
    block(preferenceChoices('pockets',gameData.settingChoices.pockets.tips)+hint(gameData.settingChoices.pockets.hint)),
  controls:()=>rows(settingsLink('keys',desktopKeyLabel('keys')?'Shortcut  '+desktopKeyLabel('keys'):'Browse and edit bindings for the desktop.',name('keys'),'keyboard',true),
      settingsLink('help','Movement, camera and interaction shortcuts.'),
      settingsLink('tutorial','Practice walking, building and using apps on this island.','Replay tutorial','reload'))+
    block(preferenceChoices('cursor',[],['pointer','glove'])),
  connectivity:()=>rows(settingsLink('connections','Find networks and manage connections.','Wi-Fi','wifi'),settingsLink('bluetooth','Pair and manage nearby devices.','Bluetooth','bluetooth'),values.tailscalePlugin?settingsLink('tailscale','View connected devices on your network.','Tailscale','link'):''),
  integrations:()=>rows(settingsLink('plugins','Browse, install and manage plugins.'),settingsLink('devices','Connect devices to objects on the island.')),
  agents:()=>rows(settingsLink('agent_access','Manage permissions for connected agents.'))+characterRules(),
  system:()=>`<div class="settings-system">
    <div class="window-settings-scroll">
      ${languageSettings()}${rows(previewWsl?'':settingsLink('system_panel','System sound, power, date and accounts.'),
        settingsLink('backup','Back up or restore preferences and Stock settings.'),settingsLink('config','Edit configuration values, colors and shortcuts.'))}
      ${gameUpdates()}${settingsResources()}
    </div>
    <footer class="settings-footer">${hint(values.portableTrial?portableTrialWarning:'Open apps may disconnect.')}
      ${action('Quit game…','quit','power','danger')}</footer>
  </div>`
}

const displaySample=[
  {name:'DP-1', size:[2560,1440], refresh:60, position:[1920,0]},
  {name:'eDP-1', size:[1920,1080], refresh:144, position:[0,0]}
]
let gameDisplay=1, displayMessage='', displayCount=2
let displayDrag=null
values.displayOutput=1
const displayBackgrounds=['Island wallpaper','Live island camera','Solid color']
const backgroundKey=i=>`displayBackground${i}`
const colorKey=i=>`displayColor${i}`
for(const i of displaySample.keys())values[backgroundKey(i)]=1
const displaySides={
  left:['Place display on the left',0,-1],up:['Place display above',1,-1],
  down:['Place display below',1,1],right:['Place display on the right',0,1]
}
const positionKeys=i=>['X','Y'].map(axis=>`display${i}${axis}`)
const displayPosition=(i,draft=true)=>displaySample[i].position.map((value,axis)=>
  draft?(values[positionKeys(i)[axis]]??value):value)
const displayCoordinates=i=>displayPosition(i).map((value,axis)=>
  /^-?\d+$/.test(String(value))?Number(value):displaySample[i].position[axis])
const displayButton=(label,command,symbol,disabled=false,primary=false)=>
  button(label,`data-act="${command}" ${disabled?'disabled':''}`,symbol,primary?'primary':'')
const displayStatus=()=>displayMessage||(hasDisplayDraft()?'Positions changed. Apply positions to save them.':
  'Game display · '+displaySample[gameDisplay].name)
function displayDiagram(){
  const positions=displaySample.map((_,i)=>displayCoordinates(i))
  const start=[0,1].map(axis=>Math.min(...positions.map(pos=>pos[axis])))
  const size=start.map((origin,axis)=>Math.max(...positions.map((pos,i)=>pos[axis]+displaySample[i].size[axis]))-origin)
  return `<div class="displays-map" role="group" aria-label="Display position" style="--display-map-height:${paintMetric('EDIT_MEDIUM')}px;`+
    `--display-caption:${paintMetric('CAPTION')}px;--display-weight:${paintMetric('STRONG')};--display-outline:${paintMetric('FOCUS')}px">`+
    `<div data-layout-width="${size[0]}" style="--layout-ratio:${size[0]/size[1]}">`+
    displaySample.map((output,i)=>{
      const [left,top]=positions[i].map((pos,axis)=>100*(pos-start[axis])/size[axis])
      const [width,height]=output.size.map((length,axis)=>100*length/size[axis])
      return `<button type="button" tabindex="-1" data-display-tile="${i}" data-act="selectDisplayTile:${i}" `+
        `aria-pressed="${i===values.displayOutput}" style="left:${left}%;top:${top}%;width:${width}%;height:${height}%">${output.name}</button>`
    }).join('')+'</div></div>'
}
register('displays','Displays','desktop',()=>{
  const index=values.displayOutput, output=displaySample[index]
  const label='Connected display'
  const pickDisplay=pickField('displayOutput',label,displaySample.map(d=>d.name))
  const chooser=displayCount===2&&!previewWsl?pickDisplay:button(previewWsl?'Display 1':output.name,'disabled','down')
  const controls=displayButton('Refresh','refreshDisplays','reload')+
    (previewWsl?'':displayButton('Move game here','moveGameDisplay','desktop',index===gameDisplay||displayCount<2))+
    (previewWsl||displayCount<2?'':displayButton('Open apps here','openDisplayApps','grid',index===gameDisplay))
  const status=previewWsl?'':`<div role="status">${hint(displayStatus())}</div>`
  const background=block(title('Secondary display view')+pickField(backgroundKey(index),'Secondary display view',displayBackgrounds)+
    (values[backgroundKey(index)]===1?hint('Right-drag to look, middle-drag to pan, and scroll to fly. Each display remembers its angle. Choose Play here on its dock to take control.'):'')+
    (values[backgroundKey(index)]===2?`<div class="displays-coordinates">${input('Hex color',colorKey(index),'#000000','',false,7)}
      ${displayButton('Apply color','applyDisplayColor','check',false,true)}</div>`:'')+
    hint('Drag an app by its title bar or top border to another display. Its window stays in Nooken. You can also use Super+Ctrl+Shift+an arrow key or choose Move here.'))
  const arrangement=displayCount<2?'':block(title('Display position')+
    hint('Drag displays to arrange them, or use the arrows to place the selected display.')+displayDiagram()+
    actions(...Object.entries(displaySides).map(([side,[label]])=>
      button('',`data-act="placeDisplay:${side}" aria-label="${label}" ${tooltipAttr(label)}`,side,'display-arrow')))+
    actions(displayButton('Apply positions','applyDisplayPositions','check',!hasDisplayDraft(),true),
      displayButton('Reset changes','resetDisplayPositions','reload',!hasDisplayDraft()))+
    `<div class="displays-coordinates">${positionKeys(index).map((key,axis)=>
      input(['Horizontal (X)','Vertical (Y)'][axis],key,output.position[axis],'',false,6)).join('')}</div>`)
  return `<div class="displays-page">${block(title(label)+chooser+
    hint(`${output.size.join(' × ')} px · ${output.refresh} Hz`)+actions(controls)+status)}
    ${previewWsl?hint('Arrange monitors in Windows Settings. Use your desktop’s window controls to move the game.'):background+arrangement}</div>`
},'monitor screen arrangement position resolution refresh rate workspace wallpaper camera color')
function hasDisplayDraft(){
  return displaySample.some((output,i)=>displayPosition(i).some((value,axis)=>String(value)!==String(output.position[axis])))
}
function clearDisplayDraft(){
  displaySample.forEach((_,i)=>positionKeys(i).forEach(key=>delete values[key]))
}
commands.refreshDisplays=()=>{displayMessage='';redraw()}
commands.resetDisplayPositions=()=>{clearDisplayDraft();commands.refreshDisplays()}
commands.selectDisplayTile=index=>renderDisplaySelection(Number(index),`[data-display-tile="${index}"]`)
function renderDisplaySelection(index,focus){
  values.displayOutput=index
  redraw()
  content.querySelector(focus)?.focus({preventScroll:true})
}
function placeDisplay(index,desired,scale,direction=''){
  const moving=displaySample[index].size
  const others=displaySample.map((output,i)=>({size:output.size,pos:displayCoordinates(i)})).filter((_,i)=>i!==index)
  let best=null, distance=Infinity
  for(const anchor of others)for(const [side,[,axis,sign]] of Object.entries(displaySides)){
    if(direction&&direction!==side)continue
    const cross=1-axis, pos=desired.slice()
    pos[axis]=anchor.pos[axis]+(sign<0?-moving[axis]:anchor.size[axis])
    if(direction){
      pos[cross]=anchor.pos[cross]
    }else{
      const overlap=Math.max(1,Math.floor(Math.min(moving[cross],anchor.size[cross])/4))
      pos[cross]=Math.min(anchor.pos[cross]+anchor.size[cross]-overlap,
        Math.max(anchor.pos[cross]-moving[cross]+overlap,desired[cross]))
      const aligned=[anchor.pos[cross],anchor.pos[cross]+anchor.size[cross]-moving[cross]]
      aligned.sort((a,b)=>Math.abs(a-pos[cross])-Math.abs(b-pos[cross]))
      if(Math.abs(pos[cross]-aligned[0])*scale<=paintMetric('SM'))pos[cross]=aligned[0]
    }
    if(others.some(other=>[0,1].every(a=>pos[a]<other.pos[a]+other.size[a]&&pos[a]+moving[a]>other.pos[a])))continue
    const score=(pos[0]-desired[0])**2+(pos[1]-desired[1])**2
    if(score<distance){best=pos;distance=score}
  }
  displayMessage=best?'':'There is no room on that side. Try a different edge.'
  if(best)positionKeys(index).forEach((key,axis)=>values[key]=best[axis])
}
commands.placeDisplay=side=>{
  const index=values.displayOutput
  placeDisplay(index,displayCoordinates(index),0,side)
  renderDisplaySelection(index,`[data-act="placeDisplay:${side}"]`)
}
commands.moveGameDisplay=()=>{
  gameDisplay=values.displayOutput
  displayMessage=`Game moved to ${displaySample[gameDisplay].name}.`
  redraw()
}
commands.openDisplayApps=()=>{
  displayMessage=`App launcher opened on ${displaySample[values.displayOutput].name}.`
  redraw()
}
commands.applyDisplayColor=()=>{
  const key=colorKey(values.displayOutput),value=String(values[key]??'#000000').trim()
  if(/^#?[0-9a-f]{6}$/i.test(value)){
    values[key]='#'+value.replace(/^#/,'')
    displayMessage='Workspace background saved.'
  }else displayMessage='Enter a six-digit hex color such as #123031.'
  redraw()
}
commands.applyDisplayPositions=()=>{
  const [first,second]=displaySample.map((_,i)=>displayPosition(i))
  if (![...first,...second].every(value=>/^-?\d+$/.test(String(value)))){
    displayMessage='Enter whole numbers for both display coordinates.'
  }else if ([...first,...second].some(value=>Math.abs(Number(value))>32768)){
    displayMessage='Enter display positions between −32768 and 32768.'
  }else{
    const [x,y]=first.map((pos,axis)=>Math.min(Number(pos)+displaySample[0].size[axis],Number(second[axis])+displaySample[1].size[axis])-
      Math.max(Number(pos),Number(second[axis])))
    if(x>0&&y>0)displayMessage='Display positions overlap.'
    else if(!((x===0&&y>0)||(y===0&&x>0)))displayMessage='Use logical pixels. Keep display edges touching so the pointer can cross between them.'
    else{
      displaySample[0].position=first.map(Number)
      displaySample[1].position=second.map(Number)
      clearDisplayDraft()
      displayMessage='Display positions saved.'
    }
  }
  redraw()
}
commands.displaySample=count=>{
  displayCount=Number(count)
  if(displayCount===1)gameDisplay=values.displayOutput=1
  clearDisplayDraft()
  displayMessage=''
  go('displays')
}
document.addEventListener('input',event=>{
  if(!event.target.closest('.displays-coordinates'))return
  displayMessage=''
  const diagram=document.querySelector('.displays-map')
  if(diagram)diagram.outerHTML=displayDiagram()
  for(const btn of document.querySelectorAll('[data-act=applyDisplayPositions], [data-act=resetDisplayPositions]'))btn.disabled=!hasDisplayDraft()
  content.querySelector('.displays-page [role=status] p').textContent=displayStatus()
})
content.addEventListener('pointerdown',event=>{
  const tile=event.target.closest('[data-display-tile]')
  if(!tile||event.button!==0||displayDrag)return
  const index=Number(tile.dataset.displayTile), layout=tile.parentElement
  displayDrag={tile,index,id:event.pointerId,start:[event.clientX,event.clientY],
    scale:layout.getBoundingClientRect().width/Number(layout.dataset.layoutWidth)}
  tile.setPointerCapture(event.pointerId)
  layout.querySelectorAll('[data-display-tile]').forEach(el=>el.setAttribute('aria-pressed',String(el===tile)))
  tile.classList.add('dragging')
})
content.addEventListener('pointermove',event=>{
  if(displayDrag?.id!==event.pointerId)return
  const {tile,start}=displayDrag
  tile.style.transform=`translate(${event.clientX-start[0]}px,${event.clientY-start[1]}px)`
})
function finishDisplayDrag(event,cancelled){
  if(displayDrag?.id!==event.pointerId)return
  const {tile,index,start,scale}=displayDrag
  displayDrag=null
  tile.classList.remove('dragging')
  tile.style.transform=''
  const offset=[event.clientX-start[0],event.clientY-start[1]]
  if(cancelled){
    renderDisplaySelection(values.displayOutput,`[data-display-tile="${values.displayOutput}"]`)
  }else if(scale>0&&Math.hypot(...offset)>=paintMetric('XS')){
    placeDisplay(index,displayCoordinates(index).map((pos,axis)=>pos+Math.round(offset[axis]/scale)),scale)
    renderDisplaySelection(index,`[data-display-tile="${index}"]`)
  }
}
content.addEventListener('pointerup',event=>finishDisplayDrag(event,false))
content.addEventListener('lostpointercapture',event=>finishDisplayDrag(event,true))
document.addEventListener('keydown',event=>{
  if(event.key!=='Escape'||!displayDrag)return
  event.stopImmediatePropagation()
  event.preventDefault()
  finishDisplayDrag({pointerId:displayDrag.id},true)
},true)

function languageSettings(){
  const {label,choices,hint:description}=gameData.settingChoices.language
  return block(title(esc(label))+pickField('language',label,choices)+hint(esc(description)))
}

commands.applyLanguage=index=>{
  values.language=Number(index)
  modal.close()
  redraw()
  content.querySelector('[data-pick=language]')?.focus({preventScroll:true})
}
let gameUpdate='idle', runningBuild='b8ae8a9/dev'
const nextBuild='a57e061/dev'
function gameUpdateMessage(){
  return {
    idle:'Check GitHub main for a newer development build.',
    checking:'Checking GitHub main…',
    available:nextBuild+' is available from GitHub main.',
    downloading:'Downloading and verifying the update ZIP…',
    building:'Building Nooken on this device…',
    validating:'Testing the new build with a temporary island…',
    ready:nextBuild+' is ready. Restart to update the game and its agent tools.',
    current:'You’re running the latest commit on GitHub main.',
    error:'The downloaded ZIP failed its SHA-256 check.'
  }[gameUpdate]
}
function gameUpdateActions(){
  const busy=['checking','downloading','building','validating'].includes(gameUpdate)
  const check=button('Check for updates','data-act="checkGameUpdate"'+(busy?' disabled':''),'reload')
  const options=['available','error'].includes(gameUpdate)?
    actions(act('Build on this device','stageGameUpdate:client','build'),act('Download GitHub build','stageGameUpdate:github','download')):''
  return gameUpdate==='ready'?act('Restart to update…','restartGameUpdate','reload','primary'):check+options
}
function gameUpdates(){
  return block(title('Game updates')+hint('Version  '+gameData.gameVersion+' · '+runningBuild)+
    '<div role="status">'+hint(gameUpdateMessage())+'</div><div class="game-update-actions">'+gameUpdateActions()+'</div>',
    'game-update')
}
function updateSample(steps){
  const [state,...remaining]=steps
  gameUpdate=state
  const panel=content.querySelector('.game-update')
  if(panel){
    panel.querySelector('[role=status]').innerHTML=hint(gameUpdateMessage())
    panel.querySelector('.game-update-actions').innerHTML=gameUpdateActions()
  }
  if(remaining.length)window.setTimeout(function advanceGameUpdate(){updateSample(remaining)},450)
}
commands.checkGameUpdate=()=>updateSample(['checking',runningBuild===nextBuild?'current':'available'])
commands.stageGameUpdate=method=>updateSample(method==='client'?
  ['downloading','building','validating','ready']:['downloading','validating','ready'])
commands.restartGameUpdate=()=>dialog('update',{version:nextBuild,restart:()=>{
  runningBuild=nextBuild
  gameUpdate='current'
  go('hud',true)
}})
commands.previewUpdateError=()=>{gameUpdate='error';go('system')}
const speaker=(k,label)=>{
  const caption=(!values[k]?'Unmute ':'Mute ')+label
  return `<div class="bay-speaker">${round(`data-act="mute:${k}"`,caption,values[k]?'volume':'mute')}${range(k,label)}</div>`
}
commands.mute=k=>{
  if(values[k]){muted.set(k,values[k]);values[k]=0}
  else{values[k]=muted.get(k)||defaults[k];if(soundSamples[k])auditionChannel(k)}
  render(false,`[data-act="mute:${k}"]`)
}
commands.resetAudio=()=>{
  for(const [key] of soundChannels){values[key]=defaults[key];muted.delete(key)}
  render(false,'[data-act=resetAudio]')
  toast('Volume levels reset')
}
document.addEventListener('change',e=>{
  if(view==='settings'&&cats[cat]==='audio'&&soundSamples[e.target.id])auditionChannel(e.target.id)
})
document.addEventListener('input',e=>{
  const id=e.target.id
  if(id==='render'&&$('#settings-graphics-readout'))$('#settings-graphics-readout').textContent=graphicsReadout()
  if(view!=='settings'||cats[cat]!=='audio'||!soundSamples[id])return
  const mute=content.querySelector(`[data-act="mute:${id}"]`),label=soundChannels.find(([key])=>key===id)[1]
  const audible=Number(e.target.value)>0
  mute.setAttribute('aria-label',(audible?'Mute ':'Unmute ')+label)
  mute.innerHTML=glyph(audible?'volume':'mute')
})
register('sound_detail','Footsteps','volume',()=>`<div class="desktop-settings-page">
<div class="window-settings-scroll sound-detail">
  ${hint('Footstep volume follows the Sound effects level.')}
  <section class="bay-card sound-detail-levels">${range('effects','Sound effects')}${range('footsteps','Footsteps')}</section>
  </div>
  <div class="audio-actions">${title('Check your levels')}${footstepSamples()}${act('Done','back','check','primary audio-tool')}</div>
</div>`)
commands.auditionStep=surface=>playSettingsSound(surface,values.volume*values.effects*values.footsteps/1000000)
register('keys','Keyboard shortcuts','keyboard',()=>keyboardShortcutsPage(),'bindings keys shortcuts')
register('config','Stock settings','sliders',()=>stockPage(),'defaults toml metrics palette')
function fieldGuideTopic(chapter){
  if(previewWsl)return chapter
  if(chapter.desktop_actions){
    const tip=`Super uses ${shortcutPrefixNames[prefixChoice()]}. In Settings, use Desktop for layouts and Controls for keyboard shortcuts.`
    const keys=[['Esc','Send Escape to the focused app.']]
    for(const id of chapter.desktop_actions){
      if(desktopBinding(id)!=='off')keys.push([desktopKeyLabel(id),desktopShortcuts.get(id).title])
    }
    return {...chapter,tip,keys}
  }
  if(!chapter.bindings)return chapter
  const keys=chapter.keys.map(([chord,label])=>{
    const labels=chord.split(' / ').map(key=>chapter.bindings[key]?desktopKeyLabel(chapter.bindings[key]):key)
    return [labels.join(' / '),label]
  })
  if(chapter.name==='Explore')keys[3][1]='Reset your view.'
  const action=chapter.name==='Work'?['All apps','app_library']:chapter.action
  return {...chapter,keys,action}
}
register('help','Island controls','help',()=>{
  const index=values.guidePage||0
  const chapter=fieldGuideTopic(gameData.chapters[index])
  const tip=chapter.name==='Saves'&&values.portableTrial?portableTrialWarning:chapter.tip
  const next=round('data-act="guideTopic:1" title="Next topic"','Next topic','right')
  const previous=round('data-act="guideTopic:-1" title="Previous topic"','Previous topic','left')
  return `<div class="guide-topics"><strong>Field guide</strong><div class="guide-topic-picker">${previous}${pickField('guidePage','Field guide',gameData.chapters.map(x=>x.name))}${next}</div></div>`+
    card(chapter.title,hint(tip),keyList(chapter.keys||[]))+
    actions(...[chapter.action,chapter.also,chapter.extra].filter(Boolean).map(([title,id],i)=>to(id,title,'',i?'':'primary')))
})
commands.guideTopic=step=>{
  const count=gameData.chapters.length
  values.guidePage=((values.guidePage||0)+Number(step)+count)%count
  redraw()
}
group('Desktop','desktop')
const layouts=Object.values(gameData.layoutChoices).map(choice=>choice[2])
const dockLabels=gameData.dockLabels
const dockTips=['Keep the dock visible and make room for it.','Keep the dock visible above app windows.','Move to the dock’s screen edge to show it over your windows.']
function preferenceChoices(key,tips=[],symbols=[]){
  const {label,choices}=gameData.settingChoices[key]
  return title(esc(label))+settingsChoices(key,label,choices,tips,symbols)
}
function settingsChoices(key,label,options,tips=[],symbols=[],locked=false){
  return `<div class="choices choices-text settings-choices${key==='accent'?' accent-choices':''}" style="--n:${options.length}" role="group" aria-label="${esc(label)}">${options.map((option,i)=>{
    const selected=values[key]===i
    const art=key==='accent'?`<span class="accent-swatch" style="--swatch:var(--accent-swatch-${esc(symbols[i])})" aria-hidden="true"></span>`:
      symbols[i]==='glove'?`<img class="sym" alt="" src="${gameData.gloveCursor.arrow}">`:symbols[i]?glyph(symbols[i]):''
    return `<button class="choice paint-choice" type="button" data-key="${key}" data-val="${i}" aria-pressed="${selected}" ${tips[i]?tooltipAttr(tips[i]):''} ${locked?'disabled':''}>${art}<span class="choice-label">${esc(option)}</span>${selected?mark:''}</button>`
  }).join('')}</div>`
}
const dockPosition=()=>[
  ['dockposition','Dock position',dockLabels.dock_position,[]],
  ...(view==='dock_settings'?[
    ['dockdensity','Dock size',dockLabels.dock_density,['','Use smaller icons and numbered workspaces. Hover to see names.']],
    ['dockwidth','Dock width',dockLabels.dock_width,['','Stretch the dock across the screen.']],
  ]:[]),
  ['dockvisibility','Visibility',dockLabels.dock_visibility,dockTips],
  ['dockapptitles','App titles',dockLabels.dock_app_titles,['','','Fit names where space allows. On a full-width dock, show the focused window in the center.']],
].map(([key,label,options,tips])=>`<section class="desktop-choice-row"><h2>${label}</h2>${settingsChoices(key,label,options,tips)}</section>`).join('')
register('window_settings','Window layout','tiled',()=>{
  const key=deskLayoutKey(),target=values[key]||0,options=['Use default',...layouts]
  const descriptions=layouts.map(label=>gameData.layoutChoices[label.toLowerCase()][1])
  bank[key]=['Desk layout',options]
  return `<div class="desktop-settings-page"><div class="window-settings-scroll">
    <section class="default-layout"><h2>Default layout</h2>${settingsChoices('defaultLayout','Default layout',layouts,descriptions)}
    ${hint(descriptions[values.defaultLayout])}
    <div class="current-desk">${glyph(desktopTitle()==='Desktop'?'desktop':'laptop')}<div><h3>${esc(desktopTitle())}</h3>
    ${hint((target?'Desk layout':'Follows default')+'   ·   '+layouts[deskLayout()])}</div>
    <div class="current-desk-controls"><button class="field" data-pick="${key}" aria-label="Desk layout, ${options[target]}" aria-controls="option-list" aria-expanded="false" aria-haspopup="listbox">${options[target]}${icon('down')}</button>
    ${target?round('data-act="deskLayoutDefault"','Use default','reload'):''}</div></div></section>
    ${dockPosition()}${to('window_appearance_stock','Window appearance','window_restore')}${to('dock_settings','Customize dock','sliders')}
    </div><footer class="settings-footer">${hint('Use Layout in the dock to change this desk only.')}${act('Done','back','check','primary')}</footer></div>`
})
commands.deskLayoutDefault=()=>{
  values[deskLayoutKey()]=0
  showDeskLayout=false
  render(false,`[data-pick="${deskLayoutKey()}"]`)
}
register('window_appearance_stock','Window appearance','window_restore',()=>stockPage())
register('window_settings_stock','Window layout defaults','tiled',()=>stockPage(),'Windows WSLg hosted')
register('dock_settings_stock','Customize dock defaults','sliders',()=>stockPage(),'Windows WSLg hosted')
screens.get('window_settings_stock').title='Window layout'
screens.get('dock_settings_stock').title='Customize dock'
const dockRoutes={workspace:'projects',applications:'applications',new:'launcher',audio:'sound_sources',system:'system_panel',
  watch:'stats',focus:'focus_mode',layout:'window_settings',island:'hud',divider:'divider',splitter:'splitter'}
const dockStatus={wifi:'Wi-Fi',bluetooth:'Bluetooth',volume:'Device volume',brightness:previewWsl?'Display':'Screen brightness',battery:'Battery',clock:'Clock'}
if(previewWsl)delete dockStatus.battery
const dockIds=gameData.dock.items.map(id=>dockStatus[id]?id:dockRoutes[id]).filter(id=>id&&!(previewWsl&&id==='system_panel'))
const widgetIds={watch:'watch',clock:'environment',tailscale:'tailscale'}
const sampleWidgets=gameData.widgetDefaults.order.filter(id=>!gameData.widgetDefaults.hidden.includes(id)).map(id=>widgetIds[id])
const originalLists={top:gameData.shortcuts.top,bottom:gameData.shortcuts.bottom_wayland,widgets:[...sampleWidgets,'plugin_window'],dock:[...dockIds]}
const lists=Object.fromEntries(Object.entries(originalLists).map(([k,ids])=>[k,[...ids]]))
const widgetLabels={watch:'System monitor',environment:'Clock & weather',tailscale:'Tailscale',plugin_window:'Snapmaker U1',divider:'Divider'}
const shortcutIds=['bag','build','help','islands','search','visor','launcher','settings','app_library','devices','connections','tailscale','codex','t3','calculator','watch','system_panel','browser','selected_agent','drawer','editor','board','style','media','desktop']
const dockNames={...dockStatus,projects:'Workspaces',applications:'Applications',launcher:'Launcher',sound_sources:'Sound sources',system_panel:'System',stats:'CPU, RAM & free space',focus_mode:'Exit Focus mode',window_settings:'Layout',hud:'Location',divider:'Divider',splitter:'Splitter'}
const dockItemTips={projects:'Shows workspaces with open apps.',applications:'Shows every app window in the active workspace.',launcher:'Appears when this computer has no open apps.',sound_sources:'Appears when an app has a sound source.',stats:'Appears while wearing the Nooken Watch.',focus_mode:'Appears in Focus mode.',divider:'Shows one line between visible controls in the same dock group.',splitter:'Starts a separate outlined dock group.'}
const hudShortcutNames={browser:'Browser',build:'Build',help:'Controls',watch:'Watch',visor:'VR Headset',
  connections:'Wi-Fi & Bluetooth',system_panel:'System tray',media:'Now playing'}
const shortcutName=id=>id==='selected_agent'?(gameData.tourProviders[chosenIslandAgent]?.[0]||'Harness'):
  hudShortcutNames[id]||widgetLabels[id]||name(id)
const dockName=id=>dockNames[id]||shortcutName(id)
const shortcutIcon=id=>id==='divider'?'divider':screens.get(id)?.ico||'grid'
const hudShortcutIcon=id=>({browser:'browser',islands:'location',media:'note',selected_agent:'selected_agent'})[id]||shortcutIcon(id)
const directions=['Horizontal','Vertical','Both']
const storedDirection=key=>directions.findIndex(value=>value.toLowerCase()===gameData.shortcuts[key+'_direction'])
Object.assign(values,{dockposition:Number(gameData.dock.position==='bottom'),dockvisibility:['reserved','overlay','auto_hide'].indexOf(gameData.dock.visibility),corner:0,
  dockdensity:Number(gameData.dock.density==='compact'),dockwidth:Number(gameData.dock.width==='full'),
  dockapptitles:['show','hide','auto'].indexOf(gameData.dock.app_titles),
  iconSize:gameData.shortcuts.icon_size_percent,customCircles:gameData.shortcuts.custom_icon_circles,topDirection:storedDirection('top'),bottomDirection:storedDirection('bottom')})
const editorAction=(action,label,symbol,disabled=false)=>round(`data-act="${action}" data-tooltip="${esc(label)}" ${disabled?'disabled':''}`,label,symbol)
const moveListItem=(list,from,to)=>list.splice(to,0,...list.splice(from,1))
let dockDrag,dockItemsEdited=false
const dockItemSymbols={wifi:'wifi',bluetooth:'bluetooth',volume:'volume',brightness:'sun',battery:'battery',clock:'clock',projects:'laptop',applications:'grid',window_settings:'dwindle',hud:'island',splitter:'split'}
function dockItem(id,index,shown,count){
  const label=dockNames[id],data=shown?`data-dock-item="${index}"`:`data-dock-hidden="${id}"`
  const art=glyph(dockItemSymbols[id]||dockSymbols[id]||shortcutIcon(id))
  return `<div class="short-row editor-item" ${data} draggable="true" data-tooltip="${esc(dockItemTips[id]||label)}">${art}<b>${esc(label)}</b>
    ${shown?editorAction(`moveDock:${index}:-1`,'Move '+label+' earlier','up',index===0)+
      editorAction(`moveDock:${index}:1`,'Move '+label+' later','down',index===count-1)+editorAction(`hideDock:${index}`,'Hide '+label,'minus'):
      editorAction(`showDock:${id}`,'Show '+label,'plus')}</div>`
}
register('dock_settings','Customize dock','sliders',()=>{
  const separators=['divider','splitter']
  const shown=lists.dock,hidden=Object.keys(dockNames).filter(id=>!separators.includes(id)&&!shown.includes(id)&&routeAvailable(id))
  const separatorButtons=separators.map(id=>button(dockNames[id],`data-act="showDock:${id}" draggable="true" data-dock-hidden="${id}" aria-label="Add ${id}" data-tooltip="${dockItemTips[id]} Drag to place it, or click to add it at the end."`,dockItemSymbols[id]||shortcutIcon(id))).join('')
  const lane=(key,label,header,items,tools='')=>`<section class="bay-card dock-editor-lane"><header><h2>${label}</h2>${header}</header>
    <div class="editor-lane" data-dock-lane="${key}">${items||hint('Drop items here')}</div>${tools}</section>`
  return `<div class="desktop-settings-page dock-editor-page"><div class="window-settings-scroll dock-editor-scroll">${dockPosition()}<div class="editor-lanes">
    ${lane('shown','On the dock','<small>Left to right</small>',shown.map((id,i)=>dockItem(id,i,true,shown.length)).join(''))}
    ${lane('hidden','Hidden','',hidden.map(id=>dockItem(id,0,false)).join(''),
      `<h2>Add separators</h2><div class="dock-separators">${separatorButtons}</div>`)}</div></div>
    <footer class="settings-footer">${button('Reset items',`data-act="restoreDock" ${dockItemsEdited?'':'disabled'}`,'undo')}${hint('Drag to show, hide or reorder.')}${act('Done','back','check','primary')}</footer></div>`
})
function redrawDockEditor(focus='',origins,hiddenOrigins){
  const positions=[...content.querySelectorAll('[data-dock-lane]')].map(lane=>lane.scrollTop)
  render(false,focus)
  for(const [i,lane] of [...content.querySelectorAll('[data-dock-lane]')].entries())lane.scrollTop=positions[i]||0
  if(focus)content.querySelector(focus)?.scrollIntoView({block:'nearest'})
  const duration=200*appliedStock('ui.motion.duration_scale')
  if(!origins||values.motion||duration<=0)return
  for(const row of content.querySelectorAll('.dock-editor-lane .editor-item')){
    const first=row.hasAttribute('data-dock-item')?origins[Number(row.dataset.dockItem)]:hiddenOrigins.get(row.dataset.dockHidden)
    if(!first)continue
    const last=row.getBoundingClientRect(),x=first.left-last.left,y=first.top-last.top
    if(Math.hypot(x,y)>1)row.animate([{transform:`translate(${x}px,${y}px)`},{transform:'none'}],
      {duration,easing:'cubic-bezier(.22,1,.36,1)'})
  }
}
function moveDockItem(index,id,at,shown,focus='',dropOrigin){
  const before=lists.dock,items=[...before]
  const origins=[...content.querySelectorAll('[data-dock-item]')].map(row=>row.getBoundingClientRect())
  const hidden=new Map([...content.querySelectorAll('[data-dock-hidden]')].map(row=>[row.dataset.dockHidden,row.getBoundingClientRect()]))
  let origin=hidden.get(id)
  if(index!==undefined){[id]=items.splice(index,1);[origin]=origins.splice(index,1);if(index<at)at--}
  origin=dropOrigin||origin
  if(shown){
    items.splice(at,0,id)
    origins.splice(at,0,origin)
  }else hidden.set(id,origin)
  if(JSON.stringify(items)===JSON.stringify(before))return
  lists.dock=items
  dockItemsEdited=true
  let target=''
  if(focus==='move')target=`[data-act="moveDock:${at}:${at<index?-1:1}"]:enabled,[data-act="hideDock:${at}"]`
  else if(focus)target=shown?`[data-act="hideDock:${at}"]`:`[data-act="showDock:${id}"]`
  redrawDockEditor(target,origins,hidden)
}
commands.moveDock=(index,step)=>moveDockItem(Number(index),'',Number(index)+(Number(step)<0?-1:2),true,'move')
commands.hideDock=index=>moveDockItem(Number(index),'',0,false,'toggle')
commands.showDock=id=>moveDockItem(undefined,id,lists.dock.length,true,'toggle')
commands.restoreDock=()=>{
  lists.dock=[...originalLists.dock]
  dockItemsEdited=false
  redrawDockEditor()
}
const clearDockDrop=()=>content.querySelector('[data-dock-drop]')?.removeAttribute('data-dock-drop')
content.addEventListener('dragstart',event=>{
  const item=event.target.closest('[data-dock-item],[data-dock-hidden]')
  if(!item)return
  const {dockItem,dockHidden}=item.dataset
  const box=item.getBoundingClientRect(),x=event.clientX-box.left,y=event.clientY-box.top
  dockDrag={index:dockItem===undefined?undefined:Number(dockItem),id:dockHidden,x,y}
  event.dataTransfer.effectAllowed='move'
  event.dataTransfer.setData('text/plain',dockDrag.id||lists.dock[dockDrag.index])
  const ghost=item.cloneNode(true)
  ghost.classList.add('dock-drag-image')
  ghost.inert=true
  Object.assign(ghost.style,{left:box.left+'px',top:box.top+'px',width:box.width+'px',height:box.height+'px'})
  document.body.append(ghost)
  event.dataTransfer.setDragImage(ghost,x,y)
  item.classList.add('dock-drag-source')
  requestAnimationFrame(()=>ghost.remove())
})
function dockDrop(event){
  if(!dockDrag)return
  const lane=event.target.closest('[data-dock-lane]')
  const shown=lane?.dataset.dockLane==='shown'
  const {index,id}=dockDrag
  clearDockDrop()
  if(!lane||!shown&&index===undefined)return
  event.preventDefault()
  const item=event.target.closest('[data-dock-item]')
  const rect=item?.getBoundingClientRect()
  const after=item&&event.clientY>rect.top+rect.height/2
  const at=item?Number(item.dataset.dockItem)+Number(after):lists.dock.length
  if(event.type==='dragover'){
    (item||lane).dataset.dockDrop=item&&after?'after':'before'
    return
  }
  const origin={left:event.clientX-dockDrag.x,top:event.clientY-dockDrag.y}
  dockDrag=undefined
  moveDockItem(index,id,at,shown,'',origin)
}
content.addEventListener('dragover',dockDrop)
content.addEventListener('drop',dockDrop)
content.addEventListener('dragleave',event=>{
  const lane=event.target.closest('[data-dock-lane]')
  if(dockDrag&&lane&&!lane.contains(event.relatedTarget))clearDockDrop()
})
content.addEventListener('dragend',()=>{
  dockDrag=undefined
  content.querySelector('.dock-drag-source')?.classList.remove('dock-drag-source')
  clearDockDrop()
})
const hudCorners=['top','bottom','widgets']
const hudCornerTitles=()=>[body.dataset.hudTop==='top_left'?'Top left':'Top right',
  body.dataset.hudBottom==='bottom_center'?'Bottom center':'Bottom right','Widgets']
const hudCapacity={top:16,bottom:24},hudCatalogSize=9
const hudDeviceIds=['devices','connections','tailscale','watch','visor']
const hudManaged='Managed in the game configuration.'
const iconCirclesHelp='Add a background to custom app icons.'
let hudQuery='',hudPage=0,hudEditorFocus=''
const hudLocations=new Map()
let hudWidthMotion
let hudWidgetOrder=[...gameData.widgetDefaults.order.map(id=>widgetIds[id]),'plugin_window']
function hudCatalog(corner){
  const managed=appliedStock('profile.override_saved_preferences')
  const term=hudQuery.trim().toLowerCase(),pins=lists[corner],other=lists[corner==='top'?'bottom':'top']
  const options=shortcutIds.filter(id=>available(id)&&!pins.includes(id)&&
    (term?(id+' '+shortcutName(id)).toLowerCase().includes(term):hudDeviceIds.includes(id)===(corner==='top')))
  const pages=Math.ceil(options.length/hudCatalogSize)
  hudPage=Math.max(0,Math.min(hudPage,pages-1))
  const pager=pages>1?editorAction('turnHud:-1','Previous page','left',hudPage===0)+`<small>${hudPage+1} / ${pages}</small>`+
    editorAction('turnHud:1','Next page','right',hudPage+1===pages):''
  const tiles=options.slice(hudPage*hudCatalogSize,(hudPage+1)*hudCatalogSize).map(id=>{
    const label=shortcutName(id),moving=other.includes(id),disabled=managed||pins.length>=hudCapacity[corner]
    const action=`${moving?'Move':'Add'} ${label} to ${hudCornerTitles()[values.corner].toLowerCase()}`
    const tip=managed?hudManaged:disabled?'Remove a shortcut to make room.':action
    return `<button class="choice" data-act="addHud:${corner}:${id}" ${tooltipAttr(tip)} aria-label="${esc(action)}" ${disabled?'disabled':''}>${hudShortcutArt(hudShortcutIcon(id))}<span>${esc(label)}</span>${glyph(moving?corner==='top'?'up':'down':'plus')}</button>`
  }).join('')
  return {pager,items:tiles?`<div class="bay-tiles">${tiles}</div>`:hint('No matches')}
}
function canClearHud(scope){
  if(scope==='bottom')return lists.bottom.length>0
  return values.show_fps||lists.top.length>0||(scope==='all'&&lists.bottom.length>0)
}
function hudChangeButton(label,key,icon){
  const locked=appliedStock('profile.override_saved_preferences')
  const empty=key.startsWith('clearHud:')&&!canClearHud(key.split(':')[1])
  return button(label,`data-act="${key}" ${locked||empty?'disabled':''} ${locked?tooltipAttr(hudManaged):''}`,icon)
}
function hudPins(corner){
  const pins=lists[corner]
  const managed=appliedStock('profile.override_saved_preferences')
  const edit=(key,label,icon,disabled=false)=>managed?
    round(`data-act="${key}" ${tooltipAttr(hudManaged)} disabled`,label,icon):editorAction(key,label,icon,disabled)
  const items=pins.map((id,index)=>{
    if(!available(id))return ''
    const label=shortcutName(id)
    return `<div class="short-row editor-item" ${id===hudEditorFocus?`data-hud-selected="${esc(id)}"`:''}>${hudShortcutArt(hudShortcutIcon(id))}<b title="${esc(label)}">${esc(label)}</b>
      ${edit(`moveHud:${corner}:${index}:-1`,'Move '+label+' earlier','up',index===0)}
      ${edit(`moveHud:${corner}:${index}:1`,'Move '+label+' later','down',index+1===pins.length)}
      ${edit(`removeHud:${corner}:${index}`,'Remove '+label,'close')}</div>`
  }).join('')
  return card('Pinned shortcuts',`<div class="hud-pin-list">${items||`<div class="hud-pin-empty">${glyph('plus')}<strong>This corner is empty</strong>${hint('Add a shortcut or leave it clear.')}</div>`}</div>`,
    sub(`${pins.length} of ${hudCapacity[corner]} shortcuts`,'',hudChangeButton('Clear this corner',
      `clearHud:${corner}`,'minus')))
}
function widgetSwitch(id,label,managed){
  const visible=lists.widgets.includes(id)
  return `<button class="switch" data-act="showWidget:${id}" role="switch" aria-checked="${visible}" aria-label="${esc(label)}" ${managed?'disabled':''}>${visible?'On':'Off'}</button>`
}
function hudWidgets(){
  const ids=hudWidgetOrder.filter(available)
  const managed=appliedStock('profile.override_saved_preferences')
  return card('',set('showWidgets','Show widgets','',managed),set('gameWidgets','Use game theme','',managed),
    `<div class="row settings-widget-width hud-compact-level">${range('widgetWidth','Width',widgetMin,widgetMax,' px',1,managed)}${editorAction('widgetDefault','Reset width','undo',managed)}</div>`)+
    hint(managed?'Managed in the game configuration.':'Drag the right edge of the column to resize. Drag a widget or press Alt + Up or Down to reorder it.')+
    card('',...ids.map((id,index)=>{
      const label=widgetLabels[id]||shortcutName(id)
      return `<div class="short-row editor-item"><b>${esc(label)}</b>
        ${editorAction(`moveWidget:${id}:-1`,'Move '+label+' up','up',index===0||managed)}
        ${editorAction(`moveWidget:${id}:1`,'Move '+label+' down','down',index+1===ids.length||managed)}
        ${widgetSwitch(id,'Show '+label,managed)}</div>`
    }))+hint('Wear a device or enable a plugin to see its widget on the island.')
}
register('hud_shortcuts','Edit HUD','grid',()=>{
  const corner=hudCorners[values.corner]
  const controls=corner==='widgets'?`<div class="hud-widget-options">${hudWidgets()}</div>`:hudCornerEditor(corner)
  return `<div class="hud-edit-page">${miniChoices('corner',hudCornerTitles())}${controls}</div>
    <div class="settings-footer hud-editor-footer">${to('hud_animation','HUD animation','play')}${to('hud','Done','check','primary')}</div>`
},'widgets shortcuts corner')

function hudCornerEditor(corner){
  const managed=appliedStock('profile.override_saved_preferences')
  const {pager,items}=hudCatalog(corner)
  const size=card('',`<div class="hud-size" ${managed?tooltipAttr(hudManaged):''}>${range('iconSize','Icon size',60,160,'%',5,managed)}</div>`)
  const circles=card('',`<div class="hud-circles" ${tooltipAttr(managed?hudManaged:iconCirclesHelp)}>${set('customCircles','Icon circles',iconCirclesHelp,managed)}</div>`)
  const catalog=card('',`<div class="hud-catalog-heading"><h3>Add shortcut</h3><div class="hud-pager" ${pager?'':'hidden'}>${pager}</div></div>`,
    search('Search shortcuts and apps','hud',hudQuery),`<div class="hud-catalog-items">${items}</div>`)
  return `<div class="hud-appearance">${size}${circles}</div>
    <div class="hud-directions">${title('Direction')}${settingsChoices(corner+'Direction','Direction',directions,directions.map(()=>managed?hudManaged:''),[],managed)}</div>
    <div class="hud-editor-lanes">${hudPins(corner)}${catalog}</div>
    <div class="settings-footer hud-editor-actions">${hudChangeButton('Restore defaults','restoreHud','undo')}
      ${hudChangeButton('Clear both corners','clearHud:all','trash')}
      ${set('show_fps','Show FPS',managed?hudManaged:'',managed)}</div>`
}

function fitEditHud(previous){
  const oldFooter=book.querySelector('.sheet > .hud-editor-footer')
  const duration=values.motion||values.hudStyle===4||systemMotion.matches?0:
    parseFloat(token('scene-time'))*appliedStock('ui.motion.duration_scale')
  if(closed||guide||view!=='hud_shortcuts'){
    oldFooter?.remove()
    if(!closed&&!guide&&previous!=='hud_shortcuts'&&duration>0)return
    const width=book.getBoundingClientRect().width/(nativeCanvasScale()||1)
    const interrupted=hudWidthMotion?.playState==='running'
    hudWidthMotion?.cancel()
    if(!closed&&!guide&&previous==='hud_shortcuts'&&book.hasAttribute('data-native-book')&&duration>0){
      const start=interrupted?width:
        Math.min(paintMetric('BOOK_WIDE_WIDTH')-paintMetric('BOOK_WIDTH')+book.clientWidth,parseFloat(book.style.getPropertyValue('--native-book-room')))
      hudWidthMotion=book.animate([{width:start+'px'},{width:'var(--book-frame-width)'}],{duration,easing:token('quint')})
    }
    return
  }
  const footer=content.querySelector('.hud-editor-footer')
  if(footer){
    oldFooter?.remove()
    content.after(footer)
    const pin=content.querySelector('[data-hud-selected]')
    if(pin){
      const list=pin.parentElement
      list.scrollTop=Math.max(0,pin.offsetTop+pin.offsetHeight-list.clientHeight)
    }
  }
  if(!duration){
    hudWidthMotion?.cancel()
    return
  }
  if(previous!==view&&book.clientWidth>parseFloat(token('book-width'))){
    hudWidthMotion=book.animate([
      {width:'min(var(--book-frame-width), var(--hud-editor-room))'},
      {width:'min(var(--book-editor-width), var(--hud-editor-room))'}
    ],{duration,easing:token('quint')})
  }
}

document.addEventListener('input',event=>{
  if(event.target.dataset.filter!=='hud')return
  hudQuery=event.target.value;hudPage=0
  const {pager,items}=hudCatalog(hudCorners[values.corner])
  const navigation=content.querySelector('.hud-pager')
  navigation.innerHTML=pager
  navigation.hidden=!pager
  const results=content.querySelector('.hud-catalog-items')
  results.innerHTML=items
  results.scrollTop=0
})
function selectHudTab(index){
  if(values.corner===index)return
  const lists=['.hud-pin-list','.hud-catalog-items','.hud-widget-options']
  const offsets=lists.map(key=>content.querySelector(key)?.scrollTop||0)
  hudLocations.set(values.corner,{query:hudQuery,page:hudPage,offsets})
  const state=hudLocations.get(index)
  hudQuery=state?.query||'';hudPage=state?.page||0;hudEditorFocus=''
  values.corner=index
  redraw()
  content.querySelector(`[data-set="corner:${index}"]`)?.focus({preventScroll:true})
  for(const [i,key] of lists.entries()){
    const list=content.querySelector(key)
    if(list)list.scrollTop=state?.offsets[i]||0
  }
  for(const row of content.querySelectorAll('.hud-edit-page>:not(.bay-select)'))revealPage(row)
}
// After the switch updates at document level, keep the buttons in place.
addEventListener('click',event=>{
  if(!event.target.closest('.hud-editor-actions [data-key=show_fps]:enabled'))return
  for(const button of content.querySelectorAll('[data-act^="clearHud:"]')){
    button.disabled=!canClearHud(button.dataset.act.split(':')[1])
  }
})
commands.turnHud=step=>{
  hudPage+=Number(step)
  redraw()
  revealPage(content.querySelector('.hud-catalog-items .bay-tiles'))
  const button=content.querySelector(`[data-act="turnHud:${step}"]:enabled`)||content.querySelector('.hud-pager button:enabled')
  button?.focus({preventScroll:true})
}
commands.moveHud=(corner,index,step)=>{
  const target=Number(index)+Number(step)
  moveListItem(lists[corner],Number(index),target)
  hudEditorFocus=lists[corner][target]
  render(false,`[data-act="moveHud:${corner}:${target}:${step}"]:enabled,[data-act="removeHud:${corner}:${target}"]`)
}
commands.removeHud=(corner,index)=>{
  lists[corner].splice(Number(index),1)
  hudEditorFocus=''
  const next=Math.min(Number(index),lists[corner].length-1)
  render(false,next<0?'[data-filter="hud"]':`[data-act="removeHud:${corner}:${next}"]`)
}
commands.addHud=(corner,id)=>{
  const other=corner==='top'?'bottom':'top'
  lists[other]=lists[other].filter(pin=>pin!==id)
  lists[corner].push(id)
  hudQuery='';hudPage=0;hudEditorFocus=id
  render(false,`[data-act="removeHud:${corner}:${lists[corner].length-1}"]`)
}
function settingsDecisionCard(id,title,detail,cancel,confirm,label,icon){
  return card('',`<h3 id="${id}-title">${esc(title)}</h3><p id="${id}-detail">${esc(detail)}</p>`,
    actions(button('Cancel',`data-act="${cancel}" aria-describedby="${id}-title ${id}-detail"`,'','cancel'),
      button(label,`data-act="${confirm}" aria-describedby="${id}-detail"`,icon,'danger')))
}
function askHudChange(scope){
  const trigger=content.querySelector(`[data-act="${scope==='defaults'?'restoreHud':'clearHud:'+scope}"]`)
  if(!trigger||trigger.disabled||content.querySelector('[data-hud-change]'))return
  const reset=scope==='defaults',both=scope==='all'
  const fpsOnly=!reset&&(both?!lists.top.length&&!lists.bottom.length:!lists[scope].length)
  const [title,detail]=fpsOnly?['Hide the FPS counter?','There are no pinned shortcuts to remove.']:
    reset?['Restore HUD defaults?','Replace shortcuts in both corners and reset icon size, icon circles and direction.']:
    both?['Clear both corners?','Remove all pinned shortcuts from both corners.']:
    ['Clear this corner?',`Remove pinned shortcuts from ${hudCornerTitles()[values.corner]} only. The other corner stays the same.`]
  const fps=!fpsOnly&&scope!=='bottom'&&values.show_fps?' This also hides the FPS counter.':''
  const icon=reset?'undo':both&&!fpsOnly?'trash':'minus'
  const prompt=document.createElement('section')
  prompt.className='settings-change'
  prompt.dataset.hudChange=scope
  prompt.dataset.scroll=content.scrollTop
  prompt.innerHTML=settingsDecisionCard('hud-change',title,detail+fps,'cancelHudChange',
    'confirmHudChange',fpsOnly?'Hide FPS':trigger.textContent.trim(),icon)
  const cancel=prompt.querySelector('.cancel')
  const editor=content.querySelector('.hud-edit-page')
  editor.hidden=true
  $('#trail .parent-label')?.setAttribute('hidden','')
  book.querySelector('.hud-editor-footer').hidden=true
  editor.after(prompt)
  content.scrollTop=0
  revealPage()
  cancel.focus()
}
function cancelHudChange(){
  const prompt=content.querySelector('[data-hud-change]')
  if(!prompt)return false
  const scope=prompt.dataset.hudChange
  prompt.remove()
  content.querySelector('.hud-edit-page').hidden=false
  $('#trail .parent-label')?.removeAttribute('hidden')
  book.querySelector('.hud-editor-footer').hidden=false
  content.scrollTop=Number(prompt.dataset.scroll)
  revealPage()
  content.querySelector(`[data-act="${scope==='defaults'?'restoreHud':'clearHud:'+scope}"]`).focus({preventScroll:true})
  return true
}
commands.clearHud=askHudChange
commands.restoreHud=()=>askHudChange('defaults')
commands.cancelHudChange=cancelHudChange
commands.confirmHudChange=()=>{
  const scope=content.querySelector('[data-hud-change]')?.dataset.hudChange
  if(!scope||appliedStock('profile.override_saved_preferences'))return
  hudEditorFocus=''
  if(scope==='defaults'){
    for(const corner of ['top','bottom'])lists[corner]=[...originalLists[corner]]
    Object.assign(values,{corner:0,iconSize:gameData.shortcuts.icon_size_percent,customCircles:gameData.shortcuts.custom_icon_circles,
      topDirection:storedDirection('top'),bottomDirection:storedDirection('bottom'),show_fps:false})
    hudLocations.clear()
    hudQuery='';hudPage=0
  }else{
    if(scope!=='bottom'){lists.top=[];values.show_fps=false}
    if(scope!=='top')lists.bottom=[]
  }
  render(true,`[data-set="corner:${values.corner}"]`)
}
function syncHudWidgets(){lists.widgets=hudWidgetOrder.filter(id=>lists.widgets.includes(id))}
commands.moveWidget=(id,step)=>{
  const availableOrder=hudWidgetOrder.filter(available),neighbor=availableOrder[availableOrder.indexOf(id)+Number(step)]
  moveListItem(hudWidgetOrder,hudWidgetOrder.indexOf(id),hudWidgetOrder.indexOf(neighbor))
  syncHudWidgets();render(false,`[data-act="moveWidget:${id}:${step}"]:enabled,[data-act="showWidget:${id}"]`)
}
commands.showWidget=id=>{
  if(lists.widgets.includes(id))lists.widgets=lists.widgets.filter(item=>item!==id)
  else lists.widgets.push(id)
  syncHudWidgets();render(false,`[data-act="showWidget:${id}"]`)
}
const hudStyles=['Slide','Center first','Edges first','Fade','Instant']
const hudStyleTips=['','Stagger icons from the middle of the screen outward.','Stagger icons from the edges toward the middle.']
const hudTimings={
  exitMs:['Exit time',60,600,'How long each icon takes to leave.'],
  returnMs:['Return time',60,600,'How long the HUD and dock take to return or a game window takes to open.'],
  staggerMs:['Stagger spread',0,300,'Delay between the first and last icons.'],
}
const staggeredHud=style=>style===1||style===2
const hudTimingDisabled=key=>values.hudStyle===4||key==='staggerMs'&&!staggeredHud(values.hudStyle)
const hudTimingNotice=()=>values.hudStyle===4?'Instant transitions skip the timing controls.':
  !staggeredHud(values.hudStyle)?'Choose Center first or Edges first to adjust the stagger.':''
const hudSample=(icons,side)=>`<div class="hud-sample-row" data-side="${side}">${icons.map(id=>`<span>${hudShortcutArt(id)}</span>`).join('')}</div>`
const hudSampleBadges={devices:'devices',codex:'agent',app_library:'all_apps'}
const samplePins=(corner,count)=>lists[corner].filter(available).slice(0,count).map(id=>hudSampleBadges[id]||hudShortcutIcon(id))
register('hud_animation','HUD animation','play',()=>{
  const notice=hudTimingNotice()
  const styles=hudStyles.map((label,index)=>{
    const selected=index===values.hudStyle
    const tip=hudStyleTips[index]
    return `<button type="button" class="choice paint-choice" data-act="hudMotionStyle:${index}" aria-pressed="${selected}" ${tip?tooltipAttr(tip):''}>${esc(label)}${selected?mark:''}</button>`
  }).join('')
  const timings=Object.entries(hudTimings).map(([key,[label,min,max,tip]])=>settingsLevel(key,label,min,max,' ms',10,tip,hudTimingDisabled(key)))
  return `<div class="desktop-settings-page hud-motion-page"><div class="window-settings-scroll">
    <div class="hud-motion-sample" role="img" aria-label="HUD entrance and exit animation">
      ${hudSample(samplePins('top',3),'right')}${hudSample(samplePins('bottom',5),'bottom')}
    </div>
    <section class="hud-motion-styles">${title('Transition')}<div role="group" aria-label="Transition">${styles}</div></section>
    <section class="bay-card hud-motion-timings">${timings.join('')}<p ${notice?'':'hidden'}>${esc(notice)}</p></section>
    </div>
    <div class="hud-motion-actions">${act('Preview','demoMotion','play','primary')}${act('Restore defaults','restoreMotion','undo')}${button('Edit HUD',`data-go="hud_shortcuts" aria-label="Edit HUD shortcuts" ${tooltipAttr('Choose and arrange the controls shown on the HUD.')}`,'grid')}${act('Done','back','check')}</div></div>`
})
function refreshHudMotion(){
  content.querySelectorAll('[data-act^="hudMotionStyle:"]').forEach((button,index)=>setExampleChoice(button,index===values.hudStyle))
  const timings=content.querySelector('.hud-motion-timings')
  for(const input of timings.querySelectorAll('input')){
    input.value=values[input.id]
    input.disabled=hudTimingDisabled(input.id)
    input.parentElement.style.setProperty('--fraction',(input.value-input.min)/(input.max-input.min))
    input.closest('.level').querySelector('output').textContent=input.value+input.dataset.unit
  }
  const notice=timings.querySelector('p')
  notice.textContent=hudTimingNotice()
  notice.hidden=!notice.textContent
}
commands.hudMotionStyle=index=>{
  values.hudStyle=Number(index)
  refreshHudMotion()
}
commands.demoMotion=()=>{
  const sample=content.querySelector('.hud-motion-sample'),items=[...sample.querySelectorAll('.hud-sample-row > span')]
  sample.scrollIntoView({block:'nearest'})
  for(const item of items)for(const animation of item.getAnimations())animation.cancel()
  const {hudStyle,exitMs,returnMs,staggerMs}=values
  const wait=280
  if(hudStyle===4){
    for(const item of items)item.animate([{opacity:0},{opacity:0}],wait)
    return
  }
  const spread=staggeredHud(hudStyle)?staggerMs:0
  const duration=exitMs+returnMs+2*spread+wait
  const bounds=sample.getBoundingClientRect(),center=(bounds.left+bounds.right)/2
  const distances=items.map(item=>{const box=item.getBoundingClientRect();return Math.abs((box.left+box.right)/2-center)})
  const near=Math.min(...distances),far=Math.max(...distances)
  const exitEase=token('quart'),returnEase=token('expo')
  const clearance=parseFloat(token('library-gap'))+parseFloat(token('book-lift'))
  items.forEach((item,i)=>{
    const distance=far===near ? .5 : (distances[i]-near)/(far-near)
    const delay=spread*(hudStyle===2?1-distance:distance)
    // The game reverses the stagger on return, so the last icon out comes back first.
    const returnAt=exitMs+2*spread+wait-delay
    const direction=item.parentElement.dataset.side==='bottom'?1:-1
    const travel=item.offsetHeight+clearance
    const transform=hudStyle===3?'none':`translateY(${direction*travel}px)`
    const resting={opacity:1,transform:'none'},leaving={opacity:0,transform}
    item.animate([
      {...resting,offset:0}, {...resting,offset:delay/duration,easing:exitEase},
      {...leaving,offset:(delay+exitMs)/duration},
      {...leaving,offset:returnAt/duration,easing:returnEase}, {...resting,offset:(returnAt+returnMs)/duration},
      {...resting,offset:1},
    ],{duration})
  })
}
commands.restoreMotion=()=>{
  const {style,exit_ms,return_ms,stagger_ms}=gameData.animation
  Object.assign(values,{exitMs:exit_ms,returnMs:return_ms,staggerMs:stagger_ms,hudStyle:['slide','center','edges','fade','instant'].indexOf(style)})
  refreshHudMotion()
}
group('Connections','wifi')
const nativeExamples={wifi:'online',bluetooth:'devices',tray:'apps',power:'battery',sound:'devices',accounts:'users'}
let connectionPrompt=null,computerPrompt=null
const connectionTitles={wifi:'Wi-Fi',bluetooth:'Bluetooth'}
const sampleNetworks={
  wifi:[{name:'Nooken',saved:true,connected:true,secure:true,signal:91},{name:'Harbor landing',secure:true,signal:82},{name:'Lighthouse',signal:58},{name:'Studio guest',saved:true,secure:true}],
  bluetooth:[{name:'Cove headphones',paired:true,connected:true,id:'41:10:20:30:40:01'},{name:'Kitt’s keyboard',paired:true,id:'41:10:20:30:40:02'},{name:'Pebble speaker',id:'41:10:20:30:40:03'},{name:'Bay controller',id:'41:10:20:30:40:04'}],
}
const nativeCard=(classes,...items)=>`<section class="bay-card native-card ${classes}">${items.join('')}</section>`
const nativeBody=(subtitle,tabs,...parts)=>`<div class="native-settings">${hint(subtitle)}${tabs}${parts.join('')}</div>`
const nativeTabsMarkup=(label,...buttons)=>`<div class="native-tabs" role="group" aria-label="${label}">${buttons.join('')}</div>`
const nativeSymbol=(symbol,style='')=>`<span class="native-symbol ${style}" aria-hidden="true">${glyph(symbol)}</span>`
const nativeLabel=(label,detail='',symbol='',tail='',style='')=>`<div class="native-label ${style}">${symbol}<div><strong>${esc(label)}</strong>${hint(detail)}</div>${tail}</div>`
const nativeEmpty=(symbol,title,detail,tail='')=>`<div class="native-message">${nativeSymbol(symbol,'feature')}<h2>${esc(title)}</h2>${hint(detail)}${tail}</div>`
const nativeActions=(...items)=>`<div class="native-actions">${items.join('')}</div>`
function cancelNativeSettings(){
  if(!connectionPrompt&&!computerPrompt)return false
  const origin=connectionPrompt?.origin||computerPrompt?.origin
  connectionPrompt=computerPrompt=null
  render(false,origin?`[data-act="${origin}"]`:'')
  return true
}
commands.cancelNativeSettings=cancelNativeSettings
commands.nativeExample=(part,example)=>{
  if(!Object.hasOwn(nativeExamples,part))return
  nativeExamples[part]=example
  connectionPrompt=computerPrompt=null
  if(part==='bluetooth'&&example==='pairing'){
    nativeExamples.bluetooth='devices'
    values.bluetooth=true
    connectionPrompt={mode:'code',index:2,origin:'confirmConnection:bluetooth:pair:2'}
    go('bluetooth')
    return
  }
  if(part==='bluetooth'){values.bluetooth=true;go('bluetooth');return}
  if(part==='wifi'){values.wifi=true;go('connections');if(example==='signin')toast('This Wi-Fi needs you to sign in.','wifi');return}
  if(part==='power'&&example==='ac')Object.assign(values,{power:0,brightness:100})
  if(part==='sound'&&example==='single')Object.assign(values,{output:0,input:0,systemVolume:50,micVolume:100})
  values.systemTab={tray:0,sound:1,power:2,accounts:4}[part]
  go('system_panel')
}
const connectedItem=(item,kind,index)=>{
  const wifi=kind==='wifi',known=wifi?item.saved:item.paired
  const action=item.connected?'Disconnect':wifi||item.paired?'Connect':'Pair'
  // A connected network can be waiting on its sign-in page (hotel, café or office Wi-Fi).
  const signin=wifi&&item.connected&&nativeExamples.wifi==='signin'
  const info=wifi?[signin?'Sign-in needed':'',item.saved?'Saved':'',item.secure?'WPA2':'Open',item.signal?`${item.signal}% signal`:''].filter(Boolean).join(' · '):item.id
  const open=signin?act('Sign in','openWifiSignIn','launch','primary'):''
  const connect=wifi&&!item.signal&&!item.connected?'':act(action,`confirmConnection:${kind}:${action.toLowerCase()}:${index}`,'',item.connected?'':'primary')
  const forget=known?editorAction(`confirmConnection:${kind}:forget:${index}`,'Forget '+item.name,'trash'):''
  return nativeLabel(item.name,info,glyph(item.connected?'check':kind),nativeActions(open,connect,forget),item.connected?'native-row current':'native-row')
}
function connectionsPage(kind){
  const title=connectionTitles[kind],wifi=kind==='wifi',powered=values[kind]
  const items=!wifi&&nativeExamples.bluetooth==='empty'?[]:sampleNetworks[kind]
  const sections=['Connected',wifi?'Available networks':'Paired',wifi?'Saved · out of range':'Nearby']
  const tabs=nativeTabsMarkup('Connections',...Object.entries(connectionTitles).map(([key,label])=>button(label,
    `data-act="connectionTab:${key}" aria-pressed="${kind===key}"`,key,kind===key?'primary':'')))
  const page=(...body)=>nativeBody('Wi-Fi and Bluetooth on this computer',tabs,nativeCard('native-radio',...body))
  if(!powered)return page(nativeEmpty(kind,title+' is off',wifi?'Turn on Wi-Fi to join a network.':'Turn on Bluetooth to connect accessories.',
    act('Turn on '+title,'powerConnection:'+kind,'power','primary')))
  if(connectionPrompt)return page(connectionConfirmation(kind))
  const entries=sections.map((section,group)=>{
    const sectionItems=items.map((item,index)=>{
      const slot=item.connected?0:(wifi?item.signal:item.paired)?1:2
      return group===slot?connectedItem(item,kind,index):''
    }).filter(Boolean)
    return sectionItems.length?`<section><h3>${esc(section)}</h3>${rows(...sectionItems)}</section>`:''
  }).join('')
  return page(nativeLabel(title+' is on',wifi?'Networks in range and saved connections':'Paired and nearby devices',nativeSymbol(kind),
    nativeActions(act('Turn off',`confirmConnection:${kind}:power`,'power'),act('Scan',`scanConnection:${kind}`,'reload','tint'))),
    items.length?`<div class="native-list">${entries}</div>`:
      nativeEmpty(kind,wifi?'No networks found':'No devices found',wifi?'Try scanning again closer to your router.':'Put your accessory in pairing mode, then scan.'))
}
register('connections','Connections','wifi',()=>connectionsPage('wifi'))
register('bluetooth','Connections','bluetooth',()=>connectionsPage('bluetooth'))
commands.connectionTab=kind=>{
  connectionPrompt=null
  go(kind==='wifi'?'connections':'bluetooth',true)
  content.querySelector(`[data-act="connectionTab:${kind}"]`).focus({preventScroll:true})
}
commands.powerConnection=kind=>{values[kind]=true;redraw()}
commands.openWifiSignIn=()=>toast('http://neverssl.com opens in your browser. Sign in there.','launch')
commands.scanConnection=kind=>toast(`Scanned ${connectionTitles[kind]}`)
function settingsConfirmation(title,copy,action,label,danger=false,extra='',disabled=false){
  const submit=button(label,`data-act="${action}" ${disabled?'disabled':''}`,'',danger?'danger':'primary')
  openDialog(esc(title),hint(copy)+extra+actions(actionCancel(),submit),extra?'input':'.actions .cancel','confirmation')
}
const actionCancel=()=>action('Cancel','cancel','','cancel')
function connectionConfirmation(kind){
  const {mode,index}=connectionPrompt
  // BlueZ asks the game to confirm a numeric comparison code during pairing.
  if(mode==='code'){
    const item=sampleNetworks.bluetooth[index]
    return nativeEmpty(kind,'Pair with '+item.name,'Pair only if your accessory shows the same code.',
      '<strong class="native-code" aria-label="Pairing code 0 1 2 3 4 5">012345</strong>'+nativeActions(act('Cancel','cancelNativeSettings'),
        button('Pair',`data-act="applyConnection:bluetooth:code:${index}"`,'','primary')))
  }
  const wifi=kind==='wifi',item=sampleNetworks[kind][index],label=connectionTitles[kind]
  const key=wifi&&mode==='connect'&&item.secure&&!item.saved
  const detail={power:`Turning off ${label} disconnects all active connections.`,
    disconnect:wifi?'Disconnect this computer from the network?':'Disconnect this accessory? It will stay paired.',
    forget:wifi?'Remove this saved network and its password from this computer?':'Remove the pairing? You’ll need to pair again to reconnect.',
    pair:'Put this accessory in pairing mode. If it shows a code, you’ll check it here.',
    connect:!wifi?'Connect to this paired accessory?':key?'Enter the Wi-Fi password. Your system manages saved passwords.':
      item?.saved?'Join this network using your saved settings?':'Join this network without a password?'}
  const extra=key?`<div class="row native-password"><input class="sink-text" id="preview-network-password" type="password" aria-label="Wi-Fi password" placeholder="Wi-Fi password" autocomplete="off">${editorAction('revealNetworkPassword','Show or hide password','eye')}</div>`:''
  const title=item?.name||label
  const call=mode==='power'?'Turn off':mode[0].toUpperCase()+mode.slice(1)
  return nativeEmpty(key?'lock':kind,title,detail[mode],extra+nativeActions(act('Cancel','cancelNativeSettings'),button(call,
    `data-act="applyConnection:${kind}:${mode}:${index||''}" ${key?'disabled':''}`,'',['power','disconnect','forget'].includes(mode)?'danger':'primary')))
}
commands.confirmConnection=(kind,mode,index)=>{
  connectionPrompt={mode,index,origin:`confirmConnection:${kind}:${mode}${index===undefined?'':':'+index}`}
  const item=sampleNetworks[kind][index]
  render(false,kind==='wifi'&&mode==='connect'&&item.secure&&!item.saved?'#preview-network-password':'[data-act=cancelNativeSettings]')
}
content.addEventListener('input',event=>{
  if(event.target.id==='preview-network-password')content.querySelector('[data-act^="applyConnection:"]').disabled=!event.target.value
})
content.addEventListener('keydown',event=>{
  if(event.target.id!=='preview-network-password'||event.key!=='Enter')return
  const submit=content.querySelector('[data-act^="applyConnection:"]:enabled')
  if(submit){event.preventDefault();submit.click()}
})
commands.revealNetworkPassword=()=>{
  const field=$('#preview-network-password')
  field.type=field.type==='password'?'text':'password'
  field.focus()
}
commands.applyConnection=(kind,mode,index)=>{
  const items=sampleNetworks[kind],item=items[index]
  if(kind==='bluetooth'&&mode==='pair'){
    connectionPrompt={mode:'code',index,origin:`confirmConnection:bluetooth:pair:${index}`}
    render(false,'[data-act=cancelNativeSettings]')
    return
  }
  if(mode==='power'){
    values[kind]=false
    for(const entry of items)entry.connected=false
  }else if(mode==='disconnect')item.connected=false
  else if(mode==='forget')Object.assign(item,{saved:false,paired:false,connected:false})
  else{
    if(kind==='wifi')for(const entry of items)entry.connected=false
    Object.assign(item,{connected:true,saved:kind==='wifi',paired:kind==='bluetooth'})
  }
  connectionPrompt=null
  redraw()
}
// The plugin owns its preferences. Devices embeds the same controls beside the directory.
const samplePlugin={id:'hello_settings',key:'helloPlugin',label:'Island add-on',ico:'group',
  summary:'Say hello and preview an island note.',
  access:'Show game notifications, Show a status line on the island HUD, Read the first 8 KiB of an island file when you open its preview',
  version:gameData.samplePluginRelease.version,min_game_version:gameData.samplePluginRelease.min_game_version,
  archive:'island-addon.zip',actions:()=>samplePluginActions()}
function interfacePlugin(themeId,id,key){
  const theme=interfaceThemes[themeId]
  return {id,key,themeId,label:theme.name,ico:'paint',summary:theme.description,version:theme.version,
    min_game_version:theme.min_game_version,
    access:'Change game and add-on colors, typography, and layout, Replace the game interface layout, fonts, and icons',
    archive:themeId+'.zip'}
}
const neutralUiPlugin=interfacePlugin('neutral-theme','neutral_ui_settings','neutralUiPlugin')
const interfacePlugins=[neutralUiPlugin]
const installedSamples=new Set([samplePlugin.id])
const hermesPlugin={...gameData.hermes,id:'hermes_settings',key:'hermesPlugin',label:gameData.hermes.name,
  ico:'agent',archive:'hermes.zip',summary:gameData.hermes.description,
  access:'Connect to a local HTTP service, http://127.0.0.1:37453/activity, http://127.0.0.1:37453/dashboard',
  actions:()=>addonEntry('Open Hermes dashboard','Command','play','Run','openHermesDashboard')}
const snapmakerPlugin={id:'snapmaker_settings',key:'snapmakerPlugin',label:'Snapmaker U1',ico:'group',
  image:gameData.snapmakerBadge,repo:'milewski/nooken-snapmaker-u1-plugin',
  archive:'snapmaker-u1.zip',version:'1.2.0',min_game_version:'0.2.1-beta',
  summary:'Follow your Snapmaker U1 print in the HUD and open its camera, temperatures, and spool information.',
  access:'Connect to a local HTTP service, http://127.0.0.1:37462/status, http://127.0.0.1:37462/ui/monitor, http://127.0.0.1:37462/ui/printers, http://127.0.0.1:37462/monitor/camera, http://127.0.0.1:37462/thumbnail, Change local settings at http://127.0.0.1:37462/ui/action',
  setup:{ubuntu_packages:[],publisher:{name:'Rafael Milewski',url:'https://github.com/milewski/nooken-snapmaker-u1-plugin#start-the-companion'}},
  actions:()=>addonEntry('Open printer dashboard','Command','play','Run','snapmakerDashboard')+
    addonEntry('Snapmaker U1 printer','Model','group','Build','place:addon.milewski.nooken-snapmaker-u1-plugin.snapmaker-u1-model',snapmakerPlugin.image)}

const localViewRoute=id=>({monitor:'plugin_window',printers:'plugin_window_detail',camera:'plugin_window_camera',preview:'plugin_window_preview'})[id]
const localViewArt={camera:[gameData.snapmakerCamera,'Sample camera frame'],preview:[gameData.snapmakerPreview,'Enlarge slicer preview']}
commands.snapmakerDashboard=()=>go(localViewRoute('monitor'))
commands.refreshPluginSample=()=>toast('Reading refreshed')
let localSampleSaved=true
commands.pairPluginSample=()=>{localSampleSaved=true;go(localViewRoute('monitor'));toast('Showing the sample printer')}
commands.forgetPluginSample=()=>{localSampleSaved=false;redraw()}
let localImagePaused=false
commands.togglePluginImage=()=>{localImagePaused=!localImagePaused;redraw()}
function localWindowHeader(id,title){
  const view=gameData.localWindowSample[id]
  const tools=(view.buttons||[]).map(button=>button.view?
    to(localViewRoute(button.view),button.label,button.icon,button.primary?'primary':''):
    round('data-act="refreshPluginSample"',button.label,'reload'))
  if(view.image&&view.refresh)tools.push(act(localImagePaused?'Resume':'Pause','togglePluginImage',localImagePaused?'play':'pause'))
  return `<h1 class="local-title">${esc(title)}</h1>`+(tools.length?`<div class="local-actions">${tools.join('')}</div>`:'')
}
function localFacts(facts){
  return `<dl class="local-facts">${facts.map(({label,value})=>
    `<div><dt>${esc(label)}</dt><dd>${esc(value??'—')}</dd></div>`).join('')}</dl>`
}
function localWindowBlock(block){
  if(block.type==='text')return hint(block.text)
  if(block.type==='form')return card('',`<label for="local-address"><strong>${esc(block.label)}</strong></label>
    <div class="local-entry"><input id="local-address" class="field" placeholder="${esc(block.placeholder)}">${act(block.submit,'pairPluginSample','','primary')}</div>`)
  if(block.type==='select'){
    if(block.remove&&!localSampleSaved)return ''
    const id=block.remove?'local-saved':'local-slicer'
    return card('',`<label for="${id}"><strong>${esc(block.label)}</strong></label>
      <div class="local-entry"><select class="field" id="${id}">${block.items.map(item=>`<option>${esc(item.label)}</option>`).join('')}</select>
      ${act(block.submit,'pairPluginSample')}${block.remove?act(block.remove.submit,'forgetPluginSample','trash'):''}</div>`)
  }
  if(block.type==='summary'){
    const [src,alt]=localViewArt[block.image]||[]
    return `<section class="bay-card local-summary">
      ${src?`<button class="chunk" data-go="${localViewRoute(block.view)}" aria-label="${esc(alt)}"><img src="${src}" alt=""></button>`:''}
      <div class="local-current"><h2>${esc(block.status)}<span>${Math.round(block.progress*100)}%</span></h2>
      <strong>${esc(block.title)}</strong><progress value="${block.progress}" max="1" aria-label="Progress"></progress></div>
      ${localFacts(block.facts)}</section>`
  }
  if(block.type==='facts')return card('',localFacts(block.items))
  if(block.type==='table')return `<section class="local-table"><h2>${esc(block.title)}</h2>
    <div class="bay-card"><table><thead><tr>${block.columns.map(c=>`<th scope="col">${esc(c.label)}</th>`).join('')}</tr></thead>
    <tbody>${block.rows.map(row=>`<tr${row.active?' class="local-active"':''}>${row.cells.map((cell,i)=>{
      const data=cell&&typeof cell==='object'?cell:{text:cell}
      const value=(data.color?`<i style="background:${esc(data.color)}"></i>`:'')+esc(data.text??'—')+
        (data.badge?`<small>${esc(data.badge)}</small>`:'')
      return i?`<td data-label="${esc(block.columns[i].label)}">${value}</td>`:`<th data-label="${esc(block.columns[i].label)}" scope="row">${value}</th>`
    }).join('')}</tr>`).join('')}</tbody></table></div></section>`
  return ''
}
function localWindow(id){
  const example=gameData.localWindowSample[id]
  if(example.image){
    const [src,alt]=localViewArt[example.image]
    return (example.refresh&&localImagePaused?hint('Paused'):'')+card('',`<img class="local-window-image" src="${src}" alt="${esc(alt)}">`)
  }
  return example.blocks.map(localWindowBlock).join('')
}
register('plugin_window',gameData.localWindowSample.monitor.title,'group',()=>localWindow('monitor'))
register('plugin_window_detail',gameData.localWindowSample.printers.title,'link',()=>localWindow('printers'))
register('plugin_window_camera',gameData.localWindowSample.camera.title,'video_camera',()=>localWindow('camera'))
register('plugin_window_preview',gameData.localWindowSample.preview.title,'group',()=>localWindow('preview'))
let removingSamplePlugin=''
let reviewingSampleSetup=''
let pluginEditorScroll=0
function dependencyPrompt(plugin){
  const {ubuntu_packages:packages,publisher}=plugin.setup
  return '<section class="settings-change">'+card('Dependencies for '+plugin.label,
    (packages.length?'<h3>Ubuntu archive packages</h3>'+hint(packages.join(', '))+
      hint('APT will review the packages and any additional dependencies in Terminal. Ubuntu may ask for administrator approval.')+
      actions(act('Open Ubuntu installer','previewDependencyInstaller','terminal','primary')):'')+
    (publisher?.name?'<h3>'+esc('Publisher setup · '+publisher.name)+'</h3>'+hint(publisher.url)+
      (publisher.command?hint('This command runs software from the publisher as your user. Review the source before running it.')+
        '<pre>'+esc(publisher.command)+'</pre>':'')+actions(to('browser','Open setup instructions','browser'),
        publisher.command?act('Copy setup command','copyDependencyCommand','copy'):''):'')+
    actions(act('Back','closeSampleSetup','left','cancel')))+'</section>'
}
commands.reviewSampleSetup=()=>{
  reviewingSampleSetup=view
  render(true,'[data-act=closeSampleSetup]')
}
commands.closeSampleSetup=()=>{
  reviewingSampleSetup=''
  render(true,'[data-act=reviewSampleSetup]')
}
commands.previewDependencyInstaller=()=>toast('The game opens Terminal to review the Ubuntu packages.')
commands.copyDependencyCommand=()=>{
  const command=pluginForPage(reviewingSampleSetup)?.setup?.publisher?.command
  if(command)navigator.clipboard.writeText(command).then(()=>toast('Setup command copied.'))
}
function removalPrompt(plugin){
  const detail='This deletes the installed package. To use it again, reinstall it from a ZIP file.'
  return '<section class="settings-change">'+settingsDecisionCard('remove-plugin','Remove '+plugin.label+'?',
    detail,'cancelSamplePluginRemoval','removeSamplePlugin','Remove plugin','trash')+'</section>'
}
values.helloPlugin=true
const plugins=[
  {id:'watch_settings',key:'watchPlugin',label:'Nooken Watch',startup:'watch',ico:'watch',device:'watch',
    summary:'Wear a watch that shows your CPU, memory, and free disk space.',reading:'CPU, memory and free space',
    access:'Read aggregate CPU, memory, and free disk space, Show a status line on the island HUD',
    options:()=>card('Watch',set('watch','Wear watch','Show your computer’s activity on your wrist and HUD.'),pick('watch_band','Strap',watchStraps))+
      watchMetricSettings()+actions(to('watch','Open Nooken Watch','eye'))},
  {id:'visor_settings',key:'visorPlugin',label:'VR Headset',startup:'visor',ico:'visor',device:'visor',
    summary:'Wear the headset to see, use, and arrange live app screens on the island.',reading:'Ready for Work Focus',
    options:()=>card('Headset',set('visor','Wear headset','Equip the headset when you enter the island.'))},
  hermesPlugin,
  {id:'tailscale_settings',key:'tailscalePlugin',label:'Tailscale',startup:'tailscale',ico:'link',art:'tailscale',device:'tailscale',
    summary:'See which devices are online, copy your Tailscale IP, and manage your connection from the island.',reading:'Connected',
    access:'Read and control the local Tailscale client, use Taildrop, and open SSH sessions',
    options:()=>card('Private network',sub('Show widget','See your Tailscale connection while you play.',widgetSwitch('tailscale','Show widget',appliedStock('profile.override_saved_preferences'))))+
      card('This device',tailnetPreferences(true))+actions(to('tailscale','Open Tailscale','eye'))},
  {id:'christmas_settings',key:'christmas',label:'Christmas in Nooken',startup:'christmas',ico:'spark',art:'christmas',
    summary:'Open Christmas in Builder for a winter village, holiday furniture and New Year fireworks. Placed pieces stay when disabled.',
    options:()=>card('Build catalog',itemGrid(['snowman','snow_globe','holiday_gifts','toy_train']),actions(act('View collection','seasonal','build','primary')))},
  {id:'office_settings',key:'officePlugin',label:gameData.office.name,startup:'office',ico:gameData.office.badge,
    summary:gameData.office.description,version:gameData.office.version},
  {id:'moon_settings',key:'moonPlugin',label:gameData.moon.name,startup:'moon',ico:'moon',art:gameData.moon.badge,
    summary:gameData.moon.description,version:gameData.moon.version},
  samplePlugin,snapmakerPlugin,...interfacePlugins
]
const pluginForPage=id=>plugins.find(p=>p.id===id)
for(const plugin of plugins)if(plugin.startup)values[plugin.key]=gameData.setupPluginDefaults[plugin.startup]??false
const pluginForDevice=id=>plugins.find(p=>p.device===id)
const pluginForRoute=id=>plugins.find(p=>p.pages?.includes(id))
const routeAvailable=id=>{
  if(previewWsl&&id==='system_panel')return false
  const plugin=pluginForRoute(id)
  return !plugin||values[plugin.key]
}
const available=id=>{
  if(id==='plugin_window')return !!values.snapmakerPlugin
  if(id==='selected_agent')return true
  const plugin=pluginForDevice(id)
  return routeAvailable(id)&&(!plugin||values[plugin.key])
}
const pluginLink=id=>{const p=pluginForDevice(id);return entry(p.id,'',p.label+' settings','settings')}
const pluginBadge=p=>p.image?`<img class="badge" src="${p.image}" alt="">`:badge(p.art||p.ico)
function pluginSearchTerms(p){
  if(p===snapmakerPlugin)return [p.label,p.summary,p.repo.replace('/','.')].join(' ')
  if(p===hermesPlugin)return [p.label,p.summary,gameData.hermes.id].join(' ')
  const manifest=p.startup?gameData.buildPluginReleases[p.startup]:
    p.themeId?interfaceThemes[p.themeId]:gameData.samplePluginRelease
  return [p.label,p.summary,manifest.id,manifest.name].filter(Boolean).join(' ')
}
const installed=()=>plugins.filter(p=>!p.archive||installedSamples.has(p.id)).map(p=>`<button class="entry bay-entry plugin-row" data-go="${p.id}" data-search="${esc(pluginSearchTerms(p))}" aria-description="${values[p.key]?'Enabled':'Disabled'}">
    ${pluginBadge(p)}<span><b>${esc(p.label)}</b><small>${esc(p.summary)}</small></span>
    <b class="sink-tag ${values[p.key]?'ready':''}">${values[p.key]?'Enabled':'Disabled'}</b>${icon('right')}</button>`).join('')
register('plugins','Plugins','group',()=>search('Find an installed plugin or paste a GitHub URL')+
  `<div class="directory-list">${installed()}</div>`+empty+
  actions(to('plugin_catalog','Browse plugins','find','primary'),act('Install from ZIP','chooseSampleZip','plus')),'plugin configuration preferences')
const catalogSamples=[
  {id:'office_settings',slug:'office',publisher:'Nooken',version:gameData.office.version,description:gameData.office.description},
  {name:'Snapmaker U1',slug:'nooken-snapmaker-u1-plugin',publisher:'milewski',version:'1.0.8',
    description:'See print progress, temperatures, and camera previews from a paired Snapmaker U1 in Nooken.'}
]
let reviewing=catalogSamples[1]
const pluginWeb=()=>to('browser','View on web','browser')
register('plugin_catalog','Browse plugins','find',()=>search('Search plugins or paste a GitHub URL or install command','catalog')+
  '<div class="directory-list">'+catalogSamples.map(item=>{
    const p=pluginForPage(item.id)
    return `<button class="entry bay-entry plugin-row" data-act="reviewPlugin:${item.slug}" data-search="${item.slug}">
      ${p?pluginBadge(p):badge('group')}<span><b>${esc(p?.label||item.name)}</b><small>${esc(item.publisher+' · '+item.description)}</small></span>${icon('right')}</button>`
  }).join('')+'</div>'+empty+actions(pluginWeb()),'install catalog publisher')
commands.reviewPlugin=slug=>{
  reviewing=catalogSamples.find(item=>item.slug===slug)
  go('plugin_install')
}
function submitPluginInput(field){
  const value=field.value.trim()
  const match=catalogSamples.find(item=>['nooken plugin install '+item.slug,'nooken://install/'+item.slug,
    'https://plugins.nooken.dev/'+(item.slug==='office'?'office/':item.publisher+'/'+item.slug)].includes(value))
  if(!match&&!/^https?:\/\//i.test(value))return false
  field.value=''
  if(match)commands.reviewPlugin(match.slug)
  else{
    const url=value.toLowerCase().split(/[?#]/)[0].replace(/\/$/,'').replace(/\.git$/,'')
    reviewing=url==='https://github.com/'+snapmakerPlugin.repo?snapmakerPlugin:
      {error:'Try the offline example at https://github.com/'+snapmakerPlugin.repo}
    go('plugin_install')
  }
  return true
}
register('plugin_install','Review plugin','group',()=>{
  if(reviewing.error)return hint(reviewing.error)+actions(act('Cancel','back','','cancel'))
  const p=pluginForPage(reviewing.id)
  if(p===snapmakerPlugin){
    const current=installedSamples.has(p.id)
    const detail=['GitHub · '+p.repo+' · v'+p.version,p.summary,
      current?'This version is already installed.':'Only install plugins from publishers you trust. This plugin will start disabled.',
      'Access · '+p.access]
    return card(current?p.label:'Install '+p.label+'?',`<p>${detail.map(esc).join('<br>')}</p>`,
      decisions(act('Cancel','back','','cancel'),pluginWeb(),act(current?'Open settings':'Install','confirmPlugin',current?'right':'download','primary')))
  }
  if(!p)return card('',`<h3>${esc(reviewing.name)}</h3>`,hint(reviewing.publisher+' · v'+reviewing.version),
    hint(reviewing.description),hint('The publisher hasn’t provided an installable ZIP.'),
    decisions(act('Cancel','back','','cancel'),pluginWeb()))
  const enabled=values[p.key]
  const detail=[reviewing.publisher+' · v'+reviewing.version,reviewing.description,
    'Included in this game · v'+gameData.buildPluginReleases[p.startup].version,p.access?'Access · '+p.access:''].filter(Boolean)
  return card('',`<h3>${esc(enabled?p.label:'Enable '+p.label+'?')}</h3><p>${detail.map(esc).join('<br>')}</p>`,
    decisions(act('Cancel','back','','cancel'),pluginWeb(),act(enabled?'Open settings':'Enable','confirmPlugin','right','primary')))
},'install plugin review permissions')
commands.confirmPlugin=()=>{
  const p=pluginForPage(reviewing.id)
  if(p===snapmakerPlugin){
    if(!installedSamples.has(p.id))values[p.key]=false
    installedSamples.add(p.id)
  }else values[p.key]=true
  go(p.id,true)
}
group('Plugin settings','group')
for(const p of plugins){
  const release=p.startup?gameData.buildPluginReleases[p.startup]:p
  register(p.id,p.label+' settings',p.ico,()=>p.archive&&!installedSamples.has(p.id)?
    hint('Open Plugins to install this package.')+actions(to('plugins','Plugins','group')):
    removingSamplePlugin===p.id?removalPrompt(p):reviewingSampleSetup===p.id?dependencyPrompt(p):
    card('',`<div class="plugin-title">${pluginBadge(p)}${set(p.key,p.themeId?'Enable '+p.label:'Enable plugin',p.summary)}</div>`,
      hint((p.archive?'Installed':'Built in')+' · '+release.version)+
      '<p class="plugin-minimum-version">Requires Nooken '+esc(release.min_game_version)+' or later</p>'+hint(p.access?'Access · '+p.access:''),
      (p.setup?actions(act('Review dependency setup','reviewSampleSetup','check')):''))+
    (values[p.key]&&p.actions?card('Actions',p.actions()):'')+
    (p.themeId?hint(activeInterfaceId()===p.themeId?'This interface is in use.':values[p.key]?
      'Another enabled interface takes precedence.':'Enable this plugin to use its interface.'):
      values[p.key]?(p.options?.()||''):hint('Enable this plugin to use its controls. Your preferences will be kept.'))+
    (p.archive?actions(act('Remove plugin','askSamplePluginRemoval','trash','danger')):''),
    'plugin configuration '+p.summary)
}
commands.chooseSampleZip=()=>openDialog('Choose a Nooken plugin package',
  card('',sub(samplePlugin.archive,'Sample package',act('Install','installSamplePlugin','plus','primary')),
    sub(hermesPlugin.archive,'Agent plugin',
      button('Install','data-act="installSamplePlugin:hermes_settings" aria-label="Install Hermes Agent"','plus','primary')),
    ...interfacePlugins.map(plugin=>sub(plugin.archive,'Interface theme',
      button('Install',`data-act="installSamplePlugin:${plugin.id}" aria-label="Install ${esc(plugin.label)}"`,'plus','primary')))),
  '[data-act=installSamplePlugin]')
commands.installSamplePlugin=(id=samplePlugin.id)=>{
  const plugin=pluginForPage(id)
  modal.close()
  installedSamples.add(id)
  values[plugin.key]=false
  redraw()
  toast('Plugin package installed.')
}
commands.askSamplePluginRemoval=()=>{
  pluginEditorScroll=content.scrollTop
  removingSamplePlugin=view
  render(true,'[data-act=cancelSamplePluginRemoval]')
}
commands.cancelSamplePluginRemoval=()=>{
  removingSamplePlugin=''
  render(true,'[data-act=askSamplePluginRemoval]')
  content.scrollTop=pluginEditorScroll
}
commands.removeSamplePlugin=()=>{
  installedSamples.delete(view)
  values[pluginForPage(view).key]=false
  removingSamplePlugin=''
  back()
  toast('Plugin removed.')
}
commands.previewInterface=id=>{
  const selected=interfacePlugins.find(plugin=>plugin.themeId===id)
  if(!selected)return
  const enable=activeInterfaceId()!==id
  installedSamples.add(selected.id)
  for(const plugin of interfacePlugins)values[plugin.key]=enable&&plugin===selected
  render(false,`[data-act="previewInterface:${id}"]`)
}
commands.seasonal=()=>{values.buildSection=sections.indexOf('Christmas');go('build')}
group('Connections','wifi')
const permissionTag=(text,on)=>`<span class="sink-tag${on?' ready':''}">${esc(text)}</span>`
const permissionRow=(label,on,value,action,description,sharedWith='')=>`<section class="agent-permission"><div class="row"><h3>${esc(label)}</h3>${permissionTag(on?value:'Off',on)}${action}</div>${hint(sharedWith)}${hint(description)}</section>`
commands.openSampleIslandAgent=()=>{
  if(chosenIslandAgent)toast('The live game opens the selected provider with Nooken tools.')
  else{
    go('launcher')
    setupLauncher('','Agents')
  }
}
register('agent_access','Agent access','agent',()=>`<div class="agent-access">
  <div class="window-settings-scroll">
  <section class="agent-tools-status">${badge('agent')}<div>
    <h3>Game tools are off</h3>
    ${hint('Set game.session.agent_tools_enabled in game.toml to let connected agents help.')}
  </div></section>
  <section class="agent-permissions" aria-label="Session permissions">
    ${chosenIslandAgent?permissionRow(gameData.tourProviders[chosenIslandAgent][0],true,'Connected',
      act('Open '+gameData.tourProviders[chosenIslandAgent][0],'openSampleIslandAgent','terminal'),
      'Open a conversation with access to Nooken’s tools.'):''}
    ${permissionRow('Panel controls',values.panelAccess,'Allowed',act(values.panelAccess?'Turn off panel controls':'Allow for this session','toggleAgentPermission:panelAccess','check'),
      'Agents can read desk and button labels, change settings and open apps using game controls. Private screens, messages and typing in apps stay private.')}
    ${permissionRow('Engine logs',values.engineLogs,'Shared',act(values.engineLogs?'Stop sharing':'Share for this session','toggleAgentPermission:engineLogs','terminal'),
      'Agents can already see game events and metrics. Sharing engine logs includes terminal output, which can contain local paths and error details.')}
  </section>
  </div>
  <footer class="agent-access-footer">${hint('Changes apply to this play session.')}${act('Done','back')}</footer>
</div>`)
commands.toggleAgentPermission=key=>{
  const active=values[key]=!values[key],panel=key==='panelAccess'
  const action=content.querySelector(`[data-act="toggleAgentPermission:${key}"]`)
  const tag=action.closest('.agent-permission').querySelector('.sink-tag')
  tag.textContent=active?(panel?'Allowed':'Shared'):'Off'
  tag.classList.toggle('ready',active)
  const text=panel?(active?'Turn off panel controls':'Allow for this session'):(active?'Stop sharing':'Share for this session')
  action.innerHTML=glyph(panel?'check':'terminal')+text
}
const backupSamples=[
  ['2026-12-21 09:40 UTC','2.4 KiB','Settings 2026-12-21 17-40-00 04e67b53.baysettings'],
  ['2026-12-20 18:10 UTC','2.2 KiB','Settings 2026-12-21 02-10-00 3d2089fa.baysettings'],
]
let settingsBackups=[]
let nextSettingsBackup=1
register('backup','Settings backups','history',()=>{
  const entries=settingsBackups.map(([date,size,file],i)=>sub(date,`${file} · ${size}`,
    button('Restore',`data-act="restoreBackup:${i}" aria-label="Restore ${esc(file)}"`,'history')))
  return hint('Copy your game preferences and Stock settings between devices.')+
    actions(act('Back up now','createBackup','download','primary'),act('Open folder','openBackupFolder','folder'),
      act('Import','importBackup','upload'))+
    card('Backup history',...(entries.length?entries:[hint('No backups in this folder yet.')]))+
    note('Keep your backups private.')
})
commands.backupExample=mode=>{settingsBackups=mode==='sample'?[...backupSamples]:[];go('backup')}
function addSettingsBackup(label){
  const date=new Date().toISOString().slice(0,16).replace('T',' ')
  const id=String(nextSettingsBackup++).padStart(8,'0')
  settingsBackups.unshift([date+' UTC','2.4 KiB',`${label} ${date.replace(':','-')}-00 ${id}.baysettings`])
}
commands.createBackup=()=>{
  addSettingsBackup('Settings')
  redraw()
  $('[data-act=createBackup]').focus({preventScroll:true})
  toast('Settings backup saved.')
}
commands.openBackupFolder=()=>openSampleWindow('drawer','Settings Backups')
commands.importBackup=()=>openDialog('Import settings backup',
  card('',sub('Island settings.baysettings','2.4 KiB',act('Open','chooseSettingsBackup','folder')))+
  actions(action('Cancel','cancel','','cancel')),'.actions .cancel')
commands.chooseSettingsBackup=()=>{
  modal.close()
  confirmSettingsRestore('Island settings.baysettings')
}
commands.restoreBackup=index=>confirmSettingsRestore(settingsBackups[Number(index)][2])
function confirmSettingsRestore(file){
  const copy='This replaces your preferences and Stock settings. Nooken keeps a copy of your current settings and reloads the island. Save any work in your open apps first.'
  openDialog('Restore settings?',hint(copy)+hint(file)+actions(action('Stay here','cancel','','cancel'),
    act('Restore and reload','continueSettingsRestore','','danger')),'.actions .cancel','confirmation')
}
commands.continueSettingsRestore=()=>{
  modal.close()
  addSettingsBackup('Settings before restore')
  go('hud',true)
}
const systemTabs=[['Tray','grid'],['Sound','volume'],['Power','power'],['Date & time','clock'],['Accounts','person']]
const sessionActions={lock:['Lock','lock'],suspend:['Sleep','moon','Lock this computer and put it to sleep?'],restart:['Restart','reload','Restart this computer? Open apps will close.'],
  shutdown:['Shut down','power','Shut down this computer? Open apps will close.']}
const systemOutput={output:['Sound output','volume','systemVolume','muted',['Speakers','Cove headphones','HDMI']],
  input:['Microphone','mic','micVolume','muteMic',['Built-in microphone','Headset']]}
let sampleClock='10:30:00',sampleDate='2026-12-20',sampleTrayPaused=false
const sampleZones=['Africa/Abidjan','Africa/Accra','Africa/Addis_Ababa','Africa/Algiers','Africa/Asmara','Africa/Bamako',
  'Africa/Bangui','Africa/Banjul','Africa/Bissau','Africa/Blantyre','Africa/Johannesburg','America/Los_Angeles','America/New_York',
  'Asia/Shanghai','Asia/Tokyo','Europe/London','Pacific/Auckland']
let sampleZone='Asia/Shanghai'
const sampleAccounts=[{login:'kitt',name:'Kitt',current:true},{login:'nooken',name:'Nooken'}]
const accountInputs=(name,login='')=>`<label class="sink-field"><span>Full name</span><input class="sink-text" id="preview-account-name" value="${esc(name)}"></label>`+
  (login?`<label class="sink-field"><span>User name</span><input class="sink-text" id="preview-account-login" value="${esc(login)}"></label>`:'')
const profileNotes=['Reduce energy use to extend battery life.','Balance performance and energy use.','Prioritise speed and use more power.']
const lockProviders=['System default','Nooken','Omarchy','Swaylock','Custom locker']
values.lockProvider=0
function lockScreenChoice(){
  return nativeCard('native-lock-choice',
    nativeLabel('Lock screen','',glyph('lock'),pickField('lockProvider','Lock screen',lockProviders)),
    hint('Used by the game and by Linux shortcuts and lid actions connected to Nooken.'))
}
commands.previewNookenLock=()=>openDialog('Nooken lock screen',
  `<div class="native-lock-preview">
    <img class="native-lock-coast" src="${gameData.launchIllustration}" alt="">
    <div class="native-lock-prompt">
      <img src="${gameData.nookenWordmark}" alt="Nooken">
      <span class="native-lock-field" role="img" aria-label="Password field"></span>
    </div>
  </div>` + actions(act('Back','closeNookenLockPreview')), '[data-act=closeNookenLockPreview]')
commands.closeNookenLockPreview=()=>modal.close()
const systemDevices=key=>nativeExamples.sound==='single'?['Built-in Audio Analog Stereo']:systemOutput[key][4]
const systemUsers=()=>nativeExamples.accounts==='local'?[{login:'local-user',name:'Local account',current:true}]:sampleAccounts
function systemSession(){
  const unavailable=nativeExamples.power==='ac'
  return nativeTabsMarkup('Session actions',...Object.entries(sessionActions).map(([key,[label,symbol]])=>
    button(label,`data-act="previewSession:${key}" ${unavailable?'disabled':''}`,symbol,key==='shutdown'?'warning':'')))
}
function systemRefresh(label='',style=''){
  return `<div class="native-footer ${style}"><p data-tooltip="${esc(label)}">${esc(label)}</p>${act('Refresh','refreshComputer','reload','tint')}</div>`
}
const systemBack=(text,description)=>`<div class="native-picker-heading">${round('data-act="cancelNativeSettings" data-tooltip="'+description+'"',description,'back')}<h2>${esc(text)}</h2></div>`
const soundHint='Changes apply to all apps on this computer.'
const accountHint='Complete changes in Terminal, then reopen Accounts to see the result.'
const systemPages=[
  ()=>`<div class="native-tray-quick">${act(values.muted?'Muted':'Volume  '+values.systemVolume+'%','systemTab:1','volume','tint')}
    ${act(nativeExamples.power==='ac'?'AC power':'Battery  82%','systemTab:2','power','tray-power')}
    ${button(sampleClock.slice(0,5),'data-act="systemTab:3" data-tooltip="Date &amp; time"','clock','tray-clock')}</div>`+
    nativeCard('native-stack',nativeLabel('System tray','','',act('Refresh','refreshComputer','reload','tint')),
      nativeExamples.tray==='empty'?nativeEmpty('grid','No tray apps','Apps that publish a tray icon will appear here.'):
        nativeLabel('Harbor Sync',sampleTrayPaused?'Paused':'Active',nativeSymbol('grid'),nativeActions(
          act('Open','openTraySample','launch'),editorAction('menuTraySample','Harbor Sync menu','more')),'native-row current'))+systemSession(),
  ()=>Object.entries(systemOutput).map(([key,[title,symbol,volume,muted]])=>nativeCard('native-centered',
    nativeLabel(title,systemDevices(key)[values[key]||0]||systemDevices(key)[0],nativeSymbol(symbol,key==='input'?'blue':''),
      act('Choose '+key,'chooseComputerAudio:'+key,'down','tint')),
    `<div class="native-audio-range">${range(volume,title+' level')}${act(values[muted]?'Unmute':'Mute','muteComputer:'+muted)}</div>`)).join('')+
    systemRefresh(soundHint),
  ()=>`<div class="native-power-row">${nativeCard('native-centered',nativeLabel(nativeExamples.power==='ac'?'Power source':'Battery',
    nativeExamples.power==='ac'?'AC power':'Plugged in',glyph(nativeExamples.power==='ac'?'power':'battery'),nativeExamples.power==='ac'?'':'<strong>82%</strong>'),
    nativeExamples.power==='ac'?'':progress(82))}${nativeCard('native-centered',nativeLabel('Screen brightness','',glyph('sun')),range('brightness','Screen brightness'))}</div>`+
    nativeCard('native-centered',nativeLabel('Power profile','',glyph('settings'),hint(profileNotes[values.power])),
      nativeTabsMarkup('Power profile',...['Power saver','Balanced','Performance'].map((label,index)=>button(label,
        `data-set="power:${index}" aria-pressed="${values.power===index}"`,values.power===index?'check':'',values.power===index?'primary':''))))+lockScreenChoice()+systemSession()+
    systemRefresh('You’ll confirm before this computer sleeps, restarts or shuts down.'),
  ()=>nativeCard('native-centered',nativeLabel(sampleClock,new Date(sampleDate+'T12:00:00').toLocaleDateString('en-GB',{weekday:'long',year:'numeric',month:'long',day:'numeric'}),
      nativeSymbol('history','feature'),button('Set manually',`data-act="setComputerClock" ${values.autoTime?'disabled data-tooltip="Turn off automatic time to set the clock manually."':''}`,'edit','tint'),'native-clock'))+
    nativeCard('native-centered',nativeLabel('Time zone',sampleZone.replaceAll('_',' '),glyph('location'),act('Change zone','chooseComputerZone','find','tint')))+
    nativeCard('native-centered',nativeLabel('Automatic time',values.autoTime?'On · Synchronized with network time.':'Off · The clock is set manually.',glyph('browser'),
      act(values.autoTime?'Turn off':'Turn on','toggleComputerTime','',values.autoTime?'':'primary')))+
    systemRefresh(values.autoTime?'Turn off automatic time to set the clock manually.':soundHint),
  ()=>nativeCard('native-stack',nativeLabel('On this computer','',glyph('laptop'),act('Add user','editComputerUser:new','plus','primary')),
    `<div class="native-list">${systemUsers().map((user,index)=>nativeLabel(user.name,(user.current?'You · ':'')+user.login+' · '+(user.current?'Administrator':'Standard'),
      `<span class="native-avatar" aria-hidden="true">${esc(user.name[0])}</span>`,nativeActions(act('Edit name','editComputerUser:'+index,'edit'),
      act(user.current?'Change password':'Set password','passwordComputerUser:'+index,'lock',user.current?'primary':'')),user.current?'native-row native-account current':'native-row native-account')).join('')}</div>`)+
    systemRefresh(accountHint,'native-account'),
]
register('system_panel','Computer settings','sliders',()=>nativeBody('Controls for this computer',
  nativeTabsMarkup('Computer settings',...systemTabs.map(([name,symbol],i)=>button(name,`data-act="systemTab:${i}" aria-pressed="${i===values.systemTab}"`,symbol,i===values.systemTab?'primary':''))),
  computerPrompt?systemPrompt():systemPages[values.systemTab]()))
Object.assign(values,{systemTab:0,readIsland:true})
commands.systemTab=index=>{computerPrompt=null;values.systemTab=Number(index);redraw()}
commands.toggleComputerTime=()=>{values.autoTime=!values.autoTime;redraw()}
commands.refreshComputer=()=>toast('Computer settings refreshed')
commands.openTraySample=()=>toast('Harbor Sync')
commands.menuTraySample=()=>{
  const anchor=content.querySelector('[data-act=menuTraySample]')
  openOptions(anchor,'Harbor Sync',[sampleTrayPaused?'Resume sync':'Pause sync'],-1,()=>{
    sampleTrayPaused=!sampleTrayPaused;redraw()
  })
}
commands.muteComputer=key=>{values[key]=!values[key];redraw()}
function systemPrompt(){
  const {kind,key}=computerPrompt
  if(kind==='audio'){
    const choices=systemDevices(key),active=values[key]||0
    return nativeCard('native-stack',systemBack('Choose '+key,'Back to sound'),
      `<div class="native-list native-picker">${choices.map((label,i)=>act(label,`selectComputerAudio:${key}:${i}`,i===active?'check':systemOutput[key][1],i===active?'tint':'')).join('')}</div>`)+
      '<div class="native-footer">'+hint('Choose the default device for this computer.')+'</div>'
  }
  if(kind==='zone')return nativeCard('native-stack',
    `<div class="native-picker-heading">${systemBack('Choose a time zone','Back to clock')}
      <input class="sink-text" id="preview-zone-query" type="search" aria-label="Search by region or city" placeholder="Search by region or city"></div>`,
    `<div class="native-list native-picker">${sampleZones.map((zone,i)=>button(zone.replaceAll('_',' '),`data-act="chooseZone:${i}" data-zone="${zone}"`,zone===sampleZone?'check':'location',zone===sampleZone?'tint':'')).join('')}</div>`)
  const cancel=act('Cancel','cancelNativeSettings')
  if(kind==='account'){
    const user=systemUsers()[key],mine=user?.current
    const title=key==='new'?'Add a standard user':computerPrompt.edit?'Edit display name for '+user.login:mine?'Change your password?':'Set a password for '+user.login+'?'
    const detail=key==='new'?'Create the account in Terminal. Password sign-in stays disabled until you reopen Accounts, choose Set password for the new user and finish in Terminal.':
      computerPrompt.edit?'Confirm as an administrator in Terminal. The username stays the same.':
        mine?`In Terminal, enter your current password for ${user.login}, then your new password twice.`:
          'This replaces any existing password. Confirm as an administrator in Terminal, then enter the new password twice.'
    return nativeCard('native-stack',nativeEmpty(computerPrompt.edit?'edit':key==='new'?'plus':'lock',title,detail,
      (computerPrompt.edit||key==='new'?accountInputs(user?.name||'',key==='new'?'new-user':''):'')+
      nativeActions(cancel,act('Open Terminal','previewAccountTerminal','terminal','primary'))))
  }
  const [label,symbol,copy]=sessionActions[key]
  return nativeCard('native-stack',nativeEmpty(symbol,copy,key==='suspend'?'':'Save your work first. Unsaved changes in other apps may be lost.',
    nativeActions(cancel,act(label,`finishComputerSession:${key}`,symbol,key==='suspend'?'primary':'danger'))))
}
function openSystemPrompt(kind,key,origin,focus,extra={}){
  computerPrompt={kind,key,origin,...extra}
  render(false,focus)
}
commands.chooseComputerAudio=key=>openSystemPrompt('audio',key,'chooseComputerAudio:'+key,'[data-act=cancelNativeSettings]')
commands.selectComputerAudio=(key,index)=>{values[key]=Number(index);cancelNativeSettings()}
commands.previewSession=key=>{
  if(key==='lock'){commands.finishComputerSession(key);return}
  openSystemPrompt('session',key,'previewSession:'+key,'[data-act=cancelNativeSettings]')
}
commands.finishComputerSession=key=>{
  computerPrompt=null
  if(key==='lock'&&values.lockProvider===1){commands.previewNookenLock();return}
  go('hud')
  toast(sessionActions[key][0]+' · Preview only')
}
commands.chooseComputerZone=()=>openSystemPrompt('zone','','chooseComputerZone','#preview-zone-query')
content.addEventListener('input',event=>{
  if(event.target.id!=='preview-zone-query')return
  const query=event.target.value.trim().toLowerCase()
  for(const zone of content.querySelectorAll('[data-zone]'))zone.hidden=!zone.textContent.trim().toLowerCase().includes(query)
})
commands.chooseZone=index=>{sampleZone=sampleZones[index];cancelNativeSettings()}
commands.setComputerClock=()=>settingsConfirmation('Set date and time','Local time', 'applyComputerClock','Set time',false,
  `<label class="sink-field"><span>Date · YYYY-MM-DD</span><input class="sink-text" id="preview-clock-date" type="date" value="${esc(sampleDate)}"></label>
    <label class="sink-field"><span>Time · HH:MM:SS</span><input class="sink-text" id="preview-clock-time" type="time" step="1" value="${esc(sampleClock)}"></label>`)
commands.applyComputerClock=()=>{
  const date=$('#preview-clock-date').value,time=$('#preview-clock-time').value
  if(!date||!time)return
  sampleDate=date;sampleClock=time.length===5?time+':00':time
  modal.close();redraw()
}
commands.editComputerUser=id=>openSystemPrompt('account',id,'editComputerUser:'+id,id==='new'?'#preview-account-login':'#preview-account-name',{edit:id!=='new'})
commands.passwordComputerUser=id=>openSystemPrompt('account',id,'passwordComputerUser:'+id,'[data-act=cancelNativeSettings]')
commands.previewAccountTerminal=()=>{computerPrompt=null;go('terminal')}
register('confirm_quit','Quit game…','power',()=>'', 'confirmation')
