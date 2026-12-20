group('Settings','settings')
register('settings','Settings','settings',null,'options preferences')
const terms={
  environment:'time day night sunset weather snow wildlife',
  appearance:'light dark theme color motion',
  graphics:'resolution render vsync battery fps ultra cinematic effects',
  audio:'music volume mute directional sound',
  desktop_hud:'window layout dock animation widgets',
  controls:'mouse pointer glove keyboard',
  connectivity:'wifi bluetooth network',
  integrations:'plugins devices agents home',
  agents:'agent model character assignment rules runtime',
  system:'shutdown restart resources power backup',
}
cats.forEach((id,i)=>register(id,categories[i],symbols[i],null,terms[id]))
const settingsPages={
  environment:()=>block(choices('time','Time of day',['Day','Sunset','Night','Local time'])+hint('Local time follows this computer’s clock.'))+
    groupRow('weather','Weather',['Clear','Rain','Snow'])+
    block(set('wildlife','Wildlife','Show birds, fish and butterflies around the island.'),'ruled'),
  appearance:()=>block(choices('theme','Color theme',['Dark','Light','System'])+hint('System follows the light or dark appearance of your computer.'))+
    block(set('motion','Reduce motion','Limit transitions, animated decorations and flashes.'),'ruled')+
    block(links(['style','Outfit, hair, skin and accessories.'],['guide','Palette, typography and interaction reference.','UI guide','bookmark'])),
  graphics:()=>sub('60 FPS · 16.7 ms/frame','3840 × 2160 px · Sample readings')+
    groupRow('quality','Graphics quality',['Low','Balanced','High','Ultra'])+
    level('render','3D render scale',50)+hint('Lower values reduce GPU load. Apps and the HUD stay sharp.')+
    block(title('Display')+rows(fps(),set('show_fps','Show frame rate','Display a counter on the island.'),set('vsync','VSync','Sync frames with the display to prevent tearing.'),set('fullscreen','Full screen','Shortcut  F11'),set('battery_saver','Battery saver','Limit island FPS while running on battery power.')),'ruled')+
    block(title('Effects')+rows(set('focus','Distance blur','Soften distant scenery at High or Ultra quality.',values.quality<2),set('cinematic','Cinematic effects','Extra lighting and lens effects require Ultra and Forward+.',values.quality!==3)),'ruled'),
  audio:()=>title('Volume')+rows(...[['volume','Master volume'],['effects','Sound effects'],['ambience','Ambience'],['radio','Cove Radio']].map(pair=>speaker(...pair)))+
    actions(action('Reset volume levels','reset','reload'))+block(set('directional','Directional sound','Hear nearby sounds from their position on the island.'),'ruled')+
    links(['sound_detail','Set footstep levels and try keyboard sounds.'],['tuner','Choose a station or play a song.']),
  desktop_hud:()=>title('Desktop')+links(['window_settings','Set how new windows and the dock share space.'],['dock_settings','Move the dock and arrange its shortcuts.'],['desktop','Try Work Focus with the desktop dock.'])+
    block(title('Island')+links(['hud_shortcuts','Arrange shortcuts and widgets on the island.'],['hud_animation','Preview transitions for the HUD, dock and windows.']),'ruled'),
  controls:()=>groupRow('cursor','Mouse pointer',['System','Glove'])+links(['keys','Find a key binding or browse available commands.'],['help','Movement, camera and interaction shortcuts.']),
  connectivity:()=>links(['connections',values.wifi?'Connected to Puffin Bay':'Find networks and manage connections.'],['bluetooth',values.bluetooth?'Cove headphones · Paired':'Pair and manage nearby devices.']),
  integrations:()=>links(['plugins','Find a plugin and change its settings.'],['devices','View connected devices and link them to island objects.'],['agent_access','Manage permissions for connected agents.']),
  agents:()=>characterRules(),
  system:()=>links(['system_panel','System sound, power, date and accounts.'],['backup','Find tools for backup and recovery.'],['config','Try changes to the stock configuration in this preview.'])+
    card('Resources',sub('Island save drive','218 GB free of 512 GB'),progress(57),hint('Engine memory  836 MiB   ·   Video memory  2,108 MiB   ·   Sample'))+
    block(title('End session')+hint('Quitting closes Puffin Bay and may disconnect open apps.')+actions(action('Quit game…','quit','power','danger')),'ruled')
}
const speaker=(k,label)=>`<div class="bay-speaker">${round('data-act="mute:'+k+'"',(!values[k]?'Unmute ':'Mute ')+label,values[k]?'volume':'mute')}${range(k,label)}</div>`
commands.mute=k=>{if(values[k]){muted.set(k,values[k]);values[k]=0}else values[k]=muted.get(k)||defaults[k];redraw()}
register('sound_detail','Footsteps & desk keys','keyboard',()=>rows(speaker('effects','Sound effects'),speaker('footsteps','Footsteps'))+
  card('Walk on',actions(...['Grass','Boards','Snow'].map(s=>demo(s,'play'))))+
  title('Desk keypad sounds')+miniChoices('typingSound',['Off','Felt','Maple','Porcelain','Ink'])+
  speaker('typing','Desk keys')+links(['keypad','Customize a desk keypad.','Desk keys','keypad']))
