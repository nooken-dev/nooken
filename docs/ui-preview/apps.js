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
  if(!d)return '<h2>Device details</h2>'+hint('Choose a device or add a connection to get started.')
  if(d.plugin){
    return `<header>${badge(d.ico)}<h2>${esc(d.label)}</h2></header><div class="device-readings">${d.plugin.options()}</div>`
  }
  const printer=d.kind==='printer'
  const header=standalone?'':deviceTitle(d.label,printer?printerSubtitle:'Web dashboard')
  const toolbar=actions(printer?button('Camera',`data-act="openPrinterCamera:${d.id}" aria-label="View printer camera" data-tooltip="View printer camera"`,'video_camera'):'',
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
    `<div class="bay-card device-location">${icon(d.prop?'home':'link')}${sub(d.prop||'No island link',d.prop?'Puffin Bay  (3.5, -1.1)':'Available in Devices',
      (d.prop&&!standalone?round('data-act="visitDevice:'+d.id+'" data-tooltip="Walk over"','Walk over','location'):'')+act(d.prop?'Manage links':'Link object','connection:link','link'))}</div></div>`
}
commands.visitDevice=id=>{go('hud');toast('Walk over · '+currentDevice(id).prop)}
function deviceLink(d,standalone=false){
  if(!d)return ''
  const printer=d.kind==='printer', prop=printer?'3D printer':'Network console'
  const linked=d.prop?d:printer?worldPrinter():null
  return (standalone?'':deviceTitle(printer?'Link a printer':'Link a network console',d.label))+
    card('',sub(prop,linked?'Linked to '+linked.label:'Puffin Bay',act(d.prop?'Unlink':linked?'Replace link':'Link','toggleDeviceLink',d.prop?'minus':'link')))+
    actions(demo('Build another','build'),act('Done','returnDevice','check'))
}
const printerWidgetSettings=()=>card('Island HUD',set('printer','Show printer widget','Show your current print and filament on the HUD.'))
function printerPluginOptions(){
  const saved=localPrinters()
  const index=Math.min(values.configPrinter||0,Math.max(0,saved.length-1))
  const record=saved[index]
  const id=record?.id||'new'
  return card('Printer',saved.length>1?pick('configPrinter','Printer',saved.map(d=>d.label)):'',
    input('Device name','printerName_'+id,record?.label||'','Workshop printer',false,48),
    input('Printer address','printerHost_'+id,record?.address||'','Local IPv4 or IPv4:port'),hint(printerAddressNote),
    '<p class="device-issue" role="status" hidden></p>',
    actions(act('Save & test connection','savePluginPrinter','wifi','primary'),saved.length?act('Pair another printer','connection:printer','plus'):''))+
    printerWidgetSettings()+(view==='devices'?'':actions(act('Open devices','openConfiguredPrinter','eye')))
}
commands.openConfiguredPrinter=()=>{
  go('devices')
  const selected=localPrinters()[values.configPrinter||0]?.id
  if(selected)commands.selectDevice(selected)
}
const validPrinterAddress=address=>{
  const [host,port='',extra]=address.split(':'), parts=host.split('.').map(Number)
  const privateAddress=parts.length===4&&parts.join('.')===host&&parts.every(p=>Number.isInteger(p)&&p>=0&&p<=255)&&
    (parts[0]===10||parts[0]===127||parts[0]===192&&parts[1]===168||parts[0]===172&&parts[1]>=16&&parts[1]<=31)
  return privateAddress&&(port===''||/^\d{1,5}$/.test(port)&&+port>0&&+port<65536)&&extra===undefined
}
commands.savePluginPrinter=()=>{
  const scope=view==='devices'?devicesPanel:content
  const nameInput=scope.querySelector('[data-store^=printerName_]')
  const hostInput=scope.querySelector('[data-store^=printerHost_]')
  const label=nameInput.value.trim(),address=hostInput.value.trim()
  const record=localPrinters()[values.configPrinter||0]
  const issue=scope.querySelector('.device-issue')
  issue.hidden=false
  if(!label||!validPrinterAddress(address)){
    issue.textContent=label?'Use a private IPv4 address and optional port.':'Choose a name for this printer.'
    ;(label?hostInput:nameInput).focus()
    return
  }
  if(record)Object.assign(record,{label,address})
  else connections.push({id:'paired-'+(++connectionNumber),kind:'printer',label,address,reading:'Ready',prop:''})
  issue.textContent='Connection saved. Checking status…'
  setTimeout(()=>{if(issue.isConnected)issue.textContent='Connection saved · Ready'},300)
}
function deviceForm(d,task,standalone=false){
  const editing=task==='edit', printer=!editing||d?.kind==='printer'
  const book=printerPairBook()
  const title=editing?(printer?'Edit printer':'Edit dashboard'):'Pair printer'
  const note=printer?printerAddressNote:'Use a dashboard link without login details or tokens. Sign in through the island browser.'
  const footer=confirmDeviceRemove?card('',hint('Remove this saved device and its island links?'),
    actions(act('Keep device','keepDevice','','cancel'),act('Remove device','forgetDevice','trash','danger'))):
    actions(editing?act('Remove','askForgetDevice','trash','danger'):'',act('Cancel','returnDevice','','cancel'),act(editing?'Save':'Pair','saveDevice','check','primary'))
  return (book?`<p class="device-pair-subtitle">${printerSubtitle}</p>`:standalone?'':deviceTitle(title,printer?printerSubtitle:'Web dashboard'))+
    `<div class="device-form">${card('Connection',input('Device name','deviceName',d?.label||'',printer?'Workshop printer':'Home server',false,48),
    `<div>${input(printer?'Printer address':'Dashboard URL','deviceHost',d?.address||'',printer?'Local IPv4 or IPv4:port':'https://device.local/dashboard',false,printer&&!editing?32:0)}${hint(note)}</div>`,
      !editing?actions(act('Use saved printer from slicer','samplePrinter','download')):'',
      pairHere?hint('This will link to 3D printer on the island.'):'','<p class="device-issue" role="status" hidden></p>')}
      ${editing&&printer?printerWidgetSettings():''}${footer}</div>`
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
const printerPairBook=()=>view==='device_edit'&&deviceTask==='printer'&&history.at(-1)?.view!=='device_detail'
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
  const valid=printer?validPrinterAddress(address):/^https?:\/\/[^\s@?#]+$/.test(address)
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
  if(event.key!=='Enter')return
  if(event.target.matches('[data-store^=printerName_]')){
    event.preventDefault()
    deviceFormScope().querySelector('[data-store^=printerHost_]')?.focus()
    return
  }
  if(event.target.matches('[data-store^=printerHost_]')){
    event.preventDefault()
    commands.savePluginPrinter()
    return
  }
  if(!event.target.closest('.device-form'))return
  const scope=deviceFormScope()
  if(event.target.dataset.store==='deviceName'){event.preventDefault();scope.querySelector('[data-store=deviceHost]').focus()}
  if(event.target.dataset.store==='deviceHost'){event.preventDefault();scope.querySelector('[data-act=saveDevice]')?.click()}
})
addEventListener('resize',fitDevices)
register('device_detail','3D printer','snapmaker_u1',()=>worldPrinter()?deviceBody(worldPrinter(),true):unlinkedPrinter())
register('device_edit','Edit printer','edit',()=>deviceForm(currentDevice(formDevice)||worldPrinter(),deviceTask||'edit',true))
register('device_link','Link a printer','link',()=>deviceLink(currentDevice(formDevice)||worldPrinter()||localPrinters()[0],true)||hint('Pair a printer to link it to the island.'))
register('device_preview','Slicer preview','cube',()=>`<div class="device-print-preview bay-card">${artTile('model')}</div><p class="printer-camera-stamp">Buoy stand.gcode</p>`)
const tailnetPeers=[
  {name:'Harbor',system:'Linux',dns:'harbor.example.invalid',ip4:'192.0.2.5',ip6:'2001:db8::5',local:true,icon:'desktop'},
  {name:'Boathouse',system:'Linux',dns:'boathouse.example.invalid',ip6:'2001:db8::6',online:true,icon:'desktop'},
  {name:'Lighthouse',system:'iOS',dns:'lighthouse.example.invalid',ip4:'192.0.2.7',icon:'phone'}
]
const tailnetTabs={devices:'Devices',transfers:'Transfers',settings:'Settings'}
const tailnetSwitches=[['dns','Use Tailscale DNS'],['routes','Use subnet routes'],['shields','Block incoming connections'],
  ['ssh','Allow Tailscale SSH to this device'],['lan','Allow LAN access through an exit node'],
  ['advertise','Offer this device as an exit node'],['updates','Automatic updates']]
