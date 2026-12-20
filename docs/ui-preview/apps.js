group('Devices','desktop')
// Keep the directory alive while swapping just the provider on the right.
const devicesPanel=document.createElement('section')
devicesPanel.className='sheet device-panel'
const connections=[
  {id:'printer_camera',kind:'printer',label:'Workshop printer',reading:'Ready',address:'192.168.0.42',prop:'3D printer'},
  {id:'sample-active-printer',kind:'printer',label:'Studio printer',reading:'Printing  ·  68%',address:'192.168.0.46',job:'Buoy stand.gcode'},
  {id:'saved-dashboard',kind:'hub',label:'Tide gauge',reading:'Linked',address:'https://seaside.local',prop:'Network console'}
]
let deviceId='',deviceOpen=false,deviceTask='',deviceQuery='',deviceOffset=0,connectionNumber=0
let formDevice='',pairHere=false,confirmDeviceRemove=false,cameraDevice=''
const localPrinters=()=>connections.filter(d=>d.kind==='printer')
const worldPrinter=()=>localPrinters().find(d=>d.prop)
const currentDevice=id=>connections.find(d=>d.id===id)
const printerSubtitle='Moonraker  ·  Read only'
const printerAddressNote='Use the printer’s local IPv4 address. The default port is 7125.'
function resetDeviceList(){
  deviceId=deviceTask=deviceQuery=''
  deviceOpen=false;deviceOffset=0
}
const deviceEntries=()=>connections.filter(d=>d.kind!=='printer'||values.printerPlugin)
  .concat(plugins.filter(p=>p.device&&values[p.key]&&(p.device!=='printer_camera'||!localPrinters().length))
    .map(p=>({...p,id:p.device,plugin:p})))
function deviceList(){
  const list=deviceEntries()
  if(!list.some(d=>d.id===deviceId)){deviceId=list[0]?.id||'';deviceTask='';deviceOpen=false}
  return search('Find a device','devices')+'<div class="device-list" role="group" aria-label="Installed devices">'+
    list.map(d=>`<button class="choice device-row" data-search="${esc(d.kind||d.key)}" data-act="selectDevice:${d.id}" aria-pressed="${d.id===deviceId}">
      ${d.kind?artTile(d.kind):badge(d.ico)}<span><b>${esc(d.label)}</b><small>${esc(d.reading)}</small></span>
      ${icon('right')}${mark}</button>`).join('')+empty+'</div>'+
    (values.printerPlugin?`<div class="device-actions">${actions(act('Pair printer','connection:printer','plus'))}</div>`:'')
}
register('devices','Devices','devices',deviceList)
const temperatureTiles=()=>`<div class="device-tools">${['Bed','Tool 1','Tool 2','Tool 3','Tool 4'].map((t,i)=>
      `<div${i===4?' class="active-tool"':''}><b>${i?`<i aria-hidden="true" class="tool-color tool-${i}"></i>`:''}${t}</b><strong>${[22,24,24,23,23][i]}°</strong>Off</div>`).join('')}</div>`
