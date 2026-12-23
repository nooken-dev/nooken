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
  <div class="work-app-title"><h2>${esc(title)}</h2>${subtitle?`<small>${esc(subtitle)}</small>`:''}</div>${tail}
  ${appIcon('close','Close','closeWorkApp','Esc')}</header>`
const appWindow=(kind,head,body)=>`<section class="work-app ${kind}" aria-label="${esc(name(view))}">${head}${body}</section>`
const appSearch=(label,key,value='')=>`<label class="bay-search work-app-search">${icon('find')}<input class="sink-text" type="search" aria-label="${esc(label)}" placeholder="${esc(label)}" data-app-input="${key}" autocomplete="off" value="${esc(value)}"></label>`
const appText=(label,key,value='',placeholder='')=>`<input class="sink-text" type="text" aria-label="${esc(label)}" placeholder="${esc(placeholder)}" data-app-input="${key}" autocomplete="off" value="${esc(value)}">`
const appFocus=selector=>content.querySelector(selector)?.focus({preventScroll:true})
const appRefresh=selector=>{redraw();if(selector)appFocus(selector)}
const appField=(key)=>`[data-app-input="${key}"]`
commands.closeWorkApp=()=>go('hud')

const samplePrompt='What should I do before the boat leaves?'
const sampleReply='Pick up your print, then stop by the mailbox. The boat leaves Harbor Landing at sunset.'
const workChats=[
  {name:'A map for the morning ferry',date:'Today',provider:0,draft:'',messages:[[samplePrompt,sampleReply]]},
  {name:'Organize the studio',date:'Yesterday',provider:0,draft:'Label the studio shelves.',messages:[]},
  {name:'New garden layout',date:'Mon',provider:0,draft:'',messages:[]},
  {name:gameData.assistantSample.chat,date:'Today',provider:1,draft:'',messages:[
    ['Summarize the north pier survey and list the next checks.','Check the railing bolts when the tide is out.']]}
]
let workChat=0,workProvider=0,renameWorkChat=0,workChatEditable=false,chatFileSelection=-1,chatFilePreview=-1,chatExcerpt=''
const workChatSearch=()=>workProvider?'Search chats and folders':'Search titles, drafts and messages'
const workChatContext=()=>`<div class="bay-card work-context">${badge(workProvider?'claude':'agent')}<div class="work-app-title"><strong>${appCorner}</strong>
  <small>${esc(workChats[workChat].name)}</small><small>${workChatEditable?'Can edit project':'Read only'}</small></div>
  ${appAction(workProvider?'Claude Code':'Codex','workProviders','down')}${to('pip_activity','Activity','list')}${appLink('work','Switch work corners','projects')}
  ${appIcon('plus','New conversation in this corner','newWorkChat')}</div>`
function workConversation(){
  const chat=workChats[workChat]
  const head=appHeading(workProvider?'Claude Code':'Pip chat',workProvider?'Project chat':'Powered by Codex','',
    to('codex_tasks','Tasks','work')+to('chats','Chats','history')+to('editor','Mousepad','terminal')+to('t3','T3 Code','t3'))
  const messages=chat.messages.map(([prompt,reply],i)=>card('',sub('You','',appIcon('more','Message details',`workMessage:${i}:0`)),hint(prompt))+
    card('',sub(workProvider?'Claude':'Codex','Done',appIcon('more','Message details',`workMessage:${i}:1`)),hint(reply))).join('')
  return appWindow('app-conversation',head,workChatContext()+appScroll(messages||card('What are we working on?',
    hint('Ask about this project or describe a change.'),appAction('Summarize this project','workChatExample','spark')),'work-messages')+
    (chatFileSelection<0?'':card('',sub(workFiles[chatFileSelection].name,'Attached',appIcon('eye','Review attachment','reviewWorkAttachment')+appIcon('close','Remove attachment','detachWorkFile'))))+
    `<textarea class="sink-text work-app-compose" aria-label="Message" placeholder="Ask about this project or describe a change…" data-app-input="chatDraft">${esc(chat.draft)}</textarea>`+
    appBar(appLink('plus','Attach an island file','codex_files'),workProvider?to('claude_profile','Profile','settings'):to('models',assistantModelLabel(),'settings'),
      appAction(workChatEditable?'Can edit project':'Read only','editWorkChat',workChatEditable?'edit':'lock'),
      '<small>Ctrl + Enter to send</small>',appSpacer,appDisabled(appAction('Send','sendWorkChat','send','primary'),!chat.draft.trim())))
}
function workChatRows(query=''){
  const needle=query.trim().toLowerCase()
  const results=workChats.map((chat,index)=>({...chat,index})).filter(chat=>chat.provider===workProvider&&
    [chat.name,chat.draft,...chat.messages.flat()].some(text=>text.toLowerCase().includes(needle)))
  return results.map(({name,date,index,messages,draft})=>`<div class="work-chat-row" ${index===workChat?'data-current':''}>
    ${button(name,`data-act="openWorkChat:${index}" data-tooltip="${esc(name)}"`,'agent')}
    <small>${messages.length?`${messages.length} ${messages.length===1?'turn':'turns'}${draft?' · Draft':''}`:'Draft'} · ${date}${index===workChat?' · Selected':''}</small>
    ${appIcon('edit','Rename conversation',`renameWorkChat:${index}`)}</div>`).join('')||hint(needle?'No matches in this corner.':'Conversations in this work corner will appear here.')
}
function workChatList(){
  return `<section class="work-book app-chats">${appBar(appSearch(workChatSearch(),'workChats'),to('codex_tasks','Tasks','work'),appAction('New chat','newWorkChat','plus','primary'))}
    ${appScroll(workChatRows(),'work-chats-list')}</section>`
}
function workRename(){
  return appWindow('app-rename',appHeading('Conversation name',appCorner),input('Name','chatName',workChats[renameWorkChat].name,'',false,84)+
    appBar(appSpacer,appAction('Cancel','back','','cancel'),appAction('Save','renameChat','check','primary')))
}
function workTasks(){
  const working=workChats.filter(chat=>chat.messages.length)
  return `<section class="work-book app-task-log"><div class="bay-card work-context">${artTile('otter')}<div class="work-app-title"><strong>All caught up</strong>
    <small>Stop ends a task. It keeps changes already made.</small></div>${to('projects','Corners','work')}</div>
    ${appScroll(working.map(chat=>`<div class="bay-card work-context">${artTile('computer')}<div class="work-app-title"><strong>${appCorner} <small>Done</small></strong>
      <div class="work-trim" data-tooltip="${esc(chat.messages.at(-1)[0])}">${esc(chat.messages.at(-1)[0])}</div><small>Codex · Read only · ${chat.date}</small></div>
      ${appAction('View',`openWorkChat:${workChats.indexOf(chat)}`,'right')}</div>`).join('')||card('Your next task will appear here',hint('Open Pip chat to start a task. You can follow its progress here.')))}
    ${appBar(`<small>Active corner · ${appCorner}</small>`,appSpacer,to('chats','Chats','history'),to('codex','Open Pip chat','agent','primary'))}</section>`
}
const workAttachmentText=file=>file.art==='sheet'?initialWorkTable.map(row=>row.join(',')).join('\n'):
  file.name==='Read me.md'?editorText:'The next ferry leaves Harbor Landing at 18:20.'
function workChatAttachments(){
  const files=workFiles.filter(file=>['paper','sheet','code','photo'].includes(file.art))
  const chosen=workFiles[chatFilePreview]||files[0],image=chosen.art==='photo'
  return appWindow('app-attachments',appHeading(workProvider?'Attach to Claude':'Attach to Pip chat',
    'Choose text or an image preview. Only the attachments you add will be included when you send your message.'),
    `<div class="work-app-split work-attachment-split"><div class="work-app-column">${appSearch('Find island files…','workAttach',values.workAttach||'')}
      ${appScroll(files.map(file=>`<button class="entry" aria-pressed="${file===chosen}" data-act="pickWorkAttachment:${workFiles.indexOf(file)}"
      data-attach-file="${esc(file.name.toLowerCase())}" data-tooltip="${esc(file.name)}">${artTile(file.art)}<span>${esc(file.name)}</span></button>`).join(''))}</div>
    <aside class="bay-card work-app-aside"><h2>${esc(chosen.name)}</h2>${image?
      `<img class="work-attachment-photo" src="${workPier()}" alt="${esc(chosen.name)}">`+hint('Send this preview. The original stays on your island.'):
      hint('Select a passage or include the whole document.')+`<textarea readonly class="sink-text work-reading-notes" aria-label="File excerpt" data-attachment-excerpt>${esc(workAttachmentText(chosen))}</textarea>`}
    ${appBar(appAction('Cancel','back','','cancel'),appSpacer,appAction(image?'Add picture':'Add document','acceptWorkAttachment','plus','primary'))}</aside></div>`)
}
function workAttachmentPreview(){
  const file=workFiles[Math.max(0,chatFileSelection)],image=file.art==='photo'
  return appWindow('app-attachment-preview',appHeading('Review attachment',appCorner),
    sub(file.name,file.path)+ (image?`<img class="work-attachment-photo" src="${workPier()}" alt="${esc(file.name)}">`:
      hint('Your draft includes the name above and the text below. Edit this excerpt without changing the original.')+
      `<textarea class="sink-text work-reading-notes" aria-label="File excerpt" data-attachment-excerpt>${esc(chatExcerpt||workAttachmentText(file))}</textarea>`)+
    appBar(appAction('Remove from draft','removeReviewedAttachment','close'),appSpacer,appAction('Cancel','back','','cancel'),appAction(image?'Back to draft':'Use excerpt',image?'back':'confirmWorkExcerpt','check','primary')))
}
function selectWorkChat(index){
  workChat=Number(index);workProvider=workChats[workChat].provider;workChatEditable=false;chatFileSelection=-1
}
commands.openWorkChat=index=>{
  selectWorkChat(index)
  go('codex');appFocus(appField('chatDraft'))
}
commands.newWorkChat=()=>{
  workChats.unshift({name:'New conversation',date:'Today',provider:workProvider,draft:'',messages:[]})
  commands.openWorkChat(0)
}
commands.renameWorkChat=index=>{
  renameWorkChat=Number(index);values.chatName=workChats[renameWorkChat].name;go('rename_chat')
  const field=content.querySelector('[data-store=chatName]');field.focus();field.select()
}
commands.renameChat=()=>{
  const name=values.chatName?.trim()
  if(!name)return
  workChats[renameWorkChat].name=name
  delete values.chatName
  back()
}
commands.workProviders=()=>{
  const field=content.querySelector('[data-act=workProviders]')
  openOptions(field,'Provider',['Codex','Claude Code'],workProvider,i=>{
    commands.openWorkChat(workChats.findIndex(chat=>chat.provider===i))
  },[icon('agent'),icon('spark')])
}
commands.editWorkChat=()=>{workChatEditable=!workChatEditable;appRefresh(appField('chatDraft'))}
commands.workChatExample=()=>{workChats[workChat].draft='Summarize this project and tell me where to start.';appRefresh(appField('chatDraft'))}
commands.sendWorkChat=()=>{
  const chat=workChats[workChat]
  const draft=chat.draft.trim()
  if(!draft)return
  if(!chat.messages.length&&chat.name==='New conversation')chat.name=draft.split('\n')[0].slice(0,84)
  chat.messages.push([draft,'The next ferry leaves Harbor Landing at 18:20.'])
  chat.draft='';chatFileSelection=-1
  appRefresh(appField('chatDraft'))
  const log=$('#work-messages');log.scrollTop=log.scrollHeight
}
commands.pickWorkAttachment=i=>{
  chatFilePreview=Number(i);appRefresh(`[data-act="pickWorkAttachment:${i}"]`)
  filterWorkAttachments(values.workAttach||'')
}
commands.attachIslandFile=id=>{
  const name=pocketTitle(id),kind=inventoryKind(id)
  let index=workFiles.findIndex(file=>file.name===name)
  if(index<0){
    index=workFiles.length
    workFiles.push({name,art:['sheet','code','photo'].includes(kind)?kind:'paper',path:pocketLocation(id)})
  }
  chatFilePreview=index
  delete values.workAttach
  go('codex_files')
}
commands.acceptWorkAttachment=()=>{
  const excerpt=content.querySelector('[data-attachment-excerpt]')
  chatFileSelection=chatFilePreview<0?0:chatFilePreview;chatFilePreview=-1
  chatExcerpt=excerpt?(excerpt.value.slice(excerpt.selectionStart,excerpt.selectionEnd)||excerpt.value):''
  delete values.workAttach
  go('codex')
}
commands.detachWorkFile=()=>{chatFileSelection=-1;redraw()}
commands.reviewWorkAttachment=()=>{go('chat_preview');appFocus('[data-attachment-excerpt]')}
commands.removeReviewedAttachment=()=>{chatFileSelection=-1;back()}
commands.confirmWorkExcerpt=()=>{chatExcerpt=content.querySelector('[data-attachment-excerpt]').value;back()}
let workMessage=''
commands.workMessage=(i,side)=>{workMessage=workChats[workChat].messages[+i][+side];go('message_content')}
function workMessageDetails(){
  return appWindow('app-message',appHeading('Message details'),appScroll(hint(workMessage||sampleReply))+
    appBar(appSpacer,appAction('Copy','copyWorkMessage','copy'),to('note','Save as note','edit')))
}
commands.copyWorkMessage=()=>downloadWorkText('message.txt',workMessage||sampleReply)

function downloadWorkText(name,text){
  const url=URL.createObjectURL(new Blob([text],{type:'text/plain'}))
  const link=document.createElement('a');link.href=url;link.download=name;link.click()
  setTimeout(()=>URL.revokeObjectURL(url),1000)
}

const workFiles=[
  {name:'Deliveries.csv',path:'',art:'sheet',size:'93 B',route:'table',category:'Documents'},
  {name:'Ferry stops.txt',path:'Reports',art:'paper',size:'24 B',route:'editor',category:'Documents'},
  {name:'Read me.md',path:'',art:'paper',size:'38 B',route:'editor',category:'Documents'},
  {name:'Tide report.pdf',path:'Reports',art:'pdf',size:'6.4 KB',route:'reader',category:'Documents'},
  {name:'South pier.jpg',path:'Photos',art:'photo',size:'1.8 MB',route:'photo',category:'Photos'},
  {name:'The last ferry.mp4',path:'Footage',art:'tape',size:'12.7 MB',route:'cinema',category:'Video & audio'},
  {name:'Buoy stand.stl',path:'Print studio',art:'model',size:'2.4 MB',route:'model',category:'3D'},
  {name:'harbor.ts',path:'src',art:'code',size:'1.2 KB',route:'editor',category:'Code'},
  {name:'Postcards.zip',path:'Archives',art:'archive',size:'8.3 MB',route:'archive',category:'Other'}
]
const fileSearch=(file,term)=>`${file.name} ${file.path} ${file.art}`.toLowerCase().includes(term.trim().toLowerCase())
const fileCard=(file,command,selected,photoPreview=false)=>`<button class="choice work-file-card" data-act="${command}:${workFiles.indexOf(file)}"
  aria-pressed="${selected}" data-tooltip="${esc(file.path?file.path+'/'+file.name:file.name)}">${photoPreview&&file.art==='photo'?'<span class="work-file-photo"></span>':artTile(file.art)}
  <strong class="work-trim">${esc(file.name)}</strong><small class="work-trim">${esc(file.path||file.location||'Project root')}</small><small>${file.size}</small></button>`
const workIslandFiles=[3,4,5,0].map(i=>workFiles[i])
const drawerFilters=['All','Photos','Video & audio','Documents','Code','3D','Other']
const drawerChecks=[new Set(),new Set()]
let drawerMode=0,drawerFilter='All',drawerQuery='',drawerPreview=false,drawerLargest=false,drawerDrive=0,drawerFolder=''
const drawerFiles=()=>{
  const files=drawerMode?workIslandFiles:workFiles
  const filtered=files.filter(file=>(drawerFilter==='All'||drawerFilter===file.category)&&fileSearch(file,drawerQuery))
  return filtered.sort((a,b)=>drawerLargest?parseFloat(b.size)*({'B':1,'KB':1024,'MB':1048576})[b.size.split(' ')[1]]-parseFloat(a.size)*({'B':1,'KB':1024,'MB':1048576})[a.size.split(' ')[1]]:a.name.localeCompare(b.name))
}
const drawerTiles=()=>drawerFiles().map(file=>fileCard(file,'drawerPick',drawerChecks[drawerMode].has(file),drawerPreview)).join('')||
  `<div class="work-empty">${badge('drawer')}<h2>Nothing matches</h2>${hint('Try a shorter name or a different filter.')}
    ${appAction('Clear filters','drawerReset','reload')}</div>`
function drawerDetail(){
  const selection=[...drawerChecks[drawerMode]],name=drawerDrive?'Portable drive':'Pockets'
  return `<strong>${drawerMode?'Export to':'Copy to'}</strong>${card('',sub(drawerMode?appCorner:name,drawerMode?'Project folder':'6 free slots',drawerMode?'':appIcon('down','Change destination','drawerTarget')))}
    ${drawerMode?appText('Project subfolder','drawerFolder',drawerFolder,'Project root')+hint('Optional subfolder. New folders are created when you export.'):
      hint('Keep the originals in your project. Each copy becomes a separate island item.')}
    ${appBar(`<strong>${selection.length} selected</strong>`,appSpacer,selection.length?appAction('Clear','drawerClear'): '')}
    ${appScroll(selection.length?selection.map(file=>sub(file.name,file.path,appIcon('close','Remove '+file.name,`drawerPick:${workFiles.indexOf(file)}`))).join(''):
      `<div class="work-empty">${badge('drawer')}<strong>Select a file to start</strong><small>You can pick several at once.</small></div>`)}
    ${hint(drawerMode?'Only saved versions are copied. Existing files keep their names.':selection.length?'A source pin opens the live project file. A copy is independent.':'Private names, hidden files and build output stay out of the drawer.')}
    ${!drawerMode&&selection.length===1&&selection[0].route==='editor'?to('editor','Open in Mousepad','editor'):''}
    ${!drawerMode&&selection.length?appAction(selection.length===1?'Make source pin':`Make ${selection.length} source pins`,'drawerTransfer:pin','pin'):''}
    ${appDisabled(appAction(drawerMode?'Review export':'Copy to '+name,'drawerTransfer:copy',drawerMode?'upload':'download','primary'),!selection.length)}`
}
function workDrawer(){
  const choice=(label,key,on,symbol='')=>button(label,`data-act="${key}" aria-pressed="${on}"`,symbol,on?'primary':'')
  const toolbar=`<div class="work-app-bar drawer-toolbar">${choice('Project files','drawerMode:0',!drawerMode,'folder')}
    ${choice('Island files','drawerMode:1',Boolean(drawerMode),'home')}
    <input class="sink-text" type="search" aria-label="Search files" placeholder="Find a file or ${drawerMode?'place':'path'}"
      aria-keyshortcuts="Control+F" data-app-input="drawerSearch" autocomplete="off" maxlength="200" value="${esc(drawerQuery)}">
    ${appIcon('reload','Refresh files','drawerRefresh','F5')}</div>`+
    appBar(...drawerFilters.map((label,i)=>choice(label,`drawerFilter:${i}`,drawerFilter===label)),
      !drawerMode?appAction('Preview photos','drawerPhoto','eye',drawerPreview?'primary':'','Read only this tray’s photos for small previews'):'')
  return appWindow('app-drawer',appHeading('Project drawer',`${appCorner}   ·   ${appPath}`,'drawer',to('projects','Work corners','work')),
    `<div class="work-app-split"><div class="work-app-column">${toolbar}<div class="work-file-deck" id="drawer-files">${drawerTiles()}</div>
      ${appBar('<small id="drawer-count">'+drawerFiles().length+' files</small>',appSpacer,appAction(drawerLargest?'Largest first':'Name','drawerSort','down','','Switch between name and largest file first'),
      appAction('Select page','drawerSelect','check'),appIcon('left','Previous page','drawerPrevious','',true),'<small>1 / 1</small>',appIcon('right','Next page','drawerNext','',true))}</div>
    <aside class="bay-card work-app-aside" id="drawer-detail">${drawerDetail()}</aside></div>`)
}
function redrawDrawer(){
  $('#drawer-files').innerHTML=drawerTiles()
  $('#drawer-count').textContent=drawerFiles().length+' files'
}
commands.drawerMode=mode=>{drawerMode=Number(mode);drawerQuery='';drawerFilter='All';appRefresh(`[data-act="drawerMode:${mode}"]`)}
commands.drawerFilter=i=>{drawerFilter=drawerFilters[Number(i)];appRefresh(`[data-act="drawerFilter:${i}"]`)}
commands.drawerReset=()=>{drawerQuery='';drawerFilter='All';appRefresh(appField('drawerSearch'))}
commands.drawerPhoto=()=>{drawerPreview=!drawerPreview;redraw()}
commands.drawerRefresh=()=>{redrawDrawer();toast('Files refreshed.')}
commands.drawerSort=()=>{drawerLargest=!drawerLargest;redraw()}
commands.drawerPick=i=>{
  const file=workFiles[Number(i)],selection=drawerChecks[drawerMode]
  if(selection.has(file))selection.delete(file);else selection.add(file)
  appRefresh(`[data-act="drawerPick:${i}"]`)
}
commands.drawerClear=()=>{drawerChecks[drawerMode].clear();redraw()}
commands.drawerSelect=()=>{for(const file of drawerFiles())drawerChecks[drawerMode].add(file);redraw()}
commands.drawerTarget=()=>openOptions(content.querySelector('[data-act=drawerTarget]'),'Copy to',['Pockets','Portable drive'],drawerDrive,i=>{drawerDrive=i;redraw()})
commands.drawerTransfer=type=>{
  const selected=[...drawerChecks[drawerMode]]
  if(!selected.length)return
  openDialog(type==='pin'?'Review source pins':drawerMode?'Review export':'Copy to '+(drawerDrive?'USB':'Pockets'),
    card('',...selected.map(file=>sub(file.name,file.path)))+appBar(appSpacer,appAction('Cancel','dismissWorkDialog','','cancel'),
      appAction(type==='pin'?'Make source pins':drawerMode?'Export files':'Copy files',`confirmDrawerTransfer:${type}`,'check','primary')),
    '[data-act=dismissWorkDialog]','work-app-dialog')
}
commands.dismissWorkDialog=()=>modal.close()
commands.confirmDrawerTransfer=type=>{
  const selected=[...drawerChecks[drawerMode]]
  if(type==='pin')for(const file of selected){if(!boardCards.some(card=>card.file===file))pushBoardCard({kind:'item',title:file.name,file})}
  else if(!drawerMode)for(const file of selected){if(!workIslandFiles.includes(file))workIslandFiles.push(file)}
  else for(const file of selected){if(file.route==='editor')downloadWorkText(file.name,file.name==='Read me.md'?editorText:'Harbor, Cove, Lighthouse')}
  const message=type==='pin'?'Source pins added':drawerMode?'Files exported':'Files copied'
  drawerChecks[drawerMode].clear();modal.close();redraw();toast(message)
}

const organizeSelected=new Set()
let organizeEverywhere=false,organizeQuery='',organizeDestination='',organizeTargetQuery='',organizeAnchor=null,organizeUndo=[]
const organizeDestinations=['Seaside Studio','Portable drive','Garden case','Locker']
const organizeFiles=()=>workIslandFiles.filter(file=>(organizeEverywhere||!file.location||file.location==='Pockets')&&fileSearch(file,organizeQuery))
const organizeTiles=()=>organizeFiles().map(file=>fileCard(file,'organizePick',organizeSelected.has(file))).join('')||hint('No matching files.')
const organizeTargets=()=>organizeDestinations.filter(name=>name.toLowerCase().includes(organizeTargetQuery.toLowerCase())).map(name=>{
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
let boardPicked=-1,boardFormIndex=-1,boardFormKind='note',boardLink=-1
const boardRecord=()=>{workBoardUndo.push(boardCards.map(card=>({...card})));workBoardRedo.length=0}
function pushBoardCard(card){boardRecord();boardCards.push(card);boardPicked=boardCards.length-1}
const boardArt=(kind)=>({note:'edit',item:'file',web:'browser'})[kind]
function workBoard(){
  const chosen=boardCards[boardPicked]
  const head=appHeading('Research board',`${appCorner}   ·   ${boardCards.length} pinned`,'board',
    appAction('New note','editResearchCard:note:-1','edit','primary')+appAction('Pin file','boardPicker:file','file')+
    appAction('Web link','editResearchCard:web:-1','browser')+appIcon('find','Find a card','boardPicker:card','Ctrl + F')+
    appDisabled(appAction('Export Markdown','boardExport','download'),!boardCards.length))
  return appWindow('app-board',head,`<div class="work-app-split"><div class="work-cork" style="--work-cork:url(${gameData.workCork})" tabindex="0" aria-label="Corkboard">
    ${boardCards.length?boardCards.map((card,i)=>`<button class="work-pin choice" draggable="true" aria-pressed="${i===boardPicked}" data-act="selectResearchCard:${i}" data-board-pin="${i}"
      style="--pin-x:${card.x||0}px;--pin-y:${card.y||0}px" data-tooltip="${esc(card.title)}">${card.file?artTile(card.file.art):icon(boardArt(card.kind))}<strong>${esc(card.title)}</strong>${hint(card.note)}</button>`).join(''):
      `<div class="work-empty board-welcome">${artTile('photo')}${artTile('paper')}${artTile('link')}<strong>What are you working on?</strong><small>Start with a note or pin an island file here.</small></div>`}</div>
    <aside class="bay-card work-app-aside">${chosen?appBar(`<strong>${({note:'Sticky note',item:'Island file',web:'Web reference'})[chosen.kind]}</strong>`,appSpacer,appIcon('close','Show this sheet','selectResearchCard:-1'))+
      appScroll(card(chosen.title,chosen.file?artTile(chosen.file.art):'',hint(chosen.note),hint(chosen.url),
      chosen.connected?hint('Connected to '+chosen.connected):''))+(chosen.kind==='note'?'':appAction(chosen.kind==='web'?'Open page':'Open file',`boardOpen:${boardPicked}`,boardArt(chosen.kind),'primary'))+
      appAction(chosen.kind==='note'?'Edit note':'Annotate',`editResearchCard:${chosen.kind}:${boardPicked}`,'edit')+
      appBar(appDisabled(appAction(boardLink===boardPicked?'Cancel':'Thread','boardThread','link'),boardCards.length<2),appAction('Unpin','boardUnpin','close')):
      `<strong>On this sheet · ${boardCards.length}</strong>`+appScroll(boardCards.map((card,i)=>appAction(card.title,`selectResearchCard:${i}`,boardArt(card.kind))).join('')||
      hint('Cards stay with this work corner. Bring a selection over from the browser to keep the passage and its source together.'))+
      card('Keep the original',hint('Pin a reference here and leave its file exactly where it is.'))}</aside></div>`+
    appBar(appIcon('undo','Undo','boardHistory:undo','Ctrl + Z',!workBoardUndo.length),appIcon('redo','Redo','boardHistory:redo','Ctrl + Y',!workBoardRedo.length),
      appDisabled(appAction('Tidy','boardTidy','grid','','Arrange this sheet into rows'),!boardCards.length),appSpacer,
      `<small>${boardLink>=0?'Choose another card to connect it.':'Drag to move · Double-click a card to open or blank cork to write · Ctrl + F to find'}</small>`,appSpacer,
      appIcon('left','Previous sheet','noWorkAction','',true),'<small>Sheet 1 / 1</small>',appIcon('right','Next sheet','noWorkAction','',true)))
}
commands.selectResearchCard=i=>{
  const index=Number(i)
  if(boardLink>=0&&index>=0&&index!==boardLink){boardRecord();boardCards[boardLink].connected=boardCards[index].title;boardCards[index].connected=boardCards[boardLink].title}
  boardPicked=index;boardLink=-1
  appRefresh(index<0?'.work-cork':`[data-board-pin="${i}"]`)
}
commands.boardThread=()=>{boardLink=boardLink===boardPicked?-1:boardPicked;redraw()}
commands.boardHistory=direction=>{
  const [from,to]=direction==='undo'?[workBoardUndo,workBoardRedo]:[workBoardRedo,workBoardUndo]
  if(!from.length)return
  to.push(boardCards.slice());boardCards.splice(0,boardCards.length,...from.pop());boardPicked=-1;appRefresh('.work-cork')
}
commands.boardTidy=()=>{boardRecord();for(const card of boardCards){delete card.x;delete card.y}appRefresh('.work-cork')}
commands.boardExport=()=>downloadWorkText('Research board.md',boardCards.map(card=>`## ${card.title}\n\n${card.note||card.url||''}`).join('\n\n'))
commands.boardUnpin=()=>{
  if(boardPicked<0)return
  boardRecord();boardCards.splice(boardPicked,1);commands.selectResearchCard(-1)
}
commands.boardOpen=i=>{
  const card=boardCards[Number(i)]
  if(!card)return
  if(card.kind==='note')commands.editResearchCard('note',i)
  else if(card.kind==='web')openWorkAddress(card.url)
  else if(card.islandFile)commands.item(card.islandFile)
  else go(card.file.route)
}
commands.editResearchCard=(kind,i)=>{
  boardFormIndex=Number(i);boardFormKind=kind
  const chosen=boardCards[boardFormIndex]
  values.boardTitle=chosen?.title||'';values.boardBody=chosen?.note||'';values.boardUrl=chosen?.url||''
  openDialog(chosen?'Edit card':kind==='web'?'Pin a web link':'New note',
    input('Title','boardTitle','','',false,100)+(kind==='web'?input('Address','boardUrl','','https://example.org'):'')+
    input('Note','boardBody','','',true)+appBar(appSpacer,appAction('Cancel','dismissWorkDialog','','cancel'),appAction('Save','saveBoardCard','check','primary')),
    '[data-store=boardTitle]','work-app-dialog')
}
commands.saveBoardCard=()=>{
  if(!values.boardTitle.trim()||boardFormKind==='web'&&!/^https?:\/\//i.test(values.boardUrl.trim()))return
  const card={...boardCards[boardFormIndex],kind:boardFormKind,title:values.boardTitle.trim(),note:values.boardBody,url:values.boardUrl.trim()}
  if(boardFormIndex<0)pushBoardCard(card)
  else{boardRecord();boardCards[boardFormIndex]=card;boardPicked=boardFormIndex}
  modal.close();appRefresh(`[data-board-pin="${boardPicked}"]`)
}
commands.boardPicker=kind=>{
  const file=kind==='file',label=file?'Search by name, location or file type':'Search all sheets, passages and notes'
  openDialog(file?'Pin an island file':'Find a card',appSearch(label,file?'boardFiles':'boardCards')+
    appScroll((file?workIslandFiles:boardCards).map((item,i)=>`<button class="entry" data-work-board-result="${esc(file?item.name+' '+item.path:item.title+' '+(item.note||'')).toLowerCase()}"
      data-act="${file?'pinWorkFile:'+workFiles.indexOf(item):'findBoardCard:'+i}">${file?artTile(item.art):icon(boardArt(item.kind))}<span>${esc(file?item.name:item.title)}</span></button>`).join('')||hint('No cards on this board yet.'))+
    (file?to('bag','Open Pockets','bag'):''),appField(file?'boardFiles':'boardCards'),'work-app-dialog')
}
commands.pinWorkFile=i=>{
  const file=workFiles[Number(i)],existing=boardCards.findIndex(card=>card.file===file)
  if(existing<0)pushBoardCard({kind:'item',title:file.name,file})
  modal.close();commands.selectResearchCard(existing<0?boardPicked:existing)
}
commands.findBoardCard=i=>{modal.close();commands.selectResearchCard(i)}

let readerNotesVisible=false,readerZoom=100,readerPage=1
function readingNotes(embedded=false){
  return appBar('<strong>Reading notes</strong>',appSpacer,'<small role="status">Saved</small>',embedded?appIcon('close','Hide notes','toggleReaderNotes'):'')+
    `<textarea class="sink-text work-reading-notes" aria-label="Reading notes" placeholder="Notes stay with this report." data-store="reportNotes">${esc(values.reportNotes||'')}</textarea>`+
    appAction('Copy as Markdown to pockets','exportWorkNotes','bag','primary')
}
function workReader(){
  return appWindow('app-full app-reader',appBar(appAction(history.length?'Back':'Island',history.length?'back':'closeWorkApp',history.length?'back':'home','','Return    Ctrl + W'),
    artTile('pdf'),'<strong>Tide report.pdf</strong>',appSpacer,appAction('Notes','toggleReaderNotes','edit'),to('send_to','Send to','send'),
    appAction('Export','exportWorkReport','upload'),appLink('more','Item details','item')),
    appBar(appSpacer,appIcon('minus','Zoom out','readerZoom:-10'),`<small>${readerZoom}%</small>`,appIcon('plus','Zoom in','readerZoom:10'),
      appIcon('left','Previous page','readerPage:-1','',readerPage===1),`<small>Page ${readerPage} of 3</small>`,appIcon('right','Next page','readerPage:1','',readerPage===3),appSpacer)+
    `<div class="work-reader-content"><div class="work-report-view"><article class="work-report" style="--report-scale:${readerZoom/100}"><h3>${['Evening tide','Harbor landing','Ferry times'][readerPage-1]}</h3>
    <p>${['The ferry leaves Harbor Landing at 18:20.','The path opens from the garden gate to the lighthouse.','Leave before dusk to make the return ferry.'][readerPage-1]}</p>
    ${appAction('Ferry schedule','openWorkDocumentLink','link')}</article></div>
    ${readerNotesVisible?`<aside class="work-app-aside">${readingNotes(true)}</aside>`:''}</div>`)
}
function workReaderNotes(){return appWindow('app-reading',appHeading('Tide report.pdf'),readingNotes())}
function workDocumentLink(){
  return appWindow('app-document-link',appHeading('Open a link from this PDF?','The page will open in a separate browser tab.'),
    appScroll(hint('https://example.org/tide'))+appBar(appAction('Back to report','back'),appSpacer,appAction('Open in browser','followWorkDocumentLink','browser','primary')))
}
commands.toggleReaderNotes=()=>{readerNotesVisible=!readerNotesVisible;appRefresh(readerNotesVisible?'[data-store=reportNotes]':'[data-act=toggleReaderNotes]')}
commands.readerZoom=step=>{readerZoom=Math.max(50,Math.min(200,readerZoom+Number(step)));redraw()}
commands.readerPage=step=>{readerPage=Math.max(1,Math.min(3,readerPage+Number(step)));redraw()}
commands.openWorkDocumentLink=()=>go('document_link')
commands.followWorkDocumentLink=()=>{if(history.at(-1)?.view==='reader')back();openWorkAddress('https://example.org/tide',true)}
commands.exportWorkReport=()=>downloadWorkText('Tide report.txt','Evening tide\n\nThe ferry leaves Harbor Landing at 18:20.\n')
commands.exportWorkNotes=()=>{if(values.reportNotes?.trim())downloadWorkText('Tide report notes.md','# Tide report\n\n'+values.reportNotes);else toast('Write a note first.')}

const browserTabs=[{address:'',history:[''],index:0}]
const browserClosed=[],browserHistory=[],browserFavorites=[]
let browserTab=0,browserPanel='',browserZoom=100,browserRecording=true,browserCodex=false,browserCompare=false,browserIsland=false
let browserTrayItem=''
commands.islandFileTray=id=>{browserTrayItem=id;browserPanel='tray';go('browser')}
const browserShortcuts=gameData.workBrowserShortcuts.map(item=>({...item}))
const webTab=()=>browserTabs[browserTab]
const webTitle=tab=>tab.address?tab.address.replace(/^https?:\/\//,'').replace(/\/$/,''):'New tab'
function openWorkAddress(raw,newTab=false){
  const address=raw.trim()
  if(!address)return
  if(newTab){browserTabs.push({address:'',history:[''],index:0});browserTab=browserTabs.length-1}
  const tab=webTab()
  tab.address=address;tab.history.splice(tab.index+1,Infinity,address);tab.index++
  if(browserRecording&&!browserHistory.includes(address))browserHistory.unshift(address)
  browserPanel=''
  if(view==='browser')appRefresh('.work-web-page');else go('browser')
}
const webButton=(symbol,label,key,shortcut='',disabled=false)=>appIcon(symbol,label,'workBrowser:'+key,shortcut,disabled)
function workBrowser(){
  const tab=webTab(),empty=!tab.address
  const tabs=browserTabs.map((item,i)=>`<div class="work-web-tab" ${i===browserTab?'data-current':''}>
    ${appAction(webTitle(item),`workBrowserTab:${i}`,'browser','',webTitle(item))}${appIcon('close','Close tab',`workBrowserClose:${i}`,'Ctrl + W')}</div>`).join('')
  const top=appBar(appAction('Island','closeWorkApp','home','','Return to Puffin Bay · Ctrl + Shift + Q'),webButton('island',browserIsland?'Hide island view':'Show the island while working','island'),to('projects',appCorner,'work'),
    `<div class="work-web-tabs" aria-label="Open tabs">${tabs}</div>`,webButton('plus','New tab','new','Ctrl + T'),webButton('down','Search tabs','tabs','Ctrl + Shift + A'),
    appAction('Codex','workBrowser:codex','agent','','Show Codex beside the page    Ctrl + Shift + J'))
  const toolbar=appBar(webButton('back','Back','back','Alt + Left',!tab.index),webButton('forward','Forward','forward','Alt + Right',tab.index>=tab.history.length-1),
    webButton('reload','Reload','reload','Ctrl + R'),webButton('home','Start page','home'),webButton('browser','Site information','site','',empty),
    appText('Address','webAddress',tab.address,'Search the web or type an address'),appAction(browserZoom+'%','workBrowser:zoom','', '', 'Reset zoom    Ctrl + 0'),
    webButton('pin','Save favorite','favorite','Ctrl + D',empty),webButton('upload','File tray','tray','Ctrl + Shift + U'),webButton('more','Browser menu','menu'))
  const wallpaper=values.workBrowserWallpaper===2?'none':`url(${values.workBrowserWallpaper===1?gameData.album[0][1]:workPier()})`
  const provider=['DuckDuckGo','Google','Bing','Brave'][values.workBrowserEngine||0]
  return appWindow('app-full app-browser',top+toolbar,`<div class="work-web-view">${browserIsland?'<aside class="work-web-island" role="img" aria-label="Island view"></aside>':''}
    <div class="work-web-page ${empty?'work-web-home':''}" style="--work-pier:${wallpaper};--web-zoom:${browserZoom/100}" tabindex="-1">
    ${empty?`<section class="bay-card work-web-start">${appBar(badge('browser'),`<h2>${appCorner}</h2>`,appSpacer,appAction('Customize','workBrowser:customize','settings','','Background and shortcuts for this work corner'))}
      ${appBar(appText(`Search with ${provider}`,'webSearch','',`Search with ${provider} or enter a web address`),webButton('forward','Go','search'))}
      <div class="work-web-shortcuts">${browserShortcuts.map((item,i)=>appAction(item.title,`openWorkShortcut:${i}`,item.icon,'',`${item.title}\n${item.url}\nRight-click to edit`)).join('')}
      ${appAction('Add shortcut','editWorkShortcut:-1','plus')}</div></section>`:
    card(webTitle(tab),hint('This is a local sample web page.'),hint('The ferry leaves Harbor Landing at 18:20.'),
      to('web_photo','Open image','photos'),to('reader','Open tide report','file'))}</div>
    ${browserCompare&&browserTabs.length>1?`<div class="work-web-page work-web-reference">${card(webTitle(browserTabs[(browserTab+1)%browserTabs.length]),hint('Reference tab'))}</div>`:''}
    ${browserCodex?`<aside class="work-app-aside work-web-chat">${appBar('<strong>Pip chat</strong>',appSpacer,appLink('full','Open full conversation','codex'),webButton('close','Close chat','codex','Ctrl + Shift + J'))}
      ${card('What are we working on?',hint('Choose text on the page and choose Include selection. Check your draft before sending.'))}
      ${appAction('Include selection','workBrowser:include','browser','','Add selected page text, title and URL to your draft')}
      <textarea class="sink-text work-app-compose" aria-label="Message" data-app-input="chatDraft">${esc(workChats[workChat].draft)}</textarea></aside>`:''}
    ${browserPanel?workBrowserPanel():''}</div>`)
}
const webMenu=[
  ['camera','Take a page photo','photo','Ctrl Shift X','page'],['list','Search tabs','tabs','Ctrl Shift A'],['launcher','Launcher','launcher','Ctrl Alt K'],
  ['work','Move tab to corner','corners','','page'],['bookmark','Favorites','favorites','Ctrl Shift O'],['home','Customize start page','customize'],
  ['history','History','history','Ctrl H'],['download','Downloads','downloads','Ctrl J'],['upload','File tray','tray','Ctrl Shift U'],
  ['split','Compare two tabs','compare','Ctrl Shift S','tabs'],['find','Find on page','find','Ctrl F','page'],['full','Full screen','full','F11','page'],
  ['agent','Ask Codex about selection','codex','','page'],['pin','Pin to research board','pin','','page'],['note','Save excerpt to pockets','notes','','page'],
  ['file','Save page as PDF','pdf','','page'],['undo','Reopen closed tab','reopen','Ctrl Shift T','closed'],['copy','Copy URL','copy','','page'],
  ['history','Pause history','record'],['settings','Preferences','prefs'],['trash','Clear site data…','clear']
]
const webPanels={menu:'Browser menu',tabs:'Search tabs',favorites:'Favorites',history:'History',downloads:'Downloads',tray:'File tray',site:'Site information',
  prefs:'Preferences',clear:'Clear site data',customize:'Customize start page',find:'Find on page'}
function workBrowserPanel(){
  const page=webTab().address
  const menu=webMenu.filter(([, ,key])=>key!=='photo'||routeAvailable('web_photo')).map(([symbol,label,key,shortcut,condition])=>{
    if(key==='record'&&!browserRecording)label='Record history'
    if(key==='compare'&&browserCompare)label='End comparison'
    const disabled=condition==='page'&&!page||condition==='tabs'&&browserTabs.length<2||condition==='closed'&&!browserClosed.length
    return appDisabled(appAction(label,'workBrowser:'+key,symbol,'',appHelp(label,shortcut)),disabled)
  }).join('')
  const entries=record=>record.map((url,i)=>`<button class="entry" data-act="workBrowserEntry:${browserPanel}:${i}" data-web-result="${esc(url.toLowerCase())}">${icon('browser')}${esc(url)}</button>`).join('')
  const panels={
    menu:appBar(webButton('minus','Zoom out','smaller','Ctrl + −'),appAction(browserZoom+'%','workBrowser:zoom'),webButton('plus','Zoom in','larger','Ctrl + +'))+`<div class="work-web-menu" role="group" aria-label="Browser actions">${menu}</div>`,
    tabs:appSearch('Find a tab','webFilter')+browserTabs.map((tab,i)=>`<button class="entry" data-act="workBrowserTab:${i}" data-web-result="${esc(webTitle(tab).toLowerCase())}">${icon('browser')}${esc(webTitle(tab))}</button>`).join(''),
    favorites:appSearch('Filter favorites','webFilter')+(entries(browserFavorites)||hint('No favorites yet.')),
    history:(entries(browserHistory)||hint(browserRecording?'Nothing here yet.':'History is paused, including recently closed pages.')),
    downloads:hint('No downloads yet.'),tray:(browserTrayItem?sub(pocketTitle(browserTrayItem),pocketLocation(browserTrayItem)):
      hint('Choose an island file to use on a page.'))+to('drawer','Project files','folder'),site:hint(page),
    prefs:hint('Website sign-ins')+to('corner_settings','Edit work corner','work')+pick('workBrowserEngine','Search engine',['DuckDuckGo','Google','Bing','Brave'])+
      set('workBrowserSuggestions','Address suggestions')+appAction('Back to menu','workBrowser:menu'),
    clear:hint('This clears this sample profile’s history and zoom. Favorites and open tabs stay.')+appAction('Clear browser data','workBrowser:confirmClear','trash','danger'),
    customize:pick('workBrowserWallpaper','Background',['Pier','Garden','Plain'])+
      appAction('Add shortcut','editWorkShortcut:-1','plus'),
    find:appSearch('Find on page','webFind')+`<small id="work-browser-matches" role="status"></small>`
  }
  return `<aside class="bay-card work-app-aside work-web-panel" aria-label="${webPanels[browserPanel]}">${appBar(`<strong>${webPanels[browserPanel]}</strong>`,appSpacer,webButton('close','Close panel','dismiss'))}${appScroll(panels[browserPanel])}</aside>`
}
commands.workBrowser=key=>{
  const tab=webTab()
  if(Object.hasOwn(webPanels,key)){
    browserPanel=browserPanel===key?'':key
    const first=({tabs:appField('webFilter'),favorites:appField('webFilter'),find:appField('webFind'),menu:'.work-web-menu button:enabled'})[browserPanel]
    appRefresh(browserPanel?first||'.work-web-panel button':null)
    return
  }
  switch(key){
    case 'dismiss':browserPanel='';appRefresh('[data-act="workBrowser:menu"]');return
    case 'new':browserTabs.push({address:'',history:[''],index:0});browserTab=browserTabs.length-1;browserPanel='';appRefresh(appField('webAddress'));return
    case 'home':if(tab.address){tab.address='';tab.history.splice(++tab.index,Infinity,'')}break
    case 'back':if(tab.index)tab.address=tab.history[--tab.index];break
    case 'forward':if(tab.index<tab.history.length-1)tab.address=tab.history[++tab.index];break
    case 'reload':toast('Reloaded page.');break
    case 'search':openWorkAddress(content.querySelector(appField('webSearch')).value);return
    case 'smaller':browserZoom=Math.max(50,browserZoom-10);break
    case 'larger':browserZoom=Math.min(200,browserZoom+10);break
    case 'zoom':browserZoom=100;break
    case 'favorite':
      if(!tab.address)return
      if(browserFavorites.includes(tab.address))browserFavorites.splice(browserFavorites.indexOf(tab.address),1)
      else browserFavorites.unshift(tab.address)
      break
    case 'compare':browserCompare=browserTabs.length>1&&!browserCompare;browserPanel='';browserIsland=false;break
    case 'record':browserRecording=!browserRecording;break
    case 'codex':browserCodex=!browserCodex;browserPanel='';browserIsland=false;break
    case 'island':browserIsland=!browserIsland;browserPanel='';browserCodex=false;browserCompare=false;break
    case 'include':workChats[workChat].draft=[workChats[workChat].draft,document.getSelection()?.toString(),tab.address].filter(Boolean).join('\n');break
    case 'confirmClear':browserHistory.length=0;browserClosed.length=0;browserZoom=100;browserPanel='';break
    case 'photo':if(routeAvailable('web_photo'))go('web_photo');return
    case 'launcher':go('launcher');return
    case 'corners':go('projects');return
    case 'full':browserPanel='';document.body.classList.toggle('work-browser-full');break
    case 'pin':pushBoardCard({kind:'web',title:webTitle(tab),url:tab.address});go('board');return
    case 'notes':go('note');return
    case 'pdf':go('reader');return
    case 'reopen':if(browserClosed.length){browserTabs.push(browserClosed.pop());browserTab=browserTabs.length-1}break
    case 'copy':if(tab.address)downloadWorkText('address.txt',tab.address);return
    case 'shortcut':browserPanel='customize';break
  }
  redraw()
}
commands.workBrowserTab=i=>{browserTab=Number(i);browserPanel='';appRefresh(appField('webAddress'))}
commands.workBrowserClose=i=>{
  i=Number(i)
  const [closed]=browserTabs.splice(i,1)
  if(browserRecording&&closed.address)browserClosed.push(closed)
  if(!browserTabs.length)browserTabs.push({address:'',history:[''],index:0})
  browserTab=Math.min(browserTabs.length-1,browserTab-(i<browserTab?1:0));browserPanel='';appRefresh(appField('webAddress'))
}
commands.workBrowserEntry=(kind,i)=>openWorkAddress((kind==='favorites'?browserFavorites:browserHistory)[Number(i)])
commands.openWorkShortcut=i=>openWorkAddress(browserShortcuts[Number(i)].url)
commands.editWorkShortcut=i=>{
  const shortcut=browserShortcuts[Number(i)]
  values.workShortcutTitle=shortcut?.title||'';values.workShortcutUrl=shortcut?.url||''
  openDialog(shortcut?'Edit shortcut':'Add shortcut',input('Name','workShortcutTitle','','',false,80)+input('Address','workShortcutUrl','','https://example.org')+
    appBar(appSpacer,appAction('Cancel','dismissWorkDialog','','cancel'),appAction('Save',`saveWorkShortcut:${i}`,'check','primary')),
    '[data-store=workShortcutTitle]','work-app-dialog')
}
commands.saveWorkShortcut=i=>{
  const index=Number(i),title=values.workShortcutTitle.trim(),url=values.workShortcutUrl.trim()
  if(!title||!/^https?:\/\//i.test(url))return
  const record={title,url,icon:browserShortcuts[index]?.icon||'browser'}
  if(index<0)browserShortcuts.push(record);else browserShortcuts[index]=record
  modal.close();redraw()
}
content.addEventListener('contextmenu',event=>{
  const shortcut=event.target.closest('[data-act^="openWorkShortcut:"]')
  if(shortcut){event.preventDefault();commands.editWorkShortcut(shortcut.dataset.act.split(':')[1])}
})

const initialWorkTable=[['Item','Recipient','Delivery'],['Parcel','Milo','10:30'],['Postcard','Skipper','11:45'],['Flowers','Kitt','14:00'],['Letter','Pip','18:20']]
let workTableSaved=structuredClone(initialWorkTable),workTableData=structuredClone(initialWorkTable),workTableCell=[0,0]
const workTableUndo=[],workTableRedo=[]
let workTableQuery='',workTableHeader=true,workTableColumns=3,workTableClipboard=''
const workTableAddress=()=>String.fromCharCode(65+workTableCell[1])+(workTableCell[0]+1)
const workTableValue=()=>workTableData[workTableCell[0]]?.[workTableCell[1]]||''
const workTableDirty=()=>JSON.stringify(workTableData)!==JSON.stringify(workTableSaved)
const workTableMatches=()=>workTableQuery.trim()?workTableData.flatMap((row,y)=>row.flatMap((text,x)=>
  text.toLowerCase().includes(workTableQuery.trim().toLowerCase())?[[y,x]]:[])):[]
function workTableGrid(){
  const cols=Math.max(15,workTableColumns+1),rows=Math.max(23,workTableData.length+1)
  return `<div class="work-sheet-grid" role="region" aria-label="Table cells"><table tabindex="0" role="grid" aria-label="Deliveries.csv"
    aria-activedescendant="work-cell-${workTableCell.join('-')}"><thead><tr><th aria-label="Row"></th>${Array.from({length:cols},(_,i)=>`<th scope="col">${String.fromCharCode(65+i)}</th>`).join('')}</tr></thead>
    <tbody>${Array.from({length:rows},(_,y)=>`<tr ${!y&&workTableHeader?'data-table-header':''}><th scope="row">${y+1}</th>${Array.from({length:cols},(_,x)=>{
      const text=workTableData[y]?.[x]||'',selected=y===workTableCell[0]&&x===workTableCell[1]
      return `<td id="work-cell-${y}-${x}" data-work-cell="${y}:${x}" aria-selected="${selected}" ${text?`data-tooltip="${esc(text)}"`:''}>${esc(text)}</td>`
    }).join('')}</tr>`).join('')}</tbody></table></div>`
}
function workTable(){
  const dirty=workTableDirty()
  const toolbar=appBar(appIcon('undo','Undo','workTableHistory:undo','Ctrl + Z',!workTableUndo.length),appIcon('redo','Redo','workTableHistory:redo','Ctrl + Y',!workTableRedo.length),
    appAction('Copy','workTableCopy','copy','','Copy selected cells    Ctrl + C'),appAction('Paste','workTablePaste','download','','Paste at the first selected cell    Ctrl + V'),
    appAction('Row','workTableAdd:row','plus','','Append a row'),appAction('Column','workTableAdd:col','plus','','Append a column'),
    appAction('Header','workTableHeader','pin',workTableHeader?'primary':'','Pin the first row and keep it out of sorts'),
    appAction('Sort','workTableSort:asc','up','','Sort rows by selected column · ascending','Sort ascending'),
    appAction('Sort','workTableSort:desc','down','','Sort rows by selected column · descending','Sort descending'),appSpacer,
    appSearch('Find in table','workTableFind',workTableQuery),`<small id="work-table-matches">${workTableMatches().length||''}</small>`,
    appIcon('up','Previous match','workTableMatch:-1','Shift + F3'),appIcon('down','Next match','workTableMatch:1','F3'))
  return appWindow('app-full app-table',appBar(appAction('Island','closeWorkApp','home'),artTile('sheet'),appAction('Tables','workTableChooser','down','','Choose another table'),
    '<strong>/ Deliveries.csv</strong>',`<small id="work-table-state">${dirty?'Unsaved draft':'Island copy'}</small>`,appSpacer,
    appAction('Reload','workTableReload','reload'),appAction('Save a copy','workTableSave:copy','copy','','Keep a separate copy in Pockets    Ctrl + Shift + S'),
    appDisabled(appAction('Save','workTableSave:original','check','primary','Save this island copy    Ctrl + S'),!dirty)),
    `<div class="work-table-body">${toolbar}${appBar(appText('Cell address','workTableAddress',workTableAddress()),appText('Cell value','workTableValue',workTableValue(),'Enter a value'),
      appAction('Apply','workTableApply','check'))}${workTableGrid()}${appBar(`<small>${workTableData.length} rows · ${workTableColumns} columns</small>`,appSpacer,
      '<small>Island copy · Double-click a cell to edit</small>',appSpacer,'<small>Ctrl + S&nbsp; Save &nbsp;·&nbsp; F3&nbsp; Find next</small>')}</div>`)
}
function selectWorkTable(y,x){
  const previous=content.querySelector('[data-work-cell][aria-selected=true]')
  workTableCell=[Math.max(0,Math.min(Math.max(22,workTableData.length),y)),Math.max(0,Math.min(Math.max(14,workTableColumns),x))]
  const cell=$(`#work-cell-${workTableCell.join('-')}`),grid=content.querySelector('[role=grid]')
  previous?.setAttribute('aria-selected','false');cell?.setAttribute('aria-selected','true');grid.setAttribute('aria-activedescendant',cell.id)
  content.querySelector(appField('workTableAddress')).value=workTableAddress()
  content.querySelector(appField('workTableValue')).value=workTableValue()
  cell.scrollIntoView({block:'nearest',inline:'nearest'});grid.focus({preventScroll:true})
}
function editWorkTable(){const field=content.querySelector(appField('workTableValue'));field.focus();field.select()}
function updateWorkTable(change){
  workTableUndo.push([structuredClone(workTableData),workTableColumns]);workTableRedo.length=0;change();appRefresh('[role=grid]')
}
commands.workTableApply=()=>{
  const text=content.querySelector(appField('workTableValue')).value,[y,x]=workTableCell
  if(workTableValue()===text)return
  updateWorkTable(()=>{while(workTableData.length<=y)workTableData.push([]);workTableData[y][x]=text;workTableColumns=Math.max(workTableColumns,x+1)})
}
commands.workTableHistory=direction=>{
  const [from,to]=direction==='undo'?[workTableUndo,workTableRedo]:[workTableRedo,workTableUndo]
  if(!from.length)return
  to.push([structuredClone(workTableData),workTableColumns]);[workTableData,workTableColumns]=from.pop();appRefresh('[role=grid]')
}
commands.workTableHeader=()=>{workTableHeader=!workTableHeader;appRefresh('[role=grid]')}
commands.workTableAdd=dimension=>updateWorkTable(()=>{if(dimension==='col')workTableColumns++;else workTableData.push(Array(workTableColumns).fill(''))})
commands.workTableSort=direction=>updateWorkTable(()=>{
  const first=workTableHeader?[workTableData.shift()]:[],col=workTableCell[1]
  workTableData.sort((a,b)=>(a[col]||'').localeCompare(b[col]||'',undefined,{numeric:true})*(direction==='asc'?1:-1));workTableData.unshift(...first)
})
commands.workTableCopy=()=>{workTableClipboard=workTableValue();toast('Copied selected cell.')}
commands.workTablePaste=()=>{if(workTableClipboard){content.querySelector(appField('workTableValue')).value=workTableClipboard;commands.workTableApply()}}
commands.workTableSave=mode=>{
  if(mode==='original'&&!workTableDirty())return
  if(mode==='copy')downloadWorkText('Deliveries copy.csv',workTableData.map(row=>Array.from(row,cell=>'"'+(cell||'').replaceAll('"','""')+'"').join(',')).join('\r\n'))
  else{workTableSaved=structuredClone(workTableData);appRefresh('[role=grid]')}
  toast(mode==='copy'?'Saved a copy.':'Saved the island copy.')
}
commands.workTableReload=()=>{
  if(workTableDirty())openDialog('Reload the island copy?',hint('Reloading discards the unsaved draft.')+
    appBar(appSpacer,appAction('Cancel','dismissWorkDialog','','cancel'),appAction('Reload','reloadWorkTable','reload','danger')), '[data-act=dismissWorkDialog]','work-app-dialog')
  else commands.reloadWorkTable()
}
commands.reloadWorkTable=()=>{
  if(modal.open)modal.close()
  workTableData=structuredClone(workTableSaved);workTableUndo.length=0;workTableRedo.length=0;appRefresh('[role=grid]')
}
commands.workTableMatch=step=>{
  const matches=workTableMatches()
  if(!matches.length)return
  const at=matches.findIndex(([y,x])=>y===workTableCell[0]&&x===workTableCell[1])
  selectWorkTable(...matches[at<0?0:(at+Number(step)+matches.length)%matches.length])
}
commands.workTableChooser=()=>openDialog('Choose another table',appSearch('Find a table','workTableChooser')+
  appAction('Deliveries.csv','dismissWorkDialog','file'),appField('workTableChooser'),'work-app-dialog')

const defaultWorkKeys=[
  ['Resume','work','desktop',0],['Browser','browser','browser',1],['Code','terminal','editor',2],['Codex','agent','codex',3],['Pinboard','pin','board',4],
  ['Drawer','folder','drawer',5],['Corners','corner','projects',7],['Pockets','bag','bag',6],['Find','find','launcher',0]
]
let savedWorkKeys=structuredClone(defaultWorkKeys),workKeys=structuredClone(savedWorkKeys),workKey=0,workKeySwap=false,workKeyConfirm=false
const workKeyDirty=()=>JSON.stringify(workKeys)!==JSON.stringify(savedWorkKeys)
function workKeypad(editing){
  const [label,symbol,route]=workKeys[workKey]
  const head=appHeading(editing?'Edit desk keys':'Desk keys',editing?'Drag to swap or tap a key to change its action.':'Shared by this corner’s keyboards','keypad',
    editing?appAction('Swap','workKeySwap','move',workKeySwap?'primary':'','Swap this key with another')+appAction('Cancel','workKeyCancel','back'):
      appAction('Edit keys','editWorkKeys','edit','primary'))
  const rack=`<div class="work-key-rack"><div class="work-key-label"><small>● ● ●</small><strong>${appCorner}</strong><span aria-hidden="true">▮▮▮▮</span></div>
    <div class="work-key-grid">${workKeys.map(([label,symbol,,hue],i)=>`<button class="work-keycap" data-keycap="${i}" data-act="pressWorkKey:${i}" style="--work-key-paint:#${gameData.workKeyColors[hue]}"
      ${editing?'draggable="true"':''} aria-label="Key ${i+1}, ${esc(label)}" aria-pressed="${editing&&i===workKey}" data-tooltip="${esc(label)}    ${i+1}">
      <small>${i+1}</small>${glyph(symbol)}<strong>${esc(label)}</strong></button>`).join('')}</div></div>`
  const inset=editing?`<aside class="bay-card work-app-aside"><strong>Key ${workKey+1} · ${esc(label)}</strong>
    ${appAction('Choose an action','chooseWorkKey','down')}${input('Key label','workKeyName',label,'',false,32)}
    ${hint('Action · '+name(route))}${appAction('Reset key','resetWorkKey','reload')}</aside>`:''
  const footer=editing?(workKeyConfirm?appBar('<strong>Discard your unsaved changes?</strong>',appSpacer,appAction('Keep editing','keepWorkKeys','edit'),appAction('Discard changes','discardWorkKeys','trash','danger')):
    appBar('<kbd>1 – 9</kbd><small>Select a key</small><kbd>Ctrl + S</kbd><small>Save</small>',appSpacer,
    `<small>${workKeyDirty()?'Unsaved changes':''}</small>`,appAction('Save keys','saveWorkKeys','check','primary'))):
    appBar('<small id="work-key-hint">Press a key or use 1–9 to launch.</small>',appSpacer,'<kbd>Alt + 0</kbd><small>Open</small>')
  return appWindow(editing?'app-keypad app-keypad-edit':'app-keypad',head,`<div class="work-app-split">${rack}${inset}</div>`+footer)
}
commands.editWorkKeys=()=>{workKeys=structuredClone(savedWorkKeys);workKeySwap=false;workKeyConfirm=false;go('keypad_edit')}
commands.pressWorkKey=i=>{
  const index=Number(i)
  if(view!=='keypad_edit'){go(savedWorkKeys[index][2]);return}
  if(workKeySwap&&index!==workKey){[workKeys[index],workKeys[workKey]]=[workKeys[workKey],workKeys[index]];workKeySwap=false}
  workKey=index;delete values.workKeyName;appRefresh(`[data-keycap="${index}"]`)
}
commands.chooseWorkKey=()=>openOptions(content.querySelector('[data-act=chooseWorkKey]'),'Choose an action',defaultWorkKeys.map(key=>key[0]),
  defaultWorkKeys.findIndex(key=>key[2]===workKeys[workKey][2]),i=>{workKeys[workKey]=[...defaultWorkKeys[i]];delete values.workKeyName;appRefresh('[data-act=chooseWorkKey]')},defaultWorkKeys.map(key=>glyph(key[1])))
commands.workKeySwap=()=>{workKeySwap=!workKeySwap;redraw()}
commands.resetWorkKey=()=>{workKeys[workKey]=[...defaultWorkKeys[workKey]];delete values.workKeyName;redraw()}
commands.workKeyCancel=()=>{if(workKeyDirty()){workKeyConfirm=true;appRefresh('[data-act=keepWorkKeys]')}else back()}
commands.keepWorkKeys=()=>{workKeyConfirm=false;redraw()}
commands.discardWorkKeys=()=>{workKeyConfirm=false;delete values.workKeyName;back()}
commands.saveWorkKeys=()=>{savedWorkKeys=structuredClone(workKeys);delete values.workKeyName;back();toast('Saved keys in '+appCorner+'.')}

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
  else {redraw();showDemo(screens.get(id)?.name||id)}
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
    ${deskApps(true)}${card('',sub('USB port','Insert a drive from your pockets',to('bag','Insert','right')))}
    ${appBar(to('drawer','Project files','folder'),to('customize','Keycaps','paint'),
      act(previewSeatedDesk===values.selectedDesk?'Stand up':'Sit at desk','computerSeat','laptop'),to('codex','Pip chat','agent'))}</section>`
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
let workPhotoZoom=1,cropRatio=0,cropZoom=1,cropPoint=[.5,.5]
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
function workWebPhoto(){
  return appWindow('app-full app-crop',appBar(appIcon('back','Cancel and return','back','Esc'),badge('camera'),'<h2>Page photo</h2>',appSpacer,
    ...['Free','Square','3:2','16:9'].map((label,i)=>appAction(label,`workCropRatio:${i}`,'',cropRatio===i?'primary':'')),
    appAction('Reset crop','workCropReset','undo','','Select all the visible pixels again.'),appIcon('minus','Zoom out','workCropZoom:-1'),
    appAction(cropZoom===1?'Fit':Math.round(cropZoom*100)+'%','workCropZoom:0'),appIcon('plus','Zoom in','workCropZoom:1')),
    `<div class="work-photo-stage" id="web-crop-stage" style="--crop-ratio:${[16/9,1,1.5,16/9][cropRatio]};--crop-x:${cropPoint[0]*100}%;--crop-y:${cropPoint[1]*100}%" tabindex="0">
      <img src="${workPier()}" alt="Page photo" style="--photo-zoom:${cropZoom}"><div class="work-crop-frame" aria-hidden="true"></div></div>`+
    `<small class="work-crop-note">Drag to crop · Arrows to nudge · Scroll to zoom</small>`+
    appBar('<small>Name</small>',appText('Photo name','workPhotoName',values.workPhotoName||'Web photo'),appSpacer,appAction('Cancel','back','','cancel'),
      appAction('Pin to board','saveWorkCrop:pin','pin','primary'),appAction('Save to Pockets','saveWorkCrop:pockets','bag','primary')))
}
commands.workCropRatio=i=>{cropRatio=Number(i);redraw()}
commands.workCropReset=()=>{cropPoint=[.5,.5];cropRatio=0;redraw()}
commands.workCropZoom=step=>{cropZoom=Number(step)?Math.max(1,Math.min(4,cropZoom*(Number(step)>0?1.25:.8))):1;redraw()}
commands.saveWorkCrop=async type=>{
  const image=new Image();image.src=workPier();await image.decode()
  const ratio=[image.width/image.height,1,1.5,16/9][cropRatio],width=Math.min(image.width,image.height*ratio)/cropZoom,height=width/ratio
  const x=Math.max(0,Math.min(image.width-width,image.width*cropPoint[0]-width/2)),y=Math.max(0,Math.min(image.height-height,image.height*cropPoint[1]-height/2))
  const canvas=document.createElement('canvas');canvas.width=width;canvas.height=height
  canvas.getContext('2d').drawImage(image,x,y,width,height,0,0,canvas.width,canvas.height)
  const name=(values.workPhotoName||'Web photo')+'.png',asset=canvas.toDataURL('image/png')
  gameData.album.push([name,asset,appCorner]);photoNames.push(name)
  if(type==='pin'){
    const file={name,art:'photo',route:'photo',path:'Pockets',location:'Pockets',size:'',category:'Photos'}
    workFiles.push(file);workIslandFiles.push(file);pushBoardCard({kind:'item',title:name,file})
  }
  back();toast('Photo saved in Pockets.')
}

const samplePlayers=[['Tape deck TV','Near the pier','tape'],['Stereo','By the window','disc'],['Stereo','Seaside Studio','disc'],['Tape deck TV','Garden nook','tape']]
function workMedia(){
  return appWindow('app-media',appHeading('Media','Choose a TV or stereo to load a tape or record.'),appScroll(samplePlayers.map(([name,where,art])=>
    `<div class="bay-card work-context">${artTile(art)}<div class="work-app-title"><strong>${name}</strong><small>${where}</small></div>
      ${art==='tape'?to('cinema','Browse','find','primary'):to('tuner','Browse','find','primary')}${appLink('eject','Open storage','storage')}</div>`).join(''))+
    to('drawer','Bring files','download'))
}
let cinemaKeepControls=true,cinemaRepeat=false,cinemaRate=1,cinemaVolume=.65,cinemaCaptions=false,cinemaTimer
const movie=()=>content.querySelector('.work-movie')
function workCinema(){
  const opts=appBar(appIcon('back','Back to the island','closeWorkApp','Esc'),'<div class="work-app-title"><strong>The last ferry</strong><small id="cinema-phase">Paused · Tape deck TV</small></div>',appSpacer,
    routeAvailable('web_photo')?appLink('camera','Pause and crop a still','web_photo'):'',appAction('Float','workMovie:float','pip','','Picture in picture    P'),
    appIcon('full',cinemaKeepControls?'Auto-hide controls':'Keep controls visible','workMovie:focus','F'),appLink('eject','Eject to pockets','media'))
  const transport=`<div class="work-film-transport">${appBar('<input type="range" min="0" max="16" value="0" step=".1" aria-label="Playback position" data-app-input="filmPosition"><small id="film-time">0:00 / 0:16</small>')}
    ${appBar(appIcon('previous','Previous','workMovie:start','B'),appIcon('previous10','Back ten seconds','workMovie:back','J'),
    appIcon('play','Play or pause','workMovie:play','Space'),appIcon('next10','Forward ten seconds','workMovie:forward','L'),appIcon('next','Next','workMovie:end','N'),
    appIcon('volume','Mute','workMovie:mute','M'),`<input type="range" min="0" max="1" step=".01" value="${cinemaVolume}" data-app-input="filmVolume" aria-label="Volume">`,
    appSpacer,appAction(cinemaRate+'×','workMovie:speed','','','Playback speed    [   ]'),appIcon('repeat','Repeat this recording','workMovie:repeat','R'),
    appIcon('captions','Audio, captions and chapters','workMovie:captions','C'),to('media','Up next','queue'))}</div>`
  return appWindow('app-full app-cinema',opts,`<video class="work-movie" src="${gameData.workMovie}" poster="${workPier()}" playsinline preload="metadata" aria-label="The last ferry"></video>
    <div id="work-film-caption" hidden>Harbor Landing</div>`+transport)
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
  if(position&&document.activeElement!==position)position.value=video.currentTime
  $('#film-time').textContent=`0:${String(Math.floor(video.currentTime)).padStart(2,'0')} / 0:${String(Math.floor(video.duration||16)).padStart(2,'0')}`
  $('#cinema-phase').textContent=`${video.paused?'Paused':'Playing'} · Tape deck TV`
  $('#work-film-caption').hidden=!cinemaCaptions
  const play=content.querySelector('[data-act="workMovie:play"]')
  play.innerHTML=icon(video.paused?'play':'pause')
}
commands.workMovie=key=>{
  const video=movie();if(!video)return
  const time=Math.floor(video.duration||16)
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
  switch(field.dataset.appInput){
    case 'chatDraft':{
      workChats[workChat].draft=value
      const send=content.querySelector('[data-act=sendWorkChat]');if(send)send.disabled=!value.trim()
      break
    }
    case 'workChats':$('#work-chats-list').innerHTML=workChatRows(value);break
    case 'workAttach':values.workAttach=value;filterWorkAttachments(value);break
    case 'drawerSearch':drawerQuery=value;redrawDrawer();break
    case 'drawerFolder':drawerFolder=value;break
    case 'organizeSearch':organizeQuery=value;$('#organize-files').innerHTML=organizeTiles();break
    case 'organizeDestinations':organizeTargetQuery=value;$('#organize-destinations').innerHTML=organizeTargets();break
    case 'boardFiles':case 'boardCards':for(const row of modal.querySelectorAll('[data-work-board-result]'))row.hidden=!row.dataset.workBoardResult.includes(value.toLowerCase());break
    case 'webFilter':for(const row of all('[data-web-result]'))row.hidden=!row.dataset.webResult.includes(value.toLowerCase());break
    case 'webFind':$('#work-browser-matches').textContent=value?(content.querySelector('.work-web-page').textContent.toLowerCase().includes(value.toLowerCase())?'1 match':'0 matches'):'';break
    case 'workTableFind':{
      workTableQuery=value
      const matches=workTableMatches()
      $('#work-table-matches').textContent=matches.length
      for(const cell of content.querySelectorAll('[data-work-match]'))cell.removeAttribute('data-work-match')
      for(const [row,col] of matches)$(`#work-cell-${row}-${col}`)?.setAttribute('data-work-match','')
      break
    }
    case 'editorText':editorText=value;$('#work-editor-state').textContent=editorText===editorSaved?'Saved':'Unsaved changes';break
    case 'workPhotoName':values.workPhotoName=value;break
    case 'filmPosition':movie().currentTime=Number(value);break
    case 'filmVolume':cinemaVolume=Number(value);movie().volume=cinemaVolume;break
  }
  if(field.dataset.store==='workKeyName')workKeys[workKey][0]=value.trim()||defaultWorkKeys[workKey][0]
})
function filterWorkAttachments(term){
  for(const row of content.querySelectorAll('[data-attach-file]'))row.hidden=!row.dataset.attachFile.includes(term.toLowerCase())
}
content.addEventListener('select',event=>{
  if(view!=='codex_files'||!event.target.matches('[data-attachment-excerpt]'))return
  const button=content.querySelector('[data-act=acceptWorkAttachment]')
  button.lastChild.textContent=event.target.selectionStart===event.target.selectionEnd?'Add document':'Add passage'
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
  if(event.target.closest('#web-crop-stage'))commands.workCropReset()
  if(event.target.matches('.work-movie'))commands.workMovie('focus')
})
let workDrag=null
content.addEventListener('dragstart',event=>{
  const pin=event.target.closest('[data-board-pin]'),cap=event.target.closest('[data-keycap]')
  if(pin){workDrag={kind:'pin',index:Number(pin.dataset.boardPin),x:event.clientX,y:event.clientY};event.dataTransfer.setData('text/plain','Board card')}
  if(cap){workDrag={kind:'key',index:Number(cap.dataset.keycap)};event.dataTransfer.setData('text/plain','Desk key')}
})
content.addEventListener('dragover',event=>{if(workDrag&&event.target.closest('.work-cork,[data-keycap]'))event.preventDefault()})
content.addEventListener('dragend',()=>{workDrag=null})
content.addEventListener('drop',event=>{
  if(!workDrag)return
  const {kind,index,x,y}=workDrag
  if(kind==='pin'&&event.target.closest('.work-cork')){
    event.preventDefault();boardRecord()
    const cork=event.target.closest('.work-cork').getBoundingClientRect(),card=content.querySelector(`[data-board-pin="${index}"]`).getBoundingClientRect()
    boardCards[index].x=(boardCards[index].x||0)+Math.max(cork.left-card.left,Math.min(cork.right-card.right,event.clientX-x))
    boardCards[index].y=(boardCards[index].y||0)+Math.max(cork.top-card.top,Math.min(cork.bottom-card.bottom,event.clientY-y))
    commands.selectResearchCard(index)
  }else if(kind==='key'){
    const next=event.target.closest('[data-keycap]');if(!next)return
    event.preventDefault();workKey=index;workKeySwap=true;commands.pressWorkKey(next.dataset.keycap)
  }
  workDrag=null
})
content.addEventListener('pointerdown',event=>{
  const stage=event.target.closest('#web-crop-stage')
  if(!stage)return
  stage.setPointerCapture(event.pointerId)
  const move=event=>{
    const image=stage.querySelector('img').getBoundingClientRect(),bounds=stage.getBoundingClientRect()
    cropPoint=[Math.max(.15,Math.min(.85,(event.clientX-image.left)/image.width)),Math.max(.15,Math.min(.85,(event.clientY-image.top)/image.height))]
    stage.style.setProperty('--crop-x',(image.left-bounds.left+image.width*cropPoint[0])+'px')
    stage.style.setProperty('--crop-y',(image.top-bounds.top+image.height*cropPoint[1])+'px')
  }
  move(event);stage.onpointermove=move;stage.onlostpointercapture=()=>{stage.onpointermove=null}
})
content.addEventListener('pointermove',event=>{
  if(view==='cinema')touchWorkMovie()
  const cap=event.target.closest('[data-keycap]')
  if(cap&&view==='keypad')$('#work-key-hint').textContent=cap.getAttribute('aria-label')
})
content.addEventListener('wheel',event=>{
  if(!event.target.closest('.work-photo-stage'))return
  if(view==='photo')commands.zoomWorkPhoto(event.deltaY<0?1:-1)
  if(view==='web_photo')commands.workCropZoom(event.deltaY<0?1:-1)
  event.preventDefault()
},{passive:false})