let tailnetTab='devices',tailnetSearch='',tailnetSelection=1,tailnetMenu=false,tailnetNotice='',tailnetRefreshTimer=0
let transferActivity='No files transferred this session.',tailnetTransferTimer=0
function resetTailnet(){tailnetTab='devices';tailnetSearch='';tailnetSelection=1;tailnetMenu=false;tailnetNotice=''}
const tailnetStatus=()=>values.tailscale?'Connected':'Disconnected'
const tailnetPeerStatus=peer=>peer.local?'This device':(values.tailscale&&peer.online?'Online':'Offline')+' · '+peer.system
const tailnetAction=(label,command,icon='',primary=false,disabled=false,description='')=>
  button(label,`data-act="${command}"${disabled?' disabled':''}${description?' data-tooltip="'+esc(description)+'"':''}`,icon,primary?'primary':'')
function tailnetPreferences(embedded=false){
  return (embedded?`<div class="row tailnet-settings-status">${set('tailscale','Connect to Tailscale',tailnetRefreshTimer?'Refreshing devices…':tailnetStatus())}${round('data-act="tailscaleRefresh" data-tooltip="Refresh Tailscale"'+(tailnetRefreshTimer?' disabled':''),'Refresh Tailscale','reload')}</div>`:'')+
    rows(...tailnetSwitches.map(([key,label])=>set(key,label)),pick('exitNode','Exit node',['None','Boathouse']),
      `<div class="tailnet-name">${input('Device name','tsName',tailnetPeers[0].name,'System name',false,63)}${act('Apply','tailscaleName')}</div>`)
}
function tailnetDeviceList(){
  const term=tailnetSearch.trim().toLowerCase()
  const visible=tailnetPeers.map((peer,i)=>[peer,i]).filter(([peer])=>
    [peer.name,peer.dns,peer.ip4,peer.ip6,peer.system,tailnetPeerStatus(peer)].join(' ').toLowerCase().includes(term))
  if(!visible.some(([,i])=>i===tailnetSelection))tailnetSelection=visible.find(([,i])=>i!==0)?.[1]??visible[0]?.[1]??-1
  return visible.map(([peer,i])=>`<button type="button" class="entry tailnet-peer" data-act="tailscalePeer:${i}" aria-pressed="${i===tailnetSelection}">
    ${glyph(peer.icon)}<span><b>${esc(peer.name)}</b><small>${esc(tailnetPeerStatus(peer))}</small></span>
    <i class="tailnet-dot" data-online="${values.tailscale&&Boolean(peer.local||peer.online)}" aria-hidden="true"></i></button>`).join('')
}
function tailnetInspector(){
  const peer=tailnetPeers[tailnetSelection]
  if(!peer)return hint('No devices match your search.')
  const presence=peer.local?`${tailnetStatus()} · This device · ${peer.system}`:tailnetPeerStatus(peer)
  const header=`<header>${glyph(peer.icon)}<div><h3>${esc(peer.name)}</h3>${hint(presence)}</div></header>`
  if(tailnetMenu)return header+card('',
    `<div class="row"><h3>Connect via SSH</h3>${round('data-act="closeTailnetMenu" data-tooltip="Close SSH options"','Close SSH options','close')}</div>`,
    input('SSH username (optional)','tailnetLogin','','SSH username (optional)',false,64),
    rows(...[['OpenSSH','Uses your system SSH client and its configured credentials.'],['Tailscale SSH','Uses your tailnet identity. The destination must have Tailscale SSH enabled.']].map(([label,desc])=>
      `<button type="button" class="entry tailnet-method" data-act="tailnetConnectMethod" aria-label="${esc(label+'. '+desc)}"><span><b>${label}</b><small>${desc}</small></span>${glyph('right')}</button>`)))
  const addressRows=[['Hostname',peer.dns],['IPv4 address',peer.ip4],['IPv6 address',peer.ip6]].filter(([,value])=>value)
  const network=`<section class="tailnet-addresses"><h3>Network</h3>${addressRows.map(([label,value])=>`<div class="tailnet-address"><span>${label}</span>
    ${round('data-act="tailscaleCopy:'+esc(label)+'" data-tooltip="Copy '+label+'"','Copy '+label,'copy')}<code title="${esc(value)}">${esc(value)}</code></div>`).join('')}</section>`
  return header+network+(peer.local?'':actions(tailnetAction('Send files','tailnetTransfer:Send','send',true,!values.tailscale||!peer.online||Boolean(tailnetTransferTimer),
    peer.online?'Choose files to send to this device':'Taildrop is unavailable for this device'),
    tailnetAction('Connect','tailscaleConnect','terminal',false,!values.tailscale,'Show SSH connection options')))
}
function tailnetPanel(){
  const preferences=tailnetTab==='settings'?tailnetPreferences():tailnetTab==='transfers'?
    rows(sub('Taildrop inbox','Choose a folder for files received from your devices.',tailnetAction('Receive files…','tailnetTransfer:Receive','download',true,!values.tailscale||Boolean(tailnetTransferTimer))),
      sub('Transfer activity',transferActivity,tailnetTransferTimer?act('Cancel transfer','cancelTailnetTransfer') :'')):''
  const devices=tailnetTab==='devices'?`<div class="tailnet-device-layout"><div class="tailnet-directory">
    <label class="bay-search">${icon('find')}<input class="sink-text" data-tailnet-search type="search" value="${esc(tailnetSearch)}" placeholder="Find a device" aria-label="Find a device" autocomplete="off"></label>
    ${hint(values.tailscale?'1 of 2 peers online':'0 of 2 peers online')}<div data-tailnet-list>${tailnetDeviceList()}</div></div>
    <div class="tailnet-inspect" data-tailnet-inspector>${tailnetInspector()}</div></div>`:''
  return `<div class="tailnet-app"><div class="tailnet-header"><div class="tailnet-title">${badge('tailscale_app')}
    <div><h2>Tailscale</h2><p title="example.invalid"><i class="tailnet-dot" data-online="${Boolean(values.tailscale)}" aria-hidden="true"></i> ${tailnetStatus()} · ${esc(tailnetPeers[0].name)}</p></div></div>
    ${set('tailscale','Tailscale connection')}${round('data-act="tailscaleRefresh" data-tooltip="Refresh devices"'+(tailnetRefreshTimer?' disabled':''),'Refresh devices','reload')}
    ${round('data-act="back" data-tooltip="Close Tailscale"','Close Tailscale','close')}</div>
    <div class="tailnet-tabs" role="group" aria-label="Tailscale sections">${Object.entries(tailnetTabs).map(([id,label])=>
      button(label,`data-act="tailscaleTab:${id}" aria-pressed="${tailnetTab===id}"`,'',tailnetTab===id?'primary':'')).join('')}
      <span role="status" data-tailnet-notice>${esc(tailnetNotice)}</span></div>
    <div class="tailnet-body">${preferences}${devices}</div>
    <div class="tailnet-perk">${badge('tailscale')}${sub('Tailscale pendant',values.pendant?'Equipped':'Not equipped',tailnetAction(values.pendant?'Unequip':'Equip','tailscaleWear','',false,false,
      (values.pendant?'Unequip':'Equip')+' Tailscale pendant'))}</div></div>`
}
register('tailscale','Tailscale','tailscale_app',tailnetPanel)
const renderTailnet=focus=>{if(view==='devices')paintDevice();else render(false,focus)}
commands.tailscaleTab=tab=>{tailnetTab=tab;tailnetMenu=false;tailnetNotice='';redraw()}
commands.tailscalePeer=index=>{tailnetSelection=Number(index);tailnetMenu=false;redraw()}
commands.tailscaleConnect=()=>{tailnetMenu=true;render(false,'[data-store=tailnetLogin]')}
commands.closeTailnetMenu=()=>{tailnetMenu=false;render(false,'[data-act=tailscaleConnect]')}
commands.tailnetConnectMethod=()=>{commands.closeTailnetMenu();toast('Connection options closed')}
commands.tailscaleName=()=>{
  const name=(values.tsName||'').trim()
  if(!name)return
  tailnetPeers[0].name=name
  tailnetNotice='Device name updated'
  renderTailnet('[data-act=tailscaleName]')
}
commands.tailscaleRefresh=()=>{
  tailnetNotice='Refreshing devices…'
  tailnetRefreshTimer=setTimeout(()=>{
    tailnetRefreshTimer=0
    tailnetNotice='Devices refreshed'
    if(['tailscale','tailscale_settings'].includes(view)||view==='devices'&&deviceId==='tailscale')renderTailnet()
  },280)
  renderTailnet()
}
commands.tailscaleCopy=async label=>{
  const value=tailnetPeers[tailnetSelection][{'Hostname':'dns','IPv4 address':'ip4','IPv6 address':'ip6'}[label]]
  try{
    await navigator.clipboard.writeText(value)
    tailnetNotice='Copied '+(label==='Hostname'?'hostname':label)
  }catch{tailnetNotice=value}
  const notice=content.querySelector('[data-tailnet-notice]')
  if(notice)notice.textContent=tailnetNotice
}
commands.tailscaleWear=()=>{values.pendant=!values.pendant;redraw()}
commands.tailnetTransfer=direction=>openDialog(direction==='Send'?'Send files to '+esc(tailnetPeers[tailnetSelection].name):'Save Taildrop files in…',
  card('',sub(direction==='Send'?'Tide report.pdf':'Studio storage','',act(direction+' sample file','finishTailnetTransfer:'+direction,'check','primary'))))
