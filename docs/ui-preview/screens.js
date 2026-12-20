Object.assign(values,{phoneTab:0,buildSection:0,dayPhoto:0,appFilter:0,albumFilter:0,playhead:33,monitor:0,mediaPlaying:false,volumeMedia:70,zoom:100,capGrid:false,selectedDesk:0,spot:0,meetingMic:true,screenMode:0,systemLocation:0,previewMode:0})
group('Island','island')
register('hud','Island HUD','game',null,'start game home widgets')
function phoneControls(){
  return '<div class="phone-radios">'+entry('connections',values.wifi?'Puffin Bay':'Off')+entry('bluetooth',values.bluetooth?'Cove headphones':'Off')+'</div>'+
    card('Sound',speaker('systemVolume','Device volume'),speaker('effects','Game sound effects'),actions(to('sound_detail','Footsteps & desk keys','keyboard'),act('System sound','soundPanel','volume')))+
    sub('Now playing',tracks[values.track][1],act(values.playing?'Pause':'Play','listen',values.playing?'pause':'play'))+
    links('tuner','media')+actions(to('settings','Game settings','settings'),to('system_panel','System tray','grid'))
}
commands.soundPanel=()=>{values.systemTab=1;go('system_panel')}
const recentNotices=[]
function phoneUpdates(){
  const samples=values.cleared?'':links(['worker_menu','Milo found a parcel by the pier.'],['printer_camera','Buoy stand · 68% printed'],
    ['meeting','Design review starts at 11:30.'],['backup','Your island was backed up this morning.'])
  const notices=recentNotices.map(({message})=>sub(message,'')).join('')+samples
  return sub('Notifications','Since your last visit',notices?act('Clear','notices','check'):'')+
    (notices||card('Up to date',hint('No new notifications.')))+links('codex_tasks')
}
register('phone','Phone','phone',()=>`<header class="phone-line">${badge('phone')}<div><strong>Kitt’s phone</strong><small><time data-clock></time> · <span data-dayline></span></small></div>${to('projects',desks[values.selectedDesk],'work')}</header>`+
  miniChoices('phoneTab',['Controls','Island','Updates'])+
  [phoneControls,()=>chips(['bag','camera','style','album','build','islands','meetings','devices','search','help','settings','app_library'])+links('projects','launcher','keys'),
    phoneUpdates][values.phoneTab]())