register('keys','Keyboard shortcuts','keyboard',shortcutIndex,'bindings keys shortcuts')
register('config','Stock settings','sliders',()=>stockPage(),'defaults toml metrics palette')
function shortcutIndex(){
  const entries=stockRows.filter(r=>r.section.startsWith('input.shortcuts'))
  const sections=new Map()
  for(const r of entries){
    if(!sections.has(r.section))sections.set(r.section,[])
    const label=r.key.replaceAll('_',' ')
    sections.get(r.section).push(`<div class="bay-setting" data-search="${esc(stockSearch(r))}"><div><b>${esc(label)}</b><code>${esc(currentValue(r))}</code></div>${hint(r.desc)}</div>`)
  }
  return `<div class="bay-sticky">${search('Find a shortcut')}</div>`+
    hint(entries.length.toLocaleString('en')+' stock shortcuts. Edit bindings in Stock settings.')+actions(to('config','Stock settings','sliders'))+
    [...sections].map(([s,rows])=>`<section class="bay-card" data-cluster><h3>${esc(s)}</h3>${rows.join('')}</section>`).join('')+empty
}
register('help','Island controls','help',()=>{
  const chapter=gameData.chapters[values.guidePage||0]
  return pick('guidePage','Field guide',gameData.chapters.map(x=>x.name))+card(chapter.title,hint(chapter.tip),keyList(chapter.keys||[]))+
    actions(...[chapter.action,chapter.also,chapter.extra].filter(Boolean).map(([title,id],i)=>to(id,title,'',i?'':'primary')))
})
group('Desktop','desktop')
const layouts=['Dwindle','Tiled','Floating','Niri']
const dockPosition=()=>groupRow('dockposition','Dock position',['Top','Bottom'])+groupRow('dockvisibility','Visibility',['Reserve space','Overlay','Auto-hide'])
register('window_settings','Window layout','tiled',()=>groupRow('defaultLayout','Default layout',layouts)+
  hint(gameData.layoutChoices[layouts[values.defaultLayout].toLowerCase()][1])+
  pick(deskLayoutKey(),routeAvailable('projects')?'Desk layout':'Desktop layout',['Use default',...layouts],'Override the current layout.')+dockPosition()+links('window_style','dock_settings','desktop'))
Object.assign(values,{titleBar:true,windowBorder:true,windowShadow:true,windowShadowSize:14,windowShadowOpacity:42,borderWidth:2,windowRadius:0,shadowQuality:1,snapWindows:true,snapDistance:24,tileGap:12,desktopMargin:10})
function advancedWindows(){
  const main=['show_title_bar','show_border','border_width_px','border_color','corner_radius_px','show_shadow','shadow_quality','shadow_size_px','shadow_opacity','snap_windows','snap_distance_px','tile_gap_px','margin_px']
  return ['desktop.layout','desktop.windows'].map(section=>card(section,
    ...stockRows.filter(r=>r.section===section&&!main.includes(r.key)).map(r=>{
      const title=r.key.replace(/_px$/,' (px)').replaceAll('_',' ')
      return stockMarkup(r,title[0].toUpperCase()+title.slice(1))
    }))).join('')
}
register('window_style','Window appearance','window_restore',()=>card('Frame',set('titleBar','Show title bar'),set('windowBorder','Show border'),range('borderWidth','Border width',1,12,' px'),range('windowRadius','Corner radius',0,64,' px'),stockMarkup(stockByPath.get('desktop.windows.border_color'),'Border color'))+
  card('Shadows',set('windowShadow','Show shadow'),pick('shadowQuality','Quality',['Low','Medium','High']),range('windowShadowSize','Size',0,40,' px'),range('windowShadowOpacity','Opacity'))+
  card('Tiling',set('snapWindows','Snap windows'),range('snapDistance','Snap distance',4,72,' px'),range('tileGap','Tile gap',0,48,' px'),range('desktopMargin','Margin',0,64,' px'))+advancedWindows()+links('desktop','config'))