commands.finishTailnetTransfer=direction=>{
  modal.close()
  const destination=tailnetPeers[tailnetSelection]?.name
  transferActivity=direction==='Send'?'Sending a file…':'Receiving files…'
  tailnetTab='transfers'
  tailnetTransferTimer=setTimeout(()=>{
    tailnetTransferTimer=0
    transferActivity=direction==='Send'?'File sent to '+destination:'Received one file'
    tailnetNotice=transferActivity
    if(view==='tailscale')redraw()
  },950)
  redraw()
}
commands.cancelTailnetTransfer=()=>{
  clearTimeout(tailnetTransferTimer)
  tailnetTransferTimer=0
  transferActivity='Transfer cancelled'
  redraw()
}
document.addEventListener('input',event=>{
  if(!event.target.hasAttribute('data-tailnet-search'))return
  tailnetSearch=event.target.value
  tailnetMenu=false
  content.querySelector('[data-tailnet-list]').innerHTML=tailnetDeviceList()
  content.querySelector('[data-tailnet-inspector]').innerHTML=tailnetInspector()
})
document.addEventListener('keydown',event=>{
  if(view==='tailscale'&&tailnetMenu&&event.key==='Escape'&&!modal.open){
    event.preventDefault()
    event.stopImmediatePropagation()
    commands.closeTailnetMenu()
  }else if(event.key==='Enter'&&event.target.matches('[data-store=tsName]')){
    event.preventDefault()
    commands.tailscaleName()
  }else if(view==='tailscale'&&['ArrowUp','ArrowDown'].includes(event.key)&&event.target.matches('[data-tailnet-search],.tailnet-peer')){
    event.preventDefault()
    event.stopImmediatePropagation()
    cycleFocus([content.querySelector('[data-tailnet-search]'),...content.querySelectorAll('.tailnet-peer')],event.key==='ArrowDown'?'ArrowRight':'ArrowLeft')
  }
},true)
const watchStraps=['Lagoon','Mandarin','Blueberry','Graphite']
const watchFaceReadings=[
  ['cpu','CPU','16 logical processors','Show CPU activity over the last minute'],
  ['ram','Memory','23 / 192 GiB used','Show memory use over the last minute'],
  ['disk_free','Disk free','542 GiB available','Show available space on the drive that stores your island']
]
let watchChart=0,watchBandPreview=null
register('watch','Puffin Watch','watch',()=>{
  const band=watchBandPreview??values.watch_band
  const strap=watchStraps[band].toLowerCase()
  const [metric,label]=watchFaceReadings[watchChart]
  const storage=metric==='disk_free'
  const tip=values.watch?'Remove the watch and hide live readings':'Show live readings on the island and at your desk'
  return `<div class="wearable-watch" data-strap="${strap}"><div class="watch-hardware"><div class="watch-screen">
    <header><h3>Puffin Watch</h3><span>WSL · GPU ${watchSamples.gpu[0]}</span>${round('data-act="back" data-tooltip="Close watch · Esc"','Close watch','close')}</header>
    <div class="watch-face-readings">${rings()}<div>${watchFaceReadings.map(([id,name,detail,help],i)=>
      `<button type="button" class="watch-reading-button" data-act="watchChart:${i}" data-reading="${watchMetrics[id].accent}"
        aria-pressed="${i===watchChart}" data-tooltip="${esc(help)}"><span class="row"><b>${name}</b><strong>${watchSamples[id][0]}</strong></span><small>${detail}</small></button>`).join('')}</div></div>
    <section class="watch-history" data-reading="${watchMetrics[metric].accent}"><div class="row"><b>${storage?'Island storage':label+' · Last minute'}</b>
      <strong>${storage?'542 GiB available':watchChart===0?'Peak 14%':'Peak 13%'}</strong></div>
      ${storage?progress(watchSamples.disk_free[1])+hint('Free to use on this volume'):`<div class="watch-graph" role="img" aria-label="${label} activity over the last minute"></div>`}</section>
    <footer><div><small>${watchStraps[band]} band</small><div class="watch-swatches">${watchStraps.map((name,i)=>
      `<button type="button" class="round" data-act="watchBand:${i}" data-strap="${name.toLowerCase()}" aria-pressed="${i===band}" aria-label="${name} band">${i===band?glyph('check'):''}</button>`).join('')}</div></div>
      <div><small>${values.watch?'On your wrist':'Preview'}</small>${button(values.watch?'Take off':'Wear watch',`data-act="wearWatchFromFace" data-tooltip="${tip}"`,'','primary')}</div></footer>
  </div></div></div>`
})
commands.watchChart=index=>{watchChart=Number(index);redraw()}
commands.watchBand=index=>{
  watchBandPreview=Number(index)
  if(values.watch)values.watch_band=watchBandPreview
  redraw()
}
commands.wearWatchFromFace=()=>{
  values.watch=!values.watch
  if(watchBandPreview!==null)values.watch_band=watchBandPreview
  watchBandPreview=null
  back()
}
register('visor','VR Headset','visor',()=>card('Headset',sub('Island view','Desktop is ready',status('Connected')),actions(to('desktop','Enter Work Focus','desktop','primary')))+pluginLink('visor'))
register('printer_camera','Printer camera','video_camera',()=>`<div class="printer-camera-stage"><div class="printer-camera-frame"><img src="${gameData.printerCamera}" alt="Sample view inside the printer"></div></div>
  <div class="printer-camera-stamp" role="status">Live  ·  Sample frame</div>`)
register('model','Model Studio','cube',()=>studioMarkup(false))
register('toolpath','Toolpath preview','tracks',()=>studioMarkup(true))
const samplePluginActive=()=>installedSamples.has(samplePlugin.id)&&values.helloPlugin
function renderPluginStatus(){
  return samplePluginActive()?'<div class="addon-status" role="status">Hello from the island</div>':''
}
const addonAction=(label,command,item)=>button(label,`data-act="${command}" aria-label="${esc(label+' '+item)}"`,'','addon-action')
register('plugin_content','Plugin content','group',()=>hint('Commands and items from enabled plugins.')+
  (samplePluginActive()?card('Island add-on',sub('Say hello','Command',addonAction('Run','runSamplePlugin','Say hello')),
    sub('Wharf marker','Model',addonAction(values.sampleMarker?'Remove':'Place nearby','placeSampleMarker','Wharf marker')),
    sub('Sailor cap','Wearable',addonAction(values.sampleCap?'Take off':'Wear','wearSampleCap','Sailor cap'))):'')+
  (robotActive()?card(robotPlugin.label,sub(robotPlugin.label,'Playable character',
    addonAction('Preview','previewHarborRobot',robotPlugin.label))):'')+
  (samplePluginActive()||robotActive()?'':card('No add-on commands or items',hint('Install and enable an add-on in Plugins to use it here.')))+
  actions(to('plugins','Manage plugins','group'),act('Done','back','check','primary')))
commands.previewHarborRobot=()=>{go('style');values.lookCharacter=1;redraw()}
commands.runSamplePlugin=()=>toast('Hello from the island')
commands.placeSampleMarker=()=>{values.sampleMarker=!values.sampleMarker;redraw()}
commands.wearSampleCap=()=>{values.sampleCap=!values.sampleCap;redraw()}
register('plugin_file_viewer','Preview island note','eye',()=>samplePluginActive()?
  '<h2>Island notes</h2>'+card('',hint('Check the mooring ropes before the ferry arrives. Leave the lamp on for the evening crew.')):
  hint('Enable Island add-on in Plugins to preview this file.'))
