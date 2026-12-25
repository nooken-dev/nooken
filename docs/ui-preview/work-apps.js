// Local sample data for the tools drawn by the game. Actions update this session.
const appCorner='Seaside Studio'
const appPath='Projects / Island notes'
const appHelp=(label,shortcut='')=>label+(shortcut?'    '+shortcut:'')
const appAction=(label,key,symbol='',type='',help='',accessibleName='')=>button(label,
  `data-act="${esc(key)}"${help?` data-tooltip="${esc(help)}"`:''}${accessibleName?` aria-label="${esc(accessibleName)}"`:''}`,symbol,type)
const appIcon=(symbol,label,key,shortcut='',disabled=false)=>round(
  `data-act="${esc(key)}" data-tooltip="${esc(appHelp(label,shortcut))}"${disabled?' disabled':''}`,label,symbol)
const appLink=(symbol,label,route)=>round(`data-go="${route}" data-tooltip="${esc(label)}"`,label,symbol)
const appBar=(...items)=>`<div class="work-app-bar">${items.join('')}</div>`
const appSpacer='<span class="work-app-spacer"></span>'
const appScroll=(contents,id='')=>`<div${id?` id="${id}"`:''} class="work-app-scroll">${contents}</div>`
const appDisabled=(markup,disabled)=>disabled?markup.replace('<button ','<button disabled '):markup
const appHeading=(title,subtitle='',art='',tail='')=>`<header class="work-app-head">${history.length?appIcon('back','Back','back'):''}${art?badge(art):''}
  <div class="work-app-title"><h2>${esc(title)}</h2>${subtitle?`<small>${esc(subtitle)}</small>`:''}</div>
  ${tail?`<div class="work-app-bar work-heading-tools">${tail}</div>`:''}
  ${appIcon('close','Close','closeWorkApp','Esc')}</header>`
const appWindow=(kind,head,body)=>`<section class="work-app ${kind}" aria-label="${esc(name(view))}">${head}${body}</section>`
const appSearch=(label,key,value='')=>`<label class="bay-search work-app-search">${icon('find')}<input class="sink-text" type="search" aria-label="${esc(label)}" placeholder="${esc(label)}" data-app-input="${key}" autocomplete="off" value="${esc(value)}"></label>`
const appText=(label,key,value='',placeholder='')=>`<input class="sink-text" type="text" aria-label="${esc(label)}" placeholder="${esc(placeholder)}" data-app-input="${key}" autocomplete="off" value="${esc(value)}">`
const appFocus=selector=>content.querySelector(selector)?.focus({preventScroll:true})
const appRefresh=selector=>{redraw();if(selector)appFocus(selector)}
const appField=(key)=>`[data-app-input="${key}"]`
commands.closeWorkApp=()=>go('hud')

function workDialog(heading,body,focus,transfer=null){
  if(!modal.open&&view==='board')modal.addEventListener('close',()=>{
    if(view==='board'&&!modal.open&&document.activeElement===document.body)appFocus('.work-cork')
  },{once:true})
  openDialog(esc(heading),body,focus,'work-app-dialog work-sheet'+(transfer?' work-transfer':''))
  const header=modal.querySelector('.strip'),close=header.querySelector('[data-do=cancel]')
  if(transfer){
    close.remove()
    header.insertAdjacentHTML('afterbegin',transfer.art)
    header.insertAdjacentHTML('beforeend',`<small class="work-trim" data-tooltip="${esc(transfer.detail)}">${esc(transfer.detail)}</small>`)
  }else close.setAttribute('aria-label',view==='board'?'Close dialog':'Close list')
}
const workActions=(...items)=>`<div class="work-app-bar work-actions">${items.join('')}</div>`
const workCancel=()=>appAction('Cancel','dismissWorkDialog','','cancel')
const workListRow=(art,label,description,tail='')=>`<div class="bay-card work-list-row">${art}
  <div><strong class="work-trim" data-tooltip="${esc(label)}">${esc(label)}</strong>${description?`<small class="work-trim">${esc(description)}</small>`:''}</div>${tail}</div>`
commands.dismissWorkDialog=()=>modal.close()

function downloadWorkText(name,text){
  const url=URL.createObjectURL(new Blob([text],{type:'text/plain'}))
  const link=document.createElement('a');link.href=url;link.download=name;link.click()
  setTimeout(()=>URL.revokeObjectURL(url),1000)
}

