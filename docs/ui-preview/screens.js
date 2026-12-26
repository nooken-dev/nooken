Object.assign(values,{buildSection:0,dayPhoto:0,appFilter:0,playhead:33,monitor:0,mediaPlaying:false,volumeMedia:70,zoom:100,selectedDesk:0,spot:0,screenMode:0,systemLocation:0,previewMode:0})
const gameplayStock=path=>stockByPath.get(path).initial
const gameplayColor=role=>{
  const mode=body.classList.contains('dark')?'dark':'light'
  const rows=[stockByPath.get(`ui.palette.${mode}.${role}`),stockByPath.get('ui.palette.shared.'+role)].filter(Boolean)
  const local=rows.find(row=>stockApplied.has(row.i))
  if(local)return resolveStockColor(local,stockApplied.get(local.i))
  const colors=activeInterface()?.colors
  return colors?.[mode]?.[role]??colors?.shared?.[role]??(rows.length?resolveStockColor(rows[0],rows[0].initial):'')
}
const gameAction=(label,command,symbol='',preset='',tip='',extra='')=>button(label,`data-act="${command}" ${tip?tooltipAttr(tip):''} ${extra}`,symbol,preset)
const gameIcon=(label,command,symbol,extra='')=>round(`data-act="${command}" ${tooltipAttr(label)} ${extra}`,label,symbol)
group('Island','island')
register('hud','Island HUD','game',null,'start game home widgets')
commands.soundPanel=()=>{values.systemTab=1;go('system_panel')}
let portraitTurn=0,portraitZoom=false
function resetCharacterPreview(){
  values.previewCharacter=robotActive()?values.playerCharacter||0:0
  portraitTurn=0
  portraitZoom=false
}
// Bar HUD (interface recipe `layout.hud.style = "bars"`): Tab opens the Menu window.
register('menu','Menu','menu',()=>barsActive()?barsMenuContent():
  hint('The Menu window comes with the bar HUD. Turn on Clearline to use it.')+actions(to('plugins','Plugins','group','primary'),to('islands','Travel','location')),
  'places characters projects apps pockets build devices tab')
register('bars_layout','Edit layout','sliders',()=>card('Start from',miniChoices('bars_preset',['Default','Dock on top','Dock on the left','Minimal','Desk'])
  +actions(button('Save as preset…','data-act="barsSavePreset"','plus'),button('Reset','data-act="barsReset"','undo'))
  +hint('Drag a bar anywhere. Drag the corner dot on the dock, Pockets, Focus or widgets to change their shape: the dock and Pockets run their tiles in rows or columns, Focus turns into its icon, widgets get wider. Every bar hugs its content. Bars snap to the screen edges, centre lines and each other, with a guide line; hold Shift to place freely. A bar dropped on another pushes it aside, and this panel moves away from the bar you pick. The panel always stays fully on screen; where it would not fit clear of the bars, this help shrinks to one line.'))
  +card('Keyboard',rows(
    sub('Tab, Shift+Tab','Pick the next or previous bar'),
    sub('Arrows','Move the picked bar 8 px; with Shift, 32 px'),
    sub('Alt+Arrows','Reshape the picked bar'),
    sub('Enter or Done','Keep the layout'),
    sub('Esc or Cancel','Put every bar back as it was')))
  +card('Bars',rows(
    sub('Context bar','Menu, place and character, plus project once there are several · Top left'),
    sub('Status bar','Search, alerts, clock, Settings · Top right'),
    sub('Dock','Pinned apps and Apps · Centre, two rows'),
    sub('Pockets','Your numbered pockets · Left side, two columns'),
    sub('Focus','Hide the island · Bottom right'),
    sub('Widgets','Agents, printer and plugin cards · Right side')))
  +actions(to('hud','Cancel','close'),to('hud','Done','check','primary')),'dock hud layout bars presets snap drag resize free guides shift tab arrows alt esc save preset')
