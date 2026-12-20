// Preview activity starts with sample uses and stays in memory.
const launcherHistory=new Map([['t3',[4,Date.now()]],['chrome',[2,Date.now()]],['editor',[1,Date.now()]]])
const launcherRoutes={grid:'app_library',focus:'focus_mode',files:'drawer',firefox:'browser',chrome:'browser',
  nautilus:'drawer',claude:'codex',claude_chat:'chats',opencode:'t3'}

function launcherDesktop(from){
  if(from==='desktop')return desktopHUD()
  const app=screens.get(from)
  return desktopHUD()+`<section class="launcher-app-background">
    <h2>${esc(app.name)}</h2><div class="bay-page">${app.draw()}</div></section>`
}

$('main').addEventListener('click',event=>{
  if(view==='launcher'&&event.target===event.currentTarget)back()
})

function launcherWeight(id){
  const [weight,at]=launcherHistory.get(id)||[0,Date.now()]
  return weight*2**(-Math.max(0,Date.now()-at)/(86400000*gameData.launcher.halfLife))
}

function launcherEntries(){
  const {apps,badges,terms,actions,tools}=gameData.launcher
  const detail=desktopTitle()
  const catalog=apps.map(([id,title])=>({
    id,label:id==='chrome'?'Google Chrome':title,art:badges[id],terms:terms[id],detail,tag:'App',rank:25,
    app:id,newWindow:!['claude','claude_chat'].includes(id),
    categories:['Tools',...(['firefox','chrome'].includes(id)?['Web']:[])]
  }))
  const running=catalog.find(item=>item.id===(deskTask()==='browser'?'chrome':'t3'))
  const toolsHere=tools.filter(([, ,id])=>!['browser','codex'].includes(id)).map(([label,art,id,terms])=>
    ({id,label,art,terms,tag:'Tool',detail:'Puffin Bay',rank:24,app:'tool:'+id,categories:['Tools']}))
  const commands=actions.filter(([,id])=>id!=='files').map(([label,id,symbol,terms])=>
    ({id,label,symbol,terms,detail,tag:'Action',rank:23,categories:['Tools']}))
  const contexts=[
    {id:'chat_preview',label:chatTitles[0],symbol:'agent',terms:'chat conversation pip',tag:'Pip chat',detail,categories:['Chats'],rank:31},
    {id:'reader',label:'Tide report.pdf',symbol:'file',terms:'island file document',tag:'Document',detail:'Pockets',categories:['Files','Island'],rank:22},
    {id:routeAvailable('corner_sites')?'corner_sites':'browser',label:'Harbor tides',symbol:'link',terms:'web bookmark favorite',tag:'Favorite',detail:'Saved sites',categories:['Web'],rank:10}
  ]
  if(routeAvailable('projects'))contexts.push({id:'projects',label:detail,symbol:'desktop',terms:'desk computer work corner',tag:'Corner',detail:'Work corners',categories:['Corners','Island'],rank:42,visit:true})
  return [{...running,label:deskTaskName(),appName:running.label,categories:['Windows',...(running.categories.includes('Web')?['Web']:['Chats'])],
    open:true,tag:'Open',rank:62},...catalog,...toolsHere,...commands,...contexts]
}