const workFiles=[
  {name:'Deliveries.csv',path:'',art:'sheet',size:'93 B',category:'Documents'},
  {name:'Ferry stops.txt',path:'Reports',art:'paper',size:'24 B',route:'editor',category:'Documents'},
  {name:'Read me.md',path:'',art:'paper',size:'38 B',route:'editor',category:'Documents'},
  {name:'Tide report.pdf',path:'Reports',art:'pdf',size:'6.4 KB',category:'Documents'},
  {name:'South pier.jpg',path:'Photos',art:'photo',size:'1.8 MB',route:'photo',category:'Photos'},
  {name:'Moon comets.webm',path:'Footage',art:'tape',size:'2.9 MB',route:'cinema',category:'Video & audio'},
  {name:'Buoy stand.stl',path:'Print studio',art:'model',size:'2.4 MB',category:'3D'},
  {name:'harbor.ts',path:'src',art:'code',size:'1.2 KB',route:'editor',category:'Code'},
  {name:'Postcards.zip',path:'Archives',art:'archive',size:'8.3 MB',route:'archive',category:'Other'}
]
const fileSearch=(file,term)=>`${file.name} ${file.path} ${file.art}`.toLowerCase().includes(term.trim().toLowerCase())
function fileCard(file,command,selected,photoPreview=false){
  const drawer=command==='drawerPick',ext=file.name.match(/\.([^.]{1,6})$/)?.[1]
  const path=file.path?file.path+'/'+file.name:file.name
  return `<button class="choice work-file-card" data-act="${command}:${workFiles.indexOf(file)}"
    aria-pressed="${selected}" data-tooltip="${esc(path+(drawer?'   ·   '+file.size:''))}">
    ${photoPreview&&file.art==='photo'?'<span class="work-file-photo"></span>':artTile(file.art)}
    ${drawer&&ext?`<small class="work-extension" aria-hidden="true">${esc(ext.toUpperCase())}</small>`:''}
    <strong class="work-trim">${esc(file.name)}</strong><small class="work-trim">${esc(file.path||file.location||'Project root')}</small>
    ${drawer?(selected?mark:''):`<small>${file.size}</small>`}</button>`
}
const workIslandFiles=[3,4,5,0].map(i=>workFiles[i])
const drawerFilters=['All','Photos','Video & audio','Documents','Code','3D','Other']
const drawerChecks=[new Set(),new Set()]
const drawerRoom=id=>id?(inventorySpec(id).capacity-inventoryBoxes.get(id).length):pockets.slice(0,values.pocket_slots).filter(item=>!item).length
const drawerHolder=()=>drawerDrive?drawerSource:''
const drawerHolderName=()=>drawerDrive?pocketTitle(drawerSource):'Pockets'
const drawerPinAllowed=file=>file.route==='editor'||file.art==='sheet'
let drawerSerial=0
let drawerMode=0,drawerFilter='All',drawerQuery='',drawerPreview=false,drawerLargest=false,drawerDrive=0,drawerFolder=''
let drawerSource='',nextDrawerSource=''
let drawerExample='',nextDrawerExample=''
function enterDrawer(){
  drawerSource=nextDrawerSource
  drawerDrive=drawerSource?1:0
  drawerExample=nextDrawerExample
  drawerMode=0
  drawerFilter='All'
  drawerQuery=drawerFolder=''
  drawerPreview=drawerLargest=false
  drawerChecks.forEach(selection=>selection.clear())
}
commands.drawerExample=state=>{
  nextDrawerExample=state
  go('drawer')
  nextDrawerExample=''
}
commands.openDriveDrawer=id=>{
  nextDrawerSource=id
  go('drawer')
  nextDrawerSource=''
}
const drawerBytes=file=>parseFloat(file.size)*({'B':1,'KB':1024,'MB':1048576})[file.size.split(' ')[1]]
const drawerTotal=files=>{
  const total=files.reduce((size,file)=>size+drawerBytes(file),0)
  return total>=1048576?(total/1048576).toFixed(1)+' MiB':total>=1024?(total/1024).toFixed(1)+' KiB':total+' B'
}
const drawerFiles=()=>{
  if(!drawerMode&&drawerExample)return []
  const files=drawerMode?workIslandFiles:workFiles
  const filtered=files.filter(file=>(drawerFilter==='All'||drawerFilter===file.category)&&fileSearch(file,drawerQuery))
  return filtered.sort((a,b)=>drawerLargest?drawerBytes(b)-drawerBytes(a):a.name.localeCompare(b.name))
}
const drawerUnavailable=()=>!drawerMode&&drawerExample==='unavailable'
function drawerTiles(){
  const files=drawerFiles()
  if(files.length)return files.map(file=>fileCard(file,'drawerPick',drawerChecks[drawerMode].has(file),drawerPreview)).join('')
  const empty=(heading,message,action)=>`<div class="work-empty">${badge('drawer')}<h2>${heading}</h2>${hint(message)}${action}</div>`
  if(drawerUnavailable())return empty('Couldn’t open this project','The project folder is unavailable.',
    appAction('Retry','drawerRefresh','reload','primary'))
  if(!drawerMode&&drawerExample==='empty'&&!drawerQuery)return empty('This project is empty','Export an island file here.',
    appAction('Show island files','drawerMode:1','right','primary'))
  return empty('Nothing matches','Try a shorter name or a different filter.',appAction('Clear filters','drawerReset','reload'))
}
function drawerDetail(){
  const selection=[...drawerChecks[drawerMode]],name=drawerHolderName(),room=drawerRoom(drawerHolder())
  const change=!drawerMode&&drawerSource?appIcon('down','Change destination','drawerTarget'):''
  const canPin=!drawerMode&&selection.length&&selection.every(drawerPinAllowed)
  const full=!drawerMode&&selection.length>room
  const file=!drawerMode&&selection.length===1?selection[0]:null
  const open=file&&usesDefaultFileApp(file.name)?act('Open in default app','openDefaultFile:'+file.name,'launch'):
    file?.route==='editor'?to('editor','Open in Mousepad','editor'):''
  return `<strong>${drawerMode?'Export to':'Copy to'}</strong>${workListRow(drawerMode?badge('work'):drawerDrive?pocketArt(drawerSource):badge('bag'),
    drawerMode?appCorner:name,drawerMode?'Project folder':room+' free slots',change)}
    ${drawerMode?appText('Project subfolder','drawerFolder',drawerFolder,'Project root')+hint('Optional subfolder. New folders are created when you export.'):
      hint('Keep the originals in your project. Each copy becomes a separate island item.')}
    ${appBar(`<strong class="work-trim">${selection.length} selected${selection.length?'   ·   '+drawerTotal(selection):''}</strong>`,appSpacer,selection.length?appAction('Clear','drawerClear'): '')}
    ${appScroll(selection.length?selection.map(file=>workListRow(artTile(file.art),file.name,'',appIcon('close','Remove '+file.name,`drawerPick:${workFiles.indexOf(file)}`))).join(''):
      `<div class="work-empty">${badge('drawer')}<strong>Select a file to start</strong><small>You can pick several at once.</small></div>`)}
    ${hint(full?(drawerDrive?'This drive needs more space. Select fewer files or switch to Pockets.':'Numbered pocket slots are full. Free a slot or add one.'):
      drawerMode?'Only saved versions are copied. Existing files keep their names.':canPin?'A source pin opens the live project file. A copy is independent.':'Private names, hidden files and build output stay out of the drawer.')}
    ${open}
    ${canPin?appDisabled(appAction(selection.length===1?'Make source pin':`Make ${selection.length} source pins`,'drawerTransfer:pin','pin'),full):''}
    ${appDisabled(appAction(drawerMode?'Review export':drawerDrive?'Copy to USB':'Copy to Pockets','drawerTransfer:copy',drawerMode?'upload':'download','primary'),!selection.length||full)}`
}
function workDrawer(){
  const choice=(label,key,on,symbol='')=>button(label,`data-act="${key}" aria-pressed="${on}"`,symbol,on?'primary':'')
  const toolbar=`<div class="work-app-bar drawer-toolbar">${choice('Project files','drawerMode:0',!drawerMode,'folder')}
    ${choice('Island files','drawerMode:1',Boolean(drawerMode),'home')}
    <input class="sink-text" type="search" aria-label="Search files" placeholder="Find a file or ${drawerMode?'place':'path'}"
      aria-keyshortcuts="Control+F" data-app-input="drawerSearch" autocomplete="off" maxlength="200" value="${esc(drawerQuery)}">
    ${appIcon('reload','Refresh files','drawerRefresh','F5')}</div>`+
    appBar(...drawerFilters.map((label,i)=>choice(label,`drawerFilter:${i}`,drawerFilter===label)),
      !drawerMode?appDisabled(appAction(drawerPreview?'Hide previews':'Preview photos','drawerPhoto','eye','','Read only this tray’s photos for small previews'),!drawerFiles().some(file=>file.art==='photo')):'')
  return appWindow('app-drawer',appHeading('Project drawer',`${appCorner}   ·   ${appPath}`,'drawer'),
    `<div class="work-app-split"><div class="work-app-column">${toolbar}<div class="work-file-deck" id="drawer-files">${drawerTiles()}</div>
      ${appBar('<small id="drawer-count">'+drawerCount()+'</small>',appSpacer,appDisabled(appAction(drawerLargest?'Size':'Name','drawerSort','down','','Switch between name and largest file first'),drawerFiles().length<2),
      appDisabled(appAction(drawerPickLabel(),'drawerSelect','check'),!drawerFiles().length),appIcon('left','Previous page','drawerPrevious','',true),'<small>1 / 1</small>',appIcon('right','Next page','drawerNext','',true))}</div>
    <aside class="bay-card work-app-aside" id="drawer-detail">${drawerDetail()}</aside></div>`)
}
const drawerCount=()=>drawerUnavailable()?'':drawerFiles().length===1?'1 file':drawerFiles().length+' files'
const drawerPickLabel=()=>drawerFiles().length&&drawerFiles().every(file=>drawerChecks[drawerMode].has(file))?'Deselect page':'Select page'
function redrawDrawer(){
  drawerPreview=false
  $('#drawer-files').innerHTML=drawerTiles()
  $('#drawer-count').textContent=drawerCount()
  const pick=$('[data-act=drawerSelect]'),preview=$('[data-act=drawerPhoto]')
  pick.disabled=!drawerFiles().length
  pick.lastChild.textContent=drawerPickLabel()
  $('[data-act=drawerSort]').disabled=drawerFiles().length<2
  if(preview){
    preview.disabled=!drawerFiles().some(file=>file.art==='photo')
    preview.lastChild.textContent='Preview photos'
  }
}
commands.drawerMode=mode=>{drawerMode=Number(mode);drawerQuery='';drawerPreview=false;drawerFilter='All';appRefresh(`[data-act="drawerMode:${mode}"]`)}
commands.drawerFilter=i=>{drawerFilter=drawerFilters[Number(i)];drawerPreview=false;appRefresh(`[data-act="drawerFilter:${i}"]`)}
commands.drawerReset=()=>{drawerQuery='';drawerFilter='All';appRefresh(appField('drawerSearch'))}
commands.drawerPhoto=()=>{drawerPreview=!drawerPreview;appRefresh('[data-act=drawerPhoto]')}
commands.drawerRefresh=()=>{
  if(drawerUnavailable()){
    drawerExample=''
    appRefresh(appField('drawerSearch'))
    return
  }
  redrawDrawer()
  toast('Files refreshed.')
}
commands.drawerSort=()=>{drawerLargest=!drawerLargest;drawerPreview=false;appRefresh('[data-act=drawerSort]')}
commands.drawerPick=i=>{
  const file=workFiles[Number(i)],selection=drawerChecks[drawerMode]
  if(selection.has(file))selection.delete(file);else selection.add(file)
  appRefresh(`[data-act="drawerPick:${i}"]`)
}
commands.drawerClear=()=>{drawerChecks[drawerMode].clear();appRefresh(appField('drawerSearch'))}
commands.drawerSelect=(all=false)=>{
  const selected=drawerChecks[drawerMode],files=drawerFiles(),remove=!all&&files.every(file=>selected.has(file))
  for(const file of files)if(remove)selected.delete(file);else selected.add(file)
  appRefresh('[data-act=drawerSelect]')
}
commands.drawerTarget=()=>workDialog('Where should the copies go?',
  `<div class="work-destinations">${['',drawerSource].map((id,i)=>{
    const selected=drawerDrive===i,title=id?pocketTitle(id):'Pockets',label=selected?'Here':'Choose'
    return workListRow(id?pocketArt(id):badge('bag'),title,drawerRoom(id)+' free slots'+(id?'   ·   '+pocketLocation(id):''),
      button(label,`data-act="drawerDestination:${i}" aria-label="${esc(label+' '+title)}" aria-pressed="${selected}"`,selected?'check':'right',selected?'primary':''))
  }).join('')}</div>`,'[aria-pressed=true]')