const deviceTitle=(title,subTitle)=>`<header class="device-title"><div><h2>${esc(title)}</h2>${hint(subTitle)}</div></header>`
const deviceArt=kind=>`<div class="device-art">${artTile(kind)}</div>`
function deviceBody(d,standalone=false){
  if(!standalone&&deviceTask)return deviceTask==='link'?deviceLink(d):deviceForm(d,deviceTask)
  if(!d)return '<h2>Device details</h2>'+hint('Choose a device to see its controls.')
  if(d.plugin){
    const launch=['watch','tailscale'].includes(d.id)?to(d.id,'Open '+d.label,'eye'):''
    return `<header>${badge(d.ico)}<h2>${esc(d.label)}</h2></header><div class="device-readings">${d.plugin.options()}${launch}</div>`
  }
  const printer=d.kind==='printer'
  const header=standalone?'':deviceTitle(d.label,printer?printerSubtitle:'Web dashboard')
  const toolbar=actions(printer?button('Camera',`data-act="openPrinterCamera:${d.id}" aria-label="View printer camera"`,'video_camera'):'',
    printer?act('Refresh','refreshPrinter','reload'):'',act(printer?'Edit printer':'Edit dashboard','connection:edit','edit'))
  const job=d.job?`<button class="device-thumbnail chunk" data-go="device_preview" aria-label="Enlarge slicer preview">${artTile('model')}</button>
    <div><div class="printer-readings-label"><span class="printer-status">Printing</span><b>68%</b></div>
    <h2 title="${esc(d.job)}">${esc(d.job)}</h2>${progress(68)}${hint('1 h 3 min elapsed  ·  ~33 min left')}${hint('Layer 582 of 811  ·  209.0 mm tall  ·  0.26 mm layers')}</div>`:
    `${deviceArt('printer')}<div><span class="printer-status">Ready</span><h2>No active print</h2>${hint('Your next print will appear here once it starts.')}</div>`
  const reading=printer?
    `<section class="bay-card printer-job">${job}</section>
    <div class="printer-readings-label"><b>Temperatures</b><span title="X 5.0 · Y 5.0 · Z 200.1 mm">X 5.0 · Y 5.0 · Z 200.1 mm</span></div>
    ${temperatureTiles()}<div class="printer-updated"><span role="status">${icon('history')}<span data-printer-checked>Checked 10:24:00</span></span><span>100% speed</span></div>`:
    `<div class="dashboard-overview">${artTile('hub')}${hint(d.address)}${to('browser','Open dashboard','browser','primary')}</div>`
  return header+'<div class="device-toolbar">'+toolbar+'</div><div class="device-readings">'+reading+
    `<div class="bay-card device-location">${icon(d.prop?'home':'link')}${sub(d.prop||'No island link',d.prop?'Puffin Bay  (3.5, -1.1)':'Available in Devices',act(d.prop?'Manage links':'Link object','connection:link','link'))}</div></div>`
}
function deviceLink(d,standalone=false){
  if(!d)return ''
  const printer=d.kind==='printer', prop=printer?'3D printer':'Network console'
  const linked=d.prop?d:printer?worldPrinter():null
  return (standalone?'':deviceTitle(printer?'Link a printer':'Link a network console',d.label))+
    card('',sub(prop,linked?'Linked to '+linked.label:'Puffin Bay',act(d.prop?'Unlink':linked?'Replace link':'Link','toggleDeviceLink',d.prop?'minus':'link')))+
    actions(demo('Build another','build'),act('Done','returnDevice','check'))
}
function deviceForm(d,task,standalone=false){
  const editing=task==='edit', printer=!editing||d?.kind==='printer'
  const title=editing?(printer?'Edit printer':'Edit dashboard'):'Pair printer'
  const note=printer?printerAddressNote:'Use a dashboard link without login details or tokens. Sign in through the island browser.'
  const footer=confirmDeviceRemove?card('',hint('Remove this saved device and its island links?'),
    actions(act('Keep device','keepDevice','','cancel'),act('Remove device','forgetDevice','trash','danger'))):
    actions(editing?act('Remove','askForgetDevice','trash','danger'):'',act('Cancel','returnDevice','','cancel'),act(editing?'Save':'Pair','saveDevice','check','primary'))
  return (standalone?'':deviceTitle(title,printer?printerSubtitle:'Web dashboard'))+
    `<div class="device-form">${card('Connection',input('Device name','deviceName',d?.label||'',printer?'Workshop printer':'Home server',false,48),
    `<div>${input(printer?'Printer address':'Dashboard URL','deviceHost',d?.address||'',printer?'Local IPv4 or IPv4:port':'https://device.local/dashboard')}${hint(note)}</div>`,
      !editing?actions(act('Use saved printer from slicer','samplePrinter','download')):'',
      pairHere?hint('This will link to 3D printer on the island.'):'','<p class="device-issue" role="status" hidden></p>')}
      ${editing&&printer?card('Island HUD',set('printer','Show printer widget','Show your current print and filament on the HUD.')):''}${footer}</div>`
}
function unlinkedPrinter(){
  const saved=localPrinters()
  return `<section class="bay-card device-unlinked"><div class="printer-job">${deviceArt('printer')}<div><h2>No printer linked</h2>${hint(saved.length?
    'Choose a saved printer to see its print progress and camera here.':'Pair your Snapmaker U1 to see print progress, temperatures, and the camera.')}</div></div>
    ${saved.length?pick('savedPrinter','Saved printer',saved.map(d=>d.label)):''}
    ${actions(saved.length?act('Link printer','linkWorldPrinter','link','primary'):'',act('Pair printer','connection:printer','plus',saved.length?'':'primary'))}</section>`
}
function fitDevices(){
  if(!devicesPanel.isConnected)return
  const compact=innerWidth-book.offsetLeft-book.offsetWidth-64<book.offsetWidth
  const onlyList=compact&&!deviceOpen&&!deviceTask
  devicesPanel.classList.toggle('compact',compact)
  devicesPanel.hidden=onlyList
  book.classList.toggle('device-only',compact&&!onlyList)
}
function paintDevice(){
  const d=deviceEntries().find(item=>item.id===deviceId)
  devicesPanel.setAttribute('aria-label',d?.label||'Device details')
  devicesPanel.innerHTML=`<div class="device-back">${act('Devices','returnDevice','back')}${round('data-act="closeDevices"','Close menu','close')}</div>
    <div class="device-body bay-page">${deviceBody(d)}</div>`
  for(const b of content.querySelectorAll('.device-row'))b.setAttribute('aria-pressed',String(b.dataset.act==='selectDevice:'+deviceId))
  devicesPanel.scrollTop=0
  fitDevices()
}
function layoutDevices(){
  if(view!=='devices'||guide){
    devicesPanel.remove()
    book.classList.remove('device-only')
    return
  }
  book.append(devicesPanel)
  const field=content.querySelector('[data-filter=devices]'),list=content.querySelector('.device-list')
  field.value=deviceQuery
  filter(field)
  list.scrollTop=deviceOffset
  list.onscroll=()=>{if(list.isConnected&&list.clientHeight)deviceOffset=list.scrollTop}
  field.onkeydown=e=>{
    if(e.key==='Enter'){e.preventDefault();list.querySelector('.device-row:not([hidden])')?.click()}
  }
  paintDevice()
}
commands.selectDevice=id=>{
  deviceId=id;deviceOpen=true;deviceTask=''
  paintDevice()
  if(book.classList.contains('device-only'))devicesPanel.querySelector('button')?.focus({preventScroll:true})
}
commands.closeDevices=()=>go('hud')
const refreshDevicePanel=()=>view==='devices'?paintDevice():redraw()
const deviceFormScope=()=>view==='devices'?devicesPanel:content
const editedDevice=()=>currentDevice(formDevice)||(view==='device_edit'&&deviceTask!=='printer'?worldPrinter():null)
commands.returnDevice=()=>{
  if(view!=='devices'){back();return}
  if(deviceTask){
    deviceTask='';confirmDeviceRemove=false
    paintDevice()
    return
  }
  deviceOpen=false
  fitDevices()
  content.querySelector('.device-list').scrollTop=deviceOffset
  ;(content.querySelector('.device-row[aria-pressed=true]:not([hidden])')||content.querySelector('[data-filter]')).focus({preventScroll:true})
}
commands.connection=task=>{
  const saved=task==='printer'?null:(view==='devices'?currentDevice(deviceId):worldPrinter())
  values.deviceName=saved?.label||''
  values.deviceHost=saved?.address||''
  formDevice=saved?.id||''
  pairHere=task==='printer'&&view==='device_detail'
  confirmDeviceRemove=false
  deviceTask=task
  if(view==='devices')paintDevice()
  else go(task==='link'?'device_link':'device_edit')
  deviceFormScope().querySelector('[data-store=deviceName]')?.focus()
}
commands.toggleDeviceLink=()=>{
  const d=currentDevice(formDevice)||worldPrinter()
  const link=!d.prop
  if(d.kind==='printer'&&link&&worldPrinter())worldPrinter().prop=''
  d.prop=link?(d.kind==='printer'?'3D printer':'Network console'):''
  if(d.kind==='hub')d.reading=d.prop?'Linked':'Dashboard'
  commands.returnDevice()
}
commands.linkWorldPrinter=()=>{
  const d=localPrinters()[values.savedPrinter||0]
  if(d)d.prop='3D printer'
  redraw()
}
commands.samplePrinter=()=>{
  values.deviceName='Cove printer';values.deviceHost='192.168.0.57'
  refreshDevicePanel()
  deviceFormScope().querySelector('[data-store=deviceHost]')?.focus()
}
commands.askForgetDevice=()=>{
  confirmDeviceRemove=true
  refreshDevicePanel()
  deviceFormScope().querySelector('[data-act=keepDevice]')?.focus()
}
commands.keepDevice=()=>{
  confirmDeviceRemove=false
  refreshDevicePanel()
  deviceFormScope().querySelector('[data-act=askForgetDevice]')?.focus()
}
commands.forgetDevice=()=>{
  const index=connections.indexOf(editedDevice())
  if(index>=0)connections.splice(index,1)
  deviceOpen=false
  if(view==='devices'){deviceTask='';confirmDeviceRemove=false;redraw()}
  else commands.returnDevice()
}
commands.saveDevice=()=>{
  const label=(values.deviceName||'').trim(),address=(values.deviceHost||'').trim()
  const existing=editedDevice(), printer=existing?.kind!=='hub'
  const [host,port='',extra]=address.split(':'), parts=host.split('.').map(Number)
  const privateAddress=parts.length===4&&parts.join('.')===host&&parts.every(p=>Number.isInteger(p)&&p>=0&&p<=255)&&
    (parts[0]===10||parts[0]===127||parts[0]===192&&parts[1]===168||parts[0]===172&&parts[1]>=16&&parts[1]<=31)
  const valid=printer?privateAddress&&(port===''||/^\d{1,5}$/.test(port)&&+port>0&&+port<65536)&&extra===undefined:/^https?:\/\/[^\s@?#]+$/.test(address)
  const scope=deviceFormScope(), issue=scope.querySelector('.device-issue')
  if(!label||label.length>48||!valid){
    issue.hidden=false
    issue.textContent=!label||label.length>48?'Choose a name up to 48 characters long.':printer?'Use a private IPv4 address and optional port.':'Use http:// or https:// with no login, query or fragment.'
    scope.querySelector(`[data-store=${label?'deviceHost':'deviceName'}]`)?.focus()
    return
  }
  if(existing)Object.assign(existing,{label,address})
  else{
    deviceId='paired-'+(++connectionNumber)
    connections.push({id:deviceId,kind:'printer',label,address,reading:'Ready',prop:pairHere?'3D printer':''})
    deviceQuery=''
  }
  if(view==='devices'){
    deviceTask='';deviceOpen=true;redraw()
    content.querySelector('.device-row[aria-pressed=true]')?.scrollIntoView({block:'nearest'})
  }else commands.returnDevice()
}
commands.refreshPrinter=()=>{
  const scope=view==='devices'?devicesPanel:content
  const label=scope.querySelector('[data-printer-checked]'), button=scope.querySelector('[data-act=refreshPrinter]')
  if(!label||!button)return
  const caption=button.innerHTML
  label.textContent='Requesting a new reading'
  button.disabled=true
  button.innerHTML=icon('reload')+'Checking…'
  setTimeout(()=>{
    if(!button.isConnected)return
    label.textContent='Checked just now'
    button.innerHTML=caption
    button.disabled=false
  },300)
}
commands.openPrinterCamera=id=>{cameraDevice=id;go('printer_camera')}
document.addEventListener('keydown',event=>{
  if(event.key!=='Enter'||!event.target.closest('.device-form'))return
  const scope=deviceFormScope()
  if(event.target.dataset.store==='deviceName'){event.preventDefault();scope.querySelector('[data-store=deviceHost]').focus()}
  if(event.target.dataset.store==='deviceHost'){event.preventDefault();scope.querySelector('[data-act=saveDevice]')?.click()}
})
addEventListener('resize',fitDevices)
register('device_detail','3D printer','snapmaker_u1',()=>worldPrinter()?deviceBody(worldPrinter(),true):unlinkedPrinter())
register('device_edit','Edit printer','edit',()=>deviceForm(currentDevice(formDevice)||worldPrinter(),deviceTask||'edit',true))
register('device_link','Link a printer','link',()=>deviceLink(currentDevice(formDevice)||worldPrinter()||localPrinters()[0],true)||hint('Pair a printer to link it to the island.'))
register('device_preview','Slicer preview','cube',()=>`<div class="device-print-preview bay-card">${artTile('model')}</div><p class="printer-camera-stamp">Buoy stand.gcode</p>`)
register('watch','Puffin Watch','watch',()=>{
  const gpu=watchSamples.gpu[0]
  const readings=['cpu','ram','disk_free'].map(id=>[watchMetrics[id].label,watchSamples[id][0]])
  return `<div class="watch-face" style="--strap:${['#377c7a','#d67739','#6575b3','#525967'][values.watch_band]}"><div>${rings()}<span>WSL · GPU ${gpu}</span></div></div>`+
    card('System monitor',keyList(readings))+pluginLink('watch')
})
register('visor','VR Headset','visor',()=>card('Headset',sub('Island view','Desktop is ready',status('Connected')),actions(to('desktop','Enter Work Focus','desktop','primary')))+pluginLink('visor'))
register('printer_camera','Printer camera','video_camera',()=>`<div class="printer-camera-stage"><div class="printer-camera-frame"><img src="${gameData.printerCamera}" alt="Sample view inside the printer"></div></div>
  <div class="printer-camera-stamp" role="status">Live  ·  Sample frame</div>`)
register('model','3D model','cube',()=>object('model','Buoy stand.stl · 2.4 MB')+keyList([['Width','72 mm'],['Depth','54 mm'],['Height','40 mm']])+range('zoom','Scale',25,200)+actions(demo('Rotate','rotate'),to('toolpath','View toolpath','eye','primary'),to('send_to','Send to','send')))
Object.assign(values,{layer:136,material:0})
register('toolpath','Toolpath','tracks',()=>object('printer','Buoy stand.gcode · 200 layers')+range('layer','Preview layer',1,200,'')+pick('material','Material',['PLA · Lagoon','PETG · Cloud','PLA · Tangerine'])+rows(set('travel','Show travel moves'),set('supports','Show supports'))+actions(to('model','Model','cube'),demo('Start print','play','primary')))
register('plugin_content','Plugin content','group',()=>card('Snapmaker U1',sub('Connected printer','Studio · 1 machine'),links('printer_camera','plugin_file_viewer'))+card('Christmas',itemGrid(['snowman','snow_globe','holiday_gifts','toy_train']),actions(to('build','Open catalog','build')))+links('plugins'))
register('plugin_file_viewer','Plugin files','folder',()=>search('Find a file')+itemGrid(['model','pdf','photo','code'])+empty+actions(demo('Import file','upload'),to('plugin_content','Plugin content','group')))
const homeDevices=[
  {name:'Reading lamp',entity:'light.reading_lamp',kind:'lamp_desk',on:true,level:60,step:1,prop:'Study lamp'},
  {name:'Desk fan',entity:'fan.desk_fan',kind:'fan',on:true,level:50,step:25,prop:''}
]
Object.assign(values,{homeConnected:true,homeSelected:0,homeAddress:'https://home.example.org',homeTrust:false})
const homeDevice=()=>homeDevices[values.homeSelected]
const homePairing=updating=>card('Your lights and fans',hint('Check real devices from your phone, or link them to lamps and fans around the island.'))+
  (updating?sub('Server address',values.homeAddress):input('Server address','homeAddress','','https://home.example.org'))+
  sub('Long-lived access token','This preview uses sample devices. Leave the token blank.')+
  `<div data-home-consent ${values.homeAddress.trim().toLowerCase().startsWith('http://')?'':'hidden'}>${set('homeTrust','Trust this private network','HTTP sends my token without encryption.')}</div>`+
  actions(act('Back','back','back','cancel'),act(updating?'Update token':'Connect','connectHome','link','primary'))
function homeDetails(){
  const d=homeDevice()
  const fan=d.kind==='fan'
  values.homeLevel=d.level
  return card('',`<div class="bay-object">${artTile(d.kind)}<div><h2>${d.name}</h2>${hint(d.entity)}
    <span class="sink-tag">${d.on?'On · '+d.level+'%':'Off'}</span></div></div>`,
    sub(fan?'Real fan':'Real light','Checked just now',act(d.on?'Turn off':'Turn on','homePower','','primary')),
    d.on?`<div class="home-level">${range('homeLevel',fan?'Speed':'Brightness',d.step,100,'%',d.step)}
      ${button('Apply','data-act="applyHomeLevel" disabled','check')}</div>`:'',
    d.prop?sub(d.prop,'Linked prop',act('Unlink','unlinkHome')):sub('On your island',
      fan?'Use a fan to see it spin.':'See its glow on a lamp.',to('home_link','Link a prop','link')))
}
register('home_assistant','Home Assistant','home',()=>values.homeConnected?
  sub('2 devices','',act('Refresh','refreshHome','reload'))+
  `<div class="home-dashboard"><div>${search('Find a light or fan')}${rows(...homeDevices.map((device,i)=>
    `<button class="entry" data-act="selectHome:${i}" data-search="${device.entity}" aria-pressed="${i===values.homeSelected}">
      <div class="home-art">${artTile(device.kind)}</div><span><b>${device.name}</b><small>${device.on?'On':'Off'}${device.prop?' · Linked':''}</small></span>
      ${i===values.homeSelected?glyph('check'):''}</button>`))}${empty}</div>${homeDetails()}</div>`+
  hint(values.homeAddress)+actions(to('home_reconnect','Update token','lock'),to('home_disconnect','Disconnect')):homePairing(false))
register('home_link','Choose an island prop','link',()=>card(homeDevice().name,
  hint('Your prop will follow this device. Linking won’t change anything in your home.'),
  rows(...(homeDevice().kind==='fan'?['Studio fan']:['Study lamp','Garden lantern']).map(prop=>
    act(prop,'linkHome:'+prop,'link')))))
register('home_reconnect','Reconnect Home Assistant','home',()=>homePairing(true))
register('home_disconnect','Disconnect this home?','home',()=>card('',
  hint('This removes the saved token from this PC and unlinks your island props. Your real devices stay as they are.'))+
  hint(values.homeAddress)+hint('You can also revoke this token in your Home Assistant profile under Security.')+
  actions(act('Keep connected','back','back','cancel'),act('Disconnect','forgetHome','trash','danger')))
commands.selectHome=i=>{values.homeSelected=Number(i);redraw()}
commands.homeProp=kind=>{values.homeSelected=kind==='fan'?1:0;go('home_assistant')}
commands.homePower=()=>{homeDevice().on=!homeDevice().on;redraw()}
commands.applyHomeLevel=()=>{homeDevice().level=Number(values.homeLevel);redraw()}
commands.refreshHome=()=>toast('Device list refreshed.')
commands.linkHome=prop=>{homeDevice().prop=prop;back()}
commands.unlinkHome=()=>{homeDevice().prop='';redraw()}
commands.connectHome=()=>{
  const address=values.homeAddress.trim()
  if(!/^https?:\/\//i.test(address)){toast('Enter the address of your Home Assistant server.');return}
  if(address.toLowerCase().startsWith('http://')&&!values.homeTrust){toast('Use HTTPS or confirm that you trust this private network.');return}
  values.homeConnected=true
  values.homeTrust=false
  if(view==='home_reconnect')back();else redraw()
}
commands.forgetHome=()=>{
  homeDevices.forEach(device=>device.prop='')
  Object.assign(values,{homeConnected:false,homeAddress:'',homeTrust:false})
  back()
}
group('Workspace','work')
const desks=['Seaside Studio','Garden nook','Harbor desk']
function deskApps(){
  const apps=[['browser','Chrome','browser'],['t3','T3 Code','t3'],['mousepad','Mousepad','editor'],
    ['terminal','Terminal','terminal'],['codex','Codex CLI','codex'],['opencode','OpenCode'],['claude','Claude']]
  return `<div class="bay-tiles desk-apps">${apps.map(([art,label,page])=>
    `<button class="choice" ${page?`data-go="${page}"`:`data-demo="${label}"`}>${badge(art)}<span>${label}</span></button>`
  ).join('')}</div>`
}
const cornerSlots=[0,1,2,-1,-1,-1], awayCorners=new Map()
let inspectedDesk=0,showAway=false
const visibleCorners=()=>desks.map((_,i)=>i).filter(i=>awayCorners.has(i)===showAway)
commands.cornerList=value=>{
  showAway=value==='away'
  inspectedDesk=visibleCorners()[0]??-1
  redraw()
}
commands.inspectCorner=id=>{inspectedDesk=Number(id);redraw()}
commands.switchCorner=()=>{values.selectedDesk=inspectedDesk;go('hud')}
commands.cornerSlot=slot=>{
  slot=Number(slot)
  const previous=cornerSlots.indexOf(inspectedDesk)
  if(previous>=0)cornerSlots[previous]=previous===slot?-1:cornerSlots[slot]
  if(previous!==slot)cornerSlots[slot]=inspectedDesk
  redraw()
}
commands.putAwayCorner=()=>{
  if(awayCorners.size>=desks.length-1)return
  const slot=cornerSlots.indexOf(inspectedDesk)
  awayCorners.set(inspectedDesk,slot)
  if(slot>=0)cornerSlots[slot]=-1
  const visible=visibleCorners()
  if(values.selectedDesk===inspectedDesk)values.selectedDesk=visible[0]
  inspectedDesk=values.selectedDesk
  redraw()
}
commands.bringBackCorner=()=>{
  const slot=awayCorners.get(inspectedDesk)
  if(slot>=0&&cornerSlots[slot]===-1)cornerSlots[slot]=inspectedDesk
  awayCorners.delete(inspectedDesk)
  showAway=false
  redraw()
}
function workCornerPage(){
  const visible=visibleCorners()
  if(!visible.includes(inspectedDesk))inspectedDesk=visible.includes(values.selectedDesk)?values.selectedDesk:visible[0]??-1
  const choices=visible.map(i=>{
    const item=deskDetails[i],slot=cornerSlots.indexOf(i),current=values.selectedDesk===i
    const info=[slot>=0?'Ctrl + '+(slot+1):'',current?'Current':''].filter(Boolean).join(' · ')
    return `<button class="entry bay-entry corner-choice" data-act="inspectCorner:${i}" aria-pressed="${i===inspectedDesk}"
      data-search="${esc(item.cornerName+' '+item.projectPath+' '+item.cornerNotes)}">${badge('computer')}
      <span><b>${esc(item.cornerName)}</b><small>${info}</small></span>${icon('right')}</button>`
  })
  const nav=search('Find by name, folder or note')+actions(
    act('Working  '+(desks.length-awayCorners.size),'cornerList:working','case',showAway?'':'primary'),
    act('Put away  '+awayCorners.size,'cornerList:away','folder',showAway?'primary':''))+
    rows(...choices)+empty+actions(to('launcher','Launcher','find'),act('New corner','cornerForm:new','plus','primary'))
  const item=deskDetails[inspectedDesk]
  let details=hint('Choose a work corner.')
  if(item){
    const heading=sub(item.cornerName,item.projectPath,`${to('corner_settings','Settings','settings')}${round('data-act="cornerForm:edit"','Edit work corner','edit')}`)
    const keys=actions(hint('Ctrl +'),...cornerSlots.map((desk,i)=>act(String(i+1),'cornerSlot:'+i,'',desk===inspectedDesk?'primary':'')),
      desks.length-awayCorners.size>1?act('Put away','putAwayCorner','folder'):'')
    details=heading+(showAway?actions(act('Bring back','bringBackCorner','undo','primary')):
      actions(to('corner_desks',item.cornerName+' · Portable','laptop'),to('app_library','Apps','grid'),to('codex','Pip chat','agent'))+
      keys+deskApps()+actions(to('corner_preset','Set up apps','settings'),to('drawer','Files','folder'),to('board','Board','pin'))+
      hint(item.cornerNotes||'Browser and T3 profiles stay with this desk. Project files and Pip chats are shared across this corner’s desks.')+
      actions(to('corner_sites','Visit a desk','location'),to('build','Build workstation','build'),to('build','Build home','home'))+
      actions(values.selectedDesk===inspectedDesk?to('hud','Return to island','right','primary'):act('Switch to this corner','switchCorner','right','primary')))
  }
  return hint('Each corner is a workspace for one folder. Ctrl + 1–6 switches corners. Add Shift to resume.')+
    `<div class="work-corners"><div class="corner-index">${nav}</div>${card('',details)}</div>`
}
register('projects','Work corners','work',workCornerPage)
screens.get('projects').name='Work corners'
register('corner_settings','Corner settings','settings',()=>card('Shared by every desk in this corner',
  links(['drawer','Browse the project folder.','Project files'],'corner_sites','corner_preset'))+
  card('On this computer',links('corner_desks','window_settings'),hint('Window names, positions and the current layout follow this desk.')))
register('corner_desks','Choose a computer','desktop',()=>hint('Choose where this corner opens its apps.')+
  miniChoices('selectedDesk',desks)+preview(values.selectedDesk%3,desks[values.selectedDesk])+
  actions(to('desktop','Open desk','desktop','primary'),to('build','Build another workstation','build')))
const presetApps={firefox:'Firefox',editor:'Mousepad',t3:'T3 Code',terminal:'Terminal'}
commands.cornerPreset=label=>{
  for(const app of Object.keys(presetApps))values['start_'+app]=gameData.presets[label].includes(app)
  redraw()
}
register('corner_preset','App set','grid',()=>title('Start with a preset')+
  actions(...Object.keys(gameData.presets).map(label=>act(label,'cornerPreset:'+label)))+
  card('Choose apps',rows(...Object.entries(presetApps).map(([app,label])=>set('start_'+app,label))))+
  pick('deskLayout','Window layout',['Use default',...layouts])+
  actions(act('Cancel','back','','cancel'),act('Save set','back','check','primary')))
register('computer','Computer','desktop',()=>object('computer',routeAvailable('projects')?desks[values.selectedDesk]+' · Desk 1':'Desktop')+actions(to('desktop','Open desktop','desktop','primary'),to('app_library','All apps','grid'))+deskApps()+links('drawer','board','keypad','system_panel'))
const cornerFinishes=['Harbour','Apricot','Ink','Wisteria','Tide','Sunflower']
const deskDetails=desks.map((name,i)=>({cornerName:name,projectPath:'Projects / '+name,cornerColor:i,cornerSites:0,cornerNotes:''}))
let editedDesk=-1
function prepareCorner(i){
  editedDesk=i
  Object.assign(values,deskDetails[i]||{cornerName:'',projectPath:'',cornerColor:desks.length%6,cornerSites:0,cornerNotes:''})
  screens.get('corner_form').name=i<0?'New work corner':'Edit work corner'
}
commands.cornerForm=mode=>{prepareCorner(mode==='new'?-1:inspectedDesk);go('corner_form')}
commands.saveCorner=()=>{
  const name=values.cornerName.trim()
  if(!name){content.querySelector('[data-store=cornerName]').focus();toast('Give the corner a name.');return}
  const i=editedDesk<0?desks.length:editedDesk
  desks[i]=name
  deskDetails[i]={cornerName:name,projectPath:values.projectPath.trim(),cornerColor:values.cornerColor,cornerSites:values.cornerSites,cornerNotes:values.cornerNotes}
  inspectedDesk=i
  if(editedDesk<0){
    const free=cornerSlots.indexOf(-1)
    if(free>=0)cornerSlots[free]=i
    values.selectedDesk=i
    showAway=false
  }
  if(history.length)back()
  else go('projects',true)
  toast('Corner saved in this preview.')
}
register('corner_form','New work corner','corner',()=>
  hint(editedDesk<0?'Link a folder you work in, or start with an empty one.':'Keep the same project and history.')+
  input('Name','cornerName','','e.g. Tide clock',false,42)+
  input('Project folder','projectPath','','Create a new folder on this island')+actions(demo('Browse…','folder'))+
  title('Corner colour')+`<div class="paints">${cornerFinishes.map((name,i)=>`<button class="round" data-set="cornerColor:${i}" aria-label="${name}" aria-pressed="${values.cornerColor===i}" style="background:var(--corner-${i+1})">${values.cornerColor===i?icon('check'):''}</button>`).join('')}</div>`+
  title('Website sign-ins')+miniChoices('cornerSites',['Shared','Separate'])+input('Notes','cornerNotes','','',true)+
  `<div class="actions form-footer">${act(editedDesk<0?'Create corner':'Save changes','saveCorner','check','primary')}</div>`)
prepareCorner(-1)
register('corner_sites','Visit a desk','laptop',()=>hint(desks[values.selectedDesk])+
  links(['computer','On this island',desks[values.selectedDesk]+' · Desk 1'])+
  actions(to('build','Build another workstation','build','primary')))
register('keypad','Desk keys','keypad',()=>pick('keyProfile','Layout',['Studio','Editing','Music'])+chips(['browser','editor','drawer','meeting','tuner','camera','codex','launcher','settings'])+actions(demo('Edit layout','edit'),demo('Add key','plus'),to('keys','Shortcuts','keyboard')))
register('drawer','Project drawer','drawer',()=>sub('Seaside Studio','Projects / Island notes',demo('New folder','plus'))+search('Search this folder')+itemGrid(['paper','code','pdf','sheet','model','photo','usb','archive','mail'])+empty+links('organize','search','versions'))
register('reader','Document reader','file',()=>sub('Tide report.pdf','Page 1 of 3',to('report_notes','Notes','edit'))+preview(1)+card('Evening tide',hint('At low tide, the path opens from the garden gate to the lighthouse. Leave before dusk to make the return ferry.'),hint('The next crossing departs from Harbor Landing at 18:20.'))+actions(demo('Previous','left'),demo('Next','right'),to('document_link','Copy link','link')))
register('report_notes','Reading notes','edit',()=>card('Tide report · Page 1',hint('“The path opens from the garden gate to the lighthouse.”'))+input('Your notes','reportNotes','Mark the path on the island map.','',true)+actions(to('reader','Read','file'),demo('Save notes','check','primary')))
register('document_link','Document link','link',()=>input('File','docFile','Tide report.pdf')+input('Page','docPage','1')+input('Text to display','docLink','Evening tide')+actions(demo('Copy link','copy','primary'),to('board','Pin on board','pin')))
register('table','Table viewer','grid',()=>sub('Deliveries.csv','4 rows · 3 columns',demo('Export','download'))+search('Filter deliveries')+`<div class="data-scroll"><table class="bay-grid"><thead><tr><th>Item</th><th>Recipient</th><th>Delivery</th></tr></thead><tbody>${[['Parcel','Milo','10:30'],['Postcard','Skipper','11:45'],['Flowers','Kitt','14:00'],['Letter','Pip','18:20']].map(([a,b,c])=>`<tr data-search=""><td>${a}</td><td>${b}</td><td>${c}</td></tr>`).join('')}</tbody></table></div>`+empty+links('drawer','organize'))
register('board','Research board','board',()=>actions(to('note','Add note','plus','primary'),to('album','Pin photo','pin'),to('document_link','Link','link'))+`<div class="pin-board">${card('Field study',preview(0),to('reader','Tide report','file'))}${card('To do',hint('Photograph the pier at sunset.'),hint('Send the result to Milo.'),to('note','Edit','edit'))}${card('References',links('table','browser'))}${card('Colour study',preview(1))}</div>`)
register('meetings','Meetings','group',()=>card('Today',links(['meeting','11:30 · 3 guests','Island design review'],['meeting','14:00 · 2 guests','Garden plans']))+input('Meeting name','meetingName','','New meeting')+actions(demo('Schedule','clock'),to('meeting','Start meeting','play','primary'))+links('meeting_sources','meetings_settings'))
register('meeting_sources','Meeting sources','folder',()=>hint('Read only · This play session')+
  card('Storage',pick('sourceShelf','Review files in',['Studio shelf','Harbor chest']),
    values.sourceShelf?links(['reader','Tide report.pdf']):links(['note','Island notes'],['table','Deliveries.csv']),
    hint('Connected agents could read these files and later edits for this session.'))+
  actions(act('Cancel','back','','cancel'),demo('Share files','check','primary')))
register('meeting','Meeting room','group',()=>sub('Island design review','3 people · Studio')+`<div class="meeting-guests">${['otter','puffin','computer'].map((id,i)=>card(['Milo','Skipper','Kitt'][i],artTile(id))).join('')}</div>`+rows(set('meetingMic','Microphone'),set('meetingCam','Camera'),set('shareBoard','Share board'))+actions(to('board','Whiteboard','board'),to('send_to','Share','send'),to('meetings','Leave','power','danger')))
register('browser','Browser','browser',()=>actions(act('Back','back','back'),demo('Refresh','reload'),to('corner_sites','Bookmarks','bookmark'),to('drawer','File tray','folder'))+input('Address','url','','Search or enter an address')+miniChoices('webTab',['New tab','Downloads'])+[
  ()=>chips(['board','drawer','reader','corner_sites']),
  ()=>card('Downloads',sub('Tide report.pdf','Ready',to('reader','Open')),sub('Studio photo','Ready',to('web_photo','View')))
][values.webTab]())
Object.assign(values,{webTab:0,modelChoice:0,chatMode:0})
register('web_photo','Web image','photos',()=>preview(0,'Studio photo')+hint('3840 × 2160')+actions(to('album','Save to album','photos','primary'),to('board','Pin','pin'),to('send_to','Share','send')))
register('editor','Mousepad','mousepad',()=>sub('Seaside Studio','Project folder',to('drawer','Files','folder'))+input('Document','mousepadText','','',true))
group('Assistants','agent')
const chatTitles=['A map for the morning ferry','Organize the studio','New garden layout']
register('codex','Pip chat','codex',()=>sub('Pip','Seaside Studio',to('chats','Chats','threads'))+card('Kitt',hint('What should I do before the boat leaves?'))+card('Pip',hint('Pick up your print, then stop by the mailbox. The boat leaves Harbor Landing at sunset.'),actions(to('message_content','Details','more'),to('pip_activity','Activity','history')))+input('Message Pip','chatMessage','','Ask about your island…',true)+actions(to('codex_files','Attach','plus'),to('models','Model','sliders'),demo('Send','send','primary'))+links('codex_tasks','agent_access'))
register('chats','Chats','threads',()=>search('Search chats')+chatTitles.map((s,i)=>`<div data-search="chat">${entry('chat_preview',['Today','Yesterday','Mon'][i],s,'codex')}</div>`).join('')+empty+actions(to('codex','New chat','plus','primary'),to('rename_chat','Rename','edit')))
register('chat_preview','Chat preview','threads',()=>card(chatTitles[0],hint('Kitt asked for a route from Seaside Studio to Harbor Landing.'),hint('Pip suggested taking the path through the cherry trees.'))+actions(to('codex','Open chat','threads','primary'),to('rename_chat','Rename','edit'),to('codex_tasks','Tasks','list')))
register('rename_chat','Rename chat','edit',()=>input('Chat name','chatName',chatTitles[0])+actions(act('Cancel','back','','cancel'),act('Save','renameChat','check','primary')))
commands.renameChat=()=>{if(values.chatName?.trim())chatTitles[0]=values.chatName.trim();back()}
register('models','Models','sliders',()=>pick('modelChoice','Provider',['Codex','Claude','OpenCode'])+groupRow('chatMode','Reasoning effort',['Low','Medium','High','Max'])+set('fastMode','Fast mode')+links('claude_profile','agent_access'))
register('claude_profile','Claude profile','claude',()=>input('Profile name','profile','Studio')+pick('loginType','Connection',['Local session','Managed account'])+pick('permission','Approval',['Always ask','Ask for changes','Allow'])+actions(demo('Connect','link'),demo('Save profile','check','primary')))
register('codex_files','Attach files','folder',()=>search('Search project files')+itemGrid(['paper','pdf','photo','sheet','code','archive'])+empty+actions(to('drawer','Browse','folder'),demo('Attach','plus','primary')))
register('codex_tasks','Pip tasks','list',()=>card('In progress',sub('Map the ferry route','2 of 3 stops marked',to('pip_activity','View','eye')),progress(67))+links(['review_patch','Ready for review','Update the ferry schedule'],['chat_preview','Done','Organize the studio'])+actions(to('codex','New task','plus','primary')))
register('pip_activity','Pip activity','history',()=>sub('Map the ferry route','Working · 2 of 3',demo('Stop','stop','danger'))+progress(67)+keyList([['10:12','Opened the studio map'],['10:13','Found the pier'],['10:14','Drawing the final path…']])+links('review_patch','message_content'))
register('review_patch','Review changes','file',()=>card('welcome.md',hint('1 addition · 1 deletion'),`<div class="patch-preview"><del>− The boat leaves in the afternoon.</del><ins>+ The boat leaves at sunset.</ins></div>`)+actions(demo('Reject','close','danger'),demo('Accept changes','check','primary'))+links('editor','codex'))
register('message_content','Message details','file',()=>card('Pip · 10:14',hint('Pick up your print, then stop by the mailbox. The boat leaves Harbor Landing at sunset.'),actions(demo('Copy','copy'),to('note','Save as note','edit')))+links('pip_activity','codex'))
register('t3','T3 Code','t3',()=>sub('Seaside Studio','Island notes · Local workspace',status('Ready'))+links('chats','codex_tasks','review_patch','codex_files','models')+actions(to('codex','New thread','plus','primary'),to('desktop','Open on desktop','desktop')))
group('System','desktop')
register('desktop','Work Focus','work',null)
register('windows','Open windows','grid',()=>sub(desktopTitle(),'1 window',to('desktop','Overview','desktop'))+
  rows(sub(deskTaskName(),name(deskTask()),act('Rename','renameWindow','edit')))+links(['projects','Move or open a workspace'])+
  actions(to('launcher','Launcher','plus','primary'),to('window_settings','Layout','dwindle')))
commands.renameWindow=()=>{values.newWindowName=windowNames[desktopIndex()];go('window_name')}
commands.saveWindowName=()=>{windowNames[desktopIndex()]=values.newWindowName||'';back()}
register('window_name','Name this window','edit',()=>input('Window name','newWindowName',windowNames[desktopIndex()],'e.g. Release checks')+
  hint('Use this name in the dock and Launcher. Clear the name to use the app title again.')+
  actions(act('Cancel','back','','cancel'),act('Save name','saveWindowName','check','primary')))
register('focus_mode','Focus mode','moon',()=>card('Work Focus',hint('Keep your apps in view while the island is paused.'),set('quiet','Do not disturb'),set('muteIsland','Mute island audio'),actions(to('desktop','Enter Work Focus','work','primary'),to('hud','Return to island','island')))+links('window_settings','dock_settings'))
register('sound_sources','Sound sources','volume',()=>card('Device',speaker('systemVolume','Speakers'),speaker('micVolume','Microphone'))+card('Applications',speaker('volume','Island'),speaker('radio','Cove Radio'),speaker('volumeMedia','Browser'))+actions(act('System sound','soundPanel','sliders'),to('audio','Game sound','volume')))
register('calculator','Calculator','calculator',()=>`<div class="bay-calc"><output id="bay-result" aria-live="polite">${esc(calcText)}</output>${['AC','⌫','%','÷','7','8','9','×','4','5','6','−','1','2','3','+','0','.','±','='].map(n=>act(n,'calc:'+n,'',n==='='?'primary':'')).join('')}</div>`)
let calcText='0',operand=null,operator='',fresh=true
commands.calc=n=>{
  const x=Number(calcText)
  if(n==='AC'){calcText='0';operator='';operand=null;fresh=true}
  else if(n==='⌫')calcText=calcText.slice(0,-1)||'0'
  else if(n==='±')calcText=String(-x)
  else if(n==='%')calcText=String(x/100)
  else if(['+','−','×','÷','='].includes(n)){
    if(operator&&!fresh){const answer={'+':operand+x,'−':operand-x,'×':operand*x,'÷':operand/x}[operator];calcText=Number.isFinite(answer)?String(+answer.toPrecision(10)):'Error'}
    operator=n==='='?'':n;operand=Number(calcText);fresh=true
  }else{
    if(fresh||calcText==='Error')calcText='0'
    fresh=false
    if(n==='.'&&!calcText.includes('.'))calcText+='.'
    if(n!=='.'&&calcText.length<12)calcText=calcText==='0'?n:calcText+n
  }
  $('#bay-result').textContent=calcText
}
register('screens','Displays','desktop',()=>miniChoices('monitor',['Island','Display 2','Display 3'])+preview(values.monitor,'Display '+(values.monitor+1))+
  groupRow('screenMode','Display mode',['Island','Desktop','Mirror'])+pick('screenSize','Resolution',['1920 × 1080','2560 × 1440','3840 × 2160'])+set('mainDisplay','Make primary display')+links('window_settings','graphics'))
register('app_library','All apps','all_apps',appLibraryPage,'installed Linux apps grid list')
register('app_shortcuts','App shortcuts','plus',()=>hint('Add a Linux program that has no menu entry.')+
  card('Program',sub('No program selected','',demo('Choose program','folder')),input('Shortcut name','shortcutName','','App name'),
    actions(demo('Add shortcut','plus','primary')))+card('My shortcuts',hint('Shortcuts you add will appear here.')))
register('launcher','Launcher','launcher',launcherPage,'quick find search installed apps windows chats and files')
register('terminal','Terminal','terminal',()=>card('Seaside Studio',hint('Current folder · Projects / Island notes'),input('Command','command','','Type a command…'),actions(demo('Run','enter','primary')))+links('editor','debug_console'))
register('stats','Performance','sliders',()=>card('Frame time',sub('60 FPS','16.7 ms per frame · Sample'),progress(60),keyList([['GPU','Forward+ · Ultra'],['Scene','3840 × 2160'],['Render scale',values.render+'%'],['Video memory','2,108 MiB']]))+set('show_fps','Show frame rate')+links('graphics','debug_console'))
register('debug_console','Debug console','terminal',()=>search('Filter events')+card('Session log',...['Loaded Seaside Studio','Ready · 88 registered panels','Connected island controls','Previewing local UI'].map((s,i)=>`<div data-search="log">${sub('10:4'+i,s)}</div>`))+empty+input('Command','debugCommand','','Type a console command…')+actions(demo('Run','enter'),to('debug_clear','Clear','trash','danger'))+links('stats'))
register('debug_clear','Clear log?','trash',()=>hint('Clear the events displayed in the preview console?')+actions(act('Cancel','back','','cancel'),demo('Clear log','trash','danger')))
group('Reference','bookmark')
register('index','All screens','grid',()=>directory())
register('guide','UI guide','bookmark',null)
register('kitchen','Kitchen sink','build',null,'components motion states')