values.phoneTab=['controls','island','updates'].indexOf(gameData.phoneTab)
commands.notices=()=>{recentNotices.length=0;values.cleared=true;redraw()}
register('style','Outfits','style',()=>{
  const styles=['Citrus Post','Blueberry','Lemon Soda','Tidepool']
  return `<div class="bay-looks">${styles.map((s,i)=>`<button class="choice" data-set="style:${i}" aria-pressed="${i===values.style}"><img alt="" src="${outfits[i]}"><span>${s}</span>${i===values.style?mark:''}</button>`).join('')}</div>`+
    card('Look',pick('hair','Hair',['Auto','Chestnut','Espresso','Strawberry','Honey','Midnight','Ash','Lilac']),pick('skin','Skin tone',['Auto','Pearl','Peach','Warm','Caramel','Umber','Cocoa']),pick('hat','Headwear',['Auto','Post cap','Buns','Sprout','Sun hat','Natural']))+
    links(['plugins','Manage wearable accessories in each plugin’s settings.','Plugin settings','settings'])
},'hair skin hat outfits')
// The map reads its palette, landscape choices and starter options from the
// game bundle. Player changes stay in this preview session, like the other menus.
{
  const {landscapes,regionStyles,regionStarts}=gameData
  const palette=Object.fromEntries(config.filter(([s])=>s==='ui.palette.shared.chart').map(([,k,v])=>[k,JSON.parse(v)]))
  const islands=['bay','alpine','mist'].map((style,i)=>({style,name:regionStyles[style][0],starter:2-i}))
  let current=0,selectedIsland=0,editing=-1,terrain='coral',pin={x:50,y:66}
  const ownName=(name,index=-1)=>islands.some((island,i)=>index!==i&&island.name.toLowerCase()===name.toLowerCase())
  function defaultName(style){
    const base=regionStyles[style][0]
    if(!ownName(base))return base
    let n=2
    while(ownName(base+' '+n))n++
    return base+' '+n
  }
  const landscape=style=>`<img class="landscape" src="${landscapes[style]}" alt="" draggable="false">`
  function points(island){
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
    return `<div class="region-chart" style="--water:${fill('water')};--pin:${palette.draw_mark_7}">
      <button type="button" class="region-ground" aria-label="Drop a pin on ${esc(island.name)}" title="Click the chart or use the arrow keys to move the pin">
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
      ${points(island).map(([id,label,x,y],i)=>`<button type="button" class="region-point" data-act="landmark:${i}" style="left:${x}%;top:${y}%" aria-label="${esc(label)}" title="${esc(label)}">${artTile(id)}</button>`).join('')}
      <span class="region-pin" style="left:${pin.x}%;top:${pin.y}%" aria-hidden="true">${icon('location')}</span>
      <span class="region-north" aria-hidden="true">N</span>
    </div>`
  }
  register('islands','Your islands','travel',()=>{
    const island=islands[selectedIsland]
    const order=islands.map((_,i)=>i).sort((a,b)=>a===current?-1:b===current?1:islands[a].name.localeCompare(islands[b].name,undefined,{numeric:true}))
    const options=order.map(i=>{
      const {name,style,starter}=islands[i]
      const desks=i===0?2:Number(starter>0)
      return `<button type="button" class="choice" data-act="selectRegion:${i}" data-name="${esc(name)}" aria-pressed="${i===selectedIsland}">${landscape(style)}<span>${esc(name)}</span>${i===current?'<small class="sink-tag">You’re here</small>':''}${desks?icon('desktop')+desks:''}${i===selectedIsland?mark:''}</button>`
    }).join('')
    const buildings=selectedIsland===0?2:Number(island.starter===2)
    const computers=selectedIsland===0?2:Number(island.starter>0)
    const count=(n,label)=>n?`<span class="sink-tag">${n} ${label}${n===1?'':'s'}</span>`:''
    const caption=pin.title||(selectedIsland===current&&!pin.moved?'You’re here':'Your pin')
    const coords=[(pin.x-50)*.7,(pin.y-50)*.5].map(n=>n.toFixed(1)).join(', ')
    const edit=selectedIsland?round('data-act="editRegion"','Edit name and landscape','edit'):''
    return hint('Pick a building to go inside, choose a landmark or drop a pin.')+
      `<div class="region-nav">${act('Find island ('+islands.length+')','browseIslands','find')}${act('New island','newRegion','plus')}</div>
      <div class="region-directory" hidden><input class="sink-text" type="search" placeholder="Search islands" aria-label="Search islands" autocomplete="off">
        <p hidden>No matching islands. Try another name.</p><div class="region-results" role="group" aria-label="Your islands">${options}</div></div><div class="region-map">`+
      `<div class="region-heading"><h2>${esc(island.name)}</h2>${count(buildings,'building')}${count(computers,'computer')}${edit}</div>`+chart(island)+
      `<div class="region-footer">${icon('location')}<div aria-live="polite"><strong>${esc(caption)}</strong><p>${coords} · ${esc(island.name)}</p></div>${actions(act('Build here','travel:build','build'),act('Visit','travel','right','primary'))}</div>`+
      links('projects','my_layouts','backup')+'</div>'
  })
  commands.browseIslands=()=>{
    const button=content.querySelector('[data-act="browseIslands"]')
    const panel=content.querySelector('.region-directory'),search=panel.querySelector('input')
    const open=panel.hidden
    panel.hidden=!open
    content.querySelector('.region-map').hidden=open
    button.innerHTML=open?icon('back')+'Show map':icon('find')+'Find island ('+islands.length+')'
    if(!open){button.focus();return}
    const results=panel.querySelector('.region-results')
    search.oninput=()=>{
      const q=search.value.trim().toLowerCase()
      for(const item of results.children)item.hidden=!item.dataset.name.toLowerCase().includes(q)
      panel.querySelector('p').hidden=!!results.querySelector('button:not([hidden])')
      results.scrollTop=0
    }
    search.onkeydown=e=>{
      if(e.key==='Enter'){e.preventDefault();results.querySelector('button:not([hidden])')?.click()}
    }
    search.value=''
    search.oninput()
    search.focus()
  }
  commands.selectRegion=index=>{
    selectedIsland=Number(index)
    pin=islands[selectedIsland].landing||{x:50,y:66}
    redraw()
  }
  commands.landmark=index=>{
    const [,title,x,y]=points(islands[selectedIsland])[index]
    pin={x,y,title}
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
    const step={ArrowRight:[2,0],ArrowLeft:[-2,0],ArrowUp:[0,-2],ArrowDown:[0,2]}[e.key]
    if(step){e.preventDefault();e.stopPropagation();dropPin(pin.x+step[0],pin.y+step[1])}
  })
  commands.travel=mode=>{
    current=selectedIsland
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
    content.querySelector('[data-store="islandName"]')?.select()
  }
  commands.newRegion=()=>openRegion(-1)
  commands.editRegion=()=>openRegion(selectedIsland)
  commands.landscape=style=>{
    if(editing<0&&(!values.islandName.trim()||values.islandName===defaultName(terrain)))values.islandName=defaultName(style)
    terrain=style
    redraw()
  }
  commands.cancelRegion=()=>{
    if(history.length)back()
    else go('islands',true)
    setupRegion()
  }
  commands.saveRegion=()=>{
    const name=values.islandName.trim()
    const message=!name?'Give your island a name.':ownName(name,editing)?'That island name is already on your map.':''
    if(message){
      const field=content.querySelector('[data-store="islandName"]')
      field.setAttribute('aria-invalid','true')
      field.focus()
      toast(message)
      return
    }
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
    const edit=editing>=0&&history.at(-1)?.view==='islands'
    if(!edit&&editing>=0)setupRegion()
    const styles=Object.entries(regionStyles).map(([key,[label,description]])=>
      `<button type="button" class="choice" data-act="landscape:${key}" title="${esc(description)}" aria-pressed="${terrain===key}">${landscape(key)}<span>${esc(label)}</span>${terrain===key?mark:''}</button>`).join('')
    const starts=regionStarts.map(([ico,label,info],i)=>`<button type="button" class="choice" data-set="islandStarter:${i}" aria-pressed="${values.islandStarter===i}">${artTile(ico)}<span>${esc(label)}</span><small>${esc(info)}</small>${values.islandStarter===i?mark:''}</button>`).join('')
    return hint(edit?'Changing the scenery keeps every building and object in place.':'Carry your pockets, work corners and apps with you. Each island keeps its own buildings and furniture.')+
      `<label class="sink-field region-name"><span class="sink-label">Island name</span><input class="sink-text" data-store="islandName" maxlength="52" autocomplete="off" value="${esc(values.islandName)}" placeholder="Name your island"></label>`+
      `<section class="region-options"><h3>Landscape</h3><div class="region-landscapes" role="group" aria-label="Landscape">${styles}</div><p aria-live="polite">${esc(regionStyles[terrain][1])}.</p></section>`+
      (edit?'':`<section class="region-options"><div class="row"><h3>Start with</h3><span class="region-project">${esc(desks[values.selectedDesk])}${icon('work')}</span></div><div class="region-starts" role="group" aria-label="Start with">${starts}</div></section>`)+
      actions(act('Cancel','cancelRegion','','cancel'),act(edit?'Save island':'Create and visit','saveRegion',edit?'check':'right','primary'))
  },'create new island edit name landscape')
  Object.defineProperty(screens.get('region_form'),'name',{get:()=>view==='region_form'&&editing>=0?'Edit island':'A new island'})
  content.addEventListener('keydown',e=>{
    if(e.key==='Enter'&&!e.isComposing&&e.target.matches('[data-store="islandName"]')){
      e.preventDefault()
      e.stopPropagation()
      commands.saveRegion()
    }
  })
  content.addEventListener('input',e=>{
    if(e.target.matches('[data-store="islandName"]'))e.target.removeAttribute('aria-invalid')
  })
}
register('worker_menu','Island crew','person',()=>`<div class="bay-object">${artTile('otter')}<div><h2>Milo</h2><p>On a break near the mailbox</p></div></div>`+card('“I can take the next delivery!”',pick('crewJob','Next job',['Deliver a parcel','Visit the garden','Help in the studio','Take a break']),pick('crewTarget','Destination',['Harbor Landing','Seaside Studio','Lighthouse Lookout']),actions(demo('Assign task','check','primary'),demo('Chat','threads')))+links('projects','islands'))
register('loading','Loading screen','reload',null)
group('Pockets','bag')
const pockets=['usb','frame','case','link','tape','disc','photo','paper','model','mail']
const itemLinks={usb:'drawer',frame:'display',case:'storage',link:'browser',tape:'cinema',disc:'media',paper:'note',model:'model',photo:'photo',mail:'message_content',computer:'computer',printer:'device_detail',radio:'tuner',board:'board',pdf:'reader',sheet:'table',code:'editor',otter:'worker_menu',puffin:'help',keypad:'keypad',archive:'archive',tuner:'tuner',tv:'cinema',book_divider:'shelve',whiteboard:'board'}
const itemGrid=(ids,op='item')=>`<div class="item-grid">${ids.map(id=>`<button class="choice" data-act="${op}:${id}" data-search="${id}">${artTile(id)}<span>${esc(itemTitle(id))}</span></button>`).join('')}</div>`
const object=(id,caption)=>`<div class="bay-object">${artTile(id)}<div><h2>${esc(values['name_'+id]||itemTitle(id))}</h2>${hint(caption)}</div></div>`
commands.item=id=>{const old=selectedItem;selectedItem=id;go('item');if(history.length)history[history.length-1].selectedItem=old}
commands.hold=id=>{held=pockets.indexOf(id);selectedItem=id;go('hud');toast(itemTitle(id)+' selected')}
register('bag','Pockets','bag',()=>sub('Quick slots',values.pocket_slots+' items equipped',to('pocket_slots','Edit','sliders'))+itemGrid(pockets.slice(0,values.pocket_slots))+
  title('In your bag')+itemGrid(['mail','photo','paper','pdf','model','archive','sheet','code'].filter(i=>!pockets.slice(0,values.pocket_slots).includes(i)))+links('storage','organize','search','import_issues'),'inventory bag')
