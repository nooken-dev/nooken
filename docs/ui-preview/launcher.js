// Only the running window is a sample. Names, artwork and commands come from
// the game, independent of the user's installed apps and local icon folder.
function launcherEntries(){
  const {apps,badges,terms,actions}=gameData.launcher
  const running=deskTask()==='browser'?'chrome':'t3'
  const catalog=apps.map(([id,title])=>({
    id,label:id==='chrome'?'Google Chrome':title,art:badges[id],
    terms:terms[id],tag:id===running?'New window':'App'
  }))
  const current=catalog.find(item=>item.id===running)
  const windows=[{...current,label:deskTaskName(),terms:current.label+' '+current.terms,tag:'Open  ·  1',open:true}]
  const keywords={keys:'hotkeys bindings guide',focus:'quiet freeze performance work pause mute',niri:'scroll scrolling columns tiling'}
  const commands=actions.filter(([,id])=>id!=='files').map(([label,id,symbol])=>
    ({label,id,symbol,terms:id+' '+(keywords[id]||''),tag:'Action'}))
  return [...windows,...catalog,...commands]
}

function launcherPage(){
  const label='Search installed apps and open windows'
  return `<div class="launcher-head">
    ${badge('launcher')}<h2>Launcher</h2><span>Workspace 1</span>
    <button class="round" data-go="app_library" aria-label="All apps">${badge('all_apps')}${tooltip('All apps')}</button>
    <button class="round" data-go="keys" aria-label="Keyboard shortcuts">${icon('keyboard')}${tooltip('Keyboard shortcuts')}</button>
    <button class="round" data-act="back" aria-label="Dismiss launcher">${icon('close')}${tooltip('Dismiss · Esc')}</button>
    </div>
    <div class="launcher-search">
      <input id="launcher-query" role="combobox" aria-autocomplete="list" aria-controls="launcher-results"
        aria-expanded="true" autocomplete="off" spellcheck="false" aria-label="${label}" placeholder="${label}">
      <button hidden aria-label="Clear search">${icon('close')}</button>
    </div>
    <div id="launcher-results" role="listbox" aria-label="Matching apps and actions" style="--rows:${gameData.launcher.rows}"></div>
    <div class="launcher-hints"><output aria-live="polite"></output>
      <span>↑ ↓ &nbsp; Choose</span><span>Enter &nbsp; Open</span><span>Shift + Enter &nbsp; New window</span><span>Esc &nbsp; Back</span>
    </div>`
}

function setupLauncher(){
  const query=$('#launcher-query'),clear=$('.launcher-search button'),list=$('#launcher-results')
  const rows=gameData.launcher.rows,entries=launcherEntries()
  let results=[],selected=0,offset=0
  function matches(item,text,words){
    const label=item.label.toLowerCase(),all=label+' '+item.terms.toLowerCase()
    item.rank=label.startsWith(text)?0:label.includes(text)?1:all.includes(text)?2:3
    if(item.id==='nautilus'&&text==='finder')item.rank=-1
    return words.every(word=>{
      if(all.includes(word))return true
      let i=0
      for(const letter of label)if(word[i]===letter)i++
      return i===word.length
    })
  }
  function draw(){
    list.innerHTML=results.slice(offset,offset+rows).map(({label,art,symbol,tag},i)=>
      `<button id="launch-${offset+i}" role="option" tabindex="-1" aria-selected="${offset+i===selected}"
        aria-posinset="${offset+i+1}" aria-setsize="${results.length}">
        ${art?badge(art):glyph(symbol||'grid')}<span>${esc(label)}</span><small>${esc(tag)}</small></button>`
    ).join('')||hint('No matches. Try a shorter name.')
    if(results.length)query.setAttribute('aria-activedescendant','launch-'+selected)
    else query.removeAttribute('aria-activedescendant')
    $('.launcher-hints output').textContent=(results.length?selected+1:0)+' / '+results.length
  }
  function search(){
    const text=query.value.trim().toLowerCase(),words=text.split(/\s+/)
    clear.hidden=!query.value
    selected=offset=0
    results=text?entries.filter(item=>matches(item,text,words)).sort((a,b)=>
      a.rank-b.rank||Number(!!b.open)-Number(!!a.open)||a.label.localeCompare(b.label)):entries
    draw()
  }
  function open(item,fresh){
    if(!item)return
    const layout=layouts.findIndex(label=>label.toLowerCase()===item.id)
    if(layout>=0){values.deskLayout=layout+1;back();return}
    const routes={grid:'app_library',find:'quick_find',focus:'focus_mode',firefox:'browser',chrome:'browser',nautilus:'drawer'}
    const id=routes[item.id]||item.id
    if(!screens.has(id)){showDemo(item.label);return}
    go(id)
    if(fresh&&item.open)showDemo('New window')
  }
  function advance(step){
    if(!results.length)return
    selected=Math.max(0,Math.min(results.length-1,selected+step))
    offset=Math.min(selected,Math.max(offset,selected-rows+1))
    draw()
  }
  query.oninput=search
  clear.onclick=()=>{query.value='';search();query.focus()}
  list.onclick=e=>{
    const option=e.target.closest('[role=option]')
    if(option)open(results[option.getAttribute('aria-posinset')-1],false)
  }
  list.onwheel=e=>{
    if(!e.deltaY||content.scrollHeight>content.clientHeight)return
    e.preventDefault()
    advance(Math.sign(e.deltaY))
  }
  query.onkeydown=e=>{
    if(e.isComposing||e.ctrlKey||e.altKey||e.metaKey)return
    const step={ArrowDown:1,ArrowUp:-1,PageDown:rows,PageUp:-rows,Tab:e.shiftKey?-1:1}[e.key]
    if(e.key==='Tab'&&(selected+step<0||selected+step>=results.length))return
    if(!step&&e.key!=='Enter')return
    e.preventDefault()
    e.stopPropagation()
    if(!step){open(results[selected],e.shiftKey);return}
    advance(step)
  }
  search()
  query.focus({preventScroll:true})
}