function launcherPage(){
  const label='Search apps, windows, chats and files'
  const filters=gameData.launcher.filters.filter(id=>id!=='Corners'||values.workCornersPlugin)
  return `<div class="launcher-head">
    ${badge('launcher')}<h2>Launcher</h2>
    <button class="round" data-go="app_library" aria-label="All apps">${badge('all_apps')}${tooltip('All apps')}</button>
    <button class="round" data-go="keys" aria-label="Keyboard shortcuts">${icon('keyboard')}${tooltip('Keyboard shortcuts')}</button>
    <button class="round" data-act="back" aria-label="Dismiss launcher">${icon('close')}${tooltip('Dismiss · Esc')}</button>
    </div>
    <div class="launcher-search"><div class="launcher-field">
      <input id="launcher-query" role="combobox" aria-autocomplete="list" aria-controls="launcher-results"
        aria-expanded="true" autocomplete="off" spellcheck="false" maxlength="200" aria-label="Search" placeholder="${label}">
      <button hidden aria-label="Clear search">${icon('close')}</button></div>
      <select id="launcher-filter" aria-label="Filter launcher results">${filters.map(id=>
        `<option value="${id}">${id==='Tools'?'Apps &amp; tools':id}</option>`).join('')}</select>
    </div>
    <div id="launcher-results" role="listbox" aria-label="Launcher results" style="--rows:${gameData.launcher.rows}"></div>
    <div class="launcher-hints"><output aria-live="polite"></output>
      <button class="round" id="launcher-name" data-go="window_name" aria-label="Name this window">${icon('edit')}${tooltip('Name this window')}</button>
      <button class="round" id="launcher-new" aria-label="Open another window">${icon('plus')}${tooltip('Open another window · Shift + Enter')}</button>
      <button class="chunk" id="launcher-visit" aria-label="Visit selected place">${icon('location')}<span>Visit</span></button>
      <button class="chunk primary" id="launcher-open" aria-label="Open selected result">${icon('right')}<span>Open ↵</span></button>
    </div>`
}

function launcherShortcut(event){
  const find=event.ctrlKey&&event.altKey&&!event.metaKey&&event.key.toLowerCase()==='k'
  const launch=event.key===' '&&(event.metaKey&&!event.ctrlKey||event.ctrlKey&&event.altKey)&&!event.shiftKey
  if(event.isComposing||event.getModifierState('AltGraph')||event.shiftKey||(!find&&!launch))return false
  if(!event.repeat){
    if(launch&&event.metaKey&&event.altKey)go('app_library')
    else if(view==='launcher')back()
    else go('launcher')
  }
  return true
}