register('item','Item details','cube',()=>object(selectedItem,'Seaside Studio · '+(catalog.find(i=>i[0]===selectedItem)?.[2]||'Object'))+
  actions(to(itemLinks[selectedItem]||'customize','Use','enter','primary'),act('Hold','hold:'+selectedItem,'pointer'),demo('Place','location'),
    available('home_assistant')&&['lamp','lamp_desk','wall_light','fan'].includes(selectedItem)?act('Home Assistant','homeProp:'+selectedItem,'wifi'):'')+
  links('rename','customize','send_to','versions','shelve','archive'))
register('storage','Storage','drawer',()=>object('case','Garden path · 8 of 24 slots')+progress(33)+itemGrid(['photo','usb','code','link','pdf','tape','archive','disc'])+actions(to('organize','Organize','grid'),to('bag','Take to pockets','bag')))
register('search','Find a prop','find',()=>search('Find furniture, files or devices')+itemGrid(catalog.filter(o=>values.christmas||o[2]!=='Christmas').map(o=>o[0]))+empty)
register('rename','Rename item','edit',()=>object(selectedItem,'Item name')+input('New name','name_'+selectedItem,itemTitle(selectedItem))+actions(act('Cancel','back','','cancel'),act('Save name','back','check','primary')))
commands.back=back
register('send_to','Send to','send',()=>object(selectedItem,'Choose where to send this item.')+links(['storage','8 of 24 slots'],['drawer','Seaside Studio'],['devices','Paired computers'],['meeting','Share with attendees'])+actions(demo('Export a copy','download')))
register('customize','Customize','paint',()=>object(selectedItem,'Choose a finish.')+groupRow('pattern','Finish',['Natural','Lagoon','Berry','Citrus'])+actions(demo('Apply','check','primary')))
register('import_issues','Import issues','error',()=>card('2 items need attention',sub('Boardwalk.mov','The file is too large.',demo('Skip')),sub('Kitt.png','A copy already exists.',demo('Replace')))+actions(demo('Try again','reload','primary'),to('bag','Done','check')))
register('pocket_slots','Pocket slots','grid',()=>range('pocket_slots','Number of slots',4,10,'')+itemGrid(pockets.slice(0,values.pocket_slots))+note('Use number keys on the island to select a slot. The tenth slot uses 0.')+actions(to('hud','See on island','eye','primary')))
register('note','Note','file',()=>input('Title','noteName','Before the boat leaves')+input('Note','noteBody','Pick up the prints from the studio.\nTake a photo of the cherry trees.\nMeet Milo by the mailbox.','',true)+actions(demo('Save note','check','primary'),to('send_to','Share','send'),to('versions','History','history')))
register('display','Display item','eye',()=>preview(photo,'Gallery frame')+actions(to('album','Choose photo','photos'),demo('Clear frame','trash','danger'))+groupRow('previewMode','Fit',['Contain','Cover','Original'])+set('slideshow','Slideshow'))
register('versions','Version history','history',()=>object(selectedItem,'Three saved versions')+rows(...['Today · 10:12','Yesterday · 17:35','Monday · 09:02'].map((s,i)=>sub(s,['Current version','Before edits','Original'][i],i?demo('Restore','history'):status('Current')))))
register('organize','Organize files','folder',()=>miniChoices('sortFiles',['Name','Date','Kind'])+search('Filter files')+itemGrid(['paper','usb','photo','pdf','sheet','model','link','code'])+actions(to('shelve','Move to shelf','folder'),to('archive','Archive','download'),to('send_to','Send','send'))+empty)
register('archive','Archive','folder',()=>card('Packed items',sub('Project snapshots','4 items · 12.4 MB'),itemGrid(['photo','code','pdf','sheet']))+actions(demo('Unpack','upload','primary'),to('shelve','Move archive','folder'),to('versions','History','history')))
register('shelve','Choose a shelf','folder',()=>object(selectedItem,'Ready to file')+pick('shelf','Destination',['Studio shelf','Travel chest','Project drawer','Pockets'])+set('copyItem','Keep a copy here')+actions(act('Cancel','back','','cancel'),demo('Move here','check','primary')))
group('Build','build')
const sections=[...new Set(catalog.map(o=>o[2]))]
register('build','Build catalog','build',()=>{
  const visible=sections.filter(name=>name!=='Christmas'||values.christmas)
  if(!visible[values.buildSection])values.buildSection=0
  const tab=visible[values.buildSection]
  return miniChoices('buildSection',visible)+search('Find in '+tab)+
    itemGrid(catalog.filter(o=>o[2]===tab).map(o=>o[0]),'place')+empty+
    actions(to('my_layouts','Layouts','grid'),to('build_tools','Build tools','sliders'))
})
commands.place=id=>{selectedItem=id;go('builder')}
register('builder','Build mode','build',null,'rotate move place snap tools')
register('build_tools','Build tools','build',()=>object(selectedItem,'Place on the island')+actions(to('builder','Preview placement','eye','primary'),demo('Rotate','rotate'),demo('Move','move'),demo('Remove','trash','danger'))+
  groupRow('snap','Snap to grid',['Coarse','Normal','Fine'])+rows(set('grid','Show grid'),set('roofs','Show roofs'),set('continuous','Place multiple copies'))+links('customize','machine','wire','my_layouts'))