const dockIds=['projects','divider','windows','launcher','divider','sound_sources','system_panel','pip_activity','stats','focus_mode','divider','window_settings','hud']
// This sample desktop has a printer and a watch paired. The network pendant can be added in Edit HUD.
const widgetIds={printer:'printer_camera',watch:'watch',clock:'environment',tailscale:'tailscale'}
const sampleWidgets=gameData.widgetDefaults.order.filter(id=>id!=='tailscale'&&!gameData.widgetDefaults.hidden.includes(id)).map(id=>widgetIds[id])
const originalLists={top:gameData.shortcuts.top,bottom:gameData.shortcuts.bottom,widgets:sampleWidgets,dock:[...dockIds]}
const lists=Object.fromEntries(Object.entries(originalLists).map(([k,ids])=>[k,[...ids]]))
const widgetLabels={printer_camera:'Printer',watch:'System monitor',environment:'Clock & weather',tailscale:'Tailscale',divider:'Divider'}
const shortcutIds=['phone','bag','build','projects','camera','tuner','help','islands','album','search','visor','launcher','settings','app_library','devices','tailscale','codex','t3','home_assistant','watch','printer_camera','system_panel','browser','drawer','editor','board','style','desktop']
const dockNames={projects:'Computers & workspaces',windows:'Other open windows',launcher:'Launcher',sound_sources:'Sound sources',system_panel:'System',pip_activity:'Pip activity',stats:'CPU, RAM & free space',focus_mode:'Exit Focus mode',window_settings:'Layout',hud:'Return to island'}
const shortcutName=id=>widgetLabels[id]||name(id)
const dockName=id=>id==='projects'&&!routeAvailable(id)?'Workspaces':dockNames[id]||shortcutName(id)
const shortcutIcon=id=>id==='divider'?'divider':screens.get(id)?.ico||'grid'
Object.assign(values,{dockposition:0,corner:0,customCircles:false})
const listEditor=k=>{
  const source=lists[k], options=k==='widgets'?Object.values(widgetIds):k==='dock'?[...new Set([...Object.keys(dockNames),...shortcutIds])]:shortcutIds
  const shortcutName=k==='dock'?dockName:id=>widgetLabels[id]||name(id)
  return rows(...source.map((id,i)=>id==='projects'&&k!=='dock'&&!routeAvailable(id)?'':`<div class="short-row">${badge(shortcutIcon(id))}<b>${esc(shortcutName(id))}</b>${round('data-act="order:'+k+':'+i+':-1" '+(!i?'disabled':''),'Move '+shortcutName(id)+' up','up')}${round('data-act="order:'+k+':'+i+':1" '+(i===source.length-1?'disabled':''),'Move '+shortcutName(id)+' down','down')}${round('data-act="remove:'+k+':'+i+'"','Remove '+shortcutName(id),'minus')}</div>`))+
     actions(act('Restore defaults','restoreList:'+k,'reload'),k==='dock'?act('Add divider','add:dock:divider','divider'):'')+
     block(title(k==='widgets'?'Available widgets':'Add a shortcut')+search(k==='widgets'?'Find a widget':'Find a shortcut')+`<div class="screen-links">${options.filter(id=>(k==='dock'&&id==='projects'||available(id))&&!source.includes(id)).map(id=>`<button class="entry" data-search="${id}" data-act="add:${k}:${id}">${badge(shortcutIcon(id))}<span>${esc(shortcutName(id))}</span>${icon('plus')}</button>`).join('')}</div>`)
}
commands.order=(k,i,step)=>{const ids=lists[k],j=+i+(+step);[ids[i],ids[j]]=[ids[j],ids[i]];redraw()}
commands.remove=(k,i)=>{lists[k].splice(+i,1);redraw()}
commands.add=(k,id)=>{if(lists[k].length>=(k==='top'?16:24))return toast('No room for more shortcuts');lists[k].push(id);redraw();toast(shortcutName(id)+' added')}
commands.restoreList=k=>{lists[k]=[...originalLists[k]];redraw()}
register('dock_settings','Customize dock','sliders',()=>dockPosition()+set('showDock','Show dock','Show shortcuts on the island and in Work Focus.')+title('Dock shortcuts')+listEditor('dock')+links('desktop'))
register('hud_shortcuts','Edit HUD','grid',()=>{
  const k=['top','bottom','widgets'][values.corner]
  if(k==='widgets')return miniChoices('corner',['Top right','Bottom right','Widgets'])+set('showWidgets','Show widgets')+widgetSettings()+listEditor(k)
  return range('iconSize','Shortcut size',60,160)+rows(set('customCircles','Circles behind custom icons'),set('show_fps','Show frame rate'),set('showWidgets','Show widgets'))+
    miniChoices('corner',['Top right','Bottom right','Widgets'])+
    groupRow(k+'Direction','Direction',['Horizontal','Vertical','Both'])+
    listEditor(k)+actions(to('hud','See on island','eye','primary'))
},'widgets shortcuts corner')
register('hud_animation','HUD animation','play',()=>
  `<div class="bay-picture scene-live hud-test">${lists.top.slice(0,4).map(id=>`<i>${badge(shortcutIcon(id))}</i>`).join('')}</div>`+
  title('Transition')+miniChoices('hudStyle',['Slide','Center first','Edges first','Fade','Instant'])+
  rows(range('exitMs','Exit',60,600,' ms',10),range('returnMs','Return',60,600,' ms',10),range('staggerMs','Stagger spread',0,300,' ms',10))+
  actions(act('Preview','demoMotion','play','primary'),act('Restore defaults','restoreMotion','reload'))+links('hud_shortcuts'))