commands.barsSavePreset=()=>{values.bars_preset=4;redraw()}
commands.barsReset=()=>{values.bars_preset=0;redraw()}
values.bars_preset??=0
register('player_characters','Playable characters','person',()=>{
  const robot=robotActive()&&values.previewCharacter===1
  const name=robot?robotPlugin.label:'Kitt'
  const portrait=robot?gameData.harborRobot.portrait:gameData.kittPortrait
  const picker=robotActive()?pickField('previewCharacter','Character',['Kitt',robotPlugin.label]):'<strong>Kitt</strong>'
  const zoomLabel=portraitZoom?'Show full character':'Look closer'
  return hint('Choose a character to play on this island.')+
    '<div class="character-choice"><strong>Character</strong>'+picker+'</div>'+
    '<div class="character-portrait" style="--portrait-backdrop:'+gameplayColor('character_preview.background')+
      ';--portrait-turn:'+portraitTurn+'deg;--portrait-zoom:'+(portraitZoom?1.6:1)+'">'+
    '<div class="portrait-stage"><img src="'+portrait+'" alt="'+esc(name)+'" draggable="false">'+
      gameIcon(zoomLabel,'portraitZoom',portraitZoom?'minus':'find')+'</div>'+
    '<div class="portrait-actions">'+gameIcon('Turn left','portraitTurn:-1','left')+'<span>Drag to turn</span>'+
      gameIcon('Turn right','portraitTurn:1','right')+'</div></div>'+
    actions(act('Cancel','back','','cancel'),
      button('Play as character','data-act="playCharacter" aria-label="Play as '+esc(name)+'"','check','primary'))
},'installed playable add-on Kitt Harbor Robot')
commands.playCharacter=()=>{
  values.playerCharacter=robotActive()?values.previewCharacter:0
  go('hud')
  toast('Playing as '+(values.playerCharacter===1?robotPlugin.label:'Kitt'))
}
commands.portraitTurn=dir=>{portraitTurn+=Number(dir)*90;redraw()}
commands.portraitZoom=()=>{portraitZoom=!portraitZoom;redraw()}
content.addEventListener('pointerdown',e=>{
  const stage=e.target.closest('.portrait-stage')
  if(!stage||e.button!==0||e.target.closest('button'))return
  stage.setPointerCapture(e.pointerId)
  stage.onpointermove=move=>{
    if(!move.buttons)return
    portraitTurn+=move.movementX
    stage.style.setProperty('--portrait-turn',portraitTurn+'deg')
  }
  stage.onlostpointercapture=()=>{stage.onpointermove=null}
})
content.addEventListener('wheel',e=>{
  if(!e.target.closest('.portrait-stage')||portraitZoom===(e.deltaY<0))return
  e.preventDefault();commands.portraitZoom()
},{passive:false})
// The map reads its palette, landscape choices and starter options from the
// game bundle. Player changes stay in this preview session, like the other menus.
{
  const {landscapes,regionStyles,regionStarts}=gameData
  const palette=Object.fromEntries(config.filter(([s])=>s==='ui.palette.shared.chart').map(([,k,v])=>[k,JSON.parse(v)]))
  const islands=['bay','alpine','mist'].map((style,i)=>({style,name:regionStyles[style][0],starter:2-i}))
  let current=0,selectedIsland=0,editing=-1,terrain='coral',pin={x:50,y:66}
  const savedLocations=[]
  let locationDraft={kind:'office'}
  const typeInfo=()=>dockPlaces().map(({id,name})=>({id,kind:id,name:id==='moon'?'Moon base':name}))
  const names=()=>[
    ...islands.map(({name},index)=>({id:'island-'+index,kind:'island',name,index})),
    ...typeInfo().filter(type=>type.id!=='island').map(type=>({...type,name:type.id==='moon'?'Moon':type.name})),
    ...savedLocations.filter(place=>typeInfo().some(type=>type.id===place.kind))
  ]
  const kindName=id=>typeInfo().find(type=>type.id===id)?.name||id
  const locationCurrent=()=>values.locationInstance
  commands.travelDestinations=names
  const ownName=(name,index=-1)=>islands.some((island,i)=>index!==i&&island.name.toLowerCase()===name.toLowerCase())
  function defaultName(style){
    const base=regionStyles[style][0]
    if(!ownName(base))return base
    let n=2
    while(ownName(base+' '+n))n++
    return base+' '+n
  }
  const landscape=style=>`<img class="landscape" src="${landscapes[style]}" alt="" draggable="false">`
  function regionLandmarks(island){
    if(island===islands[0])return [['house','Seaside Studio',40,39],['shop','Harbor Landing',63,43],['computer','Garden desk',32,63],['printer','Printer',60,64]]
    if(!island.starter)return []
    return [island.starter===1?['computer','Outdoor studio',48,43]:['house','Garden cottage',48,43]]
  }
  // The appearance editor can display this same map without opening another menu.
  commands.previewMap=()=>({name:islands[current].name,html:chart(islands[current])})
  function chart(island){
    const style=island.style,fill=k=>palette[style+'_'+k]
    const coast='M113 119 Q108 83 154 74 Q181 66 194 45 T264 31 Q302 16 337 43 Q359 64 390 56 Q437 56 440 95 Q476 113 443 147 Q434 179 397 179 Q381 214 332 206 L240 211 Q197 214 179 190 Q125 191 120 153 Q96 142 113 119 Z'
    const trees=[[32,44],[43,25],[56,31],[71,48],[67,64],[38,72],[58,75],[27,54]]
    const shore=['outer_surf','inner_surf','sand','land_edge'].map((k,i)=>`<path d="${coast}" stroke="${k==='sand'?palette.draw_paint:fill(k)}" stroke-width="${[40,28,20,4][i]}"/>`).join('')
    const player=island===islands[current]?(island.landing||{x:50,y:66}):null
    return `<div class="region-chart" style="--water:${fill('water')};--pin:${palette.draw_mark_7}">
      <button type="button" class="region-ground" aria-label="Island map" aria-description="Click the chart or use the arrow keys to move the pin.">
        <svg aria-hidden="true" viewBox="0 0 560 250" preserveAspectRatio="none">
          <defs><pattern id="bay-ripples" width="83" height="46" patternUnits="userSpaceOnUse"><path stroke="${palette.draw_mark}" stroke-width="2.5" stroke-linecap="round" d="M18 9h14m-6 5h4m24 16h10"/></pattern></defs>
          <rect width="560" height="250" fill="url(#bay-ripples)"/>
          <g fill="${fill('land')}" stroke-linejoin="round">${shore}</g>
          <path d="M280 212V234" stroke="${palette.draw_mark_3}" stroke-width="21"/>
          <path d="M280 210V234" stroke="${palette.draw_mark_4}" stroke-width="18" stroke-dasharray="5 1"/>
          ${island.starter?`<path d="M280 207V132Q280 118 268 118H222V98 M281 126H336" fill="none" stroke="${palette.draw_paint_2}" stroke-width="12" stroke-linecap="round"/>`:''}
        </svg>
        ${trees.map(([x,y],i)=>`<span style="left:${x}%;top:${y}%">${artTile(i%3?regionStyles[style][2]:'bush')}</span>`).join('')}
      </button>
      ${regionLandmarks(island).map(([id,label,x,y],i)=>`<button type="button" class="region-point" data-act="landmark:${i}" style="left:${x}%;top:${y}%" aria-label="${esc(label)}" ${tooltipAttr(label)}>${artTile(id)}</button>`).join('')}
      ${player?`<span class="region-player" style="left:${player.x}%;top:${player.y}%" aria-hidden="true"></span>`:''}
      <span class="region-pin" style="left:${pin.x}%;top:${pin.y}%" aria-hidden="true">${icon('location')}</span>
      <span class="region-compass" aria-hidden="true"><i></i>N</span><span class="region-scale" aria-hidden="true">5 m</span>
    </div>`
  }
  const moonDirectory=()=>`<div class="gameplay-panel gameplay-map office-directory">
    ${hint(gameData.moon.guide)}
    <div class="bay-card">${artTile('moon_flag')}<div><h3>Landing site</h3>
    <div class="office-controls">${act('Return to landing site','moonLanding','location')}</div></div></div>
    ${act('Build on the Moon','moonBuild','build','primary')}</div>`
  commands.moonBuild=()=>{catalogGroup='Moon';catalogQuery='';go('build')}
  commands.moonLanding=()=>{switchLocation('moon',values.officeFloor,'landing');go('hud')}
  commands.moonEnter=()=>{switchLocation('moon',values.officeFloor,'cabin');go('hud')}
  const officeDirectory=()=>`<div class="gameplay-panel gameplay-map office-directory">
    ${hint('Choose a floor or use the elevators beside the lobby compass.')}
    ${Object.values(gameData.office.directory).map(([title,description,art],i)=>`<div class="bay-card">${artTile(art)}
      <div><h3>${esc(title)} ${i+1===values.officeFloor?'<span class="sink-tag">You’re here</span>':''}</h3>
      ${hint(description)}<div class="office-controls">
        ${gameAction('Go to lobby','officeFloor:'+(i+1),'location','','',`aria-label="Go to lobby · ${esc(title)}"`)}
        <label>Curtains open <button class="switch" role="switch" data-key="officeCurtains${i+1}"
          aria-label="Curtains open · ${esc(title)}" aria-checked="${values['officeCurtains'+(i+1)]}">${values['officeCurtains'+(i+1)]?'On':'Off'}</button></label>
      </div></div></div>`).join('')}
    ${act('Build in Office','officeBuild','build','primary')}</div>`
  commands.officeBuild=()=>{catalogGroup='Office';catalogQuery='';go('build')}
  commands.officeFloor=floor=>{
    if(!inOffice())return
    switchLocation('office',Number(floor))
    go('hud')
    toast('Office · '+Object.values(gameData.office.directory)[values.officeFloor-1][0])
  }
  const travelArt=place=>'<span class="travel-art">'+badge(dockPlaces().find(type=>type.id===place.kind).art)+'</span>'
  const travelAction=(label,symbol,command,accessible=label)=>button(label,
    `data-act="${esc(command)}" data-travel-primary aria-label="${esc(accessible)}"`,symbol)
  const travelRow=(place,picking)=>{
    const art=travelArt(place),title=`<strong class="travel-name" title="${esc(place.name)}">${esc(place.name)}</strong>`
    if(picking)return `<button class="chunk travel-row" type="button" data-name="${esc(place.name)}"
      data-act="selectLocationType:${esc(place.id)}" data-travel-primary>${art}${title}${icon('right')}</button>`
    const here=locationCurrent()===place.id,kind=kindName(place.kind)
    const meta=here?'<span class="sink-tag ready">You’re here</span>':
      kind===place.name?'':`<small class="travel-kind" title="${esc(kind)}">${esc(kind)}</small>`
    const map=place.kind==='island'?(here?travelAction('Open map','location','selectRegion:'+place.index):
      gameIcon('Open map · '+place.name,'selectRegion:'+place.index,'location')):''
    const rename=savedLocations.includes(place)?gameIcon('Rename · '+place.name,'renameLocation:'+place.id,'edit'):''
    const primary=here?(place.kind==='island'?'':travelAction('Local controls','location','locationControls')):
      travelAction('Visit','right','visitDestination:'+place.id,'Visit · '+place.name)
    return `<div class="travel-destination" data-name="${esc(place.name+' '+kind)}"${here?' aria-current="location"':''}>
      ${art}${title}${meta}<div class="travel-actions">${map}${rename}${primary}</div></div>`
  }
  const travelList=(places,picking)=>`<div class="travel-directory">
    <div class="travel-fields"><label class="sink-label" for="travel-search">${picking?'Search location types':'Search locations'}</label>
      <div class="travel-toolbar">
        <input type="search" id="travel-search" class="sink-text" data-travel-search placeholder="${picking?'Name':'Name or type'}"
          autocomplete="off" value="${esc(values[picking?'typeQuery':'travelQuery']||'')}">
        ${picking?'':act('New location','newLocation','plus','primary')}
      </div>
    </div>
    <p data-travel-empty hidden>${picking?'No matching location types.':'No matching locations.'}</p>
    <div class="travel-results">${places.map(place=>travelRow(place,picking)).join('')}</div></div>`
  register('islands','Travel','travel',()=>travelList(names().sort((a,b)=>
    a.id===locationCurrent()?-1:b.id===locationCurrent()?1:a.name.localeCompare(b.name,undefined,{numeric:true})),false))
  register('location_types','New location','travel',()=>travelList(typeInfo().sort((a,b)=>a.name.localeCompare(b.name)),true))
  const directoryHeight=count=>Math.min(paintMetric('BOOK_HEIGHT'),
    2*(paintMetric('XL')+paintMetric('ACTION')+paintMetric('MD')+paintMetric('FOCUS'))+
    paintMetric('SMALL')+paintMetric('XS')+count*(paintMetric('ROW_SM')+paintMetric('SM')))
  screens.get('islands').height=()=>directoryHeight(names().length)
  screens.get('location_types').height=()=>directoryHeight(typeInfo().length)
  commands.setupTravel=entering=>{
    if(entering)content.querySelector('[data-store="islandName"],[data-store="locationName"]')?.select()
    if(view==='island_map')content.querySelector('.region-ground')?.focus({preventScroll:true})
    const search=content.querySelector('[data-travel-search]')
    if(!search)return
    const results=content.querySelector('.travel-results')
    const filter=()=>{
      const term=search.value.trim().toLowerCase()
      values[view==='location_types'?'typeQuery':'travelQuery']=search.value
      for(const row of results.children)row.hidden=!row.dataset.name.toLowerCase().includes(term)
      content.querySelector('[data-travel-empty]').hidden=!!results.querySelector(':scope > :not([hidden])')
      results.scrollTop=0
    }
    search.addEventListener('input',filter)
    search.addEventListener('keydown',event=>{
      if(event.key!=='Enter')return
      event.preventDefault()
      results.querySelector('.travel-row:not([hidden]), .travel-destination:not([hidden]) [data-travel-primary]')?.click()
    })
    filter()
    search.focus({preventScroll:true})
  }
  commands.newLocation=()=>{values.typeQuery='';go('location_types')}
  commands.selectLocationType=kind=>{
    if(kind==='island'){commands.newRegion();return}
    const stem=kindName(kind)
    let n=1,label=stem
    while(names().some(place=>place.kind===kind&&place.name.toLowerCase()===label.toLowerCase()))label=stem+' '+(++n)
    locationDraft={kind}
    values.locationName=label
    go('location_form')
  }
  commands.renameLocation=id=>{
    const place=savedLocations.find(place=>place.id===id)
    if(!place)return
    locationDraft={kind:place.kind,id:place.id}
    values.locationName=place.name
    go('location_form')
  }
  commands.visitDestination=id=>{
    const place=names().find(place=>place.id===id)
    if(!place)return
    if(place.kind==='island')current=place.index
    commands.chooseLocation(place.kind,place.id)
  }
  commands.saveLocation=()=>{
    const {kind,id}=locationDraft
    const name=values.locationName?.trim()||''
    const message=!name?'Enter a location name of 1 to 52 characters.':names().some(place=>
      place.kind===kind&&place.id!==id&&place.name.toLowerCase()===name.toLowerCase())?
      'That name is already used for this location type.':''
    if(message)return nameError(message)
    if(id){savedLocations.find(place=>place.id===id).name=name;back();return}
    const place={id:'location-'+savedLocations.length,kind,name}
    savedLocations.push(place)
    commands.visitDestination(place.id)
  }
  const localDestination=()=>names().find(place=>place.kind!=='island'&&place.id===locationCurrent())||
    names().find(place=>place.kind==='office'||place.kind==='moon')
  commands.locationControls=()=>go('location_controls')
  register('location_controls','Local controls','travel',()=>localDestination()?.kind==='moon'?moonDirectory():officeDirectory())
  screens.get('location_controls').title=()=>localDestination()?.name||'Local controls'
  screens.get('location_controls').subtitle=()=>localDestination()?kindName(localDestination().kind):''
  const nameInput=(key,label,placeholder,clear)=>`<div class="sink-field region-name">
    <label class="sink-label" for="travel-name">${label}</label>
    <div class="travel-input">
      <input id="travel-name" class="sink-text" data-store="${key}" maxlength="52" autocomplete="off"
        value="${esc(values[key]||'')}" placeholder="${placeholder}" aria-describedby="travel-error">
      <button type="button" class="clear-field" data-act="clearTravelName" aria-label="${clear}" ${tooltipAttr(clear)}>${icon('close')}</button>
    </div>
    <span id="travel-error" hidden role="alert"></span>
  </div>`
  commands.clearTravelName=()=>{
    const field=content.querySelector('#travel-name')
    field.value=''
    field.dispatchEvent(new Event('input',{bubbles:true}))
    field.focus()
  }
  function nameError(message){
    const field=content.querySelector('#travel-name'),error=content.querySelector('#travel-error')
    error.hidden=!message
    error.textContent=message
    if(!message){field.removeAttribute('aria-invalid');return}
    field.setAttribute('aria-invalid','true')
    field.focus()
  }
  register('location_form','New location','travel',()=>`
    ${nameInput('locationName','Location name','Location name','Clear location name')}
    ${decisions(act('Cancel','back','','cancel'),act(locationDraft.id?'Save name':'Create and visit','saveLocation',locationDraft.id?'check':'right','primary'))}`)
  screens.get('location_form').title=()=>locationDraft.id?'Rename location':'New location'
  screens.get('location_form').subtitle=()=>kindName(locationDraft.kind)
  register('island_map','Island map','travel',()=>{
    const island=islands[selectedIsland]
    const same=values.location==='island'&&selectedIsland===current
    const here=same&&!pin.moved&&!pin.title
    const inside=['house','shop'].includes(pin.id)
    const from=islands[current].landing||{x:50,y:66}
    const walk=same&&Math.hypot((pin.x-from.x)*.7,(pin.y-from.y)*.5)<8
    const caption=pin.title||(here?'You’re here':'Your pin')
    const destination=here?'Return':inside?'Go inside':walk?'Walk here':'Visit'
    const coords=[(pin.x-50)*.7+.2,(pin.y-66)*.5+4.9].map(n=>n.toFixed(1)).join(', ')
    const edit=selectedIsland?gameIcon('Edit name and landscape','editRegion','edit'):''
    return '<div class="gameplay-panel gameplay-map"><div class="region-map">'+chart(island)+
      `<div class="region-footer">${edit}${icon('location')}<div aria-live="polite"><strong>${esc(caption)}</strong><p>${coords}   ·   ${esc(island.name)}</p></div>${actions(gameAction(inside?'Build outside':'Build here','travel:build','build','',(inside?'Build outside':'Build here')+' · '+caption),gameAction(destination,'travel',here?'check':inside?'home':'forward','primary',here?'Close map':destination+' · '+caption))}</div></div></div>`
  })
  screens.get('island_map').title=()=>islands[selectedIsland].name
  screens.get('island_map').subtitle=()=> 'Pick a building to go inside, choose a landmark or drop a pin.'
  commands.selectRegion=index=>{
    selectedIsland=Number(index)
    pin=islands[selectedIsland].landing||{x:50,y:66}
    go('island_map')
  }
  commands.landmark=index=>{
    const [id,title,x,y]=regionLandmarks(islands[selectedIsland])[index]
    pin={x,y,title,id}
    redraw()
  }
  function dropPin(x,y){
    pin={x:Math.min(72,Math.max(28,x)),y:Math.min(72,Math.max(30,y)),moved:true}
    redraw()
    content.querySelector('.region-ground')?.focus({preventScroll:true})
  }
  content.addEventListener('click',e=>{
    const chart=e.target.closest('.region-ground')
    if(!chart||!e.detail)return
    const box=chart.getBoundingClientRect()
    dropPin((e.clientX-box.x)/box.width*100,(e.clientY-box.y)/box.height*100)
  })
  content.addEventListener('keydown',e=>{
    if(!e.target.matches('.region-ground'))return
    const step={ArrowRight:[1/.7,0],ArrowLeft:[-1/.7,0],ArrowUp:[0,-2],ArrowDown:[0,2]}[e.key]
    if(step){e.preventDefault();e.stopPropagation();dropPin(pin.x+step[0],pin.y+step[1])}
  })
  commands.travel=mode=>{
    current=selectedIsland
    switchLocation('island',undefined,undefined,'island-'+current)
    const island=islands[current]
    island.landing={x:pin.x,y:pin.y}
    go(mode==='build'?'builder':'hud')
    toast(island.name)
  }
  function setupRegion(index=-1){
    editing=index
    const island=islands[index]
    terrain=island?.style||'coral'
    values.islandName=island?.name||defaultName(terrain)
    values.islandStarter=2
  }
  function openRegion(index){
    setupRegion(index)
    go('region_form')
  }
  commands.newRegion=()=>openRegion(-1)
  commands.editRegion=()=>openRegion(selectedIsland)
  function chooseRegionOption(action){
    const next=content.querySelector(`[data-act="${action}"]`)
    const previous=next.parentElement.querySelector('[aria-pressed=true]')
    if(previous===next)return
    previous.setAttribute('aria-pressed','false')
    next.setAttribute('aria-pressed','true')
    next.append(previous.querySelector('.mark'))
  }
  commands.landscape=style=>{
    if(editing<0&&(!values.islandName.trim()||values.islandName===defaultName(terrain))){
      const field=content.querySelector('[data-store="islandName"]')
      field.value=defaultName(style)
      field.dispatchEvent(new Event('input',{bubbles:true}))
    }
    terrain=style
    chooseRegionOption('landscape:'+style)
    content.querySelector('.region-options [aria-live]').textContent=regionStyles[terrain][1]+'.'
  }
  commands.islandStarter=index=>{
    values.islandStarter=Number(index)
    chooseRegionOption('islandStarter:'+index)
  }
  commands.cancelRegion=()=>{
    if(history.length)back()
    else go('islands',true)
    setupRegion()
  }
  commands.saveRegion=()=>{
    const name=values.islandName.trim()
    const message=!name?'Give your island a name.':ownName(name,editing)?'That island name is already on your map.':''
    if(message)return nameError(message)
    if(editing>=0){
      Object.assign(islands[editing],{name,style:terrain})
      commands.cancelRegion()
      toast('Island saved')
    }else{
      selectedIsland=islands.length
      islands.push({name,style:terrain,starter:values.islandStarter})
      pin={x:50,y:66}
      setupRegion()
      commands.travel()
    }
  }
  setupRegion()
  register('region_form','A new island','island',()=>{
    const edit=editing>=0&&history.at(-1)?.view==='island_map'
    if(!edit&&editing>=0)setupRegion()
    const styles=Object.entries(regionStyles).map(([key,[label,description]])=>
      `<button type="button" class="choice" data-act="landscape:${key}" ${tooltipAttr(label+' · '+description)} aria-pressed="${terrain===key}">${landscape(key)}<span>${esc(label)}</span>${terrain===key?mark:''}</button>`).join('')
    const starts=regionStarts.map(([ico,label,info],i)=>`<button type="button" class="choice" data-act="islandStarter:${i}" ${tooltipAttr(label+' · '+info)} aria-pressed="${values.islandStarter===i}">${artTile(ico)}<span>${esc(label)}</span><small>${esc(info)}</small>${values.islandStarter===i?mark:''}</button>`).join('')
    return '<div class="region-editor">'+nameInput('islandName','Island name','Name your island','Clear island name')+
      `<section class="region-options"><h3>Landscape</h3><div class="region-landscapes" role="group" aria-label="Landscape">${styles}</div><p aria-live="polite">${esc(regionStyles[terrain][1])}.</p></section>`+
      (edit?'':`<section class="region-options"><div class="row"><h3>Start with</h3><span class="region-project">${esc(desks[values.selectedDesk])}${icon('work')}</span></div><div class="region-starts" role="group" aria-label="Start with">${starts}</div></section>`)+
      '</div>'+decisions(act('Cancel','cancelRegion','','cancel'),act(edit?'Save island':'Create and visit','saveRegion',edit?'check':'forward','primary'))
  },'create new island edit name landscape')
  Object.defineProperty(screens.get('region_form'),'name',{get:()=>view==='region_form'&&editing>=0?'Edit island':'A new island'})
  content.addEventListener('keydown',e=>{
    if(e.key==='Enter'&&!e.isComposing&&e.target.matches('[data-store="islandName"],[data-store="locationName"]')){
      e.preventDefault()
      e.stopPropagation()
      if(e.target.dataset.store==='locationName')commands.saveLocation()
      else commands.saveRegion()
    }
  })
  content.addEventListener('input',e=>{
    if(e.target.matches('#travel-name'))nameError('')
  })
}
const workerRoutes=['worker_menu','worker_helper','worker_failed']
const workerState={following:false,aside:false,archived:false}
let workerPointer
function workerMenu(id){
  const helper=id==='worker_helper',failed=id==='worker_failed'
  const open=helper?'Open parent conversation':'Open conversation'
  const command=(label,key,glyph,description,style='')=>button(label,
    `data-act="worker:${key}" data-tooltip="${esc(description)}"`,glyph,style)
  const details=failed?'Task failed':'Thinking'
  return `<button class="worker-shade" type="button" data-act="back" aria-label="Close agent menu" tabindex="-1"></button>
    <section class="worker-menu" role="dialog" aria-label="${helper?'Helper':'T3 Code'}">
      <div class="worker-header">${icon('agent')}<div><strong>${helper?'Helper':'T3 Code'}</strong>
      <small>${details} · Personal</small>${helper?'<small>Helping T3 Code</small>':''}</div>${round('data-act="back"','Close','close')}</div>
      ${command(open,'open','launch',helper?'Return to the parent agent’s conversation.':'Return to this agent’s window.','worker-open')}
      ${command('Assign character…','character','shirt','Edit which characters arrive for this agent app and model.')}
      ${failed?'':command(workerState.following?'Stop following':'Follow me','follow',workerState.following?'close':'person',
        workerState.following?'Return to their usual activity.':'Walk with you and wait at closed rooms.')+
        command(workerState.aside?'Resume':'Settle','settle',workerState.aside?'play':'pin',
        workerState.aside?'Return to the task on the island.':'Walk to the side and wait there until called.')+
        command('Snooze for 10 minutes','snooze','moon','Wait to the side and resume automatically.')}
      ${command('Archive','archive','folder','Dismiss this visit. The task and chat stay open.')}
      <p>Archiving keeps the conversation open.</p>
    </section>`
}
function placeWorkerMenu(){
  const menu=world.querySelector('.worker-menu')
  if(!menu)return
  const scale=nativeCanvasScale()||1
  menu.style.zoom=scale
  const gap=Number.parseFloat(token('tooltip-inset'))*scale
  const pt=workerPointer||[innerWidth*.52,innerHeight*.54]
  const {width,height}=menu.getBoundingClientRect()
  const x=pt[0]+gap+width<=innerWidth?pt[0]+gap:pt[0]-gap-width
  Object.assign(menu.style,{left:Math.max(gap,Math.min(x,innerWidth-width-gap))/scale+'px',
    top:Math.max(gap,Math.min(pt[1]+gap,innerHeight-height-gap))/scale+'px'})
}
commands.worker=key=>{
  if(key==='follow')workerState.following=!workerState.following
  if(key==='settle')workerState.aside=!workerState.aside
  if(key==='snooze')workerState.aside=true
  if(key==='archive'&&view==='worker_menu')workerState.archived=true
  workerPointer=null
  go('hud')
  if(key==='open')openSampleWindow('t3','T3 Code')
  if(key==='character')go('character_rule')
}
register('worker_menu','Agent menu','agent',null,'follow settle snooze archive')
register('worker_helper','Helper agent menu','agent',null,'parent conversation')
register('worker_failed','Failed agent menu','agent',null,'archive failed task')
group('Startup','power')
register('install_choice','First launch','play',null,'first run trial portable install')
register('desktop_setup','Linux desktop setup','power',null,'dedicated alongside desktop lock boot')
register('tour_plugins','Choose plugins','group',null,'first run tutorial plugins')
let installStep='portable', installMode='alongside', installMessage='', installPlugins={}
const installPluginEntries=()=>plugins.filter(plugin=>plugin.startup).sort((a,b)=>a.label.localeCompare(b.label))
const installCommand='bash platform/linux/install.sh --mode dedicated'
const installCopyMessage='Run this command in a Linux terminal.'
function showInstallStep(step){
  if(step==='plugins'&&!Object.keys(installPlugins).length){
    installPlugins=Object.fromEntries(installPluginEntries().map(p=>[p.startup,gameData.setupPluginDefaults[p.startup]??false]))
  }
  installStep=step
  installMessage=''
  redraw()
  focusInstall()
}
function focusInstall(){
  world.querySelector('[data-install-focus]')?.focus({preventScroll:true})
}
function installHeader(title, subtitle){
  return `<header><h1>${esc(title)}</h1><p>${esc(subtitle)}</p></header>`
}
function installOption(mode,label,summary,symbol){
  const selected=mode===installMode
  return `<button type="button" class="choice install-option" data-act="installMode:${mode}" data-install-mode="${mode}" tabindex="${selected?0:-1}"
      aria-pressed="${selected}" aria-label="${esc(label)}" aria-describedby="install-${mode}-summary" ${selected?'data-install-focus':''}>
    <span class="install-option-title">${icon(symbol)}${esc(label)}</span>
    <span id="install-${mode}-summary" class="install-summary">${esc(summary)}</span>
    ${selected?`<span class="mark" aria-hidden="true">${icon('check')}</span>`:''}</button>`
}
function installPluginCount(){
  const choices=Object.values(installPlugins)
  return `${choices.filter(Boolean).length} of ${choices.length} enabled`
}
function installPluginList(){
  return `<div class="install-plugin-list" role="group" aria-label="Available plugins" aria-describedby="setup-plugin-count">${installPluginEntries().map((p,i)=>{
    const enabled=installPlugins[p.startup]
    return `<div class="install-plugin-row">${pluginBadge(p)}<div><strong>${esc(p.label)}</strong>
      <p class="install-plugin-description" id="setup-${p.startup}">${esc(p.summary)}</p></div>
      <button class="switch" role="switch" type="button" aria-checked="${enabled}" aria-label="Enable ${esc(p.label)}"
        aria-describedby="setup-${p.startup}" data-act="installPluginToggle:${p.startup}"
        ${i===0?'data-install-focus':''}>${enabled?'On':'Off'}</button></div>`
  }).join('')}</div>`
}
const installPluginSizes=new ResizeObserver(updateInstallScrollHint)
function updateInstallScrollHint(){
  const hint=world.querySelector('.install-scroll-hint')
  if(!hint)return
  const list=world.querySelector('.install-plugin-list')
  const atEnd=!list.lastElementChild||list.lastElementChild.getBoundingClientRect().bottom<=list.getBoundingClientRect().bottom
  hint.setAttribute('aria-hidden',String(atEnd))
}
function setupInstallPlugins(){
  installPluginSizes.disconnect()
  const list=world.querySelector('.install-plugin-list')
  if(!list)return
  list.addEventListener('focusin',event=>event.target.closest('.install-plugin-row')?.scrollIntoView({block:'nearest'}))
  list.addEventListener('scroll',updateInstallScrollHint)
  installPluginSizes.observe(list)
  for(const row of list.children)installPluginSizes.observe(row)
  updateInstallScrollHint()
}
function installFooter(...buttons){return `<footer class="install-actions">${buttons.join('')}</footer>`}
function installPreview(){
  const focus='data-install-focus'
  const portable=installStep==='portable'
  const form=portable||installStep==='choose'?
    installHeader('Welcome to Nooken','Choose how the game opens on this PC.')+
    `<div class="install-options" role="group" aria-label="How Nooken opens">
    ${portable?installOption('alongside','Try without installing','Play for this session. The trial clears its saves when you quit.','play'):
      installOption('alongside','Alongside your desktop','Play as an app in your current Linux desktop.','desktop')}
    ${portable?installOption('dedicated','Install for this account','Keep your saves. Register Nooken as a sign-in session with administrator approval.','download'):
      installOption('dedicated','Boot into Nooken','Start this PC at the Nooken lock screen.','power')}
    </div>`+
    installFooter(act('Continue','installContinue','right','primary')):
    installStep==='plugins'?
      `<header><div class="install-plugin-heading"><h1>Choose plugins</h1>
        <output id="setup-plugin-count">${installPluginCount()}</output></div>
        <p>Plugins are optional. Change them in Settings → Integrations → Plugins.</p></header>`+
      installPluginList()+
      installFooter(`<span class="install-scroll-hint">${icon('down')}Scroll for more</span>`,
        act('Enter island','installPluginContinue','right','primary')):
    installStep==='ready'?
      installHeader('Ready for the next boot','Nooken will open when this PC restarts.')+
      installFooter(button('Continue to the island',`data-act="beginSampleTour" ${focus}`,'play','primary')):
    installHeader('Boot into Nooken','Setup opens a Linux terminal for administrator approval.')+
    `<div class="install-note">${icon('lock')}<div><strong>At the next boot</strong>
      <p>Nooken opens at its lock screen. Unlock with your Linux account password.</p></div></div>
    <p class="install-details">You can restore your previous desktop from a Linux terminal.</p>`+
    installFooter(
      button('Back',`data-act="installBack" ${focus} ${installStep==='terminal'?'disabled':''}`,'back'),
      act('Copy setup command','installCopy','copy'),
      button('Open setup terminal',`data-act="installTerminal" ${installStep==='terminal'?'disabled':''}`,'terminal','primary'))+
    (installMessage===installCopyMessage?`<input type="text" class="sink-text" aria-label="Setup command" value="${esc(installCommand)}" readonly>`:'')+
    (installStep==='terminal'?installFooter(act('Finish sample setup','installReady','check')):'')
  return `<section class="install-choice" aria-label="Nooken Linux setup">
    <div class="install-panel sheet paint-dialog" style="zoom:${nativeCanvasScale()||1}">
    <img class="setup-mark" src="${gameData.nookenMark}" alt="">${form}
    ${installMessage?`<p role="status">${esc(installMessage)}</p>`:''}</div></section>`
}
commands.installMode=mode=>{installMode=mode;showInstallStep(installStep)}
commands.beginSampleTour=()=>{
  values.portableTrial=installStep==='portable'&&installMode==='alongside'
  for(const id of pockets.filter(Boolean)){
    if(id==='usb')continue
    detachInventory(id)
    unnumberedItems.push(id)
  }
  detachInventory('usb')
  pockets[0]='usb'
  held=-1
  go('loading')
}
commands.installContinue=()=>installStep==='choose'&&installMode==='dedicated'?showInstallStep('dedicated'):commands.beginSampleTour()
commands.installBack=()=>showInstallStep('choose')
commands.installPluginToggle=id=>{
  installPlugins[id]=!installPlugins[id]
  const control=world.querySelector('[data-act="installPluginToggle:'+id+'"]')
  control.setAttribute('aria-checked',installPlugins[id])
  control.textContent=installPlugins[id]?'On':'Off'
  world.querySelector('#setup-plugin-count').textContent=installPluginCount()
}
commands.installPluginContinue=()=>{
  for(const p of installPluginEntries())values[p.key]=installPlugins[p.startup]
  history.length=0
  go('hud',true)
}
commands.installReady=()=>showInstallStep('ready')
commands.installTerminal=()=>{
  installStep='terminal'
  installMessage='Finish setup in the terminal, then return here.'
  redraw()
  world.querySelector('[data-act="installReady"]')?.focus({preventScroll:true})
}
commands.installCopy=()=>{
  navigator.clipboard?.writeText(installCommand).catch(()=>{})
  installMessage=installCopyMessage
  redraw()
  const command=world.querySelector('input[aria-label="Setup command"]')
  command.focus({preventScroll:true})
  command.select()
}
register('loading','Loading screen','reload',null)
register('loading_failed','Loading failure','error',null)
function launchPreview(failed){
  const stockSize=key=>appliedStock('ui.loading.'+key)+'px'
  const size=`--launch-width:${stockSize('message_width_px')};--launch-logo-width:${stockSize('logo_width_px')};--launch-message-size:${stockSize('message_size_px')};--launch-scale:${nativeCanvasScale()||1}`
  const first=gameData.launchStages[0][0]
  return `<section class="launch-sample" aria-label="Nooken startup" style="${size}">
    <div class="launch-backdrop"><img class="launch-art" src="${gameData.launchIllustration}" alt=""></div>
    <div class="launch-content">
      <h1><img class="launch-logo" src="${gameData.nookenWordmark}" alt="Nooken"></h1>
      ${failed?'':'<progress aria-label="Loading progress" value="0" max="1"></progress>'}
      <p role="status">${failed?'Nooken couldn’t load its game resources.':esc(first)}</p>
      ${failed?act('Close','back'):''}
    </div></section>`
}
async function playLaunchPreview(){
  const panel=world.querySelector('.launch-sample')
  const next=setupViews.includes(history.at(-1)?.view)?'tutorial':'hud'
  const bar=panel.querySelector('progress'),message=panel.querySelector('[role=status]')
  const pause=milliseconds=>new Promise(resolve=>setTimeout(resolve,milliseconds))
  for(const [text,fraction] of gameData.launchStages){
    if(!panel.isConnected)return
    message.textContent=text
    bar.value=fraction
    await pause(600)
  }
  if(!panel.isConnected)return
  const fade=values.motion?0:1000*appliedStock('ui.loading.fade_seconds')*appliedStock('ui.motion.duration_scale')
  if(fade)await panel.animate([{opacity:1},{opacity:0}],{duration:fade,fill:'forwards',easing:'ease-in-out'}).finished
  if(panel.isConnected)go(next)
}
group('Pockets','bag')
const pockets=['usb',null,null,null,null,null,null,null,null,null]
const unnumberedItems=['frame','case','link','tape','disc','photo','paper']
const importedFiles=new Map()
const albumId=index=>index===1?'photo':'album-photo-'+index
const albumFile=id=>id==='photo'?gameData.album[1]:id?.startsWith('album-photo-')?gameData.album[Number(id.slice(12))]:id?gameData.album.find(row=>row[3]===id):null
function appendAlbumPhoto(id,name,source,location){gameData.album.push([name,source,location,id]);photoNames.push(name)}
const pocketTitle=id=>values['name_'+id]||importedFiles.get(id)||albumFile(id)?.[0]||inventoryRecords.get(id)?.name||({link:'Godot',tape:'Welcome to Nooken.mp4',disc:'Tidepool.ogg',paper:'Letter from Pip.txt'})[id]||itemTitle(id)
const pieceFinishes={}
function pocketArt(id,finish=pieceFinishes[id]?.[0]){
  const kind=inventoryKind(id)
  if(finish==null)return artTile(kind)
  const {kinds,columns,rows}=gameData.finishTiles
  const slot=kinds.indexOf(kind)
  if(slot<0||kind==='printer')return artTile(kind,finish)
  return `<span class="miniature" aria-hidden="true" data-finish="${finish}" style="background-size:${columns*100}% ${rows*100}%;background-position:${slot%columns*100/(columns-1)}% ${Math.floor(slot/columns)*100/(rows-1)}%"></span>`
}
const pocketUrl=id=>values['url_'+id]||inventoryRecords.get(id)?.url||(id==='link'?'https://godotengine.org/':'')
function compassArt(id){
  const hasSample=sampleFavicon(pocketUrl(id))===gameData.linkArt.lightstation
  return hasSample?'<img class="compass-art" src="'+esc(gameData.linkArt.compass)+'" alt="">':pocketArt(id)
}
commands.openSavedWebsite=()=>toast('Opens in your default browser.','browser')
function pocketLocation(id){
  const mounted=rackItems.get(id)
  if(mounted)return rackShelves[mounted.shelf]+' · Display rack · The Bindery'
  const parent=storedIn(id)
  if(parent==='bag'||parent==='unnumbered')return 'Pockets'
  if(parent)return pocketTitle(parent)+' · '+pocketLocation(parent)
  return inventoryRecords.get(id)?.location||albumFile(id)?.[2]||'Island'
}
const allPocketItems=()=>[...pockets.filter(Boolean),...unnumberedItems]
let pocketCount=null,slotItem=''
function sampleCompass(){
  const id='lightstation_compass'
  if(!storedIn(id)&&!groundItems.has(id)&&!rackItems.has(id))unnumberedItems.push(id)
  return id
}
commands.previewCompass=()=>commands.item(sampleCompass())
const itemLinks={usb:'drawer',frame:'frame_display',case:'storage',link:'browser',tape:'cinema',disc:'media',photo:'photo',mail:'item',computer:'computer',printer:'device_detail',radio:'media',board:'board',code:'editor',otter:'worker_menu',puffin:'help',archive:'archive',cabinet:'archive',tv:'cinema',book_divider:'storage',display_rack:'display'}
const itemGrid=(ids,op='item')=>`<div class="item-grid">${ids.map(id=>`<button class="choice" data-act="${op}:${id}" data-search="${id}">${artTile(id)}<span>${esc(itemTitle(id))}</span></button>`).join('')}</div>`
commands.item=id=>{
  const old=selectedItem,depth=history.length
  selectedItem=id
  go('item')
  if(history.length>depth)history.at(-1).selectedItem=old
}
const usesDefaultFileApp=name=>/\.(pdf|csv|tsv|xls|xlsx|xlsm|ods|numbers)$/i.test(name)
const pocketUsesDefaultApp=id=>id==='pdf'||id==='sheet'||usesDefaultFileApp(pocketTitle(id))
commands.openDefaultFile=id=>{
  if(view==='item'&&selectedItem===id)back()
  if(usesDefaultFileApp(id)||pocketUsesDefaultApp(id)){
    toast('Opens in your default app.','launch')
    return
  }
  openSampleWindow('editor',pocketTitle(id))
}
commands.pinIslandFile=id=>{
  if(!boardCards.some(card=>card.islandFile===id))pushBoardCard({kind:'item',title:pocketTitle(id),islandFile:id})
  toast('Pinned to research board','pin')
}
commands.hold=id=>{
  if(held>=0&&pockets[held]===id){held=-1;go('hud');return}
  if(!pockets.includes(id)&&!moveInventory(id,'bag',true))return
  held=pockets.indexOf(id);selectedItem=id;go('hud')
}
function takeToPockets(id){
  return moveInventory(id,'bag')
}
commands.pocketTake=id=>{if(takeToPockets(id))back()}
commands.clearPocketSlot=()=>{
  const id=slotItem
  if(!pockets.includes(id))return
  const wasHeld=pockets[held]===id
  detachInventory(id)
  unnumberedItems.push(id)
  slotItem=''
  back()
  if(wasHeld)held=-1
  redraw()
}
commands.freeHands=()=>{held=-1;go('hud')}
commands.pocketImport=slot=>{
  const field=document.createElement('input')
  field.type='file'
  field.multiple=slot===undefined
  field.addEventListener('change',()=>{
    if(view==='display'&&field.files.length){rackUndo.length=rackRedo.length=0}
    for(const [index,file] of Array.from(field.files).entries()){
      const id=rememberImportedFile(file)
      if(slot!==undefined)pockets[Number(slot)]=id
      else{
        const vacant=pockets.slice(0,values.pocket_slots).indexOf(null)
        if(vacant>=0)pockets[vacant]=id
        else unnumberedItems.push(id)
      }
      if(index===0&&view==='hud')held=-1
    }
    redraw()
  },{once:true})
  field.click()
}
const bagTile=(id,i)=>{
  if(id&&!compatiblePiece(id))return reservedPocket()
  const number=i>=0?`<kbd class="pocket-number">${i+1}</kbd>`:''
  const label=id?pocketTitle(id):`Import into slot ${i+1}`
  const external=id&&pocketUsesDefaultApp(id)
  const storage=id&&inventoryBoxes.has(id)&&['usb','case','basket','shelf'].includes(inventoryKind(id))
  const open=external?'Open in default app':storage?(inventoryKind(id)==='usb'?'Open drive':'Manage contents'):''
  const action=id?(external?'openDefaultFile:':storage?'openStorage:':'item:')+id:'pocketImport:'+i
  const tip=id?`${label}   ·   ${pocketLocation(id)}\nDrag to place`+(open?'\n'+open+'\nRight-click or Shift + F10 for details':''):label
  const tile=`<button type="button" class="choice gameplay-tile" data-act="${action}" ${id?`data-pocket-item="${esc(id)}" data-search="${esc(label+' '+pocketLocation(id))}"`:'data-pocket-empty'} ${tooltipAttr(tip)} aria-label="${esc(label)}"${held>=0&&pockets[held]===id?' aria-pressed="true"':''}>${id?pocketArt(id)+`<span>${esc(label)}</span>`:icon('plus')}${number}</button>`
  return open?`<div class="pocket-cell">${tile}${gameIcon('Details · '+label,'item:'+id,'more')}</div>`:tile
}
function inventoryDetails(e){
  const tile=e.target.closest('[data-pocket-item],[data-storage-item]')
  if(!tile||e.defaultPrevented)return
  e.preventDefault()
  commands.item(tile.dataset.pocketItem||tile.dataset.storageItem)
}
content.addEventListener('contextmenu',inventoryDetails)
content.addEventListener('keydown',e=>{if(!e.repeat&&appContextKey(e))inventoryDetails(e)})
commands.pasteIntoPockets=async()=>{
  const target=view==='storage'?storageImportTarget()||'bag':'bag'
  try{
    const text=await navigator.clipboard?.readText()
    if(text?.trim()){
      let address
      try{address=new URL(text.trim())}catch{}
      let id
      if(address&&['https:','http:'].includes(address.protocol)&&!address.username&&!address.password){
        id='clipboard-link-'+inventoryRecords.size
        inventoryRecords.set(id,{kind:'link',name:address.host,url:address.href,location:'Pockets'})
      }else id=rememberImportedFile(new File([text],'Clipboard.txt',{type:'text/plain'}))
      if(moveInventory(id,target))redraw()
      return
    }
  }catch{}
  toast('Copy files, an image, text or a web link first.')
}
register('bag','Pockets','bag',()=>{
  const skipped=skippedFiles.length?to('import_issues',skippedFiles.length+' skipped','help'):''
  const actionsBar=`<div class="actions pocket-tools">${act('Import files','pocketImport','download','primary')}${gameAction('Paste','pasteIntoPockets','copy','','Paste files, a picture, text or a web link into Pockets.')}${skipped}</div>`
  const tools=`<div class="pocket-search">${search('Find something in your pockets','pockets')}${to('organize','Organize','group')}</div>`
  const tiles=pockets.slice(0,values.pocket_slots).map(bagTile).concat(unnumberedItems.map(id=>bagTile(id,-1))).join('')
  const footer=`<div class="actions pocket-tools">${act('Pocket slots','openPocketPlan','sliders')}${act('Archive','openIslandArchive','folder')}${to('search','Locate','find')}${to('build','Build','build')}${held<0?'':act('Free hands','freeHands','bag')}</div>`
  const columns=Math.max(3,Math.ceil(values.pocket_slots/2))
  return `<div class="gameplay-panel gameplay-pockets">${hint('Numbered slots match the shortcuts on the island.')}${actionsBar}${tools}
    <div class="gameplay-scroll"><div class="gameplay-grid" style="--pocket-columns:${columns}">${tiles}</div><p class="bay-empty" hidden>No matches here.</p></div>${footer}</div>`
},'inventory bag')
register('item','Item details','cube',()=>{
  const id=selectedItem,inPockets=allPocketItems().includes(id),picture=albumFile(id),spec=inventorySpec(id),kind=inventoryKind(id),file=!!spec.file
  if(groundItems.get(id)?.packed)return `<div class="gameplay-panel">${object(id,'Packed item')}${actions(act('Build','buildParcel:'+id,'build','primary'),act('Pocket','pocketTake:'+id,'download'))}</div>`
  const opens={link:['Open in browser','browser','browser'],computer:['Computer menu','computer','laptop']}
  const extension=importedFiles.get(id)?.split('.').at(-1).toLowerCase()
  const use=extension==='puffnote'&&samplePluginActive()?['Preview island note','plugin_file_viewer','eye']:
    kind==='display_rack'?['Arrange display','display','eye']:
    kind==='printer'?['Device settings','device_detail','wifi']:opens[id]||opens[kind]
  const open=kind==='link'?act(inPockets?'Open in browser':'Open '+pocketTitle(id),'openSavedWebsite','browser','primary'):
    picture?act('View photo','photo:'+gameData.album.indexOf(picture),'eye'):
    kind==='tape'||kind==='disc'?act(kind==='tape'?'Play on a TV':'Play on a stereo',`openSend:${id}:${kind==='tape'?'tv':'radio'}`,'play'):
    use?to(use[1],use[0],use[2],file?'':'primary'):
    kind==='cabinet'?act('Island archive','openIslandArchive','folder','primary'):
    inventoryBoxes.has(id)?act(kind==='usb'?'Open drive':'Manage contents','openStorage:'+id,'folder','primary'):''
  const record=inventoryRecords.get(id),filename=importedFiles.get(id)||record?.name||pocketTitle(id)
  const size=record?.size||''
  const slots=inventoryBoxes.get(id)
  const kindLabel=!file&&itemTitle(kind)===pocketTitle(id)?'':itemTitle(kind)
  const exportButton=kind==='usb'?button('Export as ZIP',slots?.length?'data-act="storageExport:'+id+'"':'disabled '+tooltipAttr('A ZIP needs files or bookmarks. Source pins stay on the island.'),'upload'):file?demo('Export a copy','upload'):''
  const summary=`<div class="item-summary">${kind==='link'?compassArt(id):pocketArt(id)}<div>
    <h2 title="${esc(pocketTitle(id))}">${esc(pocketTitle(id))}</h2>
    ${file&&filename!==pocketTitle(id)?`<small title="${esc(filename)}">${esc(filename)}</small>`:''}
    ${kindLabel?`<small>${esc(kindLabel+(size?' · '+size:''))}</small>`:''}
    ${slots&&spec.capacity?`<small>${slots.length} of ${spec.capacity} slots</small>`:''}<small>${esc(pocketLocation(id))}</small>
    ${kind==='link'&&pocketUrl(id)?`<small class="item-address">${esc(pocketUrl(id))}</small>`:''}
    ${held>=0&&pockets[held]===id?'<small>In hand</small>':''}</div></div>`
  const integrations=(file||kind==='link')?act('Pin to research board',`pinIslandFile:${id}`,'pin'):''
  return `<div class="gameplay-panel item-details">${summary}
    <div class="gameplay-scroll detail-actions">${file?act('Open in default app',`openDefaultFile:${id}`,'launch','primary'):''}${kind==='link'?integrations+open:open+integrations}${kind==='frame'?to('frame_display','Preview frame','eye'):''}${actions(act(held>=0&&pockets[held]===id?'Free hands':'Hold','hold:'+id,'bag'),inPockets?act('Move to slot','movePocket:'+id,'grid'):act('Pocket','pocketTake:'+id,'download'))}
    ${spec.small?act('Send to a container or device','openSend:'+id,'send'):''}${exportButton}${!file?to('customize',id==='keyboard'?'Mix keycaps':'Customize','paint'):''}</div>
    ${actions(act(kind==='link'?'Edit link':'Rename','editItemName','edit'),file||kind==='link'?act('Archive',`reviewIslandArchive:${id}`,'folder'):'',act(inPockets?'Place':'Move','place:'+id,'move',file||open?'':'primary'))}</div>`
})
screens.get('item').title=()=>inventorySpec(selectedItem).file?'File details':'Item details'
register('search','Find a prop','find',()=>search('Find furniture, files or devices')+itemGrid(catalog.filter(([id])=>compatiblePiece(id)).map(o=>o[0]))+empty)
commands.editItemName=()=>{
  values.itemNameDraft=pocketTitle(selectedItem)
  values.itemUrlDraft=pocketUrl(selectedItem)
  go('rename')
  const field=content.querySelector('[data-store=itemNameDraft]')
  field?.focus();field?.select()
}
commands.saveItemName=()=>{
  const name=(values.itemNameDraft||'').trim(),field=content.querySelector('[data-store=itemNameDraft]')
  if(!name){toast('Enter a name.');field?.focus();return}
  if(inventoryKind(selectedItem)==='link'){
    const address=values.itemUrlDraft.trim()
    const url=address.includes('://')?address:'https://'+address
    if(!/^https?:\/\/[^\s/]+/i.test(url)){toast('Use a web link starting with http or https.');content.querySelector('[data-store=itemUrlDraft]')?.focus();return}
    values['url_'+selectedItem]=url
  }
  values['name_'+selectedItem]=name
  back()
}
register('rename','Rename item','edit',()=>hint('Use a label you’ll recognize in the world.')+
  input('Name','itemNameDraft',pocketTitle(selectedItem),'Name',false,96)+
  (inventoryKind(selectedItem)==='link'?input('Address','itemUrlDraft',pocketUrl(selectedItem),'https://…'):'')+
  actions(act('Cancel','back','','cancel'),act('Save','saveItemName','check','primary')))