function setupLauncher(text='',category='All'){
  const query=$('#launcher-query'),clear=$('.launcher-field button'),list=$('#launcher-results'),filter=$('#launcher-filter')
  const newWindow=$('#launcher-new'),openButton=$('#launcher-open'),nameButton=$('#launcher-name'),visitButton=$('#launcher-visit')
  const entries=launcherEntries()
  let results=[],selected=0
  const fuzzy=(word,label)=>{
    let i=0
    for(const letter of label)if(word[i]===letter)i++
    return i===word.length
  }
  function rate(item,needle,words,category){
    const label=item.label.toLowerCase(),appName=(item.appName||'').toLowerCase()
    const all=[label,appName,item.terms,item.detail,item.tag].join(' ').toLowerCase()
    if(category!=='All'&&!item.categories.includes(category))return []
    let score=item.rank
    for(const word of words){
      if(!all.includes(word)){
        if(!item.app&&item.tag!=='Action'||word.length<2||!fuzzy(word,label)&&!fuzzy(word,appName))return []
        score-=24
      }
      if(label.startsWith(word))score+=49
      else if(label.includes(word))score+=25
    }
    const weight=launcherWeight(item.app)
    const alias=needle===item.app||needle==='finder'&&item.id==='nautilus'
    const exact=needle&&(alias||needle===label||needle===appName)
    const suggestion=!needle&&!item.open&&weight>=.25?weight:0
    if(needle){
      if(item.open&&(alias||needle===appName))score+=189
      else if(exact)score+=150
      else if(label.startsWith(needle))score+=60
      else if(label.includes(needle))score+=22
      score+=Math.floor(Math.min(36,12*Math.log1p(weight)))
    }
    return [{...item,exact:Number(!!exact),suggestion,access:Number(!needle&&!!item.app),score}]
  }
  function mark(reveal=false){
    const option=list.children[selected]?.firstElementChild,item=results[selected]
    for(const button of list.querySelectorAll('[role=option]'))button.setAttribute('aria-selected',String(button===option))
    if(item){
      query.setAttribute('aria-activedescendant',option.id)
      if(reveal){
        const row=option.parentElement
        if(row.offsetTop<list.scrollTop)list.scrollTop=row.offsetTop
        if(row.offsetTop+row.offsetHeight>list.scrollTop+list.clientHeight)
          list.scrollTop=row.offsetTop+row.offsetHeight-list.clientHeight
      }
    }else query.removeAttribute('aria-activedescendant')
    $('.launcher-hints output').textContent=filter.value==='Windows'&&results.length
      ? results.filter(item=>item.open).length+' running · '+results.filter(item=>!item.open).length+' recent'
      : results.length+' match'+(results.length===1?'':'es')
    openButton.disabled=!item
    openButton.lastElementChild.textContent=item?.open?'Focus ↵':item?'Open ↵':'Open'
    newWindow.hidden=!item?.newWindow
    nameButton.hidden=!item?.open
    visitButton.hidden=!item?.visit
  }
  function search(){
    const words=query.value.trim().toLowerCase().split(/\s+/).filter(Boolean)
    const needle=words.join(' ')
    clear.hidden=!query.value
    selected=0
    results=entries.flatMap(item=>rate(item,needle,words,filter.value)).sort((a,b)=>
      b.suggestion-a.suggestion||b.access-a.access||b.exact-a.exact||b.score-a.score)
    list.innerHTML=results.map(({label,art,symbol,tag,detail,open,visit},i)=>
      `<div class="launcher-result"><button id="launch-${i}" role="option" tabindex="-1" aria-posinset="${i+1}" aria-setsize="${results.length}">
        ${art?badge(art):glyph(symbol||'grid')}<span><b>${esc(label)}</b><em>${esc(detail)}</em></span><small>${esc(tag)}</small></button>
        ${open?`<button class="round launcher-result-action" data-go="window_name" aria-label="Name ${esc(label)}">${icon('edit')}</button>`:''}
        ${visit?`<button class="round launcher-result-action" data-go="hud" aria-label="Visit ${esc(label)}">${icon('location')}</button>`:''}</div>`
    ).join('')||hint('No matches. Try a shorter name or another filter.')
    list.scrollTop=0
    mark()
  }
  function open(item,fresh=false){
    if(!item||fresh&&!item.newWindow)return
    if(item.app)launcherHistory.set(item.app,[launcherWeight(item.app)+1,Date.now()])
    const layout=layouts.findIndex(label=>label.toLowerCase()===item.id)
    if(layout>=0){values[deskLayoutKey()]=layout+1;back();return}
    const id=launcherRoutes[item.id]||item.id
    if(screens.has(id))go(id)
    else back()
    if(fresh||!screens.has(id))showDemo(fresh?'New '+item.label+' window':item.label)
  }
  query.value=text
  filter.value=[...filter.options].some(option=>option.value===category)?category:'All'
  query.oninput=search
  filter.onchange=()=>{search();query.focus()}
  clear.onclick=()=>{query.value='';search();query.focus()}
  openButton.onclick=()=>open(results[selected])
  newWindow.onclick=()=>open(results[selected],true)
  visitButton.onclick=()=>go('hud')
  list.onclick=e=>{
    const option=e.target.closest('[role=option]')
    if(option)open(results[Number(option.getAttribute('aria-posinset'))-1])
  }
  query.onkeydown=e=>{
    if(e.isComposing||e.altKey||e.metaKey)return
    if(e.ctrlKey){
      if(e.key==='Enter'){
        e.preventDefault()
        if(results[selected]?.visit)go('hud')
      }
      return
    }
    const step={ArrowDown:1,ArrowUp:-1,PageDown:6,PageUp:-6}[e.key]
    if(!step&&!['Tab','Enter'].includes(e.key))return
    e.preventDefault()
    e.stopPropagation()
    if(e.key==='Enter'){open(results[selected],e.shiftKey);return}
    if(e.key==='Tab'){
      filter.selectedIndex=(filter.selectedIndex+(e.shiftKey?-1:1)+filter.length)%filter.length
      search()
    }else if(results.length){
      selected=Math.max(0,Math.min(results.length-1,selected+step))
      mark(true)
    }
  }
  search()
  query.focus({preventScroll:true})
}