commands.demoMotion=()=>{
  const icons=all('.hud-test i'),s=values.hudStyle
  if(s===4||values.motion)return toast('Instant transition')
  icons.forEach((el,i)=>{
    el.getAnimations().forEach(a=>a.cancel())
    const d=Math.abs(2*i/Math.max(1,icons.length-1)-1), delay=values.staggerMs*(s===1?d:s===2?1-d:0)
    const a=el.animate([{opacity:1,transform:'none'},{opacity:0,transform:s===3?'none':'translateY(-55px)'}],{delay,duration:values.exitMs,easing:token('quint'),fill:'forwards'})
    a.onfinish=()=>{a.cancel();el.animate([{opacity:0,transform:s===3?'none':'translateY(-55px)'},{opacity:1,transform:'none'}],{duration:values.returnMs,easing:token('quint')})}
  })
}
commands.restoreMotion=()=>{Object.assign(values,{exitMs:180,returnMs:220,staggerMs:120,hudStyle:0});redraw()}
group('Connections','wifi')
for(const [id,k,label] of [['connections','wifi','Wi-Fi'],['bluetooth','bluetooth','Bluetooth']])register(id,label,k,()=>tabLinks(['connections','bluetooth'])+set(k,label,k==='wifi'?'Find nearby networks.':'Allow nearby devices to pair.')+
  `<div id="connection-status" role="status">${connectionStatus(k)}</div>`+
  (values[k]?card(k==='wifi'?'Available networks':'Nearby devices',rows(...(k==='wifi'?['Harbor landing','Lighthouse','Studio guest']:['Kitt’s keyboard','Pebble speaker','Bay controller']).map(x=>sub(x,k==='wifi'?'Secured':'Available',demo(k==='wifi'?'Join':'Pair')))),actions(demo('Scan again','reload'),k==='wifi'?demo('Other network','plus'):'')):''))
