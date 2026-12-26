group('Hosted desktop','desktop')

let sampleDrives=[],driveFrame
const driveNotice=document.createElement('div')
driveNotice.className='removable-drive'
driveNotice.hidden=true
document.body.append(driveNotice)
const driveSamples=[{label:'Tidepool',detail:'/dev/sdb1'},{label:'Field backup',detail:'/dev/sdc1'}]
commands.previewDriveSample=(count,state)=>{
  const previous=sampleDrives.length
  sampleDrives=driveSamples.slice(0,Number(count)).map(drive=>({...drive,busy:state==='busy'}))
  go('hud')
  const added=sampleDrives.length-previous
  if(added>0)showToast(added===1?`USB drive connected · ${sampleDrives.at(-1).label}`:`${added} USB drives connected`,'disk_drive')
}
function syncDriveIndicator(){
  cancelAnimationFrame(driveFrame)
  driveNotice.hidden=sampleDrives.length===0
  if(driveNotice.hidden){
    if(driveNotice.contains(anchor))closeFlyout(false)
    driveNotice.replaceChildren()
    return
  }
  const title=sampleDrives.length===1?`USB drive · ${sampleDrives[0].label}`:`USB drives (${sampleDrives.length})`
  if(driveNotice.firstElementChild?.getAttribute('aria-label')!==title){
    driveNotice.innerHTML=`<button class="hud-key" type="button" data-act="openRemovableDrive" data-tooltip="${esc(title)}"
      aria-label="${esc(title)}" aria-haspopup="listbox" aria-expanded="false">${artTile('usb')}</button>`
  }
  placeDriveIndicator()
}
function placeDriveIndicator(){
  const scale=nativeCanvasScale()||1
  driveNotice.style.setProperty('--drive-tile-size',shortcutTileSize('compact')/scale+'px')
  const size=driveNotice.getBoundingClientRect(),gap=paintMetric('SM')*scale
  const x=innerWidth-gap-size.width,y=gap
  const dock=document.querySelector('.app-dock:not(.editor-preview)')
  const rect=dock?.getBoundingClientRect()
  const shelf=rect?.width&&rect.height?[new DOMRect(rect.x,dock.offsetTop,rect.width,rect.height)]:[]
  const hud=visibleOverlayRects('.hud-corner .hud-key,.widget-column,.inventory-row,.held-slot,#resume')
  const [left,top]=clearOverlayPosition(x,y,size,[...shelf,...hud],gap)??[x,y]
  driveNotice.style.left=left/scale+'px'
  driveNotice.style.top=top/scale+'px'
  driveFrame=requestAnimationFrame(placeDriveIndicator)
}
commands.openRemovableDrive=()=>{
  if(!sampleDrives.length)return
  const actions=sampleDrives.flatMap((drive,index)=>{
    const title=sampleDrives.length===1?drive.label:`${drive.label} · ${drive.detail}`
    return [
      [`Open ${title}`,'folder',()=>openSampleWindow('nautilus',drive.label)],
      [`Eject ${title}`,'eject',()=>{
        if(drive.busy){showToast('Couldn’t eject the USB drive. Close any files on it and try again.','help');return}
        sampleDrives.splice(index,1)
        redraw()
        showToast(`You can unplug ${drive.label}.`,'eject')
      }]
    ]
  })
  openOptions(driveNotice.firstElementChild,'USB drives',actions.map(([label])=>label),-1,
    index=>actions[index][2](),actions.map(([,symbol])=>glyph(symbol)))
}

const shareSources={
  game:['Entire Landside screen','Includes notifications and every app you switch to.','laptop'],
  window:['Chrome','Puffin share source','browser'],
  notes:['Mousepad','Meeting notes.txt','editor'],
  terminal:['Terminal','Project shell','terminal'],
}
const shareWindows=['window','notes','terminal']
let shareChoice='',sharedSource='',sharingFrame
const shareNotice=document.createElement('div')
document.body.append(shareNotice)
const shareChoiceMarkup=kind=>{
  const [app,caption,symbol]=shareSources[kind]
  const [title,detail]=kind==='game'?[app,caption]:[caption,app]
  return `<button class="chunk share-choice" data-act="previewShareSelect:${kind}" aria-pressed="false" title="${esc(title)}. ${esc(detail)}">
    ${kind==='game'?glyph(symbol):badge(symbol)}<span><strong>${esc(title)}</strong><small>${esc(detail)}</small></span>${glyph('check')}</button>`
}
register('share_picker','Screen sharing','laptop',()=>hint('Preview a browser’s sharing request for one app window or the entire Landside screen.')+
  actions(act('App window','previewShareSource:window','desktop','primary'),act('Landside screen','previewShareSource:game','laptop','primary'),
    act('No other windows','previewShareSource:empty','desktop')),'screen sharing permissions stop sharing Chrome PipeWire')