screens.get('rename').title=()=>inventoryKind(selectedItem)==='link'?'Edit link':'Rename item'
content.addEventListener('keydown',e=>{
  if(view==='rename'&&e.key==='Enter'&&e.target.matches('[data-store=itemNameDraft],[data-store=itemUrlDraft]')){
    e.preventDefault();e.stopPropagation();commands.saveItemName()
  }
})
commands.back=back
const finishArt=choice=>inventoryKind(selectedItem)==='link'?compassArt(selectedItem):pocketArt(selectedItem,choice[0]??0)
const finishIndex=(choice,field)=>choice[field]??choice[0]??0
commands.pieceFinish=(field,index)=>{
  const choice=pieceFinishes[selectedItem]??={}
  choice[field]=+index
  if(field==='0')content.querySelector('.finish-preview').innerHTML=finishArt(choice)
  for(const row of content.querySelectorAll('[data-finish-group]')){
    const selected=finishIndex(choice,row.dataset.finishGroup)
    row.querySelector('output').textContent=gameData.finishes[selected]
    row.querySelectorAll('.finish-swatches button').forEach((button,i)=>{
      if((button.getAttribute('aria-pressed')==='true')===(i===selected))return
      button.setAttribute('aria-pressed',String(i===selected))
      button.innerHTML=i===selected?icon('check'):''
    })
  }
  if(field==='size')content.querySelectorAll('.finish-size button').forEach((button,i)=>{
    button.setAttribute('aria-pressed',String(i===choice.size))
    button.classList.toggle('primary',i===choice.size)
  })
  content.querySelector(`[data-act="pieceFinish:${field}:${index}"]`)?.focus()
}
register('customize','Customize','paint',()=>{
  const room=['house','shop','winter_chalet','gingerbread_house'].includes(selectedItem),keys=selectedItem==='keyboard'
  const choice=pieceFinishes[selectedItem]||{}
  const options=keys?['Cabinet','Letter keys','Modifiers','Accent keys']:room?['Exterior','Wall panels','Flooring']:['Finish']
  return `<div class="gameplay-panel finish-editor">
    ${hint(pocketTitle(selectedItem)+' · Select a finish to apply it immediately.')}
    <div class="gameplay-scroll">
      <div class="finish-preview">${finishArt(choice)}</div>
      ${options.map((label,i)=>{
        const selected=finishIndex(choice,i)
        return `<div class="finish-row" data-finish-group="${i}">
          <div><strong>${label}</strong><output>${esc(gameData.finishes[selected])}</output></div>
          ${finishSwatches(label,selected,'pieceFinish:'+i,room&&i===0)}
        </div>`
      }).join('')}
      ${room?`<div class="finish-size"><strong>Room size</strong>${actions(...['8 × 8 m','12 × 10 m','16 × 12 m'].map((label,i)=>gameAction(label,'pieceFinish:size:'+i,'',(choice.size??1)===i?'primary':'','',`aria-pressed="${(choice.size??1)===i}"`)))}</div>`:''}
    </div>
    ${actions(act('Done','back','check','primary'))}
  </div>`
})
screens.get('customize').title=()=>selectedItem==='keyboard'?'Mix keycaps':'Customize'
let skippedFiles=[]
commands.clearSkipped=()=>{skippedFiles=[];back()}
register('import_issues','Skipped files','error',()=>{
  // A direct link opens the example after a partial import into Pockets.
  if(!history.length)history.push({...snapshot(),view:'bag',origin:'import_issues',query:'',scroll:0})
  if(!skippedFiles.length)skippedFiles=[['Boardwalk.mov','The file is too large.'],['Kitt.png','The file couldn’t be opened.']]
  const files=skippedFiles.map(([name,error])=>card('',`<strong>${esc(name)}</strong>`,hint(error))).join('')
  return `<div class="gameplay-panel skipped-files">${hint('These items couldn’t be copied. Your original files are unchanged.')}
    <div class="gameplay-scroll">${files}</div>
    <footer class="actions gameplay-commit"><div class="skipped-pager">${gameIcon('Previous files','skippedFiles','left','disabled')}
      <output>1 – ${skippedFiles.length} of ${skippedFiles.length}</output>${gameIcon('Next files','skippedFiles','right','disabled')}</div>
      ${act('Clear list','clearSkipped')}${act('Done','back','check','primary')}</footer></div>`
})
commands.openPocketPlan=()=>{slotItem='';pocketCount=null;go('pocket_slots')}
commands.movePocket=id=>{slotItem=id;pocketCount=null;go('pocket_slots')}
const pocketCountLabel=n=>`${n} pocket slot${n===1?'':'s'}`
function pocketNotice(amount){
  const moved=pockets.slice(amount,values.pocket_slots).some(Boolean)
  const status=moved?'Items from these slots stay in Pockets.':amount>values.pocket_slots?'New slots start empty.':'Items keep their slot numbers.'
  return status+(amount===10?' Press 0 to use slot 10.':'')
}
commands.pocketCount=n=>{
  pocketCount=+n
  content.querySelector('.pocket-preview strong').textContent='Preview · '+pocketCountLabel(pocketCount)
  content.querySelectorAll('.pocket-counts button').forEach((b,i)=>{
    const selected=i+1===pocketCount
    b.setAttribute('aria-pressed',String(selected))
    b.classList.toggle('primary',selected)
  })
  content.querySelectorAll('.pocket-preview [role=img]').forEach((image,i)=>{
    image.setAttribute('aria-hidden',String(i>=pocketCount))
  })
  content.querySelector('.pocket-notice > span:last-child').textContent=pocketNotice(pocketCount)
  content.querySelector('[data-act=applyPockets]').disabled=pocketCount===values.pocket_slots
}
commands.moveToSlot=n=>{
  const before=pockets.indexOf(slotItem),after=+n
  const id=slotItem
  const inHandId=pockets[held]
  if(before<0){
    if(pockets[after]||!unnumberedItems.includes(id))return
    detachInventory(id)
    pockets[after]=id
  }else [pockets[after],pockets[before]]=[pockets[before],pockets[after]]
  slotItem=''
  back()
  held=inHandId?pockets.indexOf(inHandId):-1
  redraw()
  toast(`${pocketTitle(id)}   ·   Slot ${after+1}`)
}
commands.applyPockets=()=>{
  for(let i=pocketCount;i<values.pocket_slots;i++){
    if(pockets[i])unnumberedItems.push(pockets[i])
    pockets[i]=null
  }
  values.pocket_slots=pocketCount
  pocketCount=null
  back()
  if(held>=values.pocket_slots){held=-1;redraw()}
  toast(`Pocket slots   ·   ${values.pocket_slots}`)
}
register('pocket_slots','Pocket slots','grid',()=>{
  const amount=slotItem?values.pocket_slots:pocketCount??values.pocket_slots
  const inSlot=pockets.includes(slotItem)
  const counts=pockets.map((_,i)=>button(i+1,`data-act="pocketCount:${i+1}" aria-pressed="${i+1===amount}" aria-label="${pocketCountLabel(i+1)}"`,'',i+1===amount?'primary':'')).join('')
  const slots=pockets.slice(0,slotItem?amount:pockets.length).map((id,i)=>{
    const name=id?pocketTitle(id):'Empty slot',label=`Slot ${i+1}, ${name}`
    if(!slotItem)return `<div><span role="img" aria-label="${esc(label)}" aria-hidden="${i>=amount}"><span class="pocket-disc">${id?pocketArt(id):''}</span>${i+1}</span></div>`
    return `<button class="chunk pocket-sample ${slotItem===id?'primary':''}" data-act="moveToSlot:${i}" title="${esc(name)}" aria-label="${esc(label)}" aria-pressed="${slotItem===id}" ${id&&!inSlot?'disabled':''}>${id?pocketArt(id):icon('plus')}${i+1}</button>`
  }).join('')
  return '<section class="gameplay-panel pocket-settings">'+
    hint(slotItem?`Choose where to put ${pocketTitle(slotItem)}. ${inSlot?'Occupied slots swap places.':'Choose an empty slot.'}`:'Choose how many slots to show. Using an item leaves its slot empty.')+
    `<div class="gameplay-scroll"><section class="bay-card pocket-plan">${slotItem?`<div class="pocket-samples">${slots}</div>`:
      `<div class="pocket-counts" role="group" aria-label="Number of pocket slots">${counts}</div>
       <div class="pocket-preview"><strong>Preview · ${pocketCountLabel(amount)}</strong><div class="pocket-samples">${slots}</div></div>`}</section>`+
    (slotItem?'':`<p class="pocket-notice" aria-live="polite">${icon('bag')}<span>${esc(pocketNotice(amount))}</span></p>`)+
    `</div><div class="actions gameplay-commit">${act('Cancel','back','','cancel')}${slotItem?(inSlot?act('Remove from slot','clearPocketSlot','bag'):''):button('Apply',`data-act="applyPockets" ${amount===values.pocket_slots?'disabled':''}`,'check','primary')}</div></section>`
})
screens.get('pocket_slots').title=()=>slotItem?'Move to slot':'Pocket slots'
register('frame_display','Photo frame','eye',()=>preview(photo,'Gallery frame')+actions(act('Choose photo','openStorage:frame','photos'),demo('Clear frame','trash','danger'))+groupRow('previewMode','Fit',['Contain','Cover','Original'])+set('slideshow','Slideshow'))
const rackShelves=['Bottom shelf','Middle shelf','Top shelf']
const rackItems=new Map([['rack-drive',{shelf:0,slot:0}],['rack-radio',{shelf:1,slot:2}],['rack-frame',{shelf:2,slot:0}]])
const rackUndo=[],rackRedo=[]
const rackIntro='Drag a piece between shelves and Pockets, or select it and click a spot.'
let rackSelected='',rackRear=false,rackAngle=0,rackDepth=0,rackQuery='',rackMessage='',rackProblem=false
function resetRack(){
  rackSelected=inventorySpec(pockets[held]).small?pockets[held]:''
  rackRear=false;rackAngle=rackDepth=0;rackQuery=rackMessage='';rackProblem=false
  rackUndo.length=rackRedo.length=0
}
function rackSelection(id){
  rackSelected=id;rackAngle=rackItems.get(id)?.angle||0;rackDepth=rackItems.get(id)?.depth||0
  rackMessage='';rackProblem=false
}
function cancelRackSelection(){
  if(!rackSelected)return false
  rackSelection('');redraw();return true
}
function rackTile(id,position=''){
  const title=pocketTitle(id),selected=rackSelected===id
  return `<button class="${position?'rack-piece':'choice rack-pocket'}" draggable="true" data-rack-kind="${inventoryKind(id)}" data-rack-item="${esc(id)}" data-act="rackSelect:${esc(id)}" aria-pressed="${selected}" ${tooltipAttr(title)} aria-label="${esc(title)}" ${position}>${pocketArt(id)}${position?'':'<b>'+esc(title)+'</b>'}</button>`
}
function rackPockets(){
  const query=rackQuery.trim().toLowerCase()
  const items=allPocketItems().filter(id=>inventorySpec(id).small&&`${pocketTitle(id)} ${itemTitle(inventoryKind(id))}`.toLowerCase().includes(query))
  return items.map(id=>rackTile(id)).join('')||hint(query?'No matching items.':'Small items in your pockets will appear here.')
}
function rackToolbar(){
  return `<div id="rack-heading-tools">${gameIcon('Undo move   Ctrl + Z','rackHistory:undo','undo',rackUndo.length?'':'disabled')}${gameIcon('Redo move   Ctrl + Y','rackHistory:redo','redo',rackRedo.length?'':'disabled')}${gameAction('Turn rack','rackFlip','rotate','','See the other side   V')}${gameIcon('Rack options','item:display_rack','more')}</div>`
}
register('display','Display rack','eye',()=>{
  const mounted=rackItems.get(rackSelected)
  const detail=rackMessage||(mounted?rackShelves[mounted.shelf]+'   ·   Double-click to use':rackSelected?'Choose a spot on the rack':'Select an item to move or use it.')
  const shelves=rackShelves.map((label,shelf)=>`<div class="rack-shelf" data-rack-shelf="${shelf}" role="group" aria-label="${label}">
    ${[0,1,2].map(slot=>{
      const item=[...rackItems].find(([,p])=>p.shelf===shelf&&p.slot===slot)
      const attrs=`data-rack-drop="${shelf}:${slot}"`
      return item?rackTile(item[0],`${attrs} style="--piece-turn:${item[1].angle||0}deg;--piece-depth:${item[1].depth||0}px"`):
        `<button type="button" class="rack-spot" ${attrs} data-act="rackPlace:${shelf}:${slot}" aria-label="${label}, ${['left','center','right'][slot]} spot"></button>`
    }).join('')}</div>`).join('')
  return `<div class="rack-organizer"><div class="rack-main">
    <div class="rack-stage" aria-label="${rackRear?'Back':'Front'} of display rack" data-rear="${rackRear}" style="--rack-top:${gameplayColor('model_view.backdrop_top')};--rack-bottom:${gameplayColor('model_view.backdrop_bottom')};--rack-shadow:${gameplayColor('model_view.backdrop_shadow')}">
      <div class="rack-model"><img src="${gameData.rack[rackRear?'back':'front']}" alt="">${shelves}</div>
    </div>
    <div class="rack-detail bay-card">${pocketArt(rackSelected||'display_rack')}<div aria-live="polite"><strong>${esc(rackSelected?pocketTitle(rackSelected):'On display')}</strong><p ${rackProblem?'data-rack-problem':''}>${esc(detail)}</p></div>
      ${rackSelected?gameIcon('Turn the item   R   ·   Shift + R for 15°','rackTurn:90','rotate'):''}${mounted?act('Take','rackTake','bag'):''}${rackSelected?act('Use','rackUse','enter','primary'):''}</div></div>
    <div class="rack-bag" data-rack-bag><div class="row">${artTile('basket')}<h3>Pockets</h3>${gameIcon('Import files into Pockets   Ctrl + O','pocketImport','plus')}</div>
      <label class="sink-field"><input class="sink-text" data-rack-query type="search" aria-label="Find a small item" placeholder="Find a small item" value="${esc(rackQuery)}"></label>
      <div class="rack-pockets" data-rack-pockets>${rackPockets()}</div>
      <p>R turns a piece. Scroll over the rack to adjust depth.</p></div></div>`
},'arrange shelves pockets objects turn rack')