const homeDevices=[
  {name:'Reading lamp',entity:'light.reading_lamp',kind:'lamp_desk',on:true,level:60,step:1,prop:'Study lamp'},
  {name:'Desk fan',entity:'fan.desk_fan',kind:'fan',on:true,level:50,step:25,prop:''}
]
Object.assign(values,{homeConnected:true,homeSelected:0,homeAddress:'https://home.example.org',homeTrust:false})
const homeDevice=()=>homeDevices[values.homeSelected]
const homeWindowContent=(body,...buttons)=>`<div class="home-connection-form"><div class="home-connection-scroll">${body}</div>${actions(...buttons)}</div>`
function homePairing(updating){
  const address=updating?`<label class="sink-field"><span class="sink-label">Server address</span><input class="sink-text" value="${esc(values.homeAddress)}" readonly></label>`:
    input('Server address','homeAddress','','https://home.example.org  or  http://homeassistant.local:8123',false,512)
  const banner=`<section class="home-connection-banner"><span class="home-connection-art">${artTile('lamp_desk')}</span><div>
    <h2>Your lights and fans</h2>${hint('Check real devices from your phone, or link them to lamps and fans around the island.')}</div></section>`
  const token=`<label class="sink-field"><span class="sink-label">Long-lived access token</span>
    <input class="sink-text" id="home-token" type="password" autocomplete="off" maxlength="2048" placeholder="Sample token"></label>`
  const consent=`<div data-home-consent ${values.homeAddress.trim().toLowerCase().startsWith('http://')?'':'hidden'}>
    ${set('homeTrust','Trust this private network','HTTP would send a real token without encryption.')}</div>`
  return homeWindowContent(banner+address+token+hint('In Home Assistant, go to your profile → Security → Long-lived access tokens. Use sample text in this preview.')+
    consent+'<p class="home-connection-feedback" role="status" hidden></p>',
    act('Back','back','back'),act(updating?'Update token':'Connect','connectHome','link','primary'))
}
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
register('home_disconnect','Disconnect this home?','home',()=>homeWindowContent(
  `<section class="home-disconnect-banner">${glyph('lock')}${hint('This removes the saved token from this PC and unlinks your island props. Your real devices stay as they are.')}</section>`+
  hint(values.homeAddress)+hint('You can also revoke this token in your Home Assistant profile under Security.'),
  act('Keep connected','back','back'),act('Disconnect','forgetHome','trash','danger')))