register('my_layouts','My layouts','grid',()=>actions(to('name_layout','Save layout','plus','primary'),demo('Import','upload'))+['Seaside office','Garden reading nook'].map((s,i)=>card(s,itemGrid(i?['garden_bench','parasol','hedge','tulips']:['computer','desk','lamp_desk','chair']),actions(demo('Place','location'),demo('Export','download'),to('remove_layout','Remove','trash','danger')))).join(''))
register('name_layout','Save layout','edit',()=>input('Layout name','layoutName','Seaside office')+object('desk','4 selected objects')+set('saveWires','Include connections')+actions(act('Cancel','back','','cancel'),demo('Save layout','check','primary')))
register('remove_layout','Remove layout?','trash',()=>card('Seaside office',hint('Removing this saved layout leaves objects on the island in place.'),actions(act('Cancel','back','','cancel'),demo('Remove layout','trash','danger'))))
register('machine','Machines','settings',()=>object('sorter','File sorter · Running')+progress(62)+pick('machineMode','Sort by',['File kind','Name','Date'])+set('autoRun','Run automatically')+links('route','wire','storage'))
register('route','Delivery route','send',()=>card('File sorter',pick('from','From',['Inbox','Project drawer','Printer']),pick('to','To',['Studio shelf','Travel chest','Outbox']),pick('filter','Accept',['All files','Photos','Documents','Models']))+actions(demo('Test route','play'),demo('Save route','check','primary')))
register('wire','Connect devices','link',()=>object('hub','2 of 4 ports in use')+rows(sub('Port 1','Computer',demo('Unplug')),sub('Port 2','File sorter',demo('Unplug')))+pick('port','Available port',['3','4'])+pick('linkDevice','Device',['Printer','Plotter','NAS'])+actions(demo('Connect','link','primary')))
group('Media','photos')
const photoNames=['Morning at the cottage','Golden hour','Night in the bay']
register('camera','Camera','camera',null)
register('album','Photo album','album',()=>actions(to('camera','Take photo','camera','primary'),demo('Import','upload'))+
  `<div class="photo-grid">${photoNames.map((n,i)=>`<button data-act="photo:${i}" class="choice">${preview(i)}<b>${esc(n)}</b></button>`).join('')}</div>`+links('display','cinema'))