const rackState=()=>({items:[...rackItems],pockets:[...pockets],held,boxes:[...inventoryBoxes].map(([id,items])=>[id,[...items]])})
function rackEdit(edit){
  const before=rackState()
  if(edit()){rackUndo.push(before);rackRedo.length=0}
  redraw()
}
function rackInsert(id,receiver){
  rackEdit(()=>{
    if(!moveInventory(id,receiver))return false
    rackSelection('');return true
  })
}
commands.rackSelect=id=>{
  if(rackSelected&&rackSelected!==id&&pockets.includes(rackSelected)&&rackItems.has(id)&&inventoryAccepts(id,rackSelected)){
    rackInsert(rackSelected,id);return
  }
  rackSelection(id);redraw()
}
commands.rackPlace=(shelf,slot)=>{
  const id=rackSelected
  if(!id||(!pockets.includes(id)&&!rackItems.has(id)))return
  shelf=Number(shelf);slot=Number(slot)
  rackEdit(()=>{
    if([...rackItems].some(([item,p])=>item!==id&&p.shelf===shelf&&p.slot===slot)){
      rackMessage='Choose an open spot on the rack.';rackProblem=true;return false
    }
    if(inventoryKind(id)==='frame'&&shelf<2){rackMessage='This item is too tall for this shelf.';rackProblem=true;return false}
    detachInventory(id)
    rackItems.set(id,{shelf,slot,angle:rackAngle,depth:rackDepth})
    rackMessage='';rackProblem=false;return true
  })
}
commands.rackTake=()=>{
  if(!rackItems.has(rackSelected))return
  rackEdit(()=>{
    if(!moveInventory(rackSelected,'bag'))return false
    rackSelection('');return true
  })
}
commands.rackFlip=()=>{
  rackRear=!rackRear;redraw()
  if(!values.motion)content.querySelector('.rack-model').animate([{transform:'scaleX(.85)'},{transform:'scaleX(1)'}],
    {duration:310*appliedStock('ui.motion.duration_scale'),easing:token('quint')})
}
commands.rackTurn=amount=>{
  if(!rackSelected)return
  rackAngle=(rackAngle-Number(amount)+360)%360
  const mounted=rackItems.get(rackSelected)
  if(mounted){rackEdit(()=>{rackItems.set(rackSelected,{...mounted,angle:rackAngle});return true});return}
  rackMessage=`Turned to ${rackAngle}°   ·   Choose a shelf`;redraw()
}
commands.rackHistory=direction=>{
  const [from,to]=direction==='undo'?[rackUndo,rackRedo]:[rackRedo,rackUndo]
  if(!from.length)return
  to.push(rackState())
  const state=from.pop()
  rackItems.clear();for(const [id,position] of state.items)rackItems.set(id,position)
  for(const [id,items] of state.boxes)inventoryBoxes.set(id,items)
  pockets.splice(0,pockets.length,...state.pockets);held=state.held
  rackSelection(rackItems.has(rackSelected)||pockets.includes(rackSelected)?rackSelected:'')
  redraw()
}
commands.rackUse=()=>{
  if(!rackSelected)return
  const picture=albumFile(rackSelected),kind=inventoryKind(rackSelected)
  if(picture)commands.photo(gameData.album.indexOf(picture))
  else if(kind==='frame'&&inventoryBoxes.get(rackSelected)?.length)commands.photo(gameData.album.indexOf(albumFile(inventoryBoxes.get(rackSelected)[0])))
  else if(inventoryBoxes.has(rackSelected))commands.openStorage(rackSelected)
  else commands.item(rackSelected)
}
content.addEventListener('input',event=>{
  if(!event.target.hasAttribute('data-rack-query'))return
  rackQuery=event.target.value
  content.querySelector('[data-rack-pockets]').innerHTML=rackPockets()
})
content.addEventListener('dblclick',event=>{
  if(event.target.closest('[data-rack-item]'))commands.rackUse()
})
content.addEventListener('dragstart',event=>{
  const item=event.target.closest('[data-rack-item]')
  if(!item)return
  rackSelection(item.dataset.rackItem)
  event.dataTransfer.setData('application/x-nooken-rack',rackSelected)
  event.dataTransfer.effectAllowed='move'
})
content.addEventListener('dragover',event=>{
  if(event.dataTransfer.types.includes('application/x-nooken-rack')&&event.target.closest('[data-rack-drop],[data-rack-bag]'))event.preventDefault()
})
content.addEventListener('drop',event=>{
  const id=event.dataTransfer.getData('application/x-nooken-rack')
  const target=event.target.closest('[data-rack-drop],[data-rack-bag]')
  if(!id||!target)return
  event.preventDefault();rackSelection(id)
  if(target.hasAttribute('data-rack-bag'))commands.rackTake()
  else if(target.dataset.rackItem&&inventoryAccepts(target.dataset.rackItem,id))rackInsert(id,target.dataset.rackItem)
  else commands.rackPlace(...target.dataset.rackDrop.split(':'))
})
content.addEventListener('wheel',event=>{
  if(!rackSelected||!event.target.closest('.rack-stage'))return
  event.preventDefault()
  rackDepth=bound(rackDepth+Math.sign(event.deltaY)*3,-12,12)
  content.querySelector('.rack-piece[aria-pressed=true]')?.style.setProperty('--piece-depth',rackDepth+'px')
},{passive:false})
document.addEventListener('keydown',event=>{
  if(view!=='display'||guide||modal.open||flyout||event.repeat)return
  const key=event.key.toLowerCase()
  if(event.target.matches('input,textarea')){
    if(key==='escape'){event.preventDefault();event.stopPropagation();event.target.blur()}
    return
  }
  const keys=event.ctrlKey?{z:()=>commands.rackHistory(event.shiftKey?'redo':'undo'),y:()=>commands.rackHistory('redo'),o:commands.pocketImport}:
    {v:commands.rackFlip,r:()=>commands.rackTurn(event.shiftKey?15:90),enter:commands.rackUse}
  const action=keys[key]
  const button=event.target.closest('button:not([data-rack-item])')
  const handledShortcut=!event.altKey&&!event.metaKey&&action&&!(key==='enter'&&button)
  if((key==='escape'&&cancelRackSelection())||handledShortcut){
    event.preventDefault();event.stopPropagation();action?.()
  }
},true)
register('organize','Organize files','folder',()=>workOrganize())
const archiveEntries=new Map([
  ['archive-log','Harbor maintenance log.txt','paper','trunk','Travel chest · Nooken','2026-12-18',3298],
  ['archive-audio','Pier ambience.ogg','disc','shelf','Studio shelf · Seaside Studio','2026-12-17',2519824],
  ['archive-code','ferry-times.ts','code','shore-stick','Studio drive · Garden desk','2026-12-16',872],
].map(([id,title,art,holder,place,date,bytes])=>[id,{id,title,art,holder,place,date,bytes}]))
const archiveSelection=new Set()
const archivePageSize=20
let archiveDraft=null,archiveQuery='',archivePage=0,archiveAnchor='',archiveError=''
const archiveType=art=>({paper:'Document',disc:'Record',tape:'Video tape',photo:'Photograph',link:'Bookmark',
  code:'Source cartridge',sheet:'Spreadsheet',pdf:'PDF report',model:'3D model'})[art]||'File'