// Only a plugin's own configuration page owns its preferences. Device views show readings and commands.
const plugins=[
  {id:'watch_settings',key:'watchPlugin',label:'Puffin Watch',ico:'watch',device:'watch',summary:'Watch strap and system monitor',reading:'CPU 2% · RAM 11%',
    options:()=>card('Watch',set('watch','Wear watch','Show system readings in the island HUD.'),pick('watch_band','Watch strap',['Lagoon','Mandarin','Blueberry','Graphite']))+watchMetricSettings()},
  {id:'visor_settings',key:'visorPlugin',label:'VR Headset',ico:'visor',device:'visor',summary:'Headset and Work Focus',reading:'Ready for Work Focus',
    options:()=>card('Headset',set('visor','Wear headset','Equip the headset when you enter the island.'))},
  {id:'printer_settings',key:'printerPlugin',label:'Snapmaker U1',ico:'snapmaker_u1',device:'printer_camera',summary:'Printer connection and print progress',reading:'Ready · PLA loaded',
    options:()=>card('Printer',input('Display name','printerName','Printer'),input('Address','printerHost','printer.local'),actions(demo('Test connection','wifi')))+card('Island HUD',set('printer','Show printer widget','See the printer status and filament colors on the island.'))},
  {id:'tailscale_settings',key:'tailscalePlugin',label:'Tailscale',ico:'tailscale',device:'tailscale',summary:'Pendant, exit node and network preferences',reading:'Private network',
    options:()=>card('Island HUD',set('pendant','Wear pendant','Show the network widget on the island.'))+
      card('This device',set('tailscale','Connected','Puffin Bay · Sample network'),input('Host name','tsName','seaside-studio'),pick('exitNode','Exit node',['None','Lighthouse','Harbor Mac']),set('lan','Allow LAN access with exit node'))+
      card('Network',...[[ 'dns','Use Tailscale DNS'],['routes','Accept subnet routes'],['shields','Block incoming connections'],['ssh','Allow SSH'],['advertise','Offer as exit node'],['updates','Automatic updates']].map(a=>set(...a)),actions(demo('Sign out','power')))},
  {id:'meetings_settings',key:'meetingsPlugin',label:'Meetings',ico:'group',summary:'Meeting rooms, presentations and shared files',
    options:()=>links('meetings','meeting_sources')},
  {id:'home_assistant_settings',key:'homePlugin',label:'Home Assistant',ico:'home',device:'home_assistant',summary:'Control paired lights and fans and link them to island props.',reading:'Smart home devices',
    access:'Read and control lights and fans on your paired Home Assistant server',
    options:()=>card('Connection',hint('Pair a server, update your token or manage your linked props.'),actions(to('home_assistant','Open Home Assistant','home')))},
  {id:'work_corners_settings',key:'workCornersPlugin',label:'Work Corners',ico:'work',
    pages:['projects','corner_form','corner_sites','corner_settings','corner_desks','corner_preset'],
    summary:'Organize project folders, saved desks, app sets and shortcuts into work corners.',
    options:()=>rows(to('projects','Open Work Corners','work'))},
  {id:'christmas_settings',key:'christmas',label:'Christmas',ico:'spark',summary:'Seasonal furniture and animated decorations',
    options:()=>card('Build catalog',itemGrid(['snowman','snow_globe','holiday_gifts','toy_train']),hint('Enabling Christmas adds the collection to Build and animates its decorations.'),actions(act('View collection','seasonal','build','primary')))}
]
const pluginForPage=id=>plugins.find(p=>p.id===id)
const pluginForDevice=id=>plugins.find(p=>p.device===id)
const pluginForRoute=id=>plugins.find(p=>p.pages?.includes(id))
const routeAvailable=id=>{const plugin=pluginForRoute(id);return !plugin||values[plugin.key]}
const available=id=>{const plugin=pluginForDevice(id);return routeAvailable(id)&&(!plugin||values[plugin.key])}
const pluginLink=id=>{const p=pluginForDevice(id);return entry(p.id,'',p.label+' settings','settings')}
const installed=()=>plugins.map(p=>`<button class="entry bay-entry plugin-row" data-go="${p.id}" data-search="${esc(p.key+' '+p.label+' '+p.summary)}">
    ${p.key==='christmas'?artTile('christmas_tree'):badge(p.ico)}<span><b>${esc(p.label)}</b><small>${esc(p.summary)}</small></span>
    <b class="sink-tag ${values[p.key]?'ready':''}">${values[p.key]?'Enabled':'Disabled'}</b>${icon('right')}</button>`).join('')
