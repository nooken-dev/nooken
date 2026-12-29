group('Devices','desktop')
// Keep the directory alive while swapping just the provider on the right.
const devicesPanel=document.createElement('section')
devicesPanel.className='sheet device-panel'
const connections=[
  {id:'saved-dashboard',kind:'hub',label:'Tide gauge',reading:'Linked',address:'https://seaside.local',prop:'Network console'}
]
let deviceId='',deviceOpen=false,deviceTask='',deviceQuery='',deviceOffset=0
let formDevice='',confirmDeviceRemove=false
const currentDevice=id=>connections.find(d=>d.id===id)
function resetDeviceList(){
  deviceId=deviceTask=deviceQuery=''
  deviceOpen=false;deviceOffset=0
}
const deviceEntries=()=>connections.concat(plugins.filter(p=>p.device&&values[p.key])
    .map(p=>({...p,id:p.device,plugin:p})))
function deviceList(){
  const list=deviceEntries()
  if(!list.some(d=>d.id===deviceId)){deviceId=list[0]?.id||'';deviceTask='';deviceOpen=false}
  return search('Find a device','devices')+'<div class="device-list directory-list" role="group" aria-label="Installed devices">'+
    list.map(d=>`<button type="button" class="choice device-row" data-search="${esc(d.kind||d.key)}" data-act="selectDevice:${d.id}"
      aria-label="${esc(d.label)}" aria-description="${esc(d.reading)}" aria-pressed="${d.id===deviceId}">
      ${d.kind?artTile(d.kind):badge(d.art||d.ico)}<span><b>${esc(d.label)}</b><small>${esc(d.reading)}</small></span>
      ${icon('right')}${mark}</button>`).join('')+empty+'</div>'
}
register('devices','Devices','devices',deviceList)
const deviceTitle=(title,subTitle)=>`<header class="device-title"><div><h2>${esc(title)}</h2>${hint(subTitle)}</div></header>`
function deviceBody(d,standalone=false){
  if(!standalone&&deviceTask)return deviceTask==='link'?deviceLink(d):deviceForm(d)
  if(!d)return '<h2>Device details</h2>'+hint('Choose a device or add a connection to get started.')
  if(d.plugin){
    return `<header>${badge(d.art||d.ico)}<h2>${esc(d.label)}</h2></header><div class="device-readings">${d.plugin.options()}</div>`
  }
  const header=standalone?'':deviceTitle(d.label,'Web dashboard')
  const toolbar=actions(act('Edit dashboard','connection:edit','edit'))
  const reading=`<div class="dashboard-overview">${artTile('hub')}${hint(d.address)}${to('browser','Open dashboard','browser','primary')}</div>${hint('Opens in your web browser.')}`
  return header+'<div class="device-toolbar">'+toolbar+'</div><div class="device-readings">'+reading+
    `<div class="bay-card device-location">${icon(d.prop?'home':'link')}${sub(d.prop||'No island link',!d.prop?'Available in Devices':'Island  (3.5, -1.1)',
      (d.prop&&!standalone?round('data-act="visitDevice:'+d.id+'" data-tooltip="Walk over"','Walk over','location'):'')+act(d.prop?'Manage links':'Link object','connection:link','link'))}</div></div>`
}
commands.visitDevice=id=>{go('hud');toast('Walk over · '+currentDevice(id).prop)}
function deviceLink(d,standalone=false){
  if(!d)return ''
  return (standalone?'':deviceTitle('Link a network console',d.label))+
    `<div class="device-link"><section class="bay-card device-target">${artTile(d.kind)}
      <div><h3>Network console</h3>${hint('Island')}${d.prop?hint('Linked to '+d.label):''}</div>
      ${act(d.prop?'Unlink':'Link','toggleDeviceLink',d.prop?'minus':'link',d.prop?'':'device-attach')}</section></div>
    <footer class="actions device-link-actions">${act('Build another','buildDevice:'+d.kind,'build','device-build')}${act('Done','returnDevice','check')}</footer>`
}
commands.buildDevice=kind=>{
  const piece=catalog.find(([id])=>id===kind)
  if(piece)catalogGroup=piece[2]
  catalogQuery=''
  go('build')
}
function deviceField(label,key,initial,placeholder,maxLength){
  const clear='Clear '+label
  return `<div class="device-field">${input(label,key,initial,placeholder,false,maxLength)}
    <button type="button" class="clear-field" data-act="clearDeviceField:${key}" aria-label="${clear}" ${tooltipAttr(clear)}>${icon('close')}</button></div>`
}
commands.clearDeviceField=key=>{
  const field=deviceFormScope().querySelector(`[data-store="${key}"]`)
  field.value=''
  field.dispatchEvent(new Event('input',{bubbles:true}))
  field.focus()
}
function deviceForm(d,standalone=false){
  const note='Use a dashboard link without login details or tokens. Sign in through your web browser.'
  const footer=confirmDeviceRemove?card('',hint('Remove this saved device and its island links?'),
    actions(act('Keep device','keepDevice','','cancel'),act('Remove device','forgetDevice','trash','danger'))):
    actions(act('Remove','askForgetDevice','trash','danger'),act('Cancel','returnDevice','','cancel'),act('Save','saveDevice','check','primary'))
  return (standalone?'':deviceTitle('Edit dashboard','Web dashboard'))+
    `<div class="device-form">${card('Connection',deviceField('Device name','deviceName',d?.label||'','Home server',48),
      `<div>${deviceField('Dashboard URL','deviceHost',d?.address||'','https://device.local/dashboard')}${hint(note)}</div>`,
      '<p class="device-issue" role="status" hidden></p>')}${footer}</div>`
}
function fitDevices(){
  if(!devicesPanel.isConnected)return
  const available=companionWidth()
  const compact=available<paintMetric('LIMIT')+paintMetric('PICKER')
  devicesPanel.style.width=compact?'':available+'px'
  const onlyList=compact&&!deviceOpen&&!deviceTask
  devicesPanel.classList.toggle('compact',compact)
  devicesPanel.hidden=onlyList
  book.classList.toggle('device-only',compact&&!onlyList)
}
function paintDevice(){
  const d=deviceEntries().find(item=>item.id===deviceId)
  showTrail()
  if(deviceTask){
    const trail=$('#trail')
    if(!history.length||history.at(-1).view==='hud')trail.hidden=true
    else if(trail.querySelector('.parent-label'))trail.querySelector('.parent-label').textContent='Device details'
  }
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
  deviceId=id;deviceOpen=true;deviceTask=formDevice='';confirmDeviceRemove=false
  paintDevice()
  revealPage(devicesPanel.querySelector('.device-body'))
  if(book.classList.contains('device-only'))devicesPanel.querySelector('button')?.focus({preventScroll:true})
}
commands.closeDevices=()=>go('hud')
const refreshDevicePanel=()=>view==='devices'?paintDevice():redraw()
const deviceFormScope=()=>view==='devices'?devicesPanel:content
const editedDevice=()=>currentDevice(formDevice)
commands.returnDevice=()=>{
  if(view!=='devices'){back();return}
  if(deviceTask){
    const task=deviceTask
    deviceTask=formDevice='';confirmDeviceRemove=false
    delete values.deviceName;delete values.deviceHost
    paintDevice()
    book.querySelector(`[data-act="connection:${task}"]`)?.focus()
    return
  }
  deviceOpen=false
  fitDevices()
  revealPage()
  content.querySelector('.device-list').scrollTop=deviceOffset
  ;(content.querySelector('.device-row[aria-pressed=true]:not([hidden])')||content.querySelector('[data-filter]')).focus({preventScroll:true})
}
commands.connection=task=>{
  const keyboard=document.activeElement?.matches(':focus-visible')
  const saved=view==='devices'?currentDevice(deviceId):connections[0]
  values.deviceName=saved?.label||''
  values.deviceHost=saved?.address||''
  formDevice=saved?.id||''
  confirmDeviceRemove=false
  deviceTask=task
  if(view==='devices')paintDevice()
  else go(task==='link'?'device_link':'device_edit')
  const name=deviceFormScope().querySelector('[data-store=deviceName]')
  if(name){
    name.focus()
    if(saved)name.select()
  }else if(keyboard)deviceFormScope().querySelector('[data-act=toggleDeviceLink]')?.focus()
}
commands.toggleDeviceLink=()=>{
  const d=editedDevice()
  if(!d)return
  d.prop=d.prop?'':'Network console'
  d.reading=d.prop?'Linked':'Dashboard'
  commands.returnDevice()
}
commands.askForgetDevice=()=>{
  confirmDeviceRemove=true
  refreshDevicePanel()
  const keep=deviceFormScope().querySelector('[data-act=keepDevice]')
  if(keep){
    revealPage(keep.closest('.bay-card'))
    keep.focus()
  }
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
  confirmDeviceRemove=false
  if(view==='devices'){deviceTask='';confirmDeviceRemove=false;redraw()}
  else commands.returnDevice()
}
commands.saveDevice=()=>{
  const label=(values.deviceName||'').trim(),address=(values.deviceHost||'').trim()
  const existing=editedDevice()
  if(!existing)return
  const valid=/^https?:\/\/[^\s@?#]+$/.test(address)
  const scope=deviceFormScope(), issue=scope.querySelector('.device-issue')
  if(!label||label.length>48||!valid){
    issue.hidden=false
    issue.textContent=!label||label.length>48?'Choose a name up to 48 characters long.':'Use http:// or https:// with no login, query or fragment.'
    scope.querySelector(`[data-store=${label?'deviceHost':'deviceName'}]`)?.focus()
    return
  }
  Object.assign(existing,{label,address})
  if(view==='devices'){
    deviceTask='';deviceOpen=true;redraw()
    content.querySelector('.device-row[aria-pressed=true]')?.scrollIntoView({block:'nearest'})
  }else commands.returnDevice()
}
document.addEventListener('keydown',event=>{
  if(event.key!=='Enter')return
  if(!event.target.closest('.device-form'))return
  const scope=deviceFormScope()
  if(event.target.dataset.store==='deviceName'){event.preventDefault();scope.querySelector('[data-store=deviceHost]').focus()}
  if(event.target.dataset.store==='deviceHost'){event.preventDefault();scope.querySelector('[data-act=saveDevice]')?.click()}
})
addEventListener('resize',fitDevices)
register('device_detail','Network console','devices',()=>deviceBody(connections[0],true))
register('device_edit','Edit dashboard','edit',()=>deviceForm(editedDevice(),true))
register('device_link','Link a network console','link',()=>deviceLink(editedDevice()||connections[0],true)||hint('No saved dashboard.'))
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
  return `<div class="tailnet-app"><div class="tailnet-header"><div class="tailnet-title">${badge('tailscale')}
    <div><h2>Tailscale</h2><p title="example.invalid"><i class="tailnet-dot" data-online="${Boolean(values.tailscale)}" aria-hidden="true"></i> ${tailnetStatus()} · ${esc(tailnetPeers[0].name)}</p></div></div>
    ${set('tailscale','Tailscale connection')}${round('data-act="tailscaleRefresh" data-tooltip="Refresh devices"'+(tailnetRefreshTimer?' disabled':''),'Refresh devices','reload')}
    ${round('data-act="back" data-tooltip="Close Tailscale"','Close Tailscale','close')}</div>
    <div class="tailnet-tabs" role="group" aria-label="Tailscale sections">${Object.entries(tailnetTabs).map(([id,label])=>
      button(label,`data-act="tailscaleTab:${id}" aria-pressed="${tailnetTab===id}"`,'',tailnetTab===id?'primary':'')).join('')}
      <span role="status" data-tailnet-notice>${esc(tailnetNotice)}</span></div>
    <div class="tailnet-body">${preferences}${devices}</div></div>`
}
register('tailscale','Tailscale','tailscale',tailnetPanel)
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
register('watch','Nooken Watch','watch',()=>{
  const band=watchBandPreview??values.watch_band
  const strap=watchStraps[band].toLowerCase()
  const [metric,label]=watchFaceReadings[watchChart]
  const storage=metric==='disk_free'
  const tip=values.watch?'Remove the watch and hide live readings':'Show live readings on the island and at your desk'
  return `<div class="wearable-watch" data-strap="${strap}"><div class="watch-hardware"><div class="watch-screen">
    <header><h3>Nooken Watch</h3><span>WSL · GPU ${watchSamples.gpu[0]}</span>${round('data-act="back" data-tooltip="Close watch · Esc"','Close watch','close')}</header>
    <div class="watch-face-readings">${rings()}<div>${watchFaceReadings.map(([id,name,detail,help],i)=>
      `<button type="button" class="watch-reading-button" data-act="watchChart:${i}" data-reading="${watchMetrics[id].accent}"
        aria-pressed="${i===watchChart}" data-tooltip="${esc(help)}"><span class="row"><b>${name}</b><strong>${watchSamples[id][0]}</strong></span><small>${detail}</small></button>`).join('')}</div></div>
    <section class="watch-history" data-reading="${watchMetrics[metric].accent}"><div class="row"><b>${storage?'Island storage':label+' · Last minute'}</b>
      <strong>${storage?'542 GiB available':watchChart===0?'Peak 14%':'Peak 13%'}</strong></div>
      ${storage?progress(watchSamples.disk_free[1])+hint('Free to use on this volume'):`<div class="watch-graph" role="img" aria-label="${label} activity over the last minute"></div>`}</section>
    <footer><div><small>${watchStraps[band]} band</small><div class="watch-swatches">${watchStraps.map((name,i)=>
      `<button type="button" class="round" data-act="watchBand:${i}" data-strap="${name.toLowerCase()}" aria-pressed="${i===band}" aria-label="${name} band">${i===band?glyph('check'):''}</button>`).join('')}</div></div>
      <div><small>${values.watch?'On your wrist':'Preview'}</small>${button(values.watch?'Take off':'Wear watch',`data-act="wearWatchFromFace" data-tooltip="${tip}"`)}</div></footer>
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
const samplePluginActive=()=>installedSamples.has(samplePlugin.id)&&values.helloPlugin
function renderPluginStatus(){
  return samplePluginActive()?'<div class="addon-status" role="status">Hello from the island</div>':''
}
function addonAction(label,command,item){
  const widest=['Remove','Place nearby'].includes(label)?'Place nearby':['Wear','Take off'].includes(label)?'Take off':label
  return button(label,`data-act="${command}" aria-label="${esc(label+' '+item)}" data-reserve="${esc(widest)}"`,'','addon-action')
}
const addonEntry=(item,kind,symbol,label,command,art='')=>`<div class="addon-entry">${art?`<img class="badge" src="${art}" alt="">`:icon(symbol)}
  <div><strong>${esc(item)}</strong><small>${esc(kind)}</small></div>${addonAction(label,command,item)}</div>`
function samplePluginActions(){
  return addonEntry('Say hello','Command','play','Run','runSamplePlugin')+
    addonEntry('Wharf marker','Model','group',values.sampleMarker?'Remove':'Place nearby','placeSampleMarker')+
    addonEntry('Sailor cap','Wearable','shirt',values.sampleCap?'Take off':'Wear','wearSampleCap')
}
commands.runSamplePlugin=()=>toast('Hello from the island')
commands.placeSampleMarker=()=>{
  values.sampleMarker=!values.sampleMarker
  render(false,'[data-act=placeSampleMarker]')
}
commands.wearSampleCap=()=>{
  values.sampleCap=!values.sampleCap
  render(false,'[data-act=wearSampleCap]')
}
register('plugin_file_viewer','Preview island note','eye',()=>samplePluginActive()?
  '<h2>Island notes</h2>'+card('',hint('Check the mooring ropes before the ferry arrives. Leave the lamp on for the evening crew.')):
  hint('Enable Island add-on in Plugins to preview this file.'))
group('Workspace','work')
const desks=['Seaside Studio','Garden nook','Harbor desk']
function deskApps(physical=false){
  const apps=[['chrome','browser','Chrome','browser'],['t3','t3','T3 Code'],['editor','mousepad','Mousepad','editor'],
    ['terminal','terminal','Terminal','terminal'],['codex','codex','Codex CLI'],
    ['opencode','opencode','OpenCode'],['claude','claude','Claude']]
  return `<div class="bay-tiles desk-apps">${apps.map(([id,art,label,page])=>
    `<button class="choice" data-desk-app="${id}" data-desk-art="${art}" data-desk-title="${label}"
      aria-label="${esc(label+appKeyTip(id))}" data-tooltip="${esc(label+'\n'+appShortcutHelp)}"
      ${physical?`data-act="computerApp:${id}:${page||''}"`:page?`data-go="${page}"`:`data-demo="${label}"`}>${appIconWithKey(badge(art),id)}<span>${label}</span></button>`
  ).join('')}</div>`
}
register('trial_apps','Apps need the Linux edition','desktop',()=>'', 'demo')
register('computer','Computer','desktop',workComputer)
screens.get('computer').title=()=>desks[values.selectedDesk]
register('computer_transfer','Copy computer profile','copy',workComputerTransfer)
register('drawer','Project drawer','drawer',workDrawer)
register('board','Research board','board',workBoard)
register('editor','Mousepad','mousepad',workEditor)
group('Assistants','agent')
register('t3','T3 Code','t3',()=>sub('T3 Code','Seaside Studio',status('Ready'))+actions(act('Open T3 Code','computerApp:t3','launch','primary')))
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
register('sound_sources','Sound sources','volume',()=>card('Device',speaker('systemVolume','Speakers'),speaker('micVolume','Microphone'))+card('Applications',speaker('volume','Island'),speaker('volumeMedia','Browser'))+actions(act('System sound','soundPanel','sliders'),to('audio','Game sound','volume')))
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
register('launcher','Launcher','launcher',()=>launcherPage(),'quick find search installed apps windows and files')
register('terminal','Terminal','terminal',()=>card('Seaside Studio',hint('Current folder · Projects / Island notes'),input('Command','command','','Type a command…'),actions(demo('Run','enter','primary')))+links('editor','debug_console'))
const debugArea='Nooken'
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
  modal.querySelector('.quit-copy').textContent=mode==='main'&&values.portableTrial?
    'Your test save lasts until you quit this trial.':message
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