function archiveSize(bytes){
  if(bytes<1024)return `${bytes} B`
  const format=new Intl.NumberFormat('en',{maximumFractionDigits:2})
  return bytes<1048576?`${format.format(bytes/1024)} KiB`:`${format.format(bytes/1048576)} MiB`
}
function archiveItem(id){
  return {id,title:pocketTitle(id),art:id==='tides'?'code':inventoryKind(id),holder:storedIn(id),
    place:pocketLocation(id).replace(/ +\([\d., -]+\)$/,''),bytes:id==='tides'?171:importedBytes.get(id)?.size||0}
}
function archiveFromOrganizer(file){
  const id='archive-work-'+workFiles.indexOf(file),place=file.location||'Pockets'
  const holder=storedIn(id)||({Pockets:'bag','Portable drive':'usb','Garden case':'case'})[place]||''
  const [amount,unit]=file.size.split(' ')
  const bytes=Math.round(parseFloat(amount)*({B:1,KB:1024,MB:1048576}[unit]||1))||0
  return {id,title:file.name,art:file.art,holder,place,bytes,file}
}
function archiveFiles(){
  const query=archiveQuery.trim().toLowerCase()
  return [...archiveEntries.values()].filter(record=>
    `${record.title} ${record.place} ${record.date} ${archiveType(record.art)} ${record.file?.path||''}`.toLowerCase().includes(query)).sort((a,b)=>
    b.date.localeCompare(a.date)||a.title.localeCompare(b.title,undefined,{numeric:true,sensitivity:'base'}))
}
const archiveAll=files=>files.length>0&&files.every(({id})=>archiveSelection.has(id))
function archiveRows(files){
  if(!files.length)return `<section class="bay-card archive-empty"><strong>${archiveEntries.size?'No matches':'Nothing filed away yet'}</strong>
    ${hint(archiveEntries.size?'Try a different name or earlier location.':'Choose Add files, select an item and press Archive. You can also hold a file and use a cabinet.')}</section>`
  return files.slice(archivePage*archivePageSize,(archivePage+1)*archivePageSize).map(({id,title,art,place,date})=>
    `<button class="choice archive-row" data-act="pickArchive:${id}" aria-pressed="${archiveSelection.has(id)}" ${tooltipAttr(title+'   ·   '+place)}>
      ${artTile(art)}<span class="archive-row-label"><strong>${esc(title)}</strong><small>${esc(place)}</small></span>
      <time datetime="${date}">${date}</time><span class="archive-check" aria-hidden="true">${icon('check')}</span></button>`).join('')
}
function archiveDetails(){
  const records=[...archiveSelection].map(id=>archiveEntries.get(id))
  if(!records.length)return `<div class="archive-idle">${artTile('cabinet')}<h3>${archiveEntries.size} archived</h3>
    ${hint('Select a file to restore it. Hold Shift to include a range.')}</div>`
  const bytes=records.reduce((sum,record)=>sum+record.bytes,0)
  const {title,art,place}=records[0]
  return (records.length===1?`<div class="archive-item-art">${artTile(art)}</div><strong ${tooltipAttr(title)}>${esc(title)}</strong>
    ${hint(archiveType(art)+(bytes?'   ·   '+archiveSize(bytes):''))}<div class="archive-origin"><small>Filed from</small><strong ${tooltipAttr(place)}>${esc(place)}</strong></div>`:
    `<div class="archive-stack">${records.slice(0,4).map(record=>artTile(record.art)).join('')}</div><strong>${records.length} selected</strong>
      ${hint('When archived   ·   '+archiveSize(bytes))}`)+
    `<div class="archive-restore"><p class="archive-error" role="status" ${archiveError?'':'hidden'}>${esc(archiveError)}</p>
      ${records.every(record=>record.holder==='bag')?'':act(records.length>1?'Restore original places':'Restore original place','restoreArchive:original','location','archive-mint')}
      ${act('Restore to pockets','restoreArchive:pockets','bag','primary')}</div>`
}
function archiveCount(files){
  const start=archivePage*archivePageSize
  return files.length?`${start+1} – ${Math.min(start+archivePageSize,files.length)} of ${files.length}`:'0 files'
}
function archiveBrowser(){
  const files=archiveFiles()
  return `<section class="gameplay-panel archive-browser"><p>Find files you’ve put away. Every cabinet opens the same archive.</p>
    <div class="archive-toolbar"><input class="sink-text archive-search" type="search" aria-label="Search by file, date or former location"
      placeholder="Search by file, date or former location" value="${esc(archiveQuery)}" autocomplete="off">
      ${gameAction(archiveAll(files)?'Deselect all':'Select all','selectVisibleArchive','','','',files.length?'':'disabled')}
      ${act('Add files','addArchiveFiles','plus','archive-mint')}</div>
    <div class="archive-columns"><div class="archive-files"><div class="gameplay-scroll archive-list" aria-label="Archived files">${archiveRows(files)}</div>
      <footer class="archive-pagination">${gameIcon('Previous page','archivePage:-1','left',archivePage?'':'disabled')}
      ${gameIcon('Next page','archivePage:1','right',(archivePage+1)*archivePageSize<files.length?'':'disabled')}
      <output aria-live="polite">${archiveCount(files)}</output>${act('Clear','clearArchiveSelection','close')}</footer></div>
    <aside class="bay-card archive-detail" aria-label="Archive selection">${archiveDetails()}</aside></div></section>`
}
function refreshArchive(resetScroll=false){
  const panel=content.querySelector('.archive-browser')
  if(!panel)return
  const files=archiveFiles(),list=panel.querySelector('.archive-list'),scroll=list.scrollTop
  const select=panel.querySelector('[data-act=selectVisibleArchive]')
  list.innerHTML=archiveRows(files)
  list.scrollTop=resetScroll?0:scroll
  select.textContent=archiveAll(files)?'Deselect all':'Select all'
  select.disabled=!files.length
  panel.querySelector('[data-act="archivePage:-1"]').disabled=archivePage===0
  panel.querySelector('[data-act="archivePage:1"]').disabled=(archivePage+1)*archivePageSize>=files.length
  panel.querySelector('output').textContent=archiveCount(files)
  panel.querySelector('.archive-detail').innerHTML=archiveDetails()
}
function pickArchivedFile(id,extend=false){
  const ids=archiveFiles().map(record=>record.id),from=ids.indexOf(archiveAnchor),to=ids.indexOf(id)
  if(extend&&from>=0&&to>=0)for(const match of ids.slice(Math.min(from,to),Math.max(from,to)+1))archiveSelection.add(match)
  else if(archiveSelection.has(id))archiveSelection.delete(id)
  else archiveSelection.add(id)
  archiveAnchor=id;archiveError='';refreshArchive()
  content.querySelector(`[data-act="pickArchive:${id}"]`)?.focus({preventScroll:true})
}
function resetArchive(){
  archiveQuery='';archivePage=0;archiveAnchor='';archiveError=''
  archiveSelection.clear()
}
commands.openIslandArchive=()=>{resetArchive();go('archive')}
commands.pickArchive=id=>pickArchivedFile(id)
commands.selectVisibleArchive=()=>{
  const files=archiveFiles(),remove=archiveAll(files)
  for(const {id} of files)remove?archiveSelection.delete(id):archiveSelection.add(id)
  archiveError='';refreshArchive()
}
commands.archivePage=delta=>{
  archivePage=Math.min(Math.max(0,archivePage+Number(delta)),Math.max(0,Math.ceil(archiveFiles().length/archivePageSize)-1))
  refreshArchive(true)
}
commands.clearArchiveSelection=()=>{archiveSelection.clear();archiveAnchor='';archiveError='';refreshArchive()}
commands.addArchiveFiles=()=>{
  organizeEverywhere=true;organizeQuery='';organizeTargetQuery='';organizeDestination='';organizeUndo=[]
  organizeSelected.clear();organizeAnchor=null
  go('organize')
}
function reviewArchive(records){
  if(!records.length)return
  const keyboard=document.activeElement?.matches(':focus-visible')
  archiveDraft=records
  go('shelve')
  if(keyboard)content.querySelector('.archive-confirmation footer [data-act=cancelArchiveReview]').focus({preventScroll:true})
}
commands.reviewIslandArchive=id=>{if(!archiveEntries.has(id))reviewArchive([archiveItem(id)])}
commands.reviewOrganizedArchive=()=>reviewArchive([...organizeSelected].map(archiveFromOrganizer).filter(record=>!archiveEntries.has(record.id)))
const archiveReviewFiles=()=>archiveDraft||['tides','paper','tape'].filter(id=>!archiveEntries.has(id)).slice(0,1).map(archiveItem)
const archiveReviewTitle=files=>files.length>1?`Put away ${files.length} files?`:'Put this away?'
commands.cancelArchiveReview=()=>{archiveDraft=null;back()}
commands.closeArchiveReview=()=>{archiveDraft=null;go('hud')}
commands.confirmArchive=()=>{
  const records=archiveReviewFiles(),date=new Date().toLocaleDateString('sv-SE')
  if(!records.length)return
  resetArchive()
  for(const record of records){
    if(record.file){
      const index=workIslandFiles.indexOf(record.file)
      if(index>=0)workIslandFiles.splice(index,1)
      organizeSelected.delete(record.file)
    }
    detachInventory(record.id)
    archiveEntries.set(record.id,{...record,date})
    archiveSelection.add(record.id)
  }
  while(history.at(-1)?.view==='item'&&archiveSelection.has(history.at(-1).selectedItem))history.pop()
  archiveDraft=null
  go('archive',true)
  toast('Saved in the island archive.')
}
commands.restoreArchive=destination=>{
  const records=[...archiveSelection].map(id=>archiveEntries.get(id)),toPockets=destination==='pockets'
  const keyboard=document.activeElement?.matches(':focus-visible')
  if(!records.length)return
  const targets=new Map()
  for(const record of records){
    const holder=toPockets?'bag':record.holder
    targets.set(holder,(targets.get(holder)||0)+1)
  }
  for(const [holder,amount] of targets){
    const place=inventoryBoxes.get(holder)
    const free=holder==='bag'?pockets.slice(0,values.pocket_slots).filter(id=>!id).length:
      place?inventorySpec(holder).capacity-place.length:Infinity
    if(amount>free){archiveError=holder==='bag'?'Numbered pocket slots are full. Free a slot or add one.':`${pocketTitle(holder)} has no room for these files.`;refreshArchive();return}
  }
  for(const record of records){
    const {id,title,art,file}=record,holder=toPockets?'bag':record.holder
    if(!inventoryRecords.has(id))inventoryRecords.set(id,{kind:({sheet:'paper',pdf:'paper'})[art]||art,name:title})
    if(holder==='bag')pockets[pockets.indexOf(null)]=id
    else if(holder==='unnumbered')unnumberedItems.push(id)
    else inventoryBoxes.get(holder)?.push(id)
    if(file){
      file.location=toPockets?'Pockets':record.place
      if(!workIslandFiles.includes(file))workIslandFiles.push(file)
    }
    archiveEntries.delete(id)
  }
  archivePage=0;commands.clearArchiveSelection()
  if(keyboard)content.querySelector('[data-act=clearArchiveSelection]').focus({preventScroll:true})
  toast(`Restored ${records.length} file${records.length===1?'':'s'}${toPockets?' to pockets':''}.`)
}
content.addEventListener('input',event=>{
  if(view!=='archive'||!event.target.matches('.archive-search'))return
  archiveQuery=event.target.value;archivePage=0;archiveError='';refreshArchive(true)
})
content.addEventListener('click',event=>{
  const row=event.shiftKey&&event.target.closest('[data-act^="pickArchive:"]')
  if(row){event.stopPropagation();pickArchivedFile(row.dataset.act.split(':')[1],true)}
})
$('main').addEventListener('click',event=>{
  if(view==='shelve'&&event.target===event.currentTarget)commands.cancelArchiveReview()
})
document.addEventListener('keydown',event=>{
  if(view==='shelve'&&event.key==='Escape'&&!modal.open&&!flyout){event.preventDefault();event.stopPropagation();commands.cancelArchiveReview();return}
  if(view!=='archive'||modal.open||flyout||event.altKey||event.metaKey)return
  const field=content.querySelector('.archive-search')
  if(event.ctrlKey&&event.key.toLowerCase()==='f'){field.focus();field.select()}
  else if(event.target===field)return
  else if(event.ctrlKey&&event.key.toLowerCase()==='a')commands.selectVisibleArchive()
  else if(event.key==='PageUp'||event.key==='PageDown')commands.archivePage(event.key==='PageUp'?-1:1)
  else return
  event.preventDefault();event.stopPropagation()
},true)
register('archive','Island archive','folder',archiveBrowser,'file restore cabinet')
register('shelve','Put files away','folder',()=>{
  const files=archiveReviewFiles(),title=archiveReviewTitle(files)
  return `<section class="archive-confirmation" role="dialog" aria-modal="true" aria-labelledby="archive-confirm-title">
    <header>${history.length?gameIcon('Back','cancelArchiveReview','back'):''}<div><h2 id="archive-confirm-title">${title}</h2><p>Island archive</p></div>
      ${gameIcon('Close    Esc','closeArchiveReview','close')}</header>
    <div class="bay-card archive-confirm-art">${files.slice(0,4).map(record=>artTile(record.art)).join('')}${files.length>4?`<span>+${files.length-4}</span>`:''}</div>
    <strong>${esc(files.length>1?'Everything you selected':files[0]?.title||'Choose files to archive.')}</strong>
    <p>Keep these files on disk. Restore them from any archive cabinet or Pockets → Archive.</p>
    <p>Open editors can still save changes to these files.</p>
    <footer>${act('Cancel','cancelArchiveReview','back')}${gameAction('Archive','confirmArchive','folder','primary','',files.length?'':'disabled')}</footer></section>`
},'archive reviewed files')
screens.get('shelve').title=()=>archiveReviewTitle(archiveReviewFiles())
group('Build','build')
const extraPieces={project_home:['Project home','house',['Homes','Studio','Sets']],room:['Quick room','house',['Homes','Sets']],
  station:['Workstation','computer',['Studio','Sets']],atelier:['Print shop','plotter',['Studio','Sets']],
  screening:['Movie night','tv',['Media','Sets']],water:['Stream','water',['Garden']],meadow:['Meadow','meadow',['Garden']]}