commands.drawerDestination=i=>{drawerDrive=Number(i);modal.close();appRefresh('[data-act=drawerTarget]')}
commands.drawerTransfer=type=>{
  const selected=[...drawerChecks[drawerMode]],pin=type==='pin'
  if(!selected.length||(!drawerMode&&selected.length>drawerRoom(drawerHolder())))return
  if(!pin&&!drawerMode){commands.confirmDrawerTransfer(type);return}
  const folder=drawerFolder.trim().replaceAll('\\','/').replace(/\/$/,'')
  if(!pin&&drawerFolder.trim()&&(folder.includes(':')||folder.split('/').some(part=>!part||/^\./.test(part)||/[. ]$/.test(part)))){
    toast('Use a folder inside the project, such as Gallery/Prints.')
    const field=$(appField('drawerFolder'));field.focus();field.select()
    return
  }
  const count=selected.length,path=appPath+(folder?'/'+folder:'')
  workDialog(pin?(count===1?'Make a source pin?':`Make ${count} source pins?`):'Export to your project?',
    (pin?'':card(appCorner,`<p data-tooltip="${esc(path)}">${esc(path)}</p>`))+
    appScroll(selected.map(file=>workListRow(artTile(file.art),pin&&file.path?file.path+'/'+file.name:file.name,'',pin?'':esc(file.size))).join(''),'drawer-review')+
    '<p>'+(pin?'Saves go to the project file. Moving or removing this pin leaves that file in place.':
      'This creates files on your computer. Existing files stay untouched. If a name is taken, the new copy gets a number.')+'</p>'+
    workActions(workCancel(),appAction(pin?(count===1?'Make pin':'Make pins'):'Copy to project',`confirmDrawerTransfer:${type}`,pin?'pin':'upload','primary')),
    '[data-act=dismissWorkDialog]',{art:pin?artTile('code_pin'):badge('work'),detail:pin?appCorner+'   →   '+drawerHolderName():count+' selected   ·   Saved versions'})
}
commands.confirmDrawerTransfer=type=>{
  const selected=[...drawerChecks[drawerMode]],pin=type==='pin',destination=drawerMode?appCorner:drawerHolderName()
  const copied=[]
  for(const file of selected){
    if(drawerMode){
      if(file.route==='editor')downloadWorkText(file.name,file.name==='Read me.md'?editorText:'Harbor, Cove, Lighthouse')
      copied.push({file})
    }else{
      const id='drawer-'+(++drawerSerial)
      inventoryRecords.set(id,{kind:pin?'code_pin':file.art,name:file.name,size:file.size})
      if(!moveInventory(id,drawerHolder()||'bag',true)){inventoryRecords.delete(id);continue}
      copied.push({file,id})
      if(!pin&&!workIslandFiles.includes(file))workIslandFiles.push(file)
    }
    drawerChecks[drawerMode].delete(file)
  }
  if(pin){
    modal.close();appRefresh(appField('drawerSearch'))
    toast((copied.length===1?'Source pin':copied.length+' source pins')+' added to '+destination,'pin')
    return
  }
  const open=drawerMode?'':drawerDrive?appAction('Open USB','openStorage:'+drawerSource,'disk_drive'):to('bag','Open Pockets','bag')
  workDialog(copied.length===selected.length?'Files copied':'Check these files',
    appScroll(copied.map(({file,id})=>workListRow(artTile(file.art),file.name,'',id?appIcon('right','View '+file.name,'item:'+id):icon('check'))).join(''))+
    workActions(open,appAction('Done','dismissWorkDialog','check','primary')),'[data-act=dismissWorkDialog]',{
      art:drawerMode?badge('work'):drawerDrive?pocketArt(drawerSource):badge('bag'),
      detail:`${copied.length} of ${selected.length} copied to ${destination}`+(drawerMode&&drawerFolder?' / '+drawerFolder:'')})
  modal.addEventListener('close',()=>{if(view==='drawer'&&!modal.open)appRefresh(appField('drawerSearch'))},{once:true})
}

const organizeSelected=new Set()
let organizeEverywhere=false,organizeQuery='',organizeDestination='',organizeTargetQuery='',organizeAnchor=null,organizeUndo=[]
const organizeDestinations=['Seaside Studio','Portable drive','Garden case','Pockets']
const organizeFiles=()=>workIslandFiles.filter(file=>(organizeEverywhere||!file.location||file.location==='Pockets')&&fileSearch(file,organizeQuery))
const organizeTiles=()=>organizeFiles().map(file=>fileCard(file,'organizePick',organizeSelected.has(file))).join('')||hint('No matching files.')
const organizeTargets=()=>organizeDestinations.filter(name=>(name!=='Pockets'||organizeEverywhere)&&name.toLowerCase().includes(organizeTargetQuery.toLowerCase())).map(name=>{
  const i=organizeDestinations.indexOf(name)
  return appAction(name,`organizeTarget:${i}`,'folder',name===organizeDestination?'primary':'')
}).join('')
function workOrganize(){
  return `<section class="work-book app-organize"><div class="work-app-split"><div class="work-app-column">
    ${appBar(appAction(organizeEverywhere?'All locations':'Pockets','organizeScope','location'),appSearch('Filter files','organizeSearch',organizeQuery),appAction('Select all','organizeAll','','','Select the filtered results    Ctrl + A'))}
    <div class="work-file-deck" id="organize-files">${organizeTiles()}</div>${appBar(appIcon('left','Previous page','noWorkAction','',true),'<small>1 / 1</small>',appIcon('right','Next page','noWorkAction','',true),appSpacer,
    `<strong>${organizeSelected.size} selected</strong>`,appDisabled(appAction('Clear','organizeClear','close'),!organizeSelected.size))}</div>
    <aside class="bay-card work-app-aside"><strong>Move to</strong>${appSearch('Find a drive, case or shelf','organizeDestinations',organizeTargetQuery)}
      ${appScroll(organizeTargets(),'organize-destinations')}${appDisabled(appAction('Move files','organizeMove','right','primary'),!organizeSelected.size||!organizeDestination)}</aside></div>
    ${appBar(appDisabled(appAction('Undo move','organizeUndo','undo'),!organizeUndo.length),appDisabled(appAction('Export ZIP','organizeExport','upload'),!organizeSelected.size),
      appDisabled(appAction('Archive','reviewOrganizedArchive','folder'),!organizeSelected.size),appSpacer,appAction('Done','back','check','primary'))}</section>`
}
commands.organizeScope=()=>{organizeEverywhere=!organizeEverywhere;redraw()}
commands.organizeAll=()=>{for(const file of organizeFiles())organizeSelected.add(file);redraw()}
commands.organizeClear=()=>{organizeSelected.clear();organizeAnchor=null;redraw()}
commands.organizeTarget=i=>{organizeDestination=organizeDestinations[Number(i)];redraw()}
commands.organizePick=i=>pickOrganizeFile(Number(i),false)
function pickOrganizeFile(i,extend){
  const file=workFiles[i],list=organizeFiles()
  const previous=list.indexOf(organizeAnchor),next=list.indexOf(file)
  if(extend&&previous>=0){for(const match of list.slice(Math.min(previous,next),Math.max(previous,next)+1))organizeSelected.add(match)}
  else if(organizeSelected.has(file))organizeSelected.delete(file)
  else organizeSelected.add(file)
  organizeAnchor=file
  appRefresh(`[data-act="organizePick:${i}"]`)
}
commands.organizeMove=()=>{
  organizeUndo=[...organizeSelected].map(file=>[file,file.location])
  for(const file of organizeSelected)file.location=organizeDestination
  commands.organizeClear();toast('Files moved to '+organizeDestination+'.')
}
commands.organizeUndo=()=>{for(const [file,location] of organizeUndo)file.location=location;organizeUndo=[];redraw()}
commands.organizeExport=()=>openDialog('Export selected files',card('',...Array.from(organizeSelected,file=>sub(file.name,file.path)))+
  appBar(appSpacer,appAction('Cancel','dismissWorkDialog','','cancel')), '[data-act=dismissWorkDialog]','work-app-dialog')