commands.selectHome=i=>{values.homeSelected=Number(i);redraw()}
commands.homeProp=kind=>{values.homeSelected=kind==='fan'?1:0;go('home_assistant')}
commands.homePower=()=>{homeDevice().on=!homeDevice().on;redraw()}
commands.applyHomeLevel=()=>{homeDevice().level=Number(values.homeLevel);redraw()}
commands.refreshHome=()=>toast('Device list refreshed.')
commands.linkHome=prop=>{homeDevice().prop=prop;back()}
commands.unlinkHome=()=>{homeDevice().prop='';redraw()}
commands.connectHome=()=>{
  const address=values.homeAddress.trim()
  const token=content.querySelector('#home-token'),feedback=content.querySelector('.home-connection-feedback')
  if(!token||!feedback)return
  const fail=(message,field)=>{
    feedback.hidden=false
    feedback.textContent=message
    field?.focus()
  }
  if(!/^https?:\/\//i.test(address)){fail('Enter the address of your Home Assistant server.',content.querySelector('[data-store=homeAddress]'));return}
  if(!token.value.trim()){fail('Enter a sample token.',token);return}
  if(address.toLowerCase().startsWith('http://')&&!values.homeTrust){fail('Use HTTPS or confirm that you trust this private network.');return}
  token.value=''
  values.homeConnected=true
  values.homeTrust=false
  if(view==='home_reconnect')back();else redraw()
}
commands.forgetHome=()=>{
  homeDevices.forEach(device=>device.prop='')
  Object.assign(values,{homeConnected:false,homeAddress:'',homeTrust:false})
  back()
}
document.addEventListener('keydown',event=>{
  if(event.key!=='Enter')return
  if(event.target.dataset.store==='homeAddress'){
    event.preventDefault()
    content.querySelector('#home-token')?.focus()
  }else if(event.target.id==='home-token'){
    event.preventDefault()
    commands.connectHome()
  }
})
group('Workspace','work')
const desks=['Seaside Studio','Garden nook','Harbor desk']
function deskApps(physical=false){
  const apps=[['chrome','browser','Chrome','browser'],['t3','t3','T3 Code','t3'],['editor','mousepad','Mousepad','editor'],
    ['terminal','terminal','Terminal','terminal'],['codex','codex','Codex CLI','codex'],
    ['opencode','opencode','OpenCode'],['claude','claude','Claude']]
  return `<div class="bay-tiles desk-apps">${apps.map(([id,art,label,page])=>
    `<button class="choice" data-desk-app="${id}" data-desk-art="${art}" data-desk-title="${label}"
      aria-label="${esc(label+appKeyTip(id))}" data-tooltip="${esc(label+'\n'+appShortcutHelp)}"
      ${physical?`data-act="computerApp:${id}:${page||''}"`:page?`data-go="${page}"`:`data-demo="${label}"`}>${appIconWithKey(badge(art),id)}<span>${label}</span></button>`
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
      actions(to('corner_sites','Visit a desk','location'),to('build','Build workstation','build'),awayFromIsland()?'':to('build','Build home','home'))+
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
const presetApps={firefox:'Firefox',editor:'Mousepad',t3:'T3 Code',terminal:'Terminal',claude:'Claude Code',claude_chat:'Claude Chats'}
commands.cornerPreset=label=>{
  for(const app of Object.keys(presetApps))values['start_'+app]=gameData.presets[label].includes(app)
  redraw()
}
register('corner_preset','App set','grid',()=>title('Start with a preset')+
  actions(...Object.keys(gameData.presets).map(label=>act(label,'cornerPreset:'+label)))+
  card('Choose apps',rows(...Object.entries(presetApps).map(([app,label])=>set('start_'+app,label))))+
  pick('deskLayout','Window layout',['Use default',...layouts])+
  actions(act('Cancel','back','','cancel'),act('Save set','back','check','primary')))
register('computer','Computer','desktop',workComputer)
screens.get('computer').title=()=>desks[values.selectedDesk]
register('computer_transfer','Copy computer profile','copy',workComputerTransfer)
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
  input('Project folder','projectPath','','Create a new folder on this island')+actions(act('Browse…','previewFileMode:folder:stay','folder'))+
  title('Corner colour')+`<div class="paints">${cornerFinishes.map((name,i)=>`<button class="round" data-set="cornerColor:${i}" aria-label="${name}" aria-pressed="${values.cornerColor===i}" style="background:var(--corner-${i+1})">${values.cornerColor===i?icon('check'):''}</button>`).join('')}</div>`+
  title('Website sign-ins')+miniChoices('cornerSites',['Shared','Separate'])+input('Notes','cornerNotes','','',true)+
  `<div class="actions form-footer">${act(editedDesk<0?'Create corner':'Save changes','saveCorner','check','primary')}</div>`)
prepareCorner(-1)
register('corner_sites','Visit a desk','laptop',()=>hint(desks[values.selectedDesk])+
  links(['computer','On this island',desks[values.selectedDesk]+' · Desk 1'])+
  actions(to('build','Build another workstation','build','primary')))
register('keypad','Desk keys','keypad',()=>workKeypad(false))
register('keypad_edit','Edit desk keys','keypad',()=>workKeypad(true))
register('drawer','Project drawer','drawer',workDrawer)
register('reader','Document reader','file',workReader)
register('report_notes','Reading notes','edit',workReaderNotes)
register('document_link','Open a link from this PDF?','link',workDocumentLink)
register('table','Tables','grid',workTable)
register('board','Research board','board',workBoard)
const meetingMaterials={presentation:'Presentation',whiteboard:'Whiteboard',banner:'Banner',handout:'Handout'}
const meetingSlides=[['Island design review','A new landing for the harbor'],['The design','Keep the approach clear for the ferry. Leave room for deliveries.'],['Next steps','Review the plan from the island and walk the route.']]
let meetingKind='presentation',meetingSlide=0,meetingNotes=false,meetingFull=false,meetingSharing='',meetingFeed='',meetingPlaying=false,meetingCopy=0
const meetingShelves=[{name:'Studio shelf',place:'Seaside Studio',files:['Island notes.md','Deliveries.csv']},
  {name:'Harbor chest',place:'Harbor Landing',files:['Tide report.pdf']}]
let meetingSourceReview=-1,meetingSourceGrant=-1
function meetingSourcePermission(){
  const shelf=meetingShelves[meetingSourceGrant]
  return permissionRow('Meeting sources',Boolean(shelf),'Shared',shelf?act('Stop sharing','revokeMeetingSources','','primary'):
    act('Choose storage','chooseMeetingSources','folder','primary'),
    'Share copies in one labelled container with connected agents. They can read text, view PDFs, photos and video frames, and use them in a meeting. Project folders and Pockets stay private.',
    shelf?shelf.name+' · '+shelf.place:'')
}
register('meetings','Meetings','board',()=>card('Island design review',hint('Here'),
  actions(...Object.entries(meetingMaterials).map(([kind,label])=>act(label,'openMeetingMaterial:'+kind,'',kind==='presentation'?'primary':''))))+
  card('Garden plans',hint('Harbor Landing'),actions(act('Visit room','visitMeetingRoom','location'),act('Whiteboard','openMeetingMaterial:whiteboard'))))
commands.visitMeetingRoom=()=>{go('hud');toast('Harbor Landing')}
commands.openMeetingMaterial=kind=>{
  meetingKind=kind
  meetingSlide=0
  meetingNotes=meetingFull=false
  meetingFeed=meetingSharing=''
  go('meeting')
}
function meetingSources(){
  const shelf=meetingShelves[meetingSourceReview]
  if(shelf)return `<h3>${esc(shelf.name+' · '+shelf.place)}</h3>`+
    hint('All connected agents can read these files, including later edits. New files stay private until you share again.')+
    card('',...shelf.files.map(hint))+actions(act('Back to storage','backMeetingStorage','back'),
      act(`Share ${shelf.files.length} ${shelf.files.length===1?'file':'files'}`,'shareMeetingSources','check','primary'))
  return hint('Choose one labelled container to review the files inside. Only copies stored directly in it can be shared.')+
    card('',...meetingShelves.map(({name,place,files},i)=>sub(name,place,act(`Review ${files.length} ${files.length===1?'file':'files'}`,'reviewMeetingSources:'+i,'','primary'))))+
    actions(act('Cancel','back','back','cancel'))
}
register('meeting_sources','Meeting sources','folder',meetingSources)
commands.chooseMeetingSources=()=>{meetingSourceReview=-1;go('meeting_sources')}
commands.reviewMeetingSources=index=>{meetingSourceReview=Number(index);render(false,'[data-act=backMeetingStorage]')}
commands.backMeetingStorage=()=>{meetingSourceReview=-1;redraw()}
commands.shareMeetingSources=()=>{meetingSourceGrant=meetingSourceReview;meetingSourceReview=-1;back()}
commands.revokeMeetingSources=()=>{meetingSourceGrant=-1;redraw()}
function meetingPresentation(){
  if(meetingSharing)return card('Open apps',hint('For a live call, open Meet in your browser and choose that window here. Anyone viewing this TV can see the window.'),
    act('Browser · Puffin Bay','meetingStartFeed:Browser','browser','primary'))+
    card('Island videos',act('The harbor at dusk','meetingStartFeed:Video','play'))+
    actions(act('Back to presentation','meetingShare','back','primary'))
  const [title,subtitle]=meetingSlides[meetingSlide]
  const toolbar=actions(!meetingFull&&!meetingFeed?act('Notes','meetingNotes'):'',
    !meetingFull&&!meetingFeed?act('Export PPTX','meetingExport:Slides','download'):'',
    !meetingFull&&!meetingFeed?act('Play video','meetingStartFeed:Video','play','primary'):'',
    !meetingFull?act('Share screen','meetingShare','desktop'):'' ,act(meetingFull?'Exit full screen':'Full screen','meetingFull','full'))
  const picture=meetingFeed?preview(1,meetingFeed==='Video'?'The harbor at dusk':'Puffin Bay browser window'):
    `<article class="meeting-slide"><div><span>${glyph('island')} Puffin Bay</span><h2>${esc(title)}</h2><p>${esc(subtitle)}</p></div>${preview(meetingSlide)}</article>`
  const navigation=meetingFeed?actions(meetingFeed==='Video'?act(meetingPlaying?'Pause':'Play','meetingPlay',meetingPlaying?'pause':'play'):'',act('Stop sharing','meetingStopFeed','','primary')):
    `<div class="meeting-navigation">${button('Previous','data-act="meetingSlide:-1"'+(!meetingSlide?' disabled':''),'left')}
      <span role="status">${meetingSlide+1} / ${meetingSlides.length}</span>
      ${button('Next slide','data-act="meetingSlide:1"'+(meetingSlide===meetingSlides.length-1?' disabled':''),'right','primary')}</div>`
  return toolbar+`<div class="meeting-screen">${picture}</div>`+
    (meetingNotes&&!meetingFull&&!meetingFeed?card('',hint('Discuss the landing with the studio crew before saving a new layout.')):'')+navigation
}
commands.meetingFull=()=>{meetingFull=!meetingFull;redraw()}
commands.meetingNotes=()=>{meetingNotes=!meetingNotes;redraw()}
commands.meetingShare=()=>{meetingSharing=!meetingSharing;redraw()}
commands.meetingStartFeed=source=>{meetingFeed=source;meetingSharing='';meetingPlaying=true;redraw()}
commands.meetingStopFeed=()=>{meetingFeed='';redraw()}
commands.meetingPlay=()=>{meetingPlaying=!meetingPlaying;redraw()}
commands.meetingSlide=step=>{meetingSlide=Math.min(meetingSlides.length-1,Math.max(0,meetingSlide+Number(step)));redraw()}
commands.meetingExport=material=>{
  const id='meeting-copy-'+(++meetingCopy)
  if(!takeToPockets(id))return
  const label='Island design review.'+(material==='Slides'?'pptx':'md')
  importedFiles.set(id,label)
  toast(label+' · Pockets')
}
commands.saveMeetingMaterial=()=>{back();toast('Saved to the island')}
const boardTools=[['Select','pointer'],['Pen','edit'],['Text','file'],['Bullet list','list'],['Checklist item','check'],['Sticky note','note'],
  ['Rectangle','window'],['Ellipse','circle'],['Decision','spark'],['Line','minus'],['Arrow','right']]
const boardInk=['Ink','Lagoon','Ocean','Iris','Coral','Honey']
let boardTool=0,boardColor=0,boardFill=false,boardExpanded=false,boardPan=false,boardZoom=100,boardHistory=[],boardRedo=[],boardSelected=-1
let boardFont=22,boardOffset=[0,0],boardPanDrag=null
let meetingBoard=[{x:9,y:13,kind:'Text',text:'Island design review',color:0},{x:9,y:40,kind:'Checklist item',text:'Walk the harbor route',color:1},
  {x:58,y:26,kind:'Sticky note',text:'Keep the ferry approach clear',color:5}]
function meetingWhiteboard(){
  const navigation=actions(act('Infinite canvas','boardExpand'),' <span class="board-spacer"></span>',
    boardExpanded?act('Pan','boardPan','move',boardPan?'primary':''):'',
    boardExpanded?round('data-act="boardZoom:-20" data-tooltip="Zoom out"','Zoom out','minus'):'',
    boardExpanded?button(boardZoom+'%','data-act="boardFit" data-tooltip="Reset zoom"'):'',
    boardExpanded?round('data-act="boardZoom:25" data-tooltip="Zoom in"','Zoom in','plus'):'',boardExpanded?act('Fit all','boardFit'):'')
  const tools=actions(...boardTools.map(([label,symbol],i)=>round(`data-act="boardTool:${i}" aria-pressed="${boardTool===i}"`,label,symbol)),
    button(boardFill?'Fill':'Ink','data-act="boardFill" data-tooltip="Switch between ink and fill"'),
    ...boardInk.map((name,i)=>`<button type="button" class="round" data-board-ink="${i}" data-act="boardColor:${i}" aria-pressed="${i===boardColor}" aria-label="${name}">${i===boardColor?glyph('check'):''}</button>`),
    round('data-act="boardFont:-2"','Smaller text','minus'),`<small>${boardFont}</small>`,round('data-act="boardFont:2"','Larger text','plus'),
    round('data-act="boardUndo" data-tooltip="Undo · Ctrl Z"'+(boardHistory.length?'':' disabled'),'Undo','undo'),
    round('data-act="boardRedo" data-tooltip="Redo · Ctrl Y"'+(boardRedo.length?'':' disabled'),'Redo','redo'),
    round('data-act="boardEdit" data-tooltip="Edit label · Enter"'+(boardSelected<0?' disabled':''),'Edit label','edit'),
    round('data-act="boardDuplicate" data-tooltip="Duplicate · Ctrl D"'+(boardSelected<0?' disabled':''),'Duplicate','copy'),
    round('data-act="boardRemove" data-tooltip="Delete · Del"'+(boardSelected<0?' disabled':''),'Delete','trash'))
  return actions(act('Save board','saveMeetingMaterial','check','primary'))+navigation+tools+
    `<div class="meeting-board${boardExpanded?' infinite':''}${boardPan?' panning':''}" role="group" aria-label="Whiteboard canvas" tabindex="0"
      style="--board-zoom:${boardZoom/100};--board-pan-x:${boardOffset[0]}px;--board-pan-y:${boardOffset[1]}px">
      ${meetingBoard.map(({x,y,kind,text,color,checked,font,fill},i)=>`<button type="button" class="board-element" data-kind="${kind}" data-board-ink="${color}" data-act="boardSelect:${i}"
        aria-pressed="${kind==='Checklist item'?Boolean(checked):boardSelected===i}" data-fill="${Boolean(fill)}"
        style="--x:${x}%;--y:${y}%;${font?'--board-font:'+font+'px':''}">${kind==='Checklist item'?(checked?glyph('check'):'<span class="board-check" aria-hidden="true"></span>'):''}${esc(text)}</button>`).join('')}
    </div>`
}
commands.boardTool=index=>{boardTool=Number(index);boardPan=false;redraw()}
commands.boardColor=index=>{
  boardColor=Number(index)
  if(boardSelected<0)redraw()
  else changeMeetingBoard(meetingBoard.map((item,i)=>i===boardSelected?{...item,color:boardColor,fill:boardFill?!item.fill:item.fill}:item))
}
commands.boardFill=()=>{boardFill=!boardFill;redraw()}
commands.boardExpand=()=>{boardExpanded=!boardExpanded;boardPan=false;commands.boardFit()}
commands.boardPan=()=>{boardPan=!boardPan;redraw()}
commands.boardZoom=delta=>{boardZoom=Math.min(200,Math.max(40,boardZoom+Number(delta)));redraw()}
commands.boardFit=()=>{boardZoom=100;boardOffset=[0,0];redraw()}
function changeMeetingBoard(next){boardHistory.push(meetingBoard);if(boardHistory.length>60)boardHistory.shift();meetingBoard=next;boardRedo=[];redraw()}
commands.boardSelect=index=>{
  boardSelected=Number(index)
  if(meetingBoard[boardSelected].kind==='Checklist item'&&!boardTool){
    changeMeetingBoard(meetingBoard.map((item,i)=>i===boardSelected?{...item,checked:!item.checked}:item))
  }else redraw()
}
commands.boardUndo=()=>{if(boardHistory.length){boardRedo.push(meetingBoard);meetingBoard=boardHistory.pop();boardSelected=-1;redraw()}}
commands.boardRedo=()=>{if(boardRedo.length){boardHistory.push(meetingBoard);meetingBoard=boardRedo.pop();boardSelected=-1;redraw()}}
commands.boardFont=amount=>{
  boardFont=Math.max(12,Math.min(48,boardFont+Number(amount)))
  if(boardSelected<0)redraw()
  else changeMeetingBoard(meetingBoard.map((item,i)=>i===boardSelected?{...item,font:boardFont}:item))
}
commands.boardEdit=()=>{
  const item=meetingBoard[boardSelected]
  if(!item)return
  values.boardEntry=item.text
  openDialog('Edit label',input('Label','boardEntry','','Write a label',true)+actions(act('Done','updateBoardLabel','check','primary')),'[data-store=boardEntry]')
}
commands.updateBoardLabel=()=>{modal.close();changeMeetingBoard(meetingBoard.map((item,i)=>i===boardSelected?{...item,text:values.boardEntry}:item))}
commands.boardDuplicate=()=>{
  const selected=meetingBoard[boardSelected]
  if(!selected)return
  boardSelected=meetingBoard.length
  changeMeetingBoard([...meetingBoard,{...selected,x:Math.min(selected.x+4,90),y:Math.min(selected.y+5,90)}])
}
commands.boardRemove=()=>{
  if(boardSelected<0)return
  const selected=boardSelected
  boardSelected=-1
  changeMeetingBoard(meetingBoard.filter((_,i)=>i!==selected))
}
commands.addBoardElement=(x,y)=>{
  const kind=boardTools[boardTool][0]
  modal.close()
  changeMeetingBoard([...meetingBoard,{x:Number(x),y:Number(y),kind,text:values.boardEntry||kind,color:boardColor,font:boardFont,fill:boardFill}])
}
const meetingPrint=()=>meetingKind==='banner'?actions(act('Save banner','saveMeetingMaterial','check','primary'))+
  `<div class="meeting-print">${preview(1,'Island design review')}${card('Artwork',act('Upload image','sampleBannerImage','upload'),
    hint('Print size'),input('Width (m)','meetingBannerWidth','1.2'),input('Height (m)','meetingBannerHeight','2.4'),
    act('Match image proportions','meetingBannerProportions'),pick('meetingFit','Image fit',['Contain','Cover','Stretch']))}</div>`:
  actions(act('Export Markdown','meetingExport:Markdown','download'),act('Save','saveMeetingMaterial','check','primary'))+
  `<div class="meeting-print">${card('Island design review',hint(values.meetingHandout||'Walk the harbor route before the site review.'))}
    ${card('',input('Title','meetingHandoutTitle','Island design review'),input('Subtitle','meetingSubtitle','A new landing for the harbor'),
      input('Markdown','meetingHandout','Walk the harbor route before the site review.','Write an agenda, checklist or proposal…',true))}</div>`
commands.sampleBannerImage=()=>toast('Sample artwork selected')
commands.meetingBannerProportions=()=>{values.meetingBannerHeight=String(Number(values.meetingBannerWidth||1.2)*2);redraw()}
register('meeting','Meeting room','board',()=>meetingKind==='presentation'?meetingPresentation():meetingKind==='whiteboard'?meetingWhiteboard():meetingPrint())
document.addEventListener('click',event=>{
  const surface=event.target.closest('.meeting-board')
  if(!surface||event.target!==surface||!boardTool||boardPan)return
  const bounds=surface.getBoundingClientRect()
  const x=Math.round((event.clientX-bounds.left)/bounds.width*100),y=Math.round((event.clientY-bounds.top)/bounds.height*100)
  values.boardEntry=''
  openDialog(boardTools[boardTool][0],input('Label','boardEntry','','Write a label')+actions(act('Done',`addBoardElement:${x}:${y}`,'check','primary')),'[data-store=boardEntry]')
})
document.addEventListener('contextmenu',event=>{
  const item=event.target.closest('.board-element')
  if(!item)return
  event.preventDefault()
  boardSelected=Number(item.dataset.act.split(':').at(-1))
  boardTool=0
  const actions=['Bring to front','Bring forward','Send backward','Send to back','Duplicate','Delete']
  const first=boardSelected===meetingBoard.length-1?4:0
  openOptions(item,'Whiteboard layers',actions,first,index=>{
    if(index===4){commands.boardDuplicate();return}
    if(index===5){commands.boardRemove();return}
    const next=[...meetingBoard],from=boardSelected
    const [selected]=next.splice(from,1)
    boardSelected=Math.max(0,Math.min(next.length,[next.length,from+1,from-1,0][index]))
    next.splice(boardSelected,0,selected)
    changeMeetingBoard(next)
  },[],list=>{
    if(boardSelected===0)for(const i of [2,3])list.children[i].disabled=true
    if(boardSelected===meetingBoard.length-1)for(const i of [0,1])list.children[i].disabled=true
  })
})
document.addEventListener('pointerdown',event=>{
  const surface=event.target.closest('.meeting-board')
  if(!surface||!boardExpanded||!(event.button===1||event.button===0&&boardPan))return
  event.preventDefault()
  surface.setPointerCapture(event.pointerId)
  boardPanDrag={surface,id:event.pointerId}
})
document.addEventListener('pointermove',event=>{
  if(boardPanDrag?.id!==event.pointerId)return
  boardOffset[0]+=event.movementX
  boardOffset[1]+=event.movementY
  boardPanDrag.surface.style.setProperty('--board-pan-x',boardOffset[0]+'px')
  boardPanDrag.surface.style.setProperty('--board-pan-y',boardOffset[1]+'px')
})
document.addEventListener('lostpointercapture',event=>{if(boardPanDrag?.id===event.pointerId)boardPanDrag=null})
document.addEventListener('keydown',event=>{
  if(view!=='meeting'||modal.open||event.target.matches('input,textarea,button'))return
  let run
  if(meetingKind==='presentation'&&!meetingFeed&&!meetingSharing){
    const steps={ArrowLeft:-1,PageUp:-1,ArrowRight:1,PageDown:1,' ':1,Home:-meetingSlides.length,End:meetingSlides.length}
    if(Object.hasOwn(steps,event.key))run=()=>commands.meetingSlide(steps[event.key])
  }else if(meetingKind==='whiteboard'){
    if(event.ctrlKey&&event.key.toLowerCase()==='z')run=commands.boardUndo
    if(event.ctrlKey&&event.key.toLowerCase()==='y')run=commands.boardRedo
    if(event.ctrlKey&&event.key.toLowerCase()==='d')run=commands.boardDuplicate
    if(event.key==='Enter')run=commands.boardEdit
    if(event.key==='Delete')run=commands.boardRemove
  }
  if(run){event.preventDefault();event.stopImmediatePropagation();run()}
},true)
register('browser','Browser','browser',workBrowser)
register('web_photo','Page photo','photos',workWebPhoto)
register('editor','Mousepad','mousepad',workEditor)
group('Assistants','agent')
register('codex','Pip chat','codex',workConversation)
register('chats','Pip chats','threads',workChatList)
register('chat_preview','Attachment preview','file',workAttachmentPreview)
register('rename_chat','Conversation name','edit',workRename)
const codexModels=[{model:'',name:'CLI settings',description:'Use the default set on this computer.'},...gameData.assistantSample.models]
let cornerModel={model:codexModels[1].model,effort:'medium'},modelDraft={...cornerModel}
const assistantModelLabel=()=>[cornerModel.model,cornerModel.effort].filter(Boolean).join(' · ')||'Model'
const modelEffortLabel=level=>level?level[0].toUpperCase()+level.slice(1):'Default'
function prepareAssistantSettings(route){
  const provider=Number(route==='claude_profile')
  if(workProvider!==provider)selectWorkChat(workChats.findIndex(chat=>chat.provider===provider))
  if(route==='models')modelDraft={...cornerModel}
}
function codexModelPicker(){
  const rows=codexModels.map(model=>`<button type="button" class="entry" data-act="pickCodexModel:${model.model}"
      aria-label="${esc(model.name)}" aria-pressed="${model.model===modelDraft.model}" data-tooltip="${esc(model.description)}">
    ${icon('agent')}<span><b>${esc(model.name)}</b><small>${esc(model.description)}</small></span>
    ${model.selected?'<small class="sink-tag model-default">Default</small>':''}${model.vision?icon('camera'):''}</button>`).join('')
  const efforts=codexModels.find(model=>model.model===modelDraft.model)?.efforts
  return `<section class="work-book assistant-settings">${hint('The next message in '+appCorner+' will use this setting.')}
    <div class="work-app-scroll assistant-model-list" role="group" aria-label="Available models">${rows}</div>
    ${efforts?`<div class="assistant-efforts"><h3>Reasoning effort</h3><div class="assistant-effort-options" role="group" aria-label="Reasoning effort">${['',...efforts].map(level=>
      button(modelEffortLabel(level),`data-act="pickCodexEffort:${level}" aria-pressed="${level===modelDraft.effort}"`,'',level===modelDraft.effort?'primary':'')).join('')}</div></div>`:''}
    <footer class="work-app-bar assistant-footer">${act('Refresh list','refreshCodexModels','reload')}${appSpacer}${act('Cancel','back')}${act('Save for this corner','saveCodexModel','check','primary')}</footer></section>`
}
const returnToAssistantChat=()=>history.at(-1)?.view==='codex'?back():go('codex',true)
commands.pickCodexModel=model=>{
  if(model!==modelDraft.model)modelDraft={model,effort:''}
  appRefresh(`[data-act="pickCodexModel:${model}"]`)
}
commands.pickCodexEffort=level=>{modelDraft.effort=level;appRefresh(`[data-act="pickCodexEffort:${level}"]`)}
commands.refreshCodexModels=()=>appRefresh('[data-act=refreshCodexModels]')
commands.saveCodexModel=()=>{cornerModel={...modelDraft};returnToAssistantChat()}
commands.returnToAssistantChat=returnToAssistantChat
function claudeProfile(){
  return `<section class="work-book assistant-settings">${hint('Claude Code on this computer')}
    <div class="work-app-scroll assistant-profile-details">
      <div class="bay-card assistant-profile-card">${badge('claude')}<div class="work-app-title"><strong>Harbor Reader</strong>
        <small>${esc(gameData.assistantSample.claudeFolder)}</small></div></div>
      ${hint('Reported by Claude Code on the last turn in this folder.')}
      <h3>MCP servers · 1</h3><p>Island notebook</p>
      <h3>Skills · 2</h3><p>coastal-notes, survey-check</p>
      ${hint('Your existing Claude Code settings and sign-in stay on this computer. Use Ask to edit to review individual edits and MCP tool requests.')}
    </div>${act('Back to chat','returnToAssistantChat','back','primary assistant-back')}</section>`
}
register('models','Codex model','sliders',codexModelPicker,'models reasoning effort')
register('claude_profile','Claude profile','claude',claudeProfile,'model skills MCP servers')
register('codex_files','Attach files','folder',workChatAttachments)
register('codex_tasks','Chat tasks','list',workTasks)
register('pip_activity','Pip activity','history',()=>sub('Map the ferry route','Working · 2 of 3',demo('Stop','stop','danger'))+progress(67)+keyList([['10:12','Opened the studio map'],['10:13','Found the pier'],['10:14','Drawing the final path…']])+links('review_patch','message_content'))
register('review_patch','Review changes','file',()=>card('welcome.md',hint('1 addition · 1 deletion'),`<div class="patch-preview"><del>− The boat leaves in the afternoon.</del><ins>+ The boat leaves at sunset.</ins></div>`)+actions(demo('Reject','close','danger'),demo('Accept changes','check','primary'))+links('editor','codex'))
register('message_content','Message details','file',workMessageDetails)
register('t3','T3 Code','t3',()=>sub('Seaside Studio','Island notes · Local workspace',status('Ready'))+links('chats','codex_tasks','review_patch','codex_files','models')+actions(to('codex','New thread','plus','primary'),to('desktop','Open on desktop','desktop')))
group('System','desktop')
register('desktop','Work Focus','work',null)
register('windows','Open windows','grid',()=>{
  const sample=deskWindow(),open=sample.state!=='closed'
  return sub(desktopTitle(),open?'1 window':'No open windows')+
    (open?sub(deskTaskName(),`Workspace ${sample.workspace}${sample.state==='minimized'?' · Minimized':''}`,
      actions(act(sample.state==='minimized'?'Restore':'Focus','raiseDeskWindow','window_restore'),act('Name this window','renameWindow','edit'))):'')+
    actions(to('launcher','Launcher','plus','primary'),to('app_library','All apps','all_apps'))
})
commands.renameWindow=()=>go('window_name')
commands.saveWindowName=()=>{deskWindow().title=$('#window-name-field').value.trim();back()}
register('window_name','Name this window','edit',()=>`<section class="window-name-editor" aria-label="Name this window">
  <header><div><h2>Name this window</h2><p>${esc(name(deskTask()))} · ${esc(desktopTitle())}</p></div>
    ${round('data-act="back" title="Close · Esc"','Close · Esc','close')}</header>
  <input id="window-name-field" class="sink-text" aria-label="Window name" maxlength="36" placeholder="e.g. Release checks" value="${esc(deskWindow().title)}">
  ${hint('Use this name in the dock and Launcher. It stays with '+name(deskTask())+' on this computer when you reopen it. Clear the name to use the app title again.')}
  ${actions(act('Cancel','back','','cancel'),act('Save name','saveWindowName','check','primary'))}</section>`)
function setupWindowName(){
  const [width,height]=gameData.launcher.windowNameSize
  book.style.setProperty('--window-name-width',width+'px')
  book.style.setProperty('--window-name-height',height+'px')
  const field=$('#window-name-field')
  field.focus({preventScroll:true})
  field.select()
  field.onkeydown=event=>{
    if(event.key==='Enter'&&!event.isComposing){event.preventDefault();commands.saveWindowName()}
  }
}
register('focus_mode','Focus mode','moon',()=>hint('Pause the island and mute game audio while you work.')+
  actions(act('Enter Work Focus','toggleWorkFocus','moon','primary')))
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
register('app_library','All apps','all_apps',()=>appLibraryPage(),'installed Linux apps grid list')
register('app_key_shortcut','App keyboard shortcut','keyboard',()=>`<section class="app-key-editor" aria-label="App keyboard shortcut">
  <header>${shortcutApp.art?badge(shortcutApp.art):glyph('grid')}<div><h2>App keyboard shortcut</h2><p>${esc(shortcutApp.title)}</p></div>
    ${round('data-act="back"','Cancel · Esc','close')}</header>
  ${hint('Type a letter or a combination such as Ctrl + Z, or record it below.')}
  <div class="app-key-entry"><input class="sink-text" id="app-shortcut-letter" aria-label="App keyboard shortcut" placeholder="e.g. C or Ctrl + Z" value="${esc(appKey(shortcutApp.id))}">
    ${button('Record','data-record-app-key','keyboard')}</div>
  <p id="app-shortcut-status" role="status" hidden></p>
  ${actions(appKey(shortcutApp.id)?button('Remove','data-remove-app-key','trash'):'',
    act('Cancel','back'),button('Save','data-save-app-key','check','primary'))}
  ${shortcutApp.hud?button('Edit HUD shortcuts','data-edit-app-hud','grid'):''}</section>`)
const previewPrograms=[['/sample/Apps/FieldNotes.AppImage','FieldNotes','note'],
  ['/sample/Apps/ColorPicker','ColorPicker','paint'],['/sample/Apps/MapEditor.AppImage','MapEditor','island']]
const previewAppShortcuts=[]
let previewProgram=-1,previewShortcutSequence=0
register('app_shortcuts','App shortcuts','plus',()=>{
  if(body.dataset.view!=='app_shortcuts'){previewProgram=-1;delete values.shortcutName}
  const selected=previewPrograms[previewProgram]
  return hint('Add a Linux program that has no menu entry.')+
    hint('Choose a sample program to add it to All apps. Shortcuts created in this preview use sample paths and last for this session.')+
    card('',sub(selected?.[0]||'No program selected','',act('Choose program','choosePreviewProgram','folder')),
      `<div class="row app-shortcut-editor">${input('Name in All apps','shortcutName',selected?.[1]||'','Name in All apps',false,60)}
        ${button('Add shortcut',`data-act="addPreviewShortcut" ${selected?'':'disabled'}`,'plus','primary')}</div>`)+
    title('My shortcuts')+(!previewAppShortcuts.length?hint('Shortcuts you add will appear here.'):
      rows(...previewAppShortcuts.map(item=>card('',sub(item.label,item.path,round(`data-act="removePreviewShortcut:${item.id}" title="Remove this shortcut only"`,'Remove '+item.label,'minus'))))))
})
commands.choosePreviewProgram=()=>openDialog('Choose a sample program',
  hint('/sample/Apps')+rows(...previewPrograms.map(([path,label],i)=>act(path.split('/').at(-1),`selectPreviewProgram:${i}`,'file',i===previewProgram?'primary':''))),'.chunk','confirmation')
commands.selectPreviewProgram=index=>{
  previewProgram=Number(index)
  values.shortcutName=previewPrograms[previewProgram][1]
  modal.close()
  render(false,'[data-store=shortcutName]')
}
commands.addPreviewShortcut=()=>{
  const label=values.shortcutName?.trim()
  if(!label||/^[.]|[\\/:*?"<>|\p{Cc}]/u.test(label))return toast('Give this shortcut a name without slashes or special characters.')
  if(previewAppShortcuts.some(item=>item.label===label))return toast('Choose another name for this shortcut.')
  const [path,,art]=previewPrograms[previewProgram]
  previewAppShortcuts.push({id:'custom-'+ ++previewShortcutSequence,label,art,path,terms:path})
  previewProgram=-1
  delete values.shortcutName
  back()
}
commands.removePreviewShortcut=id=>{
  const index=previewAppShortcuts.findIndex(item=>item.id===id)
  if(index>=0)previewAppShortcuts.splice(index,1)
  redraw()
}
register('launcher','Launcher','launcher',()=>launcherPage(),'quick find search installed apps windows chats and files')
register('terminal','Terminal','terminal',()=>card('Seaside Studio',hint('Current folder · Projects / Island notes'),input('Command','command','','Type a command…'),actions(demo('Run','enter','primary')))+links('editor','debug_console'))
const debugArea='Puffin Bay'
const debugSampleSave=()=>({revision:8,removable:144,previousClear:0,diagnostics:false})
const debugMainSave=debugSampleSave()
let debugSave=debugMainSave
const debugSessionPrompts={
  reset:['Reset game?','Reload your current island from its saved state.','Reset game'],
  fresh:['Start fresh?','Open a new test save with the starter island. You can return to your main save from the console.','Start fresh'],
  main:['Return to main save?','Your test save stays on disk.','Return to main save']
}
function debugConsolePage(){
  const test=debugSave!==debugMainSave
  const subtitle=`${test?'Test save':'Main save'}   ·   ${debugArea}   ·   Revision ${debugSave.revision}`
  const selected=[false,true].map(enabled=>button(enabled?'ON':'OFF',
    `data-act="debugDiagnostics:${enabled?'on':'off'}" aria-pressed="${enabled===debugSave.diagnostics}"`,
    '',enabled===debugSave.diagnostics?'primary':'debug-ghost')).join('')
  const colors={surface:gameplayColor('dark'),white:gameplayColor('white_text')||gameplayColor('white'),
    mint:gameplayColor('mint_text')||gameplayColor('mint'),ghost:gameplayColor('ghost'),
    'ghost-hover':gameplayColor('button_hover_transparent'),'ghost-press':gameplayColor('button_pressed_transparent')}
  const palette=Object.entries(colors).map(([role,color])=>`--debug-${role}:${color}`).join(';')
  const corner=gameData.paint.metrics.R_GROUP[1]
  const diagnostics=`<section class="debug-diagnostics" style="${palette};--debug-group-corner:${corner}px">${artTile('debug_console')}
    <div class="debug-diagnostics-copy"><h3>Live diagnostics</h3><p>Island and Builder HUD</p></div>
    <div class="debug-diagnostics-choices" role="group" aria-label="Live diagnostics">${selected}</div></section>`
  const clear=button('Clear area',`data-go="debug_clear" style="--debug-fill:${gameplayColor('debug_console.clear_button')}"`,
    'trash','debug-plain')
  return appWindow('app-debug-window app-debug-console',appHeading('Debug Console',subtitle),diagnostics+appSpacer+
    `<div class="debug-actions">${act('Reset game','debugSession:reset','history')}${clear}
    ${act('Start fresh','debugSession:fresh','home','debug-plain debug-fresh')}</div>`+
    (test?act('Return to main save','debugSession:main','back','primary debug-main-save'):'')+
    '<p>Start fresh opens a separate test save.</p>')
}
function debugClearPage(){
  const count=debugSave.removable
  const summary=count?`Remove ${count} pieces here`:'Nothing to remove here'
  const confirm=button('Clear area',`data-act="debugClearArea" ${count?'':'disabled'}
    style="--debug-fill:${gameplayColor('debug_console.clear_confirm')};--debug-ink:${gameplayColor('white_text')||gameplayColor('white')}"`,
    'trash','debug-plain')
  return appWindow('app-debug-window app-debug-clear',appHeading('Clear area?',debugArea),
    `<section class="debug-clear-summary"><h3>${summary}</h3>
    <p>Keeps rooms, tiles, files, consoles, occupied and protected furniture, and their supports.</p></section>
    <p class="debug-undo">Use Ctrl + Z on the island to undo.</p>
    <div class="debug-actions">${act('Cancel','debugBack')}${confirm}</div>`)
}
commands.debugDiagnostics=option=>{
  debugSave.diagnostics=option==='on'
  appRefresh(`[data-act="debugDiagnostics:${option}"]`)
}
commands.debugSession=mode=>{
  const [title,message,label]=debugSessionPrompts[mode]
  dialog('quit')
  modal.querySelector('#modalTitle').textContent=title
  modal.querySelector('.quit-copy').textContent=message
  const accept=modal.querySelector('.actions .danger')
  accept.textContent=label
  delete accept.dataset.do
  accept.dataset.act=`applyDebugSession:${mode}`
}
commands.applyDebugSession=mode=>{
  if(mode==='fresh')debugSave=debugSampleSave()
  if(mode==='main')debugSave=debugMainSave
  go('hud')
}
commands.debugBack=()=>history.length?back():go('hud')
commands.debugClearArea=()=>{
  const count=debugSave.removable
  if(!count)return
  debugSave.previousClear=count
  debugSave.removable=0
  debugSave.revision++
  go('hud')
  toast(`Cleared ${count} pieces   ·   Ctrl + Z to undo`)
}
const debugWindowOpen=()=>['debug_console','debug_clear'].includes(view)&&!modal.open
document.addEventListener('keydown',event=>{
  if(event.key==='Escape'&&debugWindowOpen()){
    event.preventDefault()
    event.stopPropagation()
    commands.debugBack()
  }
  if(view==='hud'&&!modal.open&&!flyout&&!event.target.closest('input,textarea,[contenteditable]')&&
    event.ctrlKey&&!event.shiftKey&&!event.altKey&&!event.metaKey&&event.key.toLowerCase()==='z'&&debugSave.previousClear){
    event.preventDefault()
    debugSave.removable=debugSave.previousClear
    debugSave.previousClear=0
    debugSave.revision++
  }
},true)
document.addEventListener('pointerdown',event=>{
  if(event.button===0&&event.target.matches('main[data-ui]')&&debugWindowOpen())commands.debugBack()
})
register('debug_console','Debug Console','terminal',debugConsolePage,'diagnostics island session save reset fresh')
register('debug_clear','Clear area?','trash',debugClearPage)
group('Reference','bookmark')
register('index','All screens','grid',()=>directory())
register('guide','UI guide','bookmark',null)
register('kitchen','Kitchen sink','build',null,'components motion states')