function compatiblePiece(id){
  const plan=savedLayouts.get(id)
  if(plan)return plan.pieces.every(piece=>compatiblePiece(piece.id))
  const spec=inventorySpec(id)
  if(spec.locations&&!spec.locations.includes(values.location))return false
  if(id==='moon_habitat'&&values.lunar==='cabin')return false
  if(awayFromIsland()&&(spec.yard||['project_home','water','meadow'].includes(id)))return false
  return values.christmas||catalog.find(piece=>piece[0]===inventoryKind(id))?.[2]!=='Christmas'
}
const reservedPocket=()=>`<button disabled class="choice pocket" aria-label="Reserved in another location" ${tooltipAttr('Reserved in another location')}>${icon('lock')}</button>`
const sharedGroup='shared.harbor-workshop'
const sharedPieces=[['shared.harbor-workshop.bench','Boardwalk bench',sharedGroup],
  ['shared.harbor-workshop.gateway','Carved gateway',sharedGroup]]
const buildPieces=[...catalog,...sharedPieces]
const buildGroups=()=>[...(awayFromIsland()?[locationName()]:[]),...gameData.buildCategories,...(values.christmas?['Christmas']:[]),sharedGroup]
  .filter(group=>group==='Sets'||buildPieces.some(([id,,section])=>group===section&&compatiblePiece(id)))
const groupTitle=group=>group===sharedGroup?'Harbor Workshop':awayFromIsland()&&group==='Homes'?'Rooms':group
const buildPins=new Set()
// The CSS file lives one directory below the offline HTML entry point.
body.style.setProperty('--build-home-atlas',`url("${new URL(gameData.buildHomeArt,document.baseURI).href}")`)
let catalogGroup='Homes',catalogQuery=''
const buildTitle=id=>savedLayouts.get(id)?.name||extraPieces[id]?.[0]||sharedPieces.find(([kind])=>kind===id)?.[1]||pocketTitle(id)
function buildArt(id){
  if(savedLayouts.has(id))return pocketArt(savedLayouts.get(id).icon)
  if(id.startsWith('shared.'))return artTile('case',0)
  if(awayFromIsland()&&id==='room')return artTile('door')
  if(gameData.office.kinds.includes(id)||gameData.moon.kinds.includes(id))return artTile(id,builderState.finish)
  const column=({project_home:builderState.homePlan,room:3,house:4})[id]
  if(column===undefined)return pocketArt(extraPieces[id]?.[1]||id)
  return `<span class="build-piece-art" aria-hidden="true" style="background-position:${column*25}% ${builderState.finish*20}%"></span>`
}
function buildEntries(group){
  if(group==='Pins')return [...buildPins].filter(compatiblePiece)
  const extra=Object.keys(extraPieces).filter(id=>group==='Find'||extraPieces[id][2].includes(group))
  const regular=buildPieces.filter(([id,,section])=>(group==='Find'?buildGroups().includes(section):group===section)&&!extraPieces[id]).map(([id])=>id)
  return [...(group==='Sets'||group==='Find'?[...savedLayouts.keys()]:[]),...extra,...regular].filter(compatiblePiece)
}
function buildPinTip(id){
  const help=gameData.buildHomeHelp[id]
  return buildTitle(id)+'\nRight-click or Shift + F10 to '+(buildPins.has(id)?'unpin':'pin')+(help?'\n'+help:'')
}
function buildTile(id){
  const label=buildTitle(id),pinned=buildPins.has(id)
  const tags=id==='room'&&awayFromIsland()?'walls floor windows door':gameData.buildSearch[id]||inventorySpec(id).search||''
  const active=view==='builder'&&builderState.piece===id&&builderState.mode!=='move'
  const terms=[label,id.replaceAll('_',' '),id.startsWith('shared.')?groupTitle(sharedGroup):'',tags].join(' ')
  const tip=buildPinTip(id)
  return `<button class="choice gameplay-tile" data-act="place:${id}" data-build-piece="${id}" data-search="${esc(terms)}" ${pinned?'data-pinned':''} ${tooltipAttr(tip)} aria-label="${esc(label)}" aria-pressed="${active}">${buildArt(id)}<span>${esc(label)}</span>${pinned?'<i class="build-pin">'+icon('pin')+'</i>':''}</button>`
}
register('build','Build catalog','build',()=>{
  const groups=buildGroups()
  if(!groups.includes(catalogGroup))catalogGroup=groups[0]
  const tabs=groups.map(group=>gameAction(groupTitle(group),'buildSection:'+group,'',group===catalogGroup?'primary':'','',`aria-pressed="${group===catalogGroup}"`)).join('')
  return `<div class="gameplay-panel gameplay-catalog"><div class="gameplay-scroll">
    <div class="catalog-tabs" role="group" aria-label="Build categories">${tabs}</div>
    ${search('Find in '+groupTitle(catalogGroup),'buildCatalog',catalogQuery)}
    <div class="gameplay-grid">${buildEntries(catalogGroup).map(buildTile).join('')}</div>
    <p class="bay-empty" hidden>No matching pieces. Try a shorter name.</p></div>
    ${actions(to('my_layouts','Layouts','grid'),act('Build tools','startBuilder','sliders','primary'))}</div>`
})
screens.get('build').title='Build catalog'
commands.buildSection=group=>{
  if(group===catalogGroup)return
  catalogGroup=group
  const sheet=content.querySelector('.gameplay-catalog')
  for(const tab of sheet.querySelectorAll('.catalog-tabs button')){
    const selected=tab.dataset.act==='buildSection:'+group
    tab.classList.toggle('primary',selected)
    tab.setAttribute('aria-pressed',selected)
  }
  const field=sheet.querySelector('[data-filter=buildCatalog]')
  field.value=''
  field.placeholder='Find in '+groupTitle(group)
  field.setAttribute('aria-label',field.placeholder)
  sheet.querySelector('.gameplay-grid').innerHTML=buildEntries(group).map(buildTile).join('')
  filterBuild(field)
}
function filterBuild(field){
  const str=field.value.trim().toLowerCase().replaceAll('_',' ')
  const words=str.split(/\s+/)
  const area=field.closest('.gameplay-catalog,.builder-tray')
  const tiles=[...area.querySelectorAll('[data-build-piece]')]
  for(const tile of tiles)tile.hidden=!words.every(word=>tile.dataset.search.toLowerCase().includes(word))
  const list=area.querySelector('.builder-pieces')
  if(list&&str){
    const rank=tile=>{
      const title=tile.getAttribute('aria-label').toLowerCase(),id=tile.dataset.buildPiece.replaceAll('_',' ')
      if(title===str)return 0
      if(title.endsWith(' '+str))return 1
      if(id===str)return 2
      if(title.includes(str))return 3
      return 4
    }
    const empty=list.querySelector('.bay-empty')
    tiles.sort((a,b)=>rank(a)-rank(b)||a.getAttribute('aria-label').localeCompare(b.getAttribute('aria-label')))
    list.append(...tiles,empty)
  }
  const empty=area.querySelector('.bay-empty')
  if(empty)empty.hidden=tiles.some(tile=>!tile.hidden)
  if(field.dataset.filter==='buildCatalog')catalogQuery=field.value
  else builderState.query=field.value
}
function toggleBuildPin(e){
  const button=e.target.closest('[data-build-piece]')
  if(!button||e.defaultPrevented)return
  e.preventDefault()
  const id=button.dataset.buildPiece
  if(buildPins.has(id))buildPins.delete(id)
  else buildPins.add(id)
  if(view==='builder'&&builderState.group==='Pins'){
    const list=button.parentElement
    const focus=button.nextElementSibling?.matches('button')?button.nextElementSibling:button.previousElementSibling
    const focused=button===document.activeElement
    button.remove()
    list.querySelector('.bay-empty').hidden=!!list.querySelector('[data-build-piece]')
    if(focused)(focus||world.querySelector('[data-act="builderGroup:Pins"]'))?.focus()
    return
  }
  button.toggleAttribute('data-pinned',buildPins.has(id))
  button.dataset.tooltip=buildPinTip(id)
  button.querySelector('.build-pin')?.remove()
  if(buildPins.has(id))button.insertAdjacentHTML('beforeend','<i class="build-pin">'+icon('pin')+'</i>')
}
document.addEventListener('contextmenu',toggleBuildPin)
document.addEventListener('keydown',e=>{
  const field=e.target
  if(!e.repeat&&appContextKey(e)&&field.matches('[data-build-piece]')){toggleBuildPin(e);return}
  if(e.key==='Enter'&&['buildCatalog','buildTray','pockets'].includes(field.dataset.filter)){
    e.preventDefault()
    e.stopPropagation()
    const panel=field.closest('.gameplay-panel,.builder-tray')
    panel.querySelector('[data-search]:not([hidden])')?.click()
  }
},true)
const builderState={mode:'select',group:'Homes',formerGroup:'Homes',piece:'',selection:null,groupSelection:[],angle:0,finish:0,lift:0,only:false,
  open:true,hideRoofs:true,query:'',width:4,depth:4,roof:true,brush:0,paint:[
    {id:'desk',x:69,y:55,angle:0,finish:0,backdrop:true},{id:'tv',x:23,y:64,angle:0,finish:0,backdrop:true},
    {id:'trunk',x:35,y:66,angle:0,finish:0,backdrop:true}
  ],undo:[],redo:[],target:null,targetSurface:'',homePlan:0,homePlot:0,plan:null,planFinish:null,parcel:''}