const boardCards=[],workBoardUndo=[],workBoardRedo=[]
let boardPicked=-1,boardFormIndex=-1,boardFormKind='note',boardLink=-1,boardHue=0
const boardPaper=gameData.boardPaper??[]
const notePaper=hue=>boardPaper[hue]?`--note-paper:#${boardPaper[hue][1]};`:''
const boardRecord=()=>{workBoardUndo.push(boardCards.map(card=>({...card})));workBoardRedo.length=0}
function pushBoardCard(card){boardRecord();boardCards.push(card);boardPicked=boardCards.length-1}
const boardArt=(kind)=>({note:'edit',item:'file',web:'browser'})[kind]
const boardIsCompass=card=>card.islandFile&&inventoryKind(card.islandFile)==='link'
const boardAddress=card=>boardIsCompass(card)?pocketUrl(card.islandFile):card.url||''
function sampleFavicon(address){
  try{
    const host=new URL(address).hostname
    return { 'lightstation.example':gameData.linkArt.lightstation, 'ferry.example':gameData.linkArt.ferry }[host]
  }catch{return undefined}
}
function boardArtwork(card){
  const favicon=sampleFavicon(boardAddress(card))
  if(favicon)return `<img class="board-favicon" src="${esc(favicon)}" alt="">`
  if(boardIsCompass(card))return pocketArt(card.islandFile)
  if(card.file)return artTile(card.file.art)
  return card.kind==='note'?'':icon(boardArt(card.kind))
}
commands.previewLinkBoard=()=>{
  const compass=sampleCompass()
  if(!boardCards.some(card=>card.islandFile===compass)){
    boardCards.push(
      {kind:'item',title:pocketTitle(compass),islandFile:compass},
      {kind:'web',title:'Ferry crossings',url:'https://ferry.example/crossings'})
  }
  boardPicked=boardCards.findIndex(card=>card.islandFile===compass)
  go('board')
}
function workBoard(){
  const chosen=boardCards[boardPicked]
  const head=appHeading('Research board',`${appCorner}   ·   ${boardCards.length} pinned`,'board',
    appAction('New note','editResearchCard:note:-1','edit','primary')+appAction('Pin file','boardPicker:file','pin')+
    appAction('Web link','editResearchCard:web:-1','browser')+appIcon('find','Find a card','boardPicker:card','Ctrl + F')+
    appDisabled(appAction('Export Markdown','boardExport','download'),!boardCards.length))
  return appWindow('app-board',head,`<div class="work-app-split"><div class="work-cork" style="background-image:url('${esc(gameData.workCork)}')" tabindex="0" role="group" aria-label="Research board" aria-description="Sheet 1 / 1">
    ${boardCards.length?boardCards.map((card,i)=>`<button class="work-pin choice" data-kind="${card.kind}" draggable="true" aria-pressed="${i===boardPicked}" data-act="selectResearchCard:${i}" data-board-pin="${i}"
      style="${notePaper(card.hue)}--pin-x:${card.x||0}px;--pin-y:${card.y||0}px" data-tooltip="${esc(card.title)}">${boardArtwork(card)}<strong>${esc(card.title)}</strong>${card.note?hint(card.note):''}</button>`).join(''):
      `<div class="work-empty board-welcome">${artTile('photo')}${artTile('paper')}${artTile('link')}<strong>What are you working on?</strong><small>Start with a note or pin an island file here.</small></div>`}</div>
    <aside class="bay-card work-app-aside">${chosen?appBar(`<strong>${boardIsCompass(chosen)?'Web compass':({note:'Sticky note',item:'Island file',web:'Web reference'})[chosen.kind]}</strong>`,appSpacer,appIcon('close','Show this sheet','selectResearchCard:-1'))+
      appScroll(`<div class="bay-card board-card-summary">${boardArtwork(chosen)}<strong>${esc(chosen.title)}</strong>${chosen.note?hint(chosen.note):''}</div>`+
        (boardIsCompass(chosen)?hint(pocketLocation(chosen.islandFile)):'')+
        (boardAddress(chosen)?hint(boardAddress(chosen)):'')+
        (chosen.quote?card('Selected passage',hint(chosen.quote)):'')+
        (chosen.connected?hint('Connected to '+chosen.connected):''))+(chosen.kind==='note'?'':appAction(
        boardIsCompass(chosen)?'Open in browser':chosen.kind==='web'?'Open page':'Open file',
        `boardOpen:${boardPicked}`,boardIsCompass(chosen)?'browser':boardArt(chosen.kind),'primary'))+
      appAction(chosen.kind==='note'?'Edit note':'Annotate',`editResearchCard:${chosen.kind}:${boardPicked}`,'edit',chosen.kind==='note'?'primary':'')+
      `<div class="work-app-bar board-actions">${appDisabled(appAction(boardLink===boardPicked?'Cancel':'Thread','boardThread',
        boardLink===boardPicked?'close':'link',boardLink===boardPicked?'cancel':''),boardCards.length<2)}${appAction('Unpin','boardUnpin','minus')}</div>`:
      `<strong>On this sheet · ${boardCards.length}</strong>`+appScroll(boardCards.map((card,i)=>appAction(card.title,`selectResearchCard:${i}`,boardArt(card.kind))).join('')||
      hint('Cards stay with this work corner. Bring a selection over from the browser to keep the passage and its source together.'))+
      card('Keep the original',hint('Pin a reference here and leave its file exactly where it is.'))}</aside></div>`+
    appBar(appIcon('undo','Undo','boardHistory:undo','Ctrl + Z',!workBoardUndo.length),appIcon('redo','Redo','boardHistory:redo','Ctrl + Y',!workBoardRedo.length),
      appDisabled(appAction('Tidy','boardTidy','grid','','Arrange this sheet into rows'),!boardCards.length),appSpacer,
      `<small>${boardLink>=0?'Select a second card to join them. Repeat to remove the thread.':'Drag to move · Double-click a card to open or blank cork to write · Ctrl + F to find'}</small>`,appSpacer,
      appIcon('left','Previous sheet','noWorkAction','',true),'<small>Sheet 1 / 1</small>',appIcon('right','Next sheet','noWorkAction','',true)))
}
commands.selectResearchCard=i=>{
  const index=Number(i)
  if(boardLink>=0&&index>=0&&index!==boardLink){
    boardRecord()
    const a=boardCards[boardLink],b=boardCards[index]
    if(a.connected===b.title){delete a.connected;delete b.connected}
    else{a.connected=b.title;b.connected=a.title}
  }
  boardPicked=index;boardLink=-1
  appRefresh(index<0?'.work-cork':`[data-board-pin="${i}"]`)
}
commands.boardThread=()=>{boardLink=boardLink===boardPicked?-1:boardPicked;appRefresh('[data-act=boardThread]')}
commands.boardHistory=direction=>{
  const [from,to]=direction==='undo'?[workBoardUndo,workBoardRedo]:[workBoardRedo,workBoardUndo]
  if(!from.length)return
  to.push(boardCards.slice());boardCards.splice(0,boardCards.length,...from.pop());boardPicked=-1;appRefresh('.work-cork')
}
commands.boardTidy=()=>{boardRecord();for(const card of boardCards){delete card.x;delete card.y}appRefresh('.work-cork')}
commands.boardExport=()=>{
  const name='Board - '+appCorner+'.md'
  const text=boardCards.map(card=>['## '+card.title,boardAddress(card),card.quote?'> '+card.quote:'',card.note,
    card.connected?'Connected to '+card.connected:''].filter(Boolean).join('\n\n')).join('\n\n')
  const id=rememberImportedFile(new File([text],name,{type:'text/markdown'}))
  moveInventory(id,'bag')
  workDialog('Saved in Pockets',workListRow(artTile('paper'),name,'')+
    hint('Your notes, citations and connections are in a separate Markdown file.')+
    workActions(appAction('Done','dismissWorkDialog'),appAction('Open Markdown','openBoardMarkdown:'+id,'file','primary')),
    '[data-act=dismissWorkDialog]')
}
commands.openBoardMarkdown=async id=>{
  const file=importedBytes.get(id)
  if(file){modal.close();downloadWorkText(file.name,await file.text())}
}
commands.boardUnpin=()=>{
  if(boardPicked<0)return
  const card=boardCards[boardPicked]
  workDialog('Remove this card?',`<div><strong>${esc(card.title)}</strong>`+
    hint(card.kind==='item'?'The original file stays where it is. Undo restores the card and its threads.':
      'The attached note and threads will leave this board. Undo restores them.')+'</div>'+
    workActions(workCancel(),appAction('Remove card','removeBoardCard','minus','danger')),
    '[data-act=dismissWorkDialog]')
}
commands.removeBoardCard=()=>{
  boardRecord()
  const [removed]=boardCards.splice(boardPicked,1)
  for(const card of boardCards)if(card.connected===removed.title)delete card.connected
  modal.close();commands.selectResearchCard(-1)
}
commands.boardOpen=i=>{
  const card=boardCards[Number(i)]
  if(!card)return
  if(card.kind==='note')commands.editResearchCard('note',i)
  else if(card.kind==='web'||boardIsCompass(card))commands.openSavedWebsite()
  else if(card.islandFile&&pocketUsesDefaultApp(card.islandFile))commands.openDefaultFile(card.islandFile)
  else if(card.islandFile)commands.item(card.islandFile)
  else if(usesDefaultFileApp(card.file.name))commands.openDefaultFile(card.file.name)
  else go(card.file.route)
}
commands.editResearchCard=(kind,i)=>{
  boardFormIndex=Number(i);boardFormKind=kind
  const chosen=boardCards[boardFormIndex],web=kind==='web'
  boardHue=chosen?.hue??(web?3:kind==='item'?5:boardCards.length%5)
  values.boardTitle=chosen?.title||'';values.boardBody=chosen?.note||'';values.boardUrl=chosen?.url||'';values.boardQuote=chosen?.quote||''
  const paper=boardPaper.map(([name],index)=>`<button class="choice board-swatch" style="${notePaper(index)}" data-act="boardHue:${index}"
    data-tooltip="${name}" aria-label="${name}" aria-pressed="${boardHue===index}">${icon('check')}</button>`).join('')
  workDialog(web?'Web reference':kind==='item'?'Annotate file':chosen?'Edit note':'New note',
    `<div class="board-paper" style="${notePaper(boardHue)}">`+
    input('Card title','boardTitle','','Card title',false,170)+(web?input('Web link','boardUrl','','https://',false,4096)+
    input('Quoted passage','boardQuote','','Add a passage from the source',true):
    kind==='item'?hint('This label and note stay on the board. The file keeps its name.'):'')+
    input(kind==='note'?'Note':'Your notes','boardBody','','Write an idea, question or reminder',true)+'</div>'+
    (paper?appBar('<small>Paper</small>',paper):'')+'<p role="alert" id="board-problem" hidden></p>'+
    workActions('<small>Ctrl + S to save</small>',appSpacer,workCancel(),
      appAction(chosen?'Save changes':web?'Pin link':'Pin note','saveBoardCard',chosen?'check':'pin','primary')),
    chosen?'[data-store=boardBody]':web?'[data-store=boardUrl]':'[data-store=boardTitle]')
}
commands.boardHue=index=>{
  boardHue=Number(index)
  modal.querySelector('.board-paper').style.setProperty('--note-paper','#'+boardPaper[boardHue][1])
  for(const [i,button] of modal.querySelectorAll('.board-swatch').entries())button.setAttribute('aria-pressed',String(boardHue===i))
}
function boardWarning(field,text){
  const problem=$('#board-problem'),editor=modal.querySelector(`[data-store=${field}]`)
  problem.textContent=text;problem.hidden=false
  editor.setAttribute('aria-invalid','true')
  editor.setAttribute('aria-describedby',problem.id)
  editor.focus()
}
commands.saveBoardCard=()=>{
  const title=values.boardTitle.trim(),note=values.boardBody.trim(),url=values.boardUrl.trim(),quote=values.boardQuote.trim()
  const card={...boardCards[boardFormIndex],kind:boardFormKind,title,note,hue:boardHue}
  if(note.length>8000)return boardWarning('boardBody','Keep this note within 8000 characters.')
  if(boardFormKind==='web'){
    let source
    try{source=new URL(url)}catch{}
    if(!source||!/^https?:\/\/[^\s/]+/.test(url)||source.username||source.password||/[\s"<>\\]/.test(url))
      return boardWarning('boardUrl','Use an HTTP or HTTPS address without sign-in details.')
    if(quote.length>6000)return boardWarning('boardQuote','Keep the selected passage within 6000 characters.')
    card.url=url;card.quote=quote;card.title=title||source.host
  }else if(boardFormKind==='note'){
    if(!title&&!note)return boardWarning('boardTitle','Write a title or a note before pinning it.')
    card.title=title||'Note'
  }else if(!title)card.title=card.file?.name||pocketTitle(card.islandFile)
  if(boardFormIndex<0)pushBoardCard(card)
  else{boardRecord();boardCards[boardFormIndex]=card;boardPicked=boardFormIndex}
  modal.close();appRefresh(`[data-board-pin="${boardPicked}"]`)
}
commands.boardPicker=kind=>{
  const file=kind==='file',label=file?'Search by name, location or file type':'Search all sheets, passages and notes'
  const results=(file?workIslandFiles:boardCards).map((item,i)=>{
    const view=!file||boardCards.some(card=>card.file===item),action=view?'Show':'Pin',title=file?item.name:item.title
    const detail=file?item.location||item.path||'Pockets':'Sheet 1   ·   '+(boardAddress(item)||({note:'Sticky note',item:'Island file'})[item.kind])
    const terms=[title,detail,item.note,item.quote,item.art,item.path].join(' ').toLowerCase()
    return `<div data-work-board-result="${esc(terms)}">`+
      workListRow(file?artTile(item.art):boardArtwork(item)||icon(boardArt(item.kind)),title,detail,
        appAction(action,file?'pinWorkFile:'+workFiles.indexOf(item):'findBoardCard:'+i,view?'right':'pin','',title,action+' '+title))+'</div>'
  }).join('')
  workDialog(file?'Pin an island file':'Find a card',appSearch(label,file?'boardFiles':'boardCards')+
    appScroll(results+`<p id="board-empty" ${results?'hidden':''}>No matches yet.</p>`,'board-results')+
    (file?to('bag','Open Pockets','bag'):''),appField(file?'boardFiles':'boardCards'))
}
commands.pinWorkFile=i=>{
  const file=workFiles[Number(i)],existing=boardCards.findIndex(card=>card.file===file)
  if(existing<0)pushBoardCard({kind:'item',title:file.name,file})
  modal.close();commands.selectResearchCard(existing<0?boardPicked:existing)
}
commands.findBoardCard=i=>{modal.close();commands.selectResearchCard(i)}

let editorText='# Harbor notes\n\nTake photos at sunset.\n',editorSaved=editorText
function workEditor(){
  return appWindow('app-full app-editor',appBar(appAction('Island','closeWorkApp','home'),'<strong>Read me.md — Mousepad</strong>',appSpacer,appLink('folder','Project files','drawer')),
    appBar(appAction('File','editorMenu:file'),appAction('Edit','editorMenu:edit'),appAction('View','editorMenu:view'),appSpacer,appAction('Save','saveWorkEditor','check'))+
    `<div class="work-editor-sheet"><textarea class="sink-text" aria-label="Document" data-app-input="editorText">${esc(editorText)}</textarea></div>`+
    appBar('<small>Markdown</small>',appSpacer,`<small id="work-editor-state">${editorText===editorSaved?'Saved':'Unsaved changes'}</small>`))
}
commands.saveWorkEditor=()=>{editorSaved=editorText;$('#work-editor-state').textContent='Saved';toast('Saved Read me.md.')}
commands.editorMenu=key=>{
  const actions={file:[['Open project drawer',()=>go('drawer')],['Save',commands.saveWorkEditor],['Save a copy',()=>downloadWorkText('Read me.md',editorText)]],
    edit:[['Select all',()=>content.querySelector(appField('editorText')).select()],['Undo draft',()=>{editorText=editorSaved;appRefresh(appField('editorText'))}]],
    view:[['Wrap lines',()=>content.querySelector(appField('editorText')).classList.toggle('work-no-wrap')]]}[key]
  openOptions(content.querySelector(`[data-act="editorMenu:${key}"]`),key,actions.map(action=>action[0]),-1,i=>actions[i][1]())
}

const workPier=()=>gameData.album.find(([name])=>name==='South pier.jpg')?.[1]||gameData.album[0][1]
const computerStorage='puffin-bay.preview-computer-windows'
const previewComputerProfiles=new Map()
try{
  for(const [desk,apps] of JSON.parse(localStorage.getItem(computerStorage)||'[]'))
    previewComputerProfiles.set(desk,{apps,parked:true})
}catch{}
let computerDestination=0
let previewSeatedDesk=-1
const previewComputerProfile=()=>previewComputerProfiles.get(values.selectedDesk)||{apps:[],parked:false}
function savePreviewComputerProfiles(){
  try{localStorage.setItem(computerStorage,JSON.stringify([...previewComputerProfiles].map(([desk,{apps}])=>[desk,apps])))}catch{}
}
function rememberComputerApp(id){
  const profile=previewComputerProfile()
  profile.apps=[id,...profile.apps.filter(app=>app!==id)]
  profile.parked=false
  previewComputerProfiles.set(values.selectedDesk,profile)
  savePreviewComputerProfiles()
}
commands.computerApp=(id,page)=>{
  rememberComputerApp(id)
  if(page)go(page)
  else openSampleWindow(id,gameData.launcher.apps.find(([kind])=>kind===id)?.[1]||id)
}
commands.computerSeat=()=>{
  if(view==='computer'&&previewSeatedDesk===values.selectedDesk){previewSeatedDesk=-1;go('hud');return}
  previewSeatedDesk=values.selectedDesk
  if(view==='computer')appRefresh('[data-act=computerSeat]')
  else go('computer')
}
commands.computerPark=()=>{
  previewComputerProfile().parked=true
  redraw()
  $('#computer-windows button')?.focus({preventScroll:true})
  toast('Windows saved for next time.')
}
commands.computerResume=()=>{
  const profile=previewComputerProfile()
  profile.parked=false
  values.desk=values.selectedDesk
  const names=new Map(launcherEntries().map(entry=>[entry.app,entry.label]))
  deskWindows[desktopIndex()]=profile.apps.reduceRight((previous,app)=>({app,title:names.get(app)||name(app),
    state:'open',workspace:workspaceNumber(),dockOrder:nextDockWindow++,previous}),undefined)
  go('desktop')
}
commands.computerTransfer=()=>{computerDestination=0;go('computer_transfer')}
const previewComputerDestinations=()=>desks.map((_,i)=>i).filter(i=>i!==values.selectedDesk)
commands.computerDestination=()=>{
  const choices=['Choose a destination…',...previewComputerDestinations().map(i=>desks[i])]
  openOptions(content.querySelector('[data-act=computerDestination]'),'Destination computer',choices,computerDestination,i=>{
    computerDestination=i
    redraw()
    content.querySelector('[data-act=computerDestination]')?.focus({preventScroll:true})
  })
}
commands.computerCopy=()=>{
  if(!computerDestination)return
  const to=previewComputerDestinations()[computerDestination-1]
  const source=previewComputerProfile(),destination=previewComputerProfiles.get(to)
  if(source.apps.length&&!source.parked||destination?.apps.length&&!destination.parked){
    toast('Close apps on both computers before copying.')
    return
  }
  previewComputerProfiles.set(to,{apps:[...source.apps],parked:true})
  savePreviewComputerProfiles()
  back()
  toast('Profile copied to '+desks[to]+'.')
}
function workComputer(){
  const {apps}=previewComputerProfile()
  return `<section class="work-book app-computer">${card('',sub('Apps','',
    to('app_library','All apps','grid',apps.length?'':'primary')+appLink('pin','Research board','board')))}
    ${deskApps(true)}
    ${appBar(to('drawer','Project files','folder'),to('customize','Keycaps','paint'),
      act(previewSeatedDesk===values.selectedDesk?'Stand up':'Sit at desk','computerSeat','laptop'))}</section>`
}
function computerResumeBar(){
  const {apps,parked}=previewComputerProfile()
  const count=apps.length
  if(!count)return ''
  return `<div id="computer-windows" class="bay-card"><strong>${count} ${parked?'saved':'open'} window${count===1?'':'s'}</strong>
    ${act('Resume windows','computerResume','split','primary')}</div>`
}
function computerFooter(){
  const {apps,parked}=previewComputerProfile()
  return appBar(act('Copy profile…','computerTransfer','copy'),apps.length&&!parked?act('Save and close apps','computerPark','check'):'')
}
function workComputerTransfer(){
  const choices=previewComputerDestinations(),destination=desks[choices[computerDestination-1]]
  return hint('Copy browser profiles, app settings, and saved windows to another computer.')+
    (choices.length?`<button class="field" data-act="computerDestination" aria-label="Destination computer" aria-haspopup="listbox">${esc(destination||'Choose a destination…')}${icon('down')}</button>`+
      hint(destination?`Replace the active profile on ${destination}. Close apps on both computers before copying.`:
        'This replaces the selected computer’s active profile. Close its apps before copying.')+
      actions(act('Cancel','back','back'),`<button class="chunk primary" data-act="computerCopy" ${destination?'':'disabled'}>${icon('copy')}Copy profile</button>`):
      hint('Place another computer on your island to copy this profile.'))
}
let workPhotoZoom=1
function workPhoto(){
  const title=photoNames[photo],src=gameData.album[photo]?.[1]
  return appWindow('app-full app-photo',appBar(appIcon('back','Back','back'),`<h2>${esc(title)}</h2>`,appSpacer,
    appIcon('minus','Zoom out','zoomWorkPhoto:-1'),appIcon('plus','Zoom in','zoomWorkPhoto:1'),appIcon('close','Return to island','closeWorkApp')),
    `<div class="work-photo-stage">${src?`<img src="${src}" alt="${esc(title)}" style="--photo-zoom:${workPhotoZoom}">`:preview(photo,title)}</div>`+
    appBar(appAction('Display in a frame','openSend:'+albumSource(photo),'eye'),appAction('Options','item:'+albumSource(photo),'more'),appAction('Export','exportWorkPhoto','upload')))
}
function saveWorkImage(url,name){const link=document.createElement('a');link.href=url;link.download=name;link.click()}
commands.zoomWorkPhoto=step=>{
  workPhotoZoom=Math.min(6,Math.max(1,workPhotoZoom*(Number(step)>0?1.25:.8)))
  content.querySelector('.work-photo-stage img')?.style.setProperty('--photo-zoom',workPhotoZoom)
}
commands.exportWorkPhoto=()=>{const src=gameData.album[photo]?.[1];if(src)saveWorkImage(src,photoNames[photo])}
const samplePlayers=[['Tape deck TV','Near the pier','tape'],['Stereo','By the window','disc'],['Stereo','Seaside Studio','disc'],['Tape deck TV','Garden nook','tape']]
function workMedia(){
  return appWindow('app-media',appHeading('Media','Choose a TV or stereo to load a tape or record.'),appScroll(samplePlayers.map(([name,where,art])=>
    `<div class="bay-card work-context">${artTile(art)}<div class="work-app-title"><strong>${name}</strong><small>${where}</small></div>
      ${art==='tape'?to('cinema','Browse','find','primary'):to('storage','Open stereo','note','primary')}${appLink('eject','Open storage','storage')}</div>`).join(''))+
    to('drawer','Bring files','download'))
}
const conferenceWindows=['Calculator · Screen 1','Google Chrome · Screen 2']
let conferenceWindow='', conferenceExampleEmpty=false
function workConferenceTv(){
  const status=conferenceWindow?'Sharing '+conferenceWindow:'Choose an open app window to show on this TV.'
  const picture=conferenceWindow?workPier():gameData.conferenceIdle
  return `<div class="gameplay-panel conference-tv-panel"><p aria-live="polite">${esc(status)}</p>
    <div class="conference-tv-picture"><img src="${picture}" alt=""></div>
    ${actions(to('conference_tv_sources','Share screen','desktop','primary'),conferenceWindow?act('Stop sharing','stopConferenceTv','stop'):'')}</div>`
}
function workConferenceTvSources(){
  const rows=conferenceExampleEmpty?hint('Open an app on this workspace to share it here.'):
    conferenceWindows.map((label,index)=>act(label,'projectConferenceTv:'+index,'desktop')).join('')
  return `<div class="gameplay-panel conference-tv-panel"><p>Choose a window. Anyone looking at this TV can see it.</p>
    <div class="gameplay-scroll conference-tv-sources">${rows}</div></div>`
}
commands.conferenceTvExample=example=>{conferenceExampleEmpty=example==='empty';conferenceWindow='';go('conference_tv')}
commands.projectConferenceTv=index=>{
  conferenceWindow=conferenceWindows[Number(index)]
  if(history.at(-1)?.view==='conference_tv')back()
  else go('conference_tv',true)
}
commands.stopConferenceTv=()=>{conferenceWindow='';redraw()}
let cinemaKeepControls=true,cinemaRepeat=false,cinemaRate=1,cinemaVolume=.65,cinemaCaptions=false,cinemaTimer
const movie=()=>content.querySelector('.work-movie')
function workCinema(){
  const opts=appBar(appIcon('back','Back to the island','closeWorkApp','Esc'),'<div class="work-app-title"><strong>Moon comets</strong><small id="cinema-phase">Paused · Tape deck TV</small></div>',appSpacer,
    appAction('Float','workMovie:float','pip','','Picture in picture    P'),
    appIcon('full',cinemaKeepControls?'Auto-hide controls':'Keep controls visible','workMovie:focus','F'),appLink('eject','Eject to pockets','media'))
  const transport=`<div class="work-film-transport">${appBar('<input type="range" min="0" max="20" value="0" step=".1" aria-label="Playback position" data-app-input="filmPosition"><small id="film-time">0:00 / 0:20</small>')}
    ${appBar(appIcon('previous','Previous','workMovie:start','B'),appIcon('previous10','Back ten seconds','workMovie:back','J'),
    appIcon('play','Play or pause','workMovie:play','Space'),appIcon('next10','Forward ten seconds','workMovie:forward','L'),appIcon('next','Next','workMovie:end','N'),
    appIcon('volume','Mute','workMovie:mute','M'),`<input type="range" min="0" max="1" step=".01" value="${cinemaVolume}" data-app-input="filmVolume" aria-label="Volume">`,
    appSpacer,appAction(cinemaRate+'×','workMovie:speed','','','Playback speed    [   ]'),appIcon('repeat','Repeat this recording','workMovie:repeat','R'),
    appIcon('captions','Audio, captions and chapters','workMovie:captions','C'),to('media','Up next','queue'))}</div>`
  return appWindow('app-full app-cinema',opts,`<video class="work-movie" src="${gameData.moon.comets}" playsinline preload="auto" aria-label="Moon comets"></video>
    <div id="work-film-caption" hidden>Comets over the Moon</div>`+transport)
}
function touchWorkMovie(){
  const video=movie()
  if(!video)return
  const screen=video.parentElement
  screen.classList.remove('work-movie-idle')
  clearTimeout(cinemaTimer)
  if(!cinemaKeepControls&&!video.paused)cinemaTimer=setTimeout(()=>screen.classList.add('work-movie-idle'),2600)
}
function syncWorkMovie(){
  const video=movie()
  if(!video)return
  const position=content.querySelector(appField('filmPosition'))
  if(position){
    if(Number.isFinite(video.duration))position.max=video.duration
    if(document.activeElement!==position)position.value=video.currentTime
  }
  $('#film-time').textContent=`0:${String(Math.floor(video.currentTime)).padStart(2,'0')} / 0:${String(Math.floor(video.duration||20)).padStart(2,'0')}`
  $('#cinema-phase').textContent=`${video.paused?'Paused':'Playing'} · Tape deck TV`
  $('#work-film-caption').hidden=!cinemaCaptions
  const play=content.querySelector('[data-act="workMovie:play"]')
  play.innerHTML=icon(video.paused?'play':'pause')
}
commands.workMovie=key=>{
  const video=movie();if(!video)return
  const time=video.duration||20
  switch(key){
    case 'start':video.currentTime=0;break
    case 'end':video.currentTime=Math.max(0,time-.1);break
    case 'back':video.currentTime=Math.max(0,video.currentTime-10);break
    case 'forward':video.currentTime=Math.min(time,video.currentTime+10);break
    case 'play':if(video.paused)video.play().catch(()=>toast('This browser could not play the sample.'));else video.pause();break
    case 'mute':video.muted=!video.muted;break
    case 'speed':
      openOptions(content.querySelector('[data-act="workMovie:speed"]'),'Playback speed',['0.5×','1×','1.5×','2×'],[.5,1,1.5,2].indexOf(cinemaRate),i=>{
        cinemaRate=[.5,1,1.5,2][i];video.playbackRate=cinemaRate;content.querySelector('[data-act="workMovie:speed"]').textContent=cinemaRate+'×'
      });return
    case 'repeat':cinemaRepeat=!cinemaRepeat;video.loop=cinemaRepeat;break
    case 'captions':cinemaCaptions=!cinemaCaptions;break
    case 'focus':cinemaKeepControls=!cinemaKeepControls;break
    case 'float':if(document.pictureInPictureElement)document.exitPictureInPicture().catch(()=>{});else video.requestPictureInPicture?.().catch(()=>{});break
  }
  touchWorkMovie();syncWorkMovie()
}

document.addEventListener('input',event=>{
  const field=event.target,value=field.value
  if(field.matches('[aria-describedby=board-problem]')){
    field.removeAttribute('aria-invalid')
    field.removeAttribute('aria-describedby')
    $('#board-problem').hidden=true
  }
  switch(field.dataset.appInput){
    case 'drawerSearch':drawerQuery=value;redrawDrawer();break
    case 'drawerFolder':drawerFolder=value;break
    case 'organizeSearch':organizeQuery=value;$('#organize-files').innerHTML=organizeTiles();break
    case 'organizeDestinations':organizeTargetQuery=value;$('#organize-destinations').innerHTML=organizeTargets();break
    case 'boardFiles':case 'boardCards':
      for(const row of modal.querySelectorAll('[data-work-board-result]'))row.hidden=!row.dataset.workBoardResult.includes(value.trim().toLowerCase())
      $('#board-empty').hidden=!!modal.querySelector('[data-work-board-result]:not([hidden])')
      $('#board-results').scrollTop=0
      break
    case 'editorText':editorText=value;$('#work-editor-state').textContent=editorText===editorSaved?'Saved':'Unsaved changes';break
    case 'workPhotoName':values.workPhotoName=value;break
    case 'filmPosition':movie().currentTime=Number(value);break
    case 'filmVolume':cinemaVolume=Number(value);movie().volume=cinemaVolume;break
  }
})
content.addEventListener('click',event=>{
  const cell=event.target.closest('[data-work-cell]')
  if(cell)selectWorkTable(...cell.dataset.workCell.split(':').map(Number))
  const file=event.target.closest('[data-act^="organizePick:"]')
  if(file&&event.shiftKey){event.stopPropagation();pickOrganizeFile(Number(file.dataset.act.split(':')[1]),true)}
  if(event.target.matches('.work-movie'))commands.workMovie('play')
})
content.addEventListener('dblclick',event=>{
  if(event.target.closest('[data-work-cell]'))editWorkTable()
  const cork=event.target.closest('.work-cork')
  if(cork){const pin=event.target.closest('[data-board-pin]');if(pin)commands.boardOpen(pin.dataset.boardPin);else commands.editResearchCard('note',-1)}
  if(event.target.matches('.work-movie'))commands.workMovie('focus')
})
let boardDrag=null
content.addEventListener('dragstart',event=>{
  const pin=event.target.closest('[data-board-pin]')
  if(pin){boardDrag={index:Number(pin.dataset.boardPin),x:event.clientX,y:event.clientY};event.dataTransfer.setData('text/plain','Board card')}
})
content.addEventListener('dragover',event=>{if(boardDrag&&event.target.closest('.work-cork'))event.preventDefault()})
content.addEventListener('dragend',()=>{boardDrag=null})
content.addEventListener('drop',event=>{
  if(!boardDrag)return
  const {index,x,y}=boardDrag,target=event.target.closest('.work-cork')
  if(target){
    event.preventDefault();boardRecord()
    const cork=target.getBoundingClientRect(),card=content.querySelector(`[data-board-pin="${index}"]`).getBoundingClientRect()
    boardCards[index].x=(boardCards[index].x||0)+Math.max(cork.left-card.left,Math.min(cork.right-card.right,event.clientX-x))
    boardCards[index].y=(boardCards[index].y||0)+Math.max(cork.top-card.top,Math.min(cork.bottom-card.bottom,event.clientY-y))
    commands.selectResearchCard(index)
  }
  boardDrag=null
})
content.addEventListener('pointermove',()=>{
  if(view==='cinema')touchWorkMovie()
})
content.addEventListener('wheel',event=>{
  if(!event.target.closest('.work-photo-stage'))return
  if(view==='photo')commands.zoomWorkPhoto(event.deltaY<0?1:-1)
  event.preventDefault()
},{passive:false})

let enteredWorkRoute=''
new MutationObserver(()=>{
  if(view===enteredWorkRoute)return
  if(enteredWorkRoute==='drawer'){
    drawerMode=0;drawerFilter='All';drawerQuery='';drawerLargest=false;drawerPreview=false;drawerFolder='';drawerDrive=0
    for(const selection of drawerChecks)selection.clear()
  }
  enteredWorkRoute=view
  if(view==='cinema'){
    const video=movie()
    if(!video)return
    video.volume=cinemaVolume;video.playbackRate=cinemaRate;video.loop=cinemaRepeat
    for(const signal of ['loadedmetadata','timeupdate','play','pause'])video.addEventListener(signal,()=>{syncWorkMovie();if(signal!=='timeupdate')touchWorkMovie()})
  }
}).observe(content,{childList:true})

document.addEventListener('keydown',event=>{
  const field=event.target,key=event.key.toLowerCase(),ctrl=event.ctrlKey||event.metaKey
  const typing=field.matches?.('input,textarea,[contenteditable=true]')
  const inputName=field.dataset?.appInput
  let action
  if(flyout)return
  if(modal.open){
    if(modal.classList.contains('work-app-dialog')){
      if(key==='escape')action=commands.dismissWorkDialog
      else if(ctrl&&!event.altKey&&['f','k','l','o'].includes(key))action=()=>{}
      else if(key==='tab'&&!ctrl&&!event.altKey)action=()=>{
        const choices=[...modal.querySelectorAll('button:enabled,input:enabled,textarea:enabled')].filter(el=>el.offsetWidth)
        choices[(choices.indexOf(field)+(event.shiftKey?-1:1)+choices.length)%choices.length]?.focus()
      }
    }
    if(key==='enter'&&inputName?.startsWith('board'))action=()=>modal.querySelector('[data-work-board-result]:not([hidden]) button')?.click()
    if(view==='board'&&ctrl&&(key==='s'||key==='enter')&&modal.querySelector('[data-act=saveBoardCard]'))action=commands.saveBoardCard
  }else if(view==='drawer'){
    if(ctrl&&key==='f')action=()=>appFocus(appField('drawerSearch'))
    else if(ctrl&&key==='enter')action=()=>commands.drawerTransfer('copy')
    else if(ctrl&&key==='a'&&!typing)action=()=>commands.drawerSelect(true)
    else if(key==='f5')action=commands.drawerRefresh
    else if(key==='escape'&&typing)action=()=>field.blur()
    else if(key==='arrowdown'&&inputName==='drawerSearch')action=()=>appFocus('#drawer-files button')
    else if(key==='enter'&&inputName==='drawerSearch')action=()=>$('#drawer-files button')?.click()
    else if(key.startsWith('arrow')&&field.matches?.('#drawer-files button'))action=()=>{
      const tiles=[...content.querySelectorAll('#drawer-files button')],columns=tiles.filter(tile=>tile.offsetTop===tiles[0].offsetTop).length
      const jump=({arrowup:-columns,arrowdown:columns,arrowleft:-1,arrowright:1})[key]
      tiles[Math.max(0,Math.min(tiles.length-1,tiles.indexOf(field)+jump))]?.focus()
    }
  }else if(view==='organize'&&ctrl&&key==='a'&&!typing)action=commands.organizeAll
  else if(view==='board'&&!typing){
    if(ctrl&&key==='f')action=()=>commands.boardPicker('card')
    else if(ctrl&&(key==='z'||key==='y'))action=()=>commands.boardHistory(key==='y'||event.shiftKey?'redo':'undo')
    else if(!ctrl&&key==='n')action=()=>commands.editResearchCard('note',-1)
    else if(key==='escape'&&boardPicked>=0)action=()=>commands.selectResearchCard(-1)
    else if(boardPicked>=0&&key==='delete')action=commands.boardUnpin
    else if(boardPicked>=0&&key==='enter'&&field.closest?.('.work-cork'))action=()=>commands.boardOpen(boardPicked)
    else if(boardPicked>=0&&key.startsWith('arrow')&&field.closest?.('.work-cork'))action=()=>{
      const card=boardCards[boardPicked],distance=event.shiftKey?2:12
      boardRecord();card.x=(card.x||0)+(key==='arrowright'?distance:key==='arrowleft'?-distance:0)
      card.y=(card.y||0)+(key==='arrowdown'?distance:key==='arrowup'?-distance:0);commands.selectResearchCard(boardPicked)
    }
  }else if(view==='editor'&&ctrl&&key==='s')action=commands.saveWorkEditor
  else if(view==='cinema'&&!typing&&!(key===' '&&field.matches?.('button'))){
    const control=({' ':'play',k:'play',j:'back',l:'forward',arrowleft:'back',arrowright:'forward',m:'mute',f:'focus',c:'captions',r:'repeat',p:'float',home:'start',end:'end',b:'start',n:'end'})[key]
    if(control)action=()=>commands.workMovie(control)
  }
  if(action){event.preventDefault();event.stopImmediatePropagation();action()}
},true)