commands.photo=i=>{photo=Number(i);go('photo')}
commands.slide=step=>{photo=(photo+(+step)+3)%3;redraw()}
register('photo','Photo viewer','photos',()=>preview(photo,photoNames[photo])+actions(act('Previous','slide:-1','left'),act('Next','slide:1','right'),to('display','Frame','eye'),to('send_to','Send','send'))+hint('3840 × 2160 · Puffin Bay · Ultra · Cinematic effects'))
const stations=['Island mix','Daytrip','Blue Hour','Studio','Stillwater']
const stationIds=[[0,1,2,4,3,5,8,6,10,7,9,11,12],[1,0,3,4,2,5],[6,2,7,1,0],[8,9,5,12,6],[10,11,12,7]]
function player(){
  const song=tracks[values.track]
  return `<div class="bay-object song">${artTile('radio')}<div><p>${values.playing?'Now playing':'Paused'}</p><h2>${esc(song[1])}</h2>${hint(song[2])}</div></div>`+progress(values.playhead)+actions(act('Previous','skip:-1','previous'),act(values.playing?'Pause':'Play','listen',values.playing?'pause':'play','primary'),act('Next','skip:1','next'))
}
commands.listen=()=>{values.playing=!values.playing;redraw()}
commands.song=i=>{values.track=+i;values.playing=true;redraw()}
commands.skip=delta=>{const order=stationIds[values.channel];commands.song(order[(order.indexOf(values.track)+(+delta)+order.length)%order.length])}
const covers=tracks.map(t=>t[0]).sort()
function sleeve(i){
  return `<span class="record-thumb" aria-hidden="true" style="background-image:url(${gameData.records});background-position:${100*covers.indexOf(tracks[i][0])/(covers.length-1)}% 0"></span>`
}
register('tuner','Cove Radio','radio',()=>groupRow('channel','Station',stations)+
  `<div class="radio-deck"><section class="radio-player">${sleeve(values.track)}<h2>${esc(tracks[values.track][1])}</h2>${hint((values.playing?'Playing':'Paused')+' · '+stations[values.channel])}${range('playhead','Playback position')}${actions(round('data-act="skip:-1"','Previous','previous'),round('data-act="listen"',values.playing?'Pause':'Play',values.playing?'pause':'play'),round('data-act="skip:1"','Next','next'))}${speaker('radio','Cove Radio volume')}</section>
  <section class="radio-tracks"><h3>Track list</h3>
  ${rows(...stationIds[values.channel].map(i=>`<button class="entry bay-entry ${i===values.track?'picked':''}" data-act="song:${i}" aria-pressed="${i===values.track}">${sleeve(i)}<span><b>${esc(tracks[i][1])}</b><small>${esc(tracks[i][2])}</small></span>${i===values.track?icon('note'):''}</button>`))}
  ${actions(demo('Take record','note'),demo('Print cover','camera'))}</section></div>`+
  rows(set('ownStation','Own station'),set('radioAtWork','Play at work'))+actions(to('build','Place radio','plus','primary'),to('audio','Sound settings','volume')))
register('media','Now playing','play',()=>player()+range('playhead','Playback position')+rows(set('repeat','Repeat'),set('shuffle','Shuffle'),set('captions','Show captions'))+links('tuner','cinema','album'))
register('cinema','Cinema','desktop',()=>preview(1,'The last ferry · 00:48 / 02:24')+range('playhead','Seek')+actions(demo('Back 10s','previous10'),demo('Play','play','primary'),demo('Forward 10s','next10'),demo('Full screen','full'))+range('volumeMedia','Volume')+set('captions','Captions')+links('media','album'))