// Keep each floor's sample placements and undo history with that floor.
const placedByArea=new Map()
const locationVisits=new Map()
function switchLocation(next,floor,lunar,instance=next===values.location?values.locationInstance:next==='island'?'island-0':next){
  const area=()=>values.locationInstance+'-'+(inOffice()?values.officeFloor:onMoon()&&values.lunar==='cabin'?'cabin':'ground')
  const moved=instance!==values.locationInstance
  if(moved)locationVisits.set(values.locationInstance,{officeFloor:values.officeFloor,lunar:values.lunar==='rover'?'landing':values.lunar,
    officeCurtains1:values.officeCurtains1,officeCurtains2:values.officeCurtains2})
  const visit=moved?locationVisits.get(instance):values
  floor=floor??visit?.officeFloor??1
  lunar=lunar??visit?.lunar??'landing'
  if(!moved&&next===values.location&&floor===values.officeFloor&&lunar===values.lunar)return
  const {paint,undo,redo}=builderState
  placedByArea.set(area(),{paint,undo,redo,ground:new Map(groundItems)})
  Object.assign(values,{location:next,locationInstance:instance,officeFloor:floor,lunar,
    officeCurtains1:visit?.officeCurtains1??true,officeCurtains2:visit?.officeCurtains2??true})
  const saved=placedByArea.get(area())
  clearBuild()
  catalogQuery=''
  catalogGroup=buildGroups()[0]
  Object.assign(builderState,{group:catalogGroup,formerGroup:catalogGroup,query:'',roof:!awayFromIsland(),
    paint:saved?.paint||[],undo:saved?.undo||[],redo:saved?.redo||[]})
  groundItems.clear()
  for(const [id,pose] of saved?.ground||[])groundItems.set(id,pose)
  if(held>=0&&!compatiblePiece(pockets[held]))held=-1
}
function clearBuild(){
  Object.assign(builderState,{mode:'select',piece:'',selection:null,groupSelection:[],angle:0,lift:0,only:false,target:null,targetSurface:'',targetAlt:false,targetFine:false,manualAngle:false,plan:null,planFinish:null,parcel:''})
}
const sampleTerrain=()=>builderState.paint.filter(piece=>piece.terrain)
function terrainStamp(id,x,y){
  const size=[1,3,5][builderState.brush]
  return {id,x,y,finish:builderState.finish,width:4*size,depth:6*size,terrain:true}
}
function terrainTags(stamp){
  if(stamp.id==='water')return stamp.finish>=3?['water','crossing']:['water']
  return ['dry',stamp.id==='meadow'?'soil':stamp.id]
}
function terrainArt(){
  return sampleTerrain().map(stamp=>{
    const token={water:stamp.finish>=3?'draw_paint_4':'bay_outer_surf',meadow:'draw_paint_3',path:'draw_paint_2',floor:'draw_paint_4'}[stamp.id]
    return `<span class="terrain-stamp" aria-hidden="true" style="--terrain-x:${stamp.x}%;--terrain-y:${stamp.y}%;--terrain-width:${stamp.width}%;--terrain-depth:${stamp.depth}%;--terrain-color:${gameplayColor('chart.'+token)}"></span>`
  }).join('')
}
function sampleFootprint(item){
  const [width,depth]=item.packed?[.48,.38]:inventorySpec(item.id).size||[1,1]
  const angle=(item.angle||0)*Math.PI/180
  const sin=Math.abs(Math.sin(angle)),cos=Math.abs(Math.cos(angle))
  return {x:item.x,y:item.y,width:(width*cos+depth*sin)*4,depth:(width*sin+depth*cos)*6}
}
function sampleOverlap(a,b){
  return Math.abs(a.x-b.x)<(a.width+b.width)/2&&Math.abs(a.y-b.y)<(a.depth+b.depth)/2
}
function sampleRejection(item,tags){
  if(!compatiblePiece(item.id))return 'This piece belongs in another location.'
  const rule=inventorySpec(item.id).placement||{allow:['dry','tabletop']}
  const food=rule.allow.length===1&&rule.allow[0]==='tabletop'
  const allowed=item.packed&&!food?['dry']:rule.allow
  if(allowed.some(tag=>tags.includes(tag))&&!rule.exclude?.some(tag=>tags.includes(tag)))return ''
  const name=buildTitle(item.id)
  if(food)return 'Set '+name+' on a table or shelf.'
  if(tags.includes('crossing'))return 'Keep water crossings clear of '+name+'.'
  if(tags.includes('water'))return name+' cannot be placed in water.'
  if(allowed.includes('soil'))return name+' needs soil. Choose lawn or meadow.'
  return name+' cannot be placed on this surface.'
}
function samplePlacementIssue(item){
  if(item.on)return sampleRejection(item,['tabletop'])
  const footprint=sampleFootprint(item)
  for(const stamp of sampleTerrain().toReversed()){
    if(!sampleOverlap(footprint,stamp))continue
    const issue=sampleRejection(item,terrainTags(stamp))
    if(issue)return issue
    if(Math.abs(item.x-stamp.x)+footprint.width/2<=stamp.width/2&&Math.abs(item.y-stamp.y)+footprint.depth/2<=stamp.depth/2)break
  }
  if(builderState.paint.some(piece=>inventorySpec(piece.id).under&&piece!==builderState.selection&&sampleOverlap(footprint,sampleFootprint(piece)))){
    return sampleRejection(item,['dry','cover'])
  }
  return sampleRejection(item,['dry',awayFromIsland()?'floor':'soil'])
}
function sampleBrushIssue(stamp){
  const objects=[...builderState.paint,...[...groundItems].map(([id,pose])=>({id,...pose}))]
  for(const piece of objects){
    if(piece.terrain||piece.on||!sampleOverlap(stamp,sampleFootprint(piece)))continue
    const issue=sampleRejection(piece,terrainTags(stamp))
    if(issue)return issue
  }
  return ''
}
function builderWallFace(id){
  return ['wall','window'].includes(inventoryKind(id))||inventorySpec(id).stroke==='wall'
}
function wallFurniture(){
  const {piece,mode,groupSelection,plan,lift}=builderState
  const spec=inventorySpec(piece)
  return ['place','move'].includes(mode)&&groupSelection.length<=1&&!plan&&!lift&&spec.size&&
    !['small','wall','segment','roof','room','yard','walk','under','file'].some(flag=>spec[flag])
}
function builderFloorPose(x,y,on='',alt=false,fine=false){
  const {piece,angle,selection,manualAngle}=builderState
  const pose={x,y,angle}
  const reach=gameplayStock('builder.grid.wall_snap_distance')
  if(!reach||on||alt||manualAngle||!wallFurniture())return pose
  const spec=inventorySpec(piece)
  const step=fine?'shift_spacing':['coarse_spacing','normal_spacing','fine_spacing'][values.snap]
  const spacing=gameplayStock('builder.grid.'+step)
  let nearest=Infinity
  for(const wall of builderState.paint){
    if(wall===selection||!builderWallFace(wall.id))continue
    const panel=inventorySpec(wall.id)
    const yaw=wall.angle*Math.PI/180
    const tangent=[Math.cos(yaw),Math.sin(yaw)],normal=[-tangent[1],tangent[0]]
    const dx=(x-wall.x)/4,dy=(y-wall.y)/6
    const along=dx*tangent[0]+dy*tangent[1],across=dx*normal[0]+dy*normal[1]
    if(Math.abs(along)>panel.size[0]/2)continue
    const gap=Math.abs(across)-panel.size[1]/2
    const depth=spec.size[1]/2+.025
    if(gap < -reach||gap > depth+reach||Math.abs(gap)>=nearest)continue
    nearest=Math.abs(gap)
    const side=across<0?-1:1
    const flush=(panel.size[1]/2+depth)*side
    const snapped=Math.round(along/spacing)*spacing
    Object.assign(pose,{x:wall.x+(tangent[0]*snapped+normal[0]*flush)*4,y:wall.y+(tangent[1]*snapped+normal[1]*flush)*6,
      angle:(wall.angle+(side<0?180:0)+540)%360-180,snapped:true})
  }
  return pose
}
function builderTarget(){
  const {target,targetSurface,targetAlt,targetFine}=builderState
  return builderFloorPose(...(target||[50,53]),targetSurface,targetAlt,targetFine)
}
function builderIssue(x,y,on='',angle=builderState.angle){
  const {piece,mode}=builderState
  if(!piece||inventorySpec(piece).wall&&!on)return ''
  if(mode==='brush')return sampleBrushIssue(terrainStamp(piece,x,y))
  return samplePlacementIssue({id:piece,x,y,angle,on})
}
commands.buildParcel=id=>{
  const parcel=groundItems.get(id)
  if(!parcel?.packed)return
  clearBuild()
  Object.assign(builderState,{parcel:id,piece:id,only:true,mode:'move',angle:parcel.angle,target:[parcel.x,parcel.y]})
  history.length=0
  go('builder',true)
}
commands.startBuilder=()=>{
  clearBuild()
  builderState.group=buildGroups().includes(catalogGroup)?catalogGroup:'Homes'
  builderState.hideRoofs=true
  history.length=0
  go('builder',true)
}
commands.openBuildCatalog=()=>{
  catalogGroup=buildGroups().includes(builderState.group)?builderState.group:'Homes'
  catalogQuery='';go('build')
}
commands.place=id=>{
  if(!compatiblePiece(id))return
  if(savedLayouts.has(id)){commands.placeLayout(id);return}
  const only=view==='item'
  const selection=builderState.selection
  clearBuild()
  Object.assign(builderState,{piece:id,only,selection:only?selection:null,mode:only?'move':id==='room'?'room':inventorySpec(id).paint?'brush':'place'})
  if(view!=='builder'){
    if(!only)builderState.group=extraPieces[id]?.[2][0]||buildPieces.find(piece=>piece[0]===id)?.[2]||builderState.group
    history.length=0
    go('builder',true)
  }else redraw()
}
commands.builderGroup=group=>{
  if(group==='Find'&&builderState.group!=='Find')builderState.formerGroup=builderState.group
  builderState.group=group
  builderState.query=''
  builderState.open=true
  clearBuild()
  redraw()
  if(group==='Find')world.querySelector('input[data-filter=buildTray]')?.focus()
}
commands.builderTool=mode=>{
  if(mode==='move'&&!builderState.selection)return
  if(mode==='select'){clearBuild();redraw();return}
  builderState.piece=mode==='move'?builderState.selection.id:''
  if(mode==='move')builderState.angle=builderState.selection.angle
  builderState.mode=mode
  builderState.manualAngle=false
  redraw()
}
commands.buildHistory=action=>{
  const undo=action==='undo',from=undo?builderState.undo:builderState.redo,to=undo?builderState.redo:builderState.undo
  if(!from.length)return
  to.push(builderSnapshot())
  const state=from.pop()
  builderState.paint=state.pieces
  pockets.splice(0,pockets.length,...state.pockets)
  unnumberedItems.splice(0,unnumberedItems.length,...state.unnumbered)
  groundItems.clear()
  for(const [id,position] of state.ground)groundItems.set(id,position)
  held=state.held
  clearBuild();redraw()
}
const builderSnapshot=()=>({pieces:structuredClone(builderState.paint),pockets:[...pockets],unnumbered:[...unnumberedItems],ground:[...groundItems],held})
function rememberBuild(){builderState.undo.push(builderSnapshot());builderState.redo.length=0}
commands.buildDone=()=>{clearBuild();go('hud')}
commands.buildCancel=()=>{if(builderState.only)commands.buildDone();else{clearBuild();redraw()}}
function setBuildSelection(pieces){
  const ids=new Set(pieces.map(piece=>piece.id))
  builderState.groupSelection=pieces.filter(piece=>!ids.has(piece.on))
  builderState.selection=builderState.groupSelection[0]||null
}
commands.builderSelectAll=()=>{
  if(builderState.only)return
  clearBuild()
  setBuildSelection(builderState.paint.filter(piece=>!piece.terrain))
  redraw()
}
function buildFinishTargets(){
  const selected=new Set(builderState.groupSelection)
  const supports=new Set(builderState.groupSelection.map(piece=>piece.id))
  return builderState.paint.filter(piece=>(selected.has(piece)||supports.has(piece.on))&&
    !inventorySpec(piece.id).file&&!['link','code_pin'].includes(inventoryKind(piece.id))&&!piece.id.startsWith('shared.'))
}
commands.repaintBuildSelection=value=>{
  const finish=Number(value),pieces=buildFinishTargets().filter(piece=>piece.finish!==finish)
  if(!pieces.length)return
  rememberBuild()
  for(const piece of pieces)piece.finish=finish
  redraw()
  world.querySelector(`[data-act="repaintBuildSelection:${finish}"]`)?.focus({preventScroll:true})
}
let buildGroupSerial=0
commands.groupBuildSelection=()=>{
  const pieces=builderState.groupSelection
  if(pieces.length<2)return
  if(!pieces.every(piece=>piece.on===pieces[0].on)){toast('Keep the group together, or ungroup it first.');return}
  rememberBuild()
  const same=pieces[0].group&&pieces.every(piece=>piece.group===pieces[0].group)
  const group=same?'':++buildGroupSerial
  for(const piece of pieces)piece.group=group
  redraw()
}
function builderBack(){
  if(builderState.only){commands.buildDone();return true}
  if(builderState.mode!=='select'||builderState.selection){commands.buildCancel();return true}
  if(builderState.group==='Find'){commands.builderGroup(builderState.formerGroup);return true}
  return false
}
commands.buildAngle=n=>{
  builderState.angle=(builderTarget().angle+Number(n)+360)%360
  builderState.manualAngle=true
  redraw()
}
commands.buildLift=n=>{builderState.lift=Math.max(0,builderState.lift+Number(n)/100);redraw()}
commands.buildFinish=n=>{
  if(builderState.plan)builderState.planFinish=Number(n)
  else builderState.finish=Number(n)
  redraw()
}
commands.buildSnap=()=>{values.snap=(values.snap+1)%3;redraw()}
commands.builderRoofs=()=>{if(awayFromIsland())return;builderState.hideRoofs=!builderState.hideRoofs;redraw()}
commands.buildRoomRoof=()=>{builderState.roof=!builderState.roof;redraw()}
commands.buildBrush=()=>{builderState.brush=(builderState.brush+1)%3;redraw()}
commands.buildSize=(axis,n)=>{builderState[axis]=Math.max(2,Math.min(10,builderState[axis]+Number(n)));redraw()}
commands.buildFold=()=>{builderState.open=!builderState.open;redraw()}
commands.buildHomePlan=n=>{builderState.homePlan=(builderState.homePlan+Number(n)+gameData.homePlans.length)%gameData.homePlans.length;redraw()}
commands.buildFindPlot=()=>{
  const sites=[[50,54],[34,50],[62,61]]
  builderState.homePlot=(builderState.homePlot+1)%sites.length
  builderState.target=sites[builderState.homePlot]
  redraw()
}
commands.buildAtCenter=()=>placeBuildPiece(...(builderState.target||[50,53]))
function selectBuildPiece(i,extend=false){
  const piece=builderState.paint[+i]
  const members=piece.group&&builderState.mode==='select'?builderState.paint.filter(item=>item.group===piece.group):[piece]
  if(extend){
    const selected=builderState.groupSelection
    setBuildSelection(selected.includes(piece)?selected.filter(item=>!members.includes(item)):[...new Set([...selected,...members])])
  }else setBuildSelection(members)
  if(builderState.mode==='erase'){commands.builderRemove();return}
  if(builderState.mode==='lift'){commands.buildPocket();return}
  if(builderState.mode==='paint'){
    rememberBuild()
    builderState.selection.finish=builderState.finish
    builderState.selection=null
  }
  redraw()
}
commands.builderSelect=i=>selectBuildPiece(i)
function placeBuildPiece(x,y,on='',alt=false,fine=false){
  const {mode,piece,selection,finish,only,plan,planFinish,parcel}=builderState
  if(view==='tutorial'&&tutorialBuilding){
    clearBuild()
    tutorialBuilding=false
    if(tourId()==='parcel'){
      tourDrop={x,y}
      tourDone('The chair fits here. Click Put away to clear the practice chair.')
    }else{
      tourDone('You placed a plant. Open Builder any time to add trees, furniture and more.')
    }
    return
  }
  const pose=builderFloorPose(x,y,on,alt,fine)
  x=pose.x
  y=pose.y
  const angle=pose.angle
  const issue=builderIssue(x,y,on,angle)
  if(issue){toast(issue);return}
  rememberBuild()
  if(mode==='move'&&selection){
    const radians=angle*Math.PI/180,cos=Math.cos(radians),sin=Math.sin(radians)
    const moving=builderState.groupSelection.map(item=>{
      const dx=item.x-selection.x,dy=item.y-selection.y
      return {...item,x:x+dx*cos-dy*sin,y:y+dx*sin+dy*cos,angle:(item.angle+angle)%360,on}
    })
    builderState.paint=builderState.paint.filter(item=>!builderState.groupSelection.includes(item)).concat(moving)
    clearBuild()
  }else if(plan)builderState.paint.push(...layoutPieces(plan,x,y,angle,planFinish))
  else if(mode==='brush'){
    const stamp=terrainStamp(piece,x,y)
    builderState.paint=builderState.paint.filter(old=>!old.terrain||Math.abs(x-old.x)>=stamp.width/2||Math.abs(y-old.y)>=stamp.depth/2)
    builderState.paint.push(stamp)
  }else builderState.paint.push({id:mode==='move'?piece:createPlacedContainer(piece),x,y,angle,finish,on,fromParcel:!!parcel||selection?.fromParcel})
  if(parcel)groundItems.delete(parcel)
  const slot=pockets.indexOf(piece)
  if(only&&slot>=0){pockets[slot]=null;if(held===slot)held=-1}
  if(only&&unnumberedItems.includes(piece))unnumberedItems.splice(unnumberedItems.indexOf(piece),1)
  if(mode==='place')builderState.manualAngle=false
  if(only)commands.buildDone()
  else redraw()
}
function placeOnIsland(event,ground){
  const box=ground.getBoundingClientRect(),x=(event.clientX-box.left)/box.width*100,y=(event.clientY-box.top)/box.height*100
  if(builderState.piece&&(!event.detail||x>18&&x<82&&y>20&&y<80))placeBuildPiece(event.detail?x:50,event.detail?y:52,'',event.altKey,event.shiftKey)
  else if(builderState.mode==='scrub'){
    const stamp=sampleTerrain().findLast(tile=>Math.abs(x-tile.x)<tile.width/2&&Math.abs(y-tile.y)<tile.depth/2)
    if(stamp){rememberBuild();builderState.paint.splice(builderState.paint.indexOf(stamp),1);redraw()}
  }
  else if(builderState.mode==='select'&&builderState.selection){setBuildSelection([]);redraw()}
}
let packedTabletopSerial=0
commands.builderRemove=(record=true)=>{
  const pieces=builderState.groupSelection
  if(!pieces.length)return
  if(record&&pieces.some(piece=>inventorySpec(piece.id).file||inventoryBoxes.get(piece.id)?.length)){
    toast('Put files in your pockets or empty the container before removing it.');return
  }
  const surfaces=pieces.filter(({id})=>{
    const spec=inventorySpec(id)
    return spec.surface&&!spec.capacity&&!spec.shelves
  }).map(piece=>piece.id)
  const tabletop=record?builderState.paint.filter(piece=>surfaces.includes(piece.on)):[]
  if(record)rememberBuild()
  builderState.paint=builderState.paint.filter(piece=>!pieces.includes(piece)&&!tabletop.includes(piece))
  for(const piece of tabletop){
    let id=piece.id
    if(storedIn(id)){
      id='packed-tabletop-'+ ++packedTabletopSerial
      inventoryRecords.set(id,{kind:inventoryKind(piece.id),name:pocketTitle(piece.id)})
    }
    const slot=pockets.slice(0,values.pocket_slots).indexOf(null)
    if(slot<0)unnumberedItems.push(id)
    else pockets[slot]=id
  }
  clearBuild();redraw()
  if(tabletop.length)toast('Moved tabletop items to your pockets.','bag')
}
world.addEventListener('click',e=>{
  const item=e.target.closest('[data-act^="builderSelect:"]')
  if(item?.dataset.surface==='tabletop'&&builderState.piece&&inventorySpec(builderState.piece).small&&!e.altKey){
    const target=builderState.paint[+item.dataset.act.split(':')[1]]
    e.stopPropagation();placeBuildPiece(target.x,target.y,target.id);return
  }
  if(item&&e.shiftKey&&builderState.mode==='select'){
    e.stopPropagation();selectBuildPiece(item.dataset.act.split(':')[1],true);return
  }
  if(e.target.matches('.builder-ground'))placeOnIsland(e,e.target)
  else if(item?.hasAttribute('data-wall-face')&&wallFurniture()){
    e.stopPropagation()
    placeOnIsland(e,world.querySelector('.builder-ground'))
  }
})
function updateBuilderTarget(){
  const {x,y,angle,snapped}=builderTarget()
  const piece=world.querySelector('.build-preview'),instruction=world.querySelector('.builder-instruction')
  if(!piece||!instruction)return
  piece.style.setProperty('--target-x',x+'%')
  piece.style.setProperty('--target-y',y+'%')
  piece.style.setProperty('--turn',angle+'deg')
  const rotation=world.querySelector('.build-adjust[aria-label="Rotation"] output')
  if(rotation)rotation.value=angle+'°'
  const issue=builderIssue(x,y,builderState.targetSurface,angle)
  piece.toggleAttribute('data-blocked',!!issue)
  instruction.toggleAttribute('data-blocked',!!issue)
  const message=issue||builderInstruction(snapped)
  if(instruction.textContent!==message)instruction.textContent=message
}
world.addEventListener('pointermove',e=>{
  if(view!=='builder'||!builderState.piece)return
  const table=e.altKey?null:e.target.closest('[data-surface=tabletop]')
  const wall=wallFurniture()&&e.target.closest('[data-wall-face]')
  if(!e.target.matches('.builder-ground')&&!table&&!wall)return
  const rect=world.querySelector('.builder-ground').getBoundingClientRect()
  const target=table&&inventorySpec(builderState.piece).small?builderState.paint[+table.dataset.act.split(':')[1]]:null
  const x=target?.x??(e.clientX-rect.left)/rect.width*100,y=target?.y??(e.clientY-rect.top)/rect.height*100
  builderState.target=[x,y]
  builderState.targetSurface=target?.id||''
  builderState.targetAlt=e.altKey
  builderState.targetFine=e.shiftKey
  updateBuilderTarget()
})
for(const type of ['keydown','keyup'])document.addEventListener(type,e=>{
  if(view!=='builder'||!builderState.target||!['Alt','Shift'].includes(e.key))return
  builderState.targetAlt=e.altKey
  builderState.targetFine=e.shiftKey
  updateBuilderTarget()
})
register('builder','Builder','build',null,'rotate move place snap tools')
register('build_tools','Build tools','build',()=>actions(act('Builder','startBuilder','build','primary'),to('build','Build catalog','build')))
const deliveryTypes={photo:'Photographs',tape:'Videos',disc:'Audio',code:'Code',paper:'Documents',model:'3D models',archive:'Other files',link:'Web links'}
const sorterPlaces=[['trunk',25,48],['plotter',43,48],['nas',58,65],['shelf',73,50]]
const sorterRoutes={photo:'plotter',code:'nas',model:'nas',paper:'shelf'}
const deliveryTitle=()=>`Send ${deliveryTypes[sorterKind].toLowerCase()} to…`
const wirePrompt='Move with WASD, then click a place to connect.'
let sorterKind='photo',sorterAutomatic=true,sorterReceives=false,wirePan=[0,0],wireCursor=null,wireFrame=0
const sorterPlacesFor=kind=>sorterPlaces.filter(([id])=>inventoryAccepts(id,kind))
const sorterCount=id=>{
  const used=inventoryBoxes.get(id)?.length||0,capacity=inventorySpec(id).capacity
  return `<span class="sink-tag ${used>=capacity?'alert':'ready'}">${used} / ${capacity}</span>`
}
register('machine','Post sorter','settings',()=>{
  const tray=inventoryBoxes.get('sorter')
  return `<div class="sorter-overview bay-card">${artTile('sorter')}<div><strong>The Bindery</strong>${hint(sorterReceives?'Drops and downloads arrive here':'Drops and downloads go to Pockets')}</div>${act(sorterReceives?'Use pockets':'Receive here','sorterInbox','download')}</div>
    <div class="row sorter-heading"><h3>Delivery routes</h3><span class="sink-tag">${tray.length} in tray</span>${act(sorterAutomatic?'Sort on arrival':'Sort by hand','sorterAutomatic',sorterAutomatic?'check':'pointer')}</div>
    <div class="sorter-list">${Object.entries(deliveryTypes).map(([kind,label])=>{
      const destination=sorterRoutes[kind],linked=destination&&sorterPlacesFor(kind).some(([id])=>id===destination)
      return `<div class="bay-card sorter-row">${artTile(kind)}<strong>${label}</strong>${glyph('forward')}
        <div class="sorter-destination">${linked?`${pocketArt(destination)}<b>${esc(pocketTitle(destination))}</b>${sorterCount(destination)}`:hint(destination?'Missing destination':'No connection')}</div>
        ${act(linked?'Change':'Connect',`chooseDelivery:${kind}:route`)}${gameIcon('Pick a destination in the world',`chooseDelivery:${kind}:wire`,'pointer')}</div>`
    }).join('')}</div>
    <div class="actions sorter-footer">${gameIcon('Item options','item:sorter','more')}${act('Tray','openStorage:sorter','folder')}${act('Import','sorterImport','download')}${button('Sort tray',`data-act="sortTray" ${tray.length?'':'disabled'}`,'send','primary')}</div>`
},'sorter delivery routes tray')
commands.sorterAutomatic=()=>{sorterAutomatic=!sorterAutomatic;redraw()}
commands.sorterInbox=()=>{sorterReceives=!sorterReceives;redraw()}
commands.sorterImport=()=>commands.storageImport('', 'sorter')
commands.sortTray=()=>{
  for(const id of [...inventoryBoxes.get('sorter')]){
    const destination=sorterRoutes[inventoryKind(id)]
    if(destination&&inventoryBoxes.get(destination)?.length<inventorySpec(destination).capacity)moveInventory(id,destination)
  }
  redraw()
}
commands.chooseDelivery=(kind,page)=>{sorterKind=kind;go(page)}
commands.swapDelivery=page=>go(page,true)
commands.connectDelivery=(id='')=>{
  if(id&&!sorterPlacesFor(sorterKind).some(([place])=>place===id))return
  if(id)sorterRoutes[sorterKind]=id
  else delete sorterRoutes[sorterKind]
  if(history.at(-1)?.view==='machine')back()
  else go('machine',true)
  toast(id?'Connected · '+pocketTitle(id):'Disconnected','link')
}
register('route','Choose a delivery destination','send',()=>`<div class="sorter-list delivery-list">${sorterPlacesFor(sorterKind).sort(([a],[b])=>pocketTitle(a).localeCompare(pocketTitle(b))).map(([id])=>
  `<div class="bay-card sorter-row">${pocketArt(id)}<div><strong>${esc(pocketTitle(id))}</strong>${hint(id==='trunk'?'Island':'The Bindery')}</div>${sorterCount(id)}${gameIcon('Connect to '+pocketTitle(id),`connectDelivery:${id}`,'send')}</div>`).join('')}</div>
  <div class="actions sorter-footer">${act('Disconnect','connectDelivery','close')}${act('Pick on island','swapDelivery:wire','pointer')}</div>`,'sorter compatible containers all places')
