// The preview reads the same labels, keywords and link destinations as the game.
function settingsDestinations(launcher=false){
  return Object.entries(gameData.settingsDestinations).flatMap(([key,items])=>{
    const category=({desktop:'desktop_hud',hud:'island_hud'})[key]||key
    const [detail,symbol]=nativeTabs[category]
    const base={category,symbol,detail,tag:'Settings',rank:20,categories:['Tools']}
    const root={...base,detail:'Settings category',label:detail,rank:21,alias:key}
    return [root,...items.flatMap(([destination,label,terms,page,related=[]])=>{
      if(launcher&&page==='keys'||page==='tailscale'&&!values.tailscalePlugin)return []
      const route=destination==='OpenBluetooth'?'bluetooth':page==='stock_settings'?'config':page
      if(route&&(!screens.has(route)||!routeAvailable(route)))return []
      return [{...base,destination,label,terms:[terms,...related].join(' '),route}]
    })]
  })
}

function openSettingsDestination(item){
  const {category,destination,route,label}=item
  if(view==='launcher'){
    history.length=0
    go(category,true)
  }else navigate(cats.indexOf(category))
  if(!destination){heading.focus({preventScroll:true});return}
  if(route){
    // Give Back the same origin as the regular Settings link.
    const link=content.querySelector(`[data-go="${route}"]`)
    link?.focus({preventScroll:true})
    if(link)go(route,false,true,destination)
    return
  }
  const special={FrameLimit:'[data-do=fps]',ResetVolumes:'[data-act=resetAudio]',ReplayTutorial:'[data-go=tutorial]',
    AddCharacterRule:'[data-act="editCharacter:-1"]',InterfaceLanguage:'[data-pick=language]',GameVersion:'.game-update',
    SystemResources:'.settings-resources',QuitGame:'[data-do=quit]'}
  const control=content.querySelector(special[destination]||`[aria-label="${CSS.escape(label)}"]`)
  const target=control?.querySelector('[aria-pressed=true]')||control
  if(!target)return
  if(!target.matches('input,button'))target.tabIndex=-1
  if(!target.disabled)target.focus({preventScroll:true})
  target.scrollIntoView({block:'nearest'})
}

let settingsSearchResize
function setupSettingsSearch(){
  settingsSearchResize?.disconnect()
  $('#find-settings')?.remove()
  $('#search-back')?.remove()
  $('#search-summary')?.remove()
  $('#settings-query')?.remove()
  $('#settings-results')?.remove()
  if(guide||!isSettings())return
  const title='Search settings',tip=title+' · Ctrl + F'
  if(heading.firstChild?.nodeType===Node.TEXT_NODE){
    const caption=document.createElement('span')
    caption.textContent=heading.firstChild.textContent
    heading.firstChild.replaceWith(caption)
  }
  $('#close').insertAdjacentHTML('beforebegin',
    round('id="search-back" hidden','Back','back')+
    '<span id="search-summary" aria-live="polite" hidden></span>'+
    round('id="find-settings" data-tooltip="'+tip+'"',title,'find')+
    `<div id="settings-query"><input type="search" class="sink-text" id="settings-search" aria-label="${title}" placeholder="${title}"
      title="${tip}" aria-keyshortcuts="Control+f Meta+f" aria-controls="settings-results" autocomplete="off" spellcheck="false">
      <button id="settings-clear" aria-label="Clear search" hidden>${icon('close')}</button></div>`)
  content.insertAdjacentHTML('beforeend','<div id="settings-results" class="bay-page" aria-live="polite" hidden></div>')
  const button=$('#find-settings'),field=$('#settings-search'),results=$('#settings-results')
  const clear=$('#settings-clear'),header=button.parentElement,page=content.firstElementChild,entries=settingsDestinations()
  const back=$('#search-back'),summary=$('#search-summary')
  let offset=0,expanded=false
  function fit(){
    if(!field.isConnected)return
    const style=getComputedStyle(header)
    const width=header.clientWidth-parseFloat(style.paddingLeft)-parseFloat(style.paddingRight)
    const wide=width>=paintMetric('LIMIT')+paintMetric('PICKER')+paintMetric('ACTION')+3*paintMetric('SM')
    field.hidden=!wide&&!expanded&&document.activeElement!==field&&results.hidden
    field.title=document.activeElement===field||!results.hidden?'':tip
    back.hidden=results.hidden&&(wide||field.hidden)
    summary.hidden=!wide||results.hidden
    button.hidden=!field.hidden
  }
  function find(){
    const active=!!field.value.trim()
    clear.hidden=!field.value
    if(active===results.hidden){
      if(active)offset=content.scrollTop
      page.hidden=active
      results.hidden=!active
      const category=$('.rail [data-nav="'+index()+'"]')
      if(active)category?.removeAttribute('aria-current')
      else category?.setAttribute('aria-current','page')
      fit()
      if(!active)content.scrollTop=offset
      revealPage()
    }
    results.replaceChildren()
    if(!active)return
    const hits=rankLauncherItems(entries,field.value)
    summary.textContent='Search results · '+hits.length
    results.innerHTML=hits.map(({label,detail,symbol,route})=>settingsLink('',detail,label,symbol,route==='keys')).join('')||
      hint('No matching settings. Try another name.')
    Array.from(results.children).forEach((button,i)=>{
      if(!hits[i])return
      button.removeAttribute('data-go')
      button.onclick=()=>openSettingsDestination(hits[i])
    })
    content.scrollTop=0
  }
  button.onclick=()=>{
    const opening=field.hidden
    expanded=true
    fit()
    if(opening)revealPage(field)
    field.focus()
    field.select()
  }
  back.onclick=()=>{
    const returning=!back.hidden
    expanded=false
    field.value=''
    find()
    field.blur()
    fit()
    heading.focus({preventScroll:true})
    if(returning)revealPage(heading)
  }
  field.oninput=find
  field.onfocus=fit
  field.onblur=()=>queueMicrotask(fit)
  clear.onclick=()=>{field.value='';find();field.focus()}
  settingsSearchResize=new ResizeObserver(fit)
  settingsSearchResize.observe(header)
  fit()
}

document.addEventListener('keydown',event=>{
  const field=$('#settings-search')
  if(!field||event.isComposing||event.altKey||event.shiftKey||modal.open||flyout)return
  const results=$('#settings-results'),first=results.querySelector('button')
  if((event.ctrlKey||event.metaKey)&&event.key.toLowerCase()==='f'){
    if(!event.repeat)$('#find-settings').click()
  }else if(event.key==='Escape'&&(!results.hidden||event.target===field||!$('#search-back').hidden)){
    $('#search-back').click()
  }else if(event.target===field&&event.key==='Enter'){
    if(!event.repeat)first?.click()
  }else if(event.target===field&&first&&['ArrowDown','Tab'].includes(event.key))first.focus()
  else if(results.contains(event.target)&&['ArrowUp','ArrowDown','Home','End'].includes(event.key)){
    const list=Array.from(results.querySelectorAll('button'))
    const index=list.indexOf(event.target),last=list.length-1
    if(event.key==='ArrowUp'&&index===0){field.focus();field.select()}
    else list[({ArrowUp:index-1,ArrowDown:Math.min(last,index+1),Home:0,End:last})[event.key]]?.focus()
  }
  else return
  event.preventDefault()
  event.stopPropagation()
},true)