let enteredWorkRoute=''
new MutationObserver(()=>{
  if(view===enteredWorkRoute)return
  if(enteredWorkRoute==='drawer'){
    drawerMode=0;drawerFilter='All';drawerQuery='';drawerLargest=false;drawerFolder='';drawerDrive=0
    for(const selection of drawerChecks)selection.clear()
  }
  enteredWorkRoute=view
  const initial={chats:appField('workChats'),codex:appField('chatDraft'),codex_files:appField('workAttach'),reader:'.work-report-view',report_notes:'[data-store=reportNotes]',
    rename_chat:'[data-store=chatName]',browser:appField('webAddress'),table:'[role=grid]'}[view]
  if(initial&&!content.contains(document.activeElement))appFocus(initial)
  if(view==='cinema'){
    const video=movie()
    if(!video)return
    video.volume=cinemaVolume;video.playbackRate=cinemaRate;video.loop=cinemaRepeat
    for(const signal of ['loadedmetadata','timeupdate','play','pause'])video.addEventListener(signal,()=>{syncWorkMovie();if(signal!=='timeupdate')touchWorkMovie()})
  }
  if(view!=='browser')document.body.classList.remove('work-browser-full')
}).observe(content,{childList:true})

document.addEventListener('keydown',event=>{
  const field=event.target,key=event.key.toLowerCase(),ctrl=event.ctrlKey||event.metaKey
  const typing=field.matches?.('input,textarea,[contenteditable=true]')
  const inputName=field.dataset?.appInput
  let action
  if(flyout)return
  if(!modal.open&&event.altKey&&!ctrl&&key==='0')action=()=>go('keypad')
  else if(modal.open){
    if(key==='escape'&&modal.classList.contains('work-app-dialog'))action=()=>{
      modal.close()
      if(view==='board')appFocus('.work-cork')
    }
    if(key==='enter'&&inputName?.startsWith('board'))action=()=>modal.querySelector('[data-work-board-result]:not([hidden])')?.click()
    if(view==='board'&&ctrl&&(key==='s'||key==='enter')&&modal.querySelector('[data-act=saveBoardCard]'))action=commands.saveBoardCard
  }else if(key==='enter'&&inputName==='workChats')action=()=>$('#work-chats-list [data-act^="openWorkChat:"]')?.click()
  else if(key==='enter'&&view==='rename_chat'&&field.matches('[data-store=chatName]'))action=commands.renameChat
  else if(key==='enter'&&inputName==='workAttach')action=()=>content.querySelector('[data-attach-file]:not([hidden])')?.click()
  else if(ctrl&&key==='enter'&&view==='codex')action=commands.sendWorkChat
  else if(view==='drawer'){
    if(ctrl&&key==='f')action=()=>appFocus(appField('drawerSearch'))
    else if(ctrl&&key==='enter')action=()=>commands.drawerTransfer('copy')
    else if(ctrl&&key==='a'&&!typing)action=commands.drawerSelect
    else if(key==='f5')action=commands.drawerRefresh
    else if(key==='escape'&&inputName==='drawerSearch')action=()=>field.blur()
    else if(key==='arrowdown'&&inputName==='drawerSearch')action=()=>appFocus('#drawer-files button')
    else if(key==='enter'&&inputName==='drawerSearch')action=()=>$('#drawer-files button')?.click()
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
  }else if(view==='reader'&&ctrl&&key==='w')action=back
  else if(view==='browser'){
    if(key==='enter'&&['webAddress','webSearch'].includes(inputName))action=()=>openWorkAddress(field.value)
    else if(key==='enter'&&inputName==='webFilter')action=()=>content.querySelector('[data-web-result]:not([hidden])')?.click()
    else if(key==='escape'&&browserPanel)action=()=>commands.workBrowser('dismiss')
    else if(browserPanel&&field.closest?.('.work-web-panel')&&['arrowup','arrowdown','home','end'].includes(key)&&!typing)
      action=()=>cycleFocus(content.querySelectorAll('.work-web-panel button:enabled:not([hidden])'),event.key)
    else if(key==='escape'&&document.body.classList.contains('work-browser-full'))action=()=>commands.workBrowser('full')
    else if(ctrl&&key==='l')action=()=>{const address=content.querySelector(appField('webAddress'));address.focus();address.select()}
    else if(ctrl&&key==='w')action=()=>commands.workBrowserClose(browserTab)
    else if(ctrl&&key==='t')action=()=>commands.workBrowser(event.shiftKey?'reopen':'new')
    else if(ctrl&&event.shiftKey&&['a','o','u','j','s'].includes(key))action=()=>commands.workBrowser(({a:'tabs',o:'favorites',u:'tray',j:'codex',s:'compare'})[key])
    else if(ctrl&&['f','h','j','r','d','0'].includes(key))action=()=>commands.workBrowser(({f:'find',h:'history',j:'downloads',r:'reload',d:'favorite',0:'zoom'})[key])
    else if(key==='f11')action=()=>commands.workBrowser('full')
    else if(event.altKey&&['arrowleft','arrowright'].includes(key))action=()=>commands.workBrowser(key==='arrowleft'?'back':'forward')
  }else if(view==='table'){
    const [y,x]=workTableCell
    if(ctrl&&key==='s')action=()=>commands.workTableSave(event.shiftKey?'copy':'original')
    else if(ctrl&&key==='f')action=()=>appFocus(appField('workTableFind'))
    else if(key==='f3'||key==='enter'&&inputName==='workTableFind')action=()=>commands.workTableMatch(event.shiftKey?-1:1)
    else if(key==='enter'&&inputName==='workTableValue')action=()=>{commands.workTableApply();selectWorkTable(y+1,x)}
    else if(key==='enter'&&inputName==='workTableAddress')action=()=>{const match=field.value.toUpperCase().match(/^([A-Z])(\d+)$/);if(match)selectWorkTable(+match[2]-1,match[1].charCodeAt(0)-65)}
    else if(!typing&&ctrl&&['z','y'].includes(key))action=()=>commands.workTableHistory(key==='y'||event.shiftKey?'redo':'undo')
    else if(!typing&&ctrl&&key==='c')action=commands.workTableCopy
    else if(!typing&&ctrl&&key==='v')action=commands.workTablePaste
    else if(field.matches('[role=grid]')&&key==='f2')action=editWorkTable
    else if(field.matches('[role=grid]')&&['arrowup','arrowdown','arrowleft','arrowright','enter','tab'].includes(key))action=()=>{
      const step=({arrowup:[-1,0],arrowdown:[1,0],arrowleft:[0,-1],arrowright:[0,1],enter:[event.shiftKey?-1:1,0],tab:[0,event.shiftKey?-1:1]})[key]
      selectWorkTable(y+step[0],x+step[1])
    }
  }else if(['keypad','keypad_edit'].includes(view)){
    if(view==='keypad_edit'&&ctrl&&key==='s')action=commands.saveWorkKeys
    else if(view==='keypad_edit'&&key==='escape')action=workKeyConfirm?commands.keepWorkKeys:workKeySwap?commands.workKeySwap:typing?()=>field.blur():commands.workKeyCancel
    else if(!typing&&!ctrl&&!event.shiftKey&&/^[1-9]$/.test(key))action=()=>commands.pressWorkKey(Number(key)-1)
    else if(!typing&&!ctrl&&view==='keypad'&&key==='e')action=commands.editWorkKeys
    else if(!typing&&view==='keypad_edit'&&['arrowleft','arrowright','arrowup','arrowdown'].includes(key))action=()=>commands.pressWorkKey((workKey+9+({arrowleft:-1,arrowright:1,arrowup:-3,arrowdown:3})[key])%9)
  }else if(view==='editor'&&ctrl&&key==='s')action=commands.saveWorkEditor
  else if(view==='web_photo'&&ctrl&&key==='s')action=()=>commands.saveWorkCrop('pockets')
  else if(view==='web_photo'&&key.startsWith('arrow')&&field.id==='web-crop-stage')action=()=>{
    const [dx,dy]=({arrowright:[.01,0],arrowleft:[-.01,0],arrowdown:[0,.01],arrowup:[0,-.01]})[key]
    cropPoint=cropPoint.map((value,index)=>Math.max(.15,Math.min(.85,value+(index?dy:dx))))
    appRefresh('#web-crop-stage')
  }
  else if(view==='cinema'&&!typing&&!(key===' '&&field.matches?.('button'))){
    const control=({' ':'play',k:'play',j:'back',l:'forward',arrowleft:'back',arrowright:'forward',m:'mute',f:'focus',c:'captions',r:'repeat',p:'float',home:'start',end:'end',b:'start',n:'end'})[key]
    if(control)action=()=>commands.workMovie(control)
  }
  if(action){event.preventDefault();event.stopImmediatePropagation();action()}
},true)