commands.previewShareSource=kind=>{
  shareChoice=sharedSource=''
  go('desktop')
  const windows=kind==='window'?`<div class="share-list" role="group" aria-label="App windows">${shareWindows.map(shareChoiceMarkup).join('')}</div>`:
    hint('No other windows are open.')
  const options=kind==='game'?shareChoiceMarkup(kind):`<section class="share-windows"><h3>App windows</h3>${windows}</section>`
  openDialog(glyph('laptop')+'Choose what to share',hint('Chrome 2 can only see what you choose in Landside. Your computer’s desktop stays private.')+
    options+nativeActions(act('Cancel','previewShareCancel'),button('Share','data-act="previewShareConfirm" disabled','check','primary')),
    '[data-act=previewShareCancel]','share-picker')
}
commands.previewShareCancel=()=>modal.close()
commands.previewShareSelect=kind=>{
  shareChoice=kind
  for(const choice of modal.querySelectorAll('.share-choice'))choice.setAttribute('aria-pressed',String(choice.dataset.act.endsWith(':'+kind)))
  modal.querySelector('[data-act=previewShareConfirm]').disabled=false
}
commands.previewShareConfirm=()=>{
  if(!shareChoice)return
  sharedSource=shareChoice
  modal.close()
  redraw()
}
function syncSharingIndicator(){
  if(!sharedSource){cancelAnimationFrame(sharingFrame);shareNotice.replaceChildren();return}
  if(shareNotice.firstElementChild?.dataset.source===sharedSource)return
  cancelAnimationFrame(sharingFrame)
  const label=sharedSource==='game'?'Landside':shareSources[sharedSource][0]
  shareNotice.innerHTML=`<div class="sharing-indicator" data-source="${sharedSource}">${glyph('laptop')}<span role="status">Sharing ${esc(label)}</span>
    ${act('Stop sharing','previewShareStop','stop','danger')}</div>`
  placeSharingIndicator()
}
function placeSharingIndicator(){
  const indicator=shareNotice.firstElementChild
  const scale=nativeCanvasScale()||1
  const size=indicator.getBoundingClientRect(),gap=paintMetric('SM')*scale
  const top=values.sharing===1||(values.sharing===0&&values.dockposition===1)
  const x=innerWidth/2-size.width/2,y=top?gap:innerHeight-size.height-gap
  const dock=world.querySelector('.app-dock')
  // Use the dock's resting layout, independent of its reveal animation.
  const rect=dock?.getBoundingClientRect()
  const shelf=rect?.width&&rect.height?[new DOMRect(rect.x,dock.offsetTop,rect.width,rect.height)]:[]
  const occupied=[...shelf,...visibleOverlayRects('.hud-corner,.widget-column,.inventory-row,.held-slot,#resume,#book .sheet,#book .rail')]
  const [left,edge]=clearOverlayPosition(x,y,size,occupied,gap)??clearOverlayPosition(x,y,size,shelf,gap)??[x,y]
  indicator.style.left=left/scale+'px'
  indicator.style.top=edge/scale+'px'
  sharingFrame=requestAnimationFrame(placeSharingIndicator)
}
commands.previewShareStop=()=>{sharedSource='';redraw()}
modal.addEventListener('keydown',event=>{
  if(!modal.classList.contains('share-picker')||!['Home','End'].includes(event.key))return
  event.preventDefault()
  cycleFocus(modal.querySelectorAll('.share-choice,.native-actions button:not([disabled])'),event.key)
})

const fileCases={
  import:{title:'Import files into Pockets',route:'bag',button:'Open'},
  folder:{title:'Choose a folder',route:'file_picker',button:'Select'},
  upload:{title:'Open File',route:'desktop',button:'Open'},
}
register('file_picker','Linux file chooser','folder',()=>hint('Try the game’s window frame around a desktop file chooser. The example uses local sample names.')+
  actions(act('Import files into Pockets','previewFileMode:import','download','primary'),act('Choose a folder','previewFileMode:folder','folder'),
    act('Choose a file in an app','previewFileMode:upload','file')),'GTK file chooser choose folder import upload')