register('wire','Pick a destination','link',null,'sorter connect delivery island')
function wireWorld(){
  return `<div class="sorter-wire">
    <div class="sorter-wire-places" style="--wire-x:${wirePan[0]}px;--wire-y:${wirePan[1]}px">
      <span class="sorter-wire-source" aria-hidden="true">${artTile('sorter')}</span>
      ${sorterPlaces.map(([id,x,y])=>{
        const valid=sorterPlacesFor(sorterKind).some(([place])=>place===id)
        return `<button class="sorter-wire-place" style="left:${x}%;top:${y}%" data-wire-place="${id}" ${valid?`data-act="connectDelivery:${id}"`:'aria-disabled="true"'} aria-label="${esc(pocketTitle(id))}">${pocketArt(id)}</button>`
      }).join('')}
    </div><canvas class="sorter-wire-ink" aria-hidden="true"></canvas>
    <div class="sorter-wire-header">${artTile(sorterKind)}<div><h2>${deliveryTypes[sorterKind]}  ·  Pick a destination</h2><p data-wire-hint>${wirePrompt}</p></div>
      ${act('All places','swapDelivery:route','list')}${gameIcon('Cancel','back','close')}</div>
  </div>`
}
function wireMove(key){
  const move={a:[28,0],d:[-28,0],w:[0,22],s:[0,-22]}[key]
  wirePan=wirePan.map((n,i)=>bound(n+move[i],-68,68))
  const places=world.querySelector('.sorter-wire-places')
  places.style.setProperty('--wire-x',wirePan[0]+'px');places.style.setProperty('--wire-y',wirePan[1]+'px')
}
function wirePoint(event){
  const wire=event.target.closest('.sorter-wire')
  if(!wire)return
  const target=event.target.closest('[data-wire-place]'),valid=target&&target.hasAttribute('data-act')
  const point=target?.getBoundingClientRect()
  const x=event.type==='focusin'?point?.x+point?.width/2:event.clientX
  const y=event.type==='focusin'?point?.y+point?.height/2:event.clientY
  const hint=wire.querySelector('[data-wire-hint]'),message=valid?pocketTitle(target.dataset.wirePlace)+' · Click to connect':wirePrompt
  if(hint.textContent!==message)hint.textContent=message
  wireCursor=Number.isFinite(x)&&!event.target.closest('.sorter-wire-header')?[x,y,valid]:null
  if(!wireFrame)paintWire()
}
function paintWire(time=performance.now()){
  wireFrame=0
  const wire=world.querySelector('.sorter-wire')
  if(!wire)return
  const canvas=wire.querySelector('canvas'),source=wire.querySelector('.sorter-wire-source').getBoundingClientRect()
  if(canvas.width!==innerWidth||canvas.height!==innerHeight){canvas.width=innerWidth;canvas.height=innerHeight}
  const ink=canvas.getContext('2d')
  ink.clearRect(0,0,canvas.width,canvas.height)
  if(!wireCursor)return
  const [x,y,valid]=wireCursor
  const start=[source.x+source.width/2,source.y+source.height/2]
  const steps=Math.max(1,Math.ceil(Math.hypot(x-start[0],y-start[1])/18))
  const paint=valid?token('clock-weather'):token('key'),edge=token('rim')
  const motion=values.motion?0:appliedStock('ui.motion.duration_scale')
  for(let i=0;i<steps;i++){
    const t=(i+time*motion/1000%1)/steps,px=start[0]+(x-start[0])*t,py=start[1]+(y-start[1])*t-Math.sin(t*Math.PI)*Math.min(74,steps*2)
    for(const [radius,color] of [[4.4,edge],[3.1,paint]]){
      ink.beginPath();ink.arc(px,py,radius,0,2*Math.PI);ink.fillStyle=color;ink.fill()
    }
  }
  for(const [width,color] of [[6,edge],[3,paint]]){
    ink.beginPath();ink.arc(x,y,21,0,2*Math.PI);ink.lineWidth=width;ink.strokeStyle=color;ink.stroke()
  }
  if(motion)wireFrame=requestAnimationFrame(paintWire)
}
world.addEventListener('pointermove',wirePoint)
world.addEventListener('focusin',wirePoint)
group('Media','photos')
const photoNames=gameData.album.map(([name])=>name)
register('photo','Photo viewer','photos',()=>workPhoto())
register('media','Media','play',()=>workMedia())
register('cinema','Cinema','desktop',()=>workCinema())
register('conference_tv','Conference TV','desktop',()=>workConferenceTv(),'project share screen window')
register('conference_tv_sources','Share screen','desktop',()=>workConferenceTvSources())