register('plugins','Plugins','group',()=>`<div class="bay-sticky">${search('Find an installed plugin')}</div>`+
  rows(installed())+empty+actions(demo('Install from ZIP','plus'),to('plugin_content','Plugin content','folder')),'plugin configuration preferences')
register('tailscale','Tailscale','tailscale',()=>sub('Private network','Puffin Bay',values.tailscale?status('Connected'):hint('Offline'))+
  card('Devices',sub('Lighthouse','Linux',status('Online')),sub('Harbor Mac','macOS · Last seen yesterday'),actions(demo('Add device','plus')))+pluginLink('tailscale'))
group('Plugin settings','group')
for(const p of plugins){
  register(p.id,p.pages?p.label:p.label+' settings',p.ico,()=>
    card('',`<div class="plugin-title">${p.key==='christmas'?artTile('christmas_tree'):badge(p.ico)}${set(p.key,'Enable plugin',p.summary)}</div>`,
      p.access||p.pages?hint('Built in · 1.0.0')+hint(p.access?'Access · '+p.access:''):'')+
    (values[p.key]?p.options()+(p.device&&p.key!=='homePlugin'?actions(to(p.device,'Open '+p.label,'eye')):''):note('Enable this plugin to use its controls. Your preferences will be kept.')),
    'plugin configuration '+p.summary)
}
commands.seasonal=()=>{values.buildSection=sections.indexOf('Christmas');go('build')}
group('Connections','wifi')
register('agent_access','Agent access','agent',()=>card('Game tools',sub('Game tools are connected','Agents can arrange windows, build and move around the island.',status('Sample')))+
  card('Session permissions',set('panelAccess','Panel controls','Read labels and interact with controls on this island.'),set('engineLogs','Engine logs','Share engine logs for this session.'),pick('meetingSource','Meeting sources',['Off','Studio storage','Project drawer','All meeting sources']),actions(demo('Choose storage','folder'),demo('Review sources','eye')))+
  note('Permissions shown here are local examples. This preview has no connection to an agent or your computer.')+links('pip_activity','codex'))
register('backup','Island backups','history',()=>set('backup','Automatic backups','Keep a copy of your island before major changes.')+card('Seaside Studio',sub('Today · 09:40','Automatic · 48 MB',demo('Restore','history')),sub('Yesterday · 18:10','Manual · 47 MB',demo('Restore','history')))+actions(demo('Back up now','download','primary'),demo('Open folder','folder'),demo('Import','upload'))+note('These sample backups stay in the mock.'))
register('system_panel','Computer settings','sliders',()=>miniChoices('systemTab',['Tray','Sound','Power','Date & time','Accounts'])+[
  ()=>links('connections','bluetooth','devices')+rows(set('quiet','Do not disturb'),set('nightLight','Night light'))+range('brightness','Brightness'),
  ()=>card('Output',pick('output','Device',['Speakers','Cove headphones','HDMI']),speaker('systemVolume','Output volume'),set('muted','Mute output'))+card('Input',pick('mic','Microphone',['Built-in microphone','Headset']),speaker('micVolume','Input level'),set('muteMic','Mute microphone')),
  ()=>card('Battery',sub('82%','Connected to power'),progress(82))+groupRow('power','Power profile',['Power saver','Balanced','Performance'])+range('brightness','Brightness')+actions(demo('Lock','lock'),demo('Sleep','moon'),demo('Restart','reload'),demo('Shut down','power','danger')),
  ()=>card('Clock',set('autoTime','Automatic time'),set('autoZone','Automatic time zone'),pick('zone','Time zone',['Asia / Shanghai','Asia / Tokyo','Europe / London','America / Los Angeles']),input('Local date','localDate',new Date().toLocaleDateString()),input('Time','localTime','10:30'),set('clock24','24-hour clock'),actions(demo('Apply date & time','check'))),
  ()=>card('Accounts',sub('Kitt','Local account',status('Active')),input('Display name','user','Kitt'),actions(demo('Add account','plus'),demo('Switch user','person'),demo('Sign out','power')))
][values.systemTab]())
Object.assign(values,{systemTab:0,autoZone:true,readIsland:true})
register('confirm_quit','Quit game…','power',()=>'', 'confirmation')