let fileMode='',fileFolder='home',fileSelection=''
commands.previewFileMode=(kind,stay)=>{
  const sample=fileCases[kind]
  if(!sample)return
  if(!stay)go(sample.route)
  fileMode=kind;fileFolder='home';fileSelection=''
  openDialog(esc(sample.title),filePickerMarkup(),'[data-act=previewFileCancel]','native-file-picker')
  const close=modal.querySelector('.strip>.round')
  close.setAttribute('aria-label','Close file picker')
  close.dataset.tooltip='Close file picker'
  close.insertAdjacentHTML('beforebegin',round('data-act="previewFileZoom" data-tooltip="Maximize window"','Maximize window','full'))
}
function filePickerMarkup(){
  const sample=fileCases[fileMode]
  const choices=fileFolder==='home'?(fileMode==='folder'?['Ferry']:['Ferry','field-notes.txt']):[]
  return `<div class="native-file-toolbar">${act('Cancel','previewFileCancel')}
    <strong>${esc(sample.title)}</strong>${editorAction('previewFileSearch','Search','find')}
    ${button(sample.button,'data-act="previewFileAccept" disabled','','primary')}</div>
    <div class="native-file-browser"><nav aria-label="Places">${button('Home','data-act="previewFileHome" aria-current="location"','house')}
      ${button('Ferry','data-act="previewFileDirectory"','folder')}</nav>
    <div><div class="native-file-path">${editorAction('previewFileHome','Parent folder','back')}${esc(fileFolder)}
      <input type="search" aria-label="Find files" placeholder="Find files" hidden></div>
    <div class="native-file-list" aria-label="Files and folders"><strong>Name</strong>${choices.map(name=>
      button(name,`data-act="previewFileChoice:${name}" aria-pressed="false"`,name==='Ferry'?'folder':'file')).join('')}${choices.length?'':hint('This folder is empty.')}</div></div></div>`+
    (fileMode==='import'?'<label class="native-file-footer"><input type="checkbox"> Open files read-only</label>':'')
}
function redrawFilePicker(){
  for(const part of modal.querySelectorAll('.native-file-toolbar,.native-file-browser,.native-file-footer'))part.remove()
  modal.insertAdjacentHTML('beforeend',filePickerMarkup())
  modal.querySelector('[data-act=previewFileCancel]').focus()
}
commands.previewFileCancel=()=>modal.close()
const filePickerMotion={pane:modal}
modal.addEventListener('close',()=>filePickerMotion.motion?.cancel())
commands.previewFileZoom=()=>{
  const first=modal.getBoundingClientRect()
  const expanded=modal.classList.toggle('file-picker-maximized')
  const button=modal.querySelector('[data-act=previewFileZoom]'),label=expanded?'Restore window':'Maximize window'
  button.setAttribute('aria-label',label)
  button.dataset.tooltip=label
  button.innerHTML=glyph(expanded?'collapse':'full')
  settlePane(filePickerMotion,first)
}
commands.previewFileHome=()=>{fileFolder='home';fileSelection='';redrawFilePicker()}
commands.previewFileDirectory=()=>{fileFolder='Ferry';fileSelection='';redrawFilePicker()}
commands.previewFileSearch=()=>{
  const field=modal.querySelector('.native-file-path input')
  field.hidden=false;field.focus()
}
commands.previewFileChoice=name=>{
  fileSelection=name
  for(const item of modal.querySelectorAll('[data-act^="previewFileChoice:"]'))item.setAttribute('aria-pressed',String(item.dataset.act.endsWith(':'+name)))
  modal.querySelector('[data-act=previewFileAccept]').disabled=false
}
commands.previewFileAccept=()=>{
  if(!fileSelection)return
  if(fileSelection==='Ferry'&&fileMode!=='folder'){commands.previewFileDirectory();return}
  modal.close()
  toast(fileSelection+' selected in the preview.')
}
modal.addEventListener('input',event=>{
  if(!event.target.matches('.native-file-path input'))return
  const query=event.target.value.trim().toLowerCase()
  for(const item of modal.querySelectorAll('[data-act^="previewFileChoice:"]'))item.hidden=!item.textContent.toLowerCase().includes(query)
})
modal.addEventListener('dblclick',event=>{
  if(event.target.closest('[data-act^="previewFileChoice:"]'))commands.previewFileAccept()
})
