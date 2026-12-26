const shortcutGroupStarts={launcher:'Desktop',terminal:'Apps',close:'Windows',save_width:'Resize',page_next:'Workspaces',
  system_panel:'System',bag:'Island',walk_left:'Movement',build_exit:'Build'}
const shortcutModifiers=['Win','Ctrl','Alt','Shift']
const shortcutPrefixes={windows:['Win'],alt:['Alt'],ctrl:['Ctrl'],ctrl_alt:['Ctrl','Alt']}
const shortcutPrefixNames={windows:'Windows',alt:'Alt',ctrl:'Ctrl',ctrl_alt:'Ctrl + Alt'}
const shortcutLabels={Escape:'Esc',Minus:'−',Equal:'=',BracketLeft:'[',BracketRight:']'}
const desktopShortcuts=new Map()
{
  let group='Desktop'
  for(const row of stockRows.filter(row=>row.section==='input.shortcuts')){
    group=shortcutGroupStarts[row.key]||group
    if(previewWsl&&['system_panel','sound','power','clock'].includes(row.key))continue
    const {titles,icons,groups}=gameData.desktopKeys
    desktopShortcuts.set(row.key,{...row,group,title:titles[row.key]||row.desc.replace(/\.$/,''),symbol:icons[row.key]||groups[group]})
  }
}
const shortcutChanges=new Map()
let shortcutPrefix='',shortcutReference=false,openingShortcutReference=false,ctrlAltAlias=true
const prefixChoice=()=>shortcutPrefix||appliedStock('input.super_key')
const usesCtrlAltAlias=()=>appliedStock('input.ctrl_alt_alias')==='on'||appliedStock('input.ctrl_alt_alias')==='auto'&&ctrlAltAlias

function translateDesktopChord(chord){
  const parts=chord.split('+').map(part=>part.trim()).filter(Boolean)
  const key=parts.pop()
  const pressed=new Set(parts.map(part=>part==='Super'?'Win':part))
  const prefix=shortcutPrefixes[prefixChoice()]||shortcutPrefixes.windows
  const logical=pressed.has('Win'),physical=prefix.every(part=>pressed.has(part))
  if(logical!==physical&&!(prefix.length===2&&pressed.has('Ctrl')!==pressed.has('Alt'))){
    if(logical){pressed.delete('Win');prefix.forEach(part=>pressed.add(part))}
    else{prefix.forEach(part=>pressed.delete(part));pressed.add('Win')}
  }
  return [...shortcutModifiers.filter(part=>pressed.has(part)),key].join('+')
}
function desktopBaseBinding(id){
  const row=desktopShortcuts.get(id)
  return row?shortcutChanges.get(id)??appliedStock(row.path):'off'
}
function desktopBinding(id){
  const base=desktopBaseBinding(id)
  if(!replacedAppActions.has(id))return base
  const chord=normalizeAppKey(translateDesktopChord(base))
  const reserved=replacedAppActions.get(id)||chord
  return reserved===chord&&[...appLaunchShortcuts.values()].includes(reserved)?'off':base
}
function desktopKeyLabel(id){
  const binding=desktopBinding(id)
  return binding==='off'?'Unassigned':translateDesktopChord(binding).split('+').map(part=>shortcutLabels[part]||part).join(' + ')
}
const desktopKeyHint=id=>desktopBinding(id)==='off'?'':desktopKeyLabel(id)
function eventDesktopChord(event,key){
  return [event.metaKey?'Win':'',event.ctrlKey?'Ctrl':'',event.altKey?'Alt':'',event.shiftKey?'Shift':'',key].filter(Boolean).join('+')
}
function eventShortcutKey(event){
  const keys={' ':'Space',ArrowLeft:'Left',ArrowRight:'Right',ArrowUp:'Up',ArrowDown:'Down','-':'Minus','=':'Equal',
    '+':'Equal','[':'BracketLeft',']':'BracketRight','/':'Slash'}
  if(/^Digit[0-9]$/.test(event.code))return event.code.at(-1)
  return keys[event.key]||(event.key?.length===1?event.key.toUpperCase():event.key)
}

function keyboardShortcutsPage(){
  if(shortcutReference)return shortcutReferencePage()
  const filter=(id,label)=>`<label>${label}<button id="${id}" class="field" aria-haspopup="listbox" aria-controls="option-list" aria-expanded="false"><span></span>${icon('down')}</button></label>`
  return `<section class="shortcut-editor shortcut-editable" aria-label="Keyboard shortcuts"
    style="--shortcut-selection:${gameplayColor('sea')};--shortcut-keycap-size:${gameData.paint.metrics.MINI[1]}px;--shortcut-rows:${gameData.desktopKeys.page}">
    <header class="shortcut-head">${icon('keyboard')}<h2>Keyboard shortcuts</h2><span>Super key</span>
      <div class="shortcut-prefixes" aria-label="Super key" role="group"></div>
      ${round('data-act="back" title="Close shortcuts · Esc"','Close shortcuts · Esc','close')}</header>
    <div class="shortcut-filters">${filter('shortcut-group','Shortcut group')}${filter('shortcut-prefix','Super key')}</div>
    <div class="shortcut-columns"><nav class="shortcut-groups" aria-label="Shortcut group"></nav><div class="shortcut-list-column">
      <div class="shortcut-search"><input class="sink-text" id="keys-query" type="search" aria-label="Search actions or keys" placeholder="Search actions or keys, like browser or Win + Shift" autocomplete="off" role="combobox" aria-controls="keys-results" aria-expanded="true">
      ${round('data-clear-key-query hidden','Clear search','close')}</div>
      <div class="shortcut-results" id="keys-results" role="listbox" aria-label="Keyboard shortcuts"></div>
      <div class="shortcut-paging"><output aria-live="polite"></output>${round('data-keys-page="-1" title="Previous page · Page Up"','Previous page · Page Up','left')}${round('data-keys-page="1" title="Next page · Page Down"','Next page · Page Down','right')}</div>
    </div></div>
    <footer class="shortcut-foot">${icon('edit')}<span role="status">Choose a shortcut to change it. Use ↑ ↓ to browse and Enter to edit.</span>
      ${button('Restore defaults','data-keys-reset aria-label="Restore defaults" title="Restore defaults"','reload')}</footer>
  </section>`
}

function setupKeyboardShortcuts(){
  if(shortcutReference){setupShortcutReference();return}
  const query=$('#keys-query'),editor=query.closest('.shortcut-editor'),list=$('#keys-results')
  const groups=editor.querySelector('.shortcut-groups'),prefixes=editor.querySelector('.shortcut-prefixes')
  const output=editor.querySelector('output'),footer=editor.querySelector('footer [role=status]')
  const clear=editor.querySelector('[data-clear-key-query]')
  const prev=editor.querySelector('[data-keys-page="-1"]'),next=editor.querySelector('[data-keys-page="1"]')
  const groupPicker=$('#shortcut-group'),prefixPicker=$('#shortcut-prefix')
  const reset=editor.querySelector('[data-keys-reset]'),pager=editor.querySelector('.shortcut-paging')
  const groupsByName={'All shortcuts':'list',...gameData.desktopKeys.groups}
  let group='All shortcuts',match=[],selected=0,rows=gameData.desktopKeys.page

  function draw(){
    const first=selected-selected%rows,end=Math.min(first+rows,match.length)
    const display=match.slice(first,end).map(({key,title,group,symbol},index)=>{
      const label=desktopKeyLabel(key),custom=shortcutChanges.has(key)
      const keys=label==='Unassigned'?`<small>${label}</small>`:label.split(' + ').map(part=>`<kbd>${esc(part)}</kbd>`).join('')
      return `<button class="chunk" id="shortcut-${key}" data-key-binding="${key}" tabindex="-1" role="option" aria-selected="${first+index===selected}"
          title="${esc(title+' · '+group+' · Change shortcut')}" aria-label="${esc(title+' · '+label)}">
        ${icon(symbol)}<span>${esc(title)}</span>${custom?'<small class="shortcut-edited">Edited</small>':''}<span class="shortcut-chord">${keys}</span></button>`
    }).join('')
    list.innerHTML=display||`<div class="shortcut-empty">${hint(group==='Customized'?'No custom shortcuts yet':'No matching shortcuts')}${button('Show all shortcuts','data-key-group="All shortcuts"','list')}</div>`
    list.scrollTop=0
    const current=match[selected]
    if(current)query.setAttribute('aria-activedescendant','shortcut-'+current.key)
    else query.removeAttribute('aria-activedescendant')
    const summary=match.length?`${first+1} – ${end} of ${match.length}`:'0 results'
    output.value=match.length&&editor.classList.contains('stacked')?`${first+1}–${end} / ${match.length}`:summary
    output.setAttribute('aria-label',summary)
    prev.disabled=first===0
    next.disabled=end===match.length
  }
  function search(keep=false){
    clear.hidden=!query.value
    groupPicker.querySelector('span').textContent=group
    groupPicker.setAttribute('aria-label','Shortcut group, '+group)
    const superKey=shortcutPrefixNames[prefixChoice()]
    prefixPicker.querySelector('span').textContent=superKey
    prefixPicker.setAttribute('aria-label','Super key, '+superKey)
    groups.innerHTML=Object.entries(groupsByName).map(([name,symbol])=>
      `<button type="button" class="chunk" data-key-group="${esc(name)}" aria-pressed="${group===name}">${glyph(symbol)}${esc(name)}${categoryBookmark()}</button>`).join('')
    prefixes.innerHTML=Object.entries(shortcutPrefixNames).map(([key,name])=>button(name,
      `data-super="${key}" aria-pressed="${prefixChoice()===key}" title="${key==='windows'?'Use the Windows logo key for Super':'Swap Windows and '+name+' across shortcuts'}"`)).join('')
    const terms=query.value.toLowerCase().replaceAll('windows key','win').replaceAll('super',shortcutPrefixNames[prefixChoice()].toLowerCase().replace('windows','win')).split(/[\s+]+/).filter(Boolean)
    match=[...desktopShortcuts.values()].filter(row=>{
      if(!routeAvailable(row.key==='capture'?'camera':row.key))return false
      if(group==='Customized'?!shortcutChanges.has(row.key):group!=='All shortcuts'&&row.group!==group)return false
      const words=(row.group+' '+row.title+' '+desktopKeyLabel(row.key)).toLowerCase()
      return terms.every(term=>words.includes(term))
    })
    selected=keep?Math.min(selected,Math.max(0,match.length-1)):0
    draw()
  }
  function move(step){
    if(!match.length)return
    selected=bound(selected+step,0,match.length-1)
    draw()
    query.focus({preventScroll:true})
    list.querySelector('[aria-selected=true]')?.scrollIntoView({block:'nearest'})
  }
  function refresh(message){
    search(true)
    footer.textContent=message
    if(editor.classList.contains('compact'))toast(message)
    query.focus({preventScroll:true})
  }
  function chooseGroup(name){
    group=name
    query.value=''
    search()
    query.focus({preventScroll:true})
  }
  function choosePrefix(prefix){
    if(prefix===prefixChoice())return
    shortcutPrefix=prefix
    refresh(`Super now uses ${shortcutPrefixNames[prefix]}. The key labels show your new combinations.`)
  }
  editor.onclick=e=>{
    const control=e.target.closest('button')
    if(!control)return
    const {keyBinding,keyGroup,super:prefix,keysPage}=control.dataset
    if(keyBinding)recordDesktopShortcut(desktopShortcuts.get(keyBinding),refresh)
    if(keyGroup)chooseGroup(keyGroup)
    if(control===groupPicker){
      const names=Object.keys(groupsByName)
      openOptions(control,'Shortcut group',names,names.indexOf(group),i=>chooseGroup(names[i]),Object.values(groupsByName).map(symbol=>icon(symbol)))
    }
    if(control===prefixPicker){
      const keys=Object.keys(shortcutPrefixNames)
      openOptions(control,'Super key',Object.values(shortcutPrefixNames),keys.indexOf(prefixChoice()),i=>choosePrefix(keys[i]))
    }
    if(control===clear){query.value='';query.oninput();query.focus({preventScroll:true})}
    if(prefix)choosePrefix(prefix)
    if(keysPage)move(Number(keysPage)*rows)
    if(control.hasAttribute('data-keys-reset'))resetDesktopShortcuts(refresh)
  }
  query.oninput=()=>{group='All shortcuts';search()}
  query.onkeydown=e=>{
    if(e.altKey||e.ctrlKey||e.metaKey||e.shiftKey||e.isComposing)return
    const step={ArrowUp:-1,ArrowDown:1,PageUp:-rows,PageDown:rows}[e.key]
    if(step){e.preventDefault();e.stopPropagation();move(step)}
    if(e.key==='Enter'&&match[selected]&&!e.repeat){e.preventDefault();e.stopPropagation();recordDesktopShortcut(match[selected],refresh)}
  }
  list.onwheel=e=>{
    if(list.scrollHeight<=list.clientHeight&&e.deltaY){
      e.preventDefault();move(Math.sign(e.deltaY)*rows)
    }
  }
  function fit(){
    if(!editor.isConnected)return
    const maxRows=gameData.desktopKeys.page
    editor.style.setProperty('--shortcut-rows',maxRows)
    const narrow=book.clientWidth+2*paintMetric('SELECT')<paintMetric('BOOK_WIDE_WIDTH')
    // Measure a full page before choosing the compact layout. Keep the same
    // space for filtered results so typing never moves the search or pager.
    const wasStacked=editor.classList.contains('stacked')
    editor.classList.remove('compact','stacked')
    editor.style.removeProperty('--shortcut-height')
    const compact=narrow||content.scrollHeight>content.clientHeight+1
    editor.classList.toggle('compact',compact)
    const stacked=editor.clientWidth<2*paintMetric('WIDE')
    editor.classList.toggle('stacked',stacked)
    const height=paintMetric(stacked?'ROW_MD':'ACTION')
    editor.style.setProperty('--shortcut-height',height+'px')
    const parent=compact?pager:footer.parentElement
    if(reset.parentElement!==parent){
      reset.className=compact?'round':'chunk'
      reset.innerHTML=icon('reload')+(compact?'':'Restore defaults')
      parent.append(reset)
    }
    query.placeholder=compact?'Search actions or keys':'Search actions or keys, like browser or Win + Shift'
    const overflow=Math.max(0,content.scrollHeight-content.clientHeight)
    const count=Math.max(1,maxRows-Math.ceil(overflow/(height+paintMetric('XS'))))
    editor.style.setProperty('--shortcut-rows',count)
    if(rows!==count||stacked!==wasStacked){rows=count;draw()}
  }
  search()
  editor.addEventListener('fit',fit)
  fit()
  requestAnimationFrame(fit)
  query.focus({preventScroll:true})
}

window.addEventListener('resize',()=>requestAnimationFrame(()=>$('.shortcut-editable')?.dispatchEvent(new Event('fit'))))

function shortcutReferencePage(){
  return `<section class="shortcut-editor shortcut-reference" aria-label="Keyboard shortcuts">
    <header class="shortcut-head">${icon('keyboard')}<h2>Keyboard shortcuts</h2>
      ${button('Use Ctrl + Alt '+(usesCtrlAltAlias()?'On':'Off'),`id="shortcut-alias" data-tooltip="Use Ctrl + left Alt in place of Super when the host intercepts shortcuts." aria-pressed="${usesCtrlAltAlias()}" ${appliedStock('input.ctrl_alt_alias')==='auto'?'':'disabled'}`)}
      ${round('data-act="back"','Dismiss · Esc','close')}</header>
    <input id="keys-query" class="sink-text" type="search" autocomplete="off" aria-label="Filter by shortcut or action" placeholder="Filter by shortcut or action" role="combobox" aria-controls="keys-results" aria-expanded="true">
    <div class="shortcut-results" id="keys-results" role="listbox" aria-label="Keyboard shortcuts"></div>
    <output aria-live="polite"></output></section>`
}

function setupShortcutReference(){
  const page=$('.shortcut-reference'),query=$('#keys-query'),list=$('#keys-results'),output=page.querySelector('output')
  const rows=gameData.desktopKeys.referenceRows
  const entries=gameData.desktopKeys.reference.map(([title,keys,unprefixed])=>[title,unprefixed?keys:'Super + '+keys])
  let selected=0,first=0,results=[]
  function draw(){
    list.innerHTML=results.slice(first,first+rows).map(([title,keys],index)=>
      `<div id="shortcut-reference-${first+index}" class="shortcut-reference-row" role="option" aria-selected="${first+index===selected}"
        data-tooltip="${esc(title)}"><b>${esc(title)}</b><small>${esc(keys)}</small></div>`).join('')||hint('No matches. Try a shorter name.')
    if(results.length)query.setAttribute('aria-activedescendant','shortcut-reference-'+selected)
    else query.removeAttribute('aria-activedescendant')
    const tip=usesCtrlAltAlias()?'Ctrl + Alt can replace Super. Ctrl + Alt + / opens this list.':'Super is the Windows or Command key.'
    output.value=`${results.length?selected+1:0} / ${results.length}     ${tip}`
  }
  query.oninput=()=>{
    const terms=query.value.toLowerCase().trim().split(/\s+/)
    results=entries.filter(row=>terms.every(term=>row.join(' ').toLowerCase().includes(term)))
    selected=first=0
    draw()
  }
  const move=step=>{
    selected=bound(selected+step,0,Math.max(0,results.length-1))
    if(selected<first||selected>=first+rows)first=bound(selected-(step>0?rows-1:0),0,Math.max(0,results.length-rows))
    draw()
  }
  query.onkeydown=event=>{
    if(event.metaKey||event.altKey||event.ctrlKey||event.isComposing)return
    const step={ArrowUp:-1,ArrowDown:1,PageUp:-rows,PageDown:rows,Tab:event.shiftKey?-1:1}[event.key]
    if(step){event.preventDefault();event.stopPropagation();move(step)}
  }
  list.addEventListener('wheel',event=>{event.preventDefault();move(Math.sign(event.deltaY))},{passive:false})
  $('#shortcut-alias').onclick=()=>{ctrlAltAlias=!ctrlAltAlias;redraw()}
  query.oninput()
  query.focus({preventScroll:true})
}

function desktopShortcutDialog(title,markup){
  const dialog=document.createElement('dialog')
  dialog.id='key-recording'
  dialog.style.setProperty('--shortcut-dialog-width',(paintMetric('LIMIT')+paintMetric('PICKER'))+'px')
  dialog.setAttribute('aria-label',title)
  dialog.innerHTML=`<header class="shortcut-dialog-head">${icon('keyboard')}<h2>${esc(title)}</h2>${round('data-close-binding','Cancel · Esc','close')}</header>${markup}`
  dialog.querySelector('[data-close-binding]').onclick=()=>dialog.close()
  dialog.addEventListener('close',()=>{dialog.remove();$('#keys-query')?.focus({preventScroll:true})},{once:true})
  dialog.addEventListener('keydown',event=>event.stopPropagation())
  body.append(dialog)
  dialog.showModal()
  return dialog
}

function recordDesktopShortcut(row,refresh){
  const mouse=['drag','size','wheel_next','wheel_prev'].includes(row.key)
  const wheel=row.key.startsWith('wheel_')
  const prompt=mouse?(wheel?'Hold a modifier and scroll up or down.':'Hold a modifier and click the left or right mouse button.'):
    row.group==='Movement'?'Press one key without modifiers. Esc cancels.':'Press the new shortcut. Esc cancels.'
  const dialog=desktopShortcutDialog(row.title,`<div class="shortcut-current"><span>Current shortcut</span><b>${esc(desktopKeyLabel(row.key))}</b></div>
    <p class="shortcut-record-prompt" aria-live="polite" tabindex="-1">${prompt}</p>
    <div class="actions" data-binding-actions>${button('Unassign','data-unassign-binding','minus')}${button('Default',`data-default-binding title="${esc(row.initial)}"`,'reload')}</div>
    <div class="actions" data-binding-conflict hidden>${button('Cancel','data-cancel-conflict','','cancel')}${button('Replace','data-replace-binding','check','danger')}</div>`)
  const message=dialog.querySelector('.shortcut-record-prompt'),decision=dialog.querySelector('[data-binding-conflict]')
  const cancel=dialog.querySelector('[data-cancel-conflict]'),replace=dialog.querySelector('[data-replace-binding]')
  message.focus({preventScroll:true})
  let pending='off',conflicts=[]
  const record=(chord,others=[])=>{
    for(const other of others)shortcutChanges.set(other.key,'off')
    if(chord!=='off'){
      replacedAppActions.delete(row.key)
      if(row.group!=='Build'){
        for(const [id,key] of appLaunchShortcuts)if(key===normalizeAppKey(translateDesktopChord(chord)))appLaunchShortcuts.delete(id)
      }
      persistAppKeys()
    }
    if(chord===appliedStock(row.path))shortcutChanges.delete(row.key)
    else shortcutChanges.set(row.key,chord)
    dialog.close()
    refresh(`${row.title} · ${desktopKeyLabel(row.key)}`)
  }
  const inBuild=id=>['fullscreen','desktop_fullscreen','quick_find','lock','screenshot','keys'].includes(id)||/^(walk|arrow)_/.test(id)
  const propose=chord=>{
    pending=chord
    conflicts=chord==='off'?[]:[...desktopShortcuts.values()].filter(other=>other.key!==row.key&&
      (other.group==='Build'&&row.group==='Build'||other.group!=='Build'&&row.group!=='Build'||
       (row.group==='Build'?inBuild(other.key):inBuild(row.key)))&&desktopBinding(other.key)!=='off'&&
       translateDesktopChord(desktopBinding(other.key))===translateDesktopChord(chord))
    const names=conflicts.map(other=>other.title)
    const app=row.group!=='Build'&&[...appLaunchShortcuts].find(([,key])=>key===normalizeAppKey(translateDesktopChord(chord)))?.[0]
    if(app)names.push(launcherEntries().find(item=>item.app===app)?.label||app)
    if(!names.length){record(chord);return}
    message.textContent=`${translateDesktopChord(chord).split('+').join(' + ')} is already assigned. Replace will remove this shortcut from ${names.map(name=>'“'+name+'”').join(', ')}.`
    dialog.querySelector('[data-binding-actions]').hidden=true
    decision.hidden=false
    cancel.focus({preventScroll:true,focusVisible:true})
  }
  dialog.querySelector('[data-unassign-binding]').onclick=()=>record('off')
  dialog.querySelector('[data-default-binding]').onclick=()=>propose(appliedStock(row.path))
  cancel.onclick=()=>dialog.close()
  replace.onclick=()=>record(pending,conflicts)
  dialog.onkeydown=e=>{
    const buttonPress=['Enter',' '].includes(e.key)&&e.target.matches('button')&&!(e.ctrlKey||e.metaKey||e.altKey||e.shiftKey)
    if(e.key==='Escape'||e.key==='Tab'||buttonPress||e.isComposing||e.getModifierState('AltGraph'))return
    if(!decision.hidden){e.preventDefault();return}
    if(mouse||['Shift','Control','Alt','Meta','Unidentified'].includes(e.key))return
    e.preventDefault()
    if(row.group==='Movement'&&(e.ctrlKey||e.metaKey||e.altKey||e.shiftKey))return
    propose(translateDesktopChord(eventDesktopChord(e,eventShortcutKey(e))))
  }
  const mouseChord=(e,key)=>{
    if(!decision.hidden||!(e.ctrlKey||e.metaKey||e.altKey||e.shiftKey)||e.target.closest('button'))return
    e.preventDefault()
    propose(translateDesktopChord(eventDesktopChord(e,key)))
  }
  if(mouse&&wheel)dialog.addEventListener('wheel',e=>mouseChord(e,e.deltaY<0?'Wheel up':'Wheel down'),{passive:false})
  if(mouse&&!wheel){
    dialog.onpointerdown=e=>{if([0,2].includes(e.button))mouseChord(e,e.button===0?'Left drag':'Right drag')}
    dialog.oncontextmenu=e=>e.preventDefault()
  }
}

function resetDesktopShortcuts(refresh){
  const dialog=desktopShortcutDialog('Restore all keyboard shortcuts?',hint('This clears your custom shortcuts and restores the configured defaults, including the Super key.')+
    actions(button('Cancel','data-cancel-reset','','cancel'),button('Restore defaults','data-confirm-reset','reload','danger')))
  dialog.classList.add('shortcut-reset')
  dialog.querySelector('[data-cancel-reset]').onclick=()=>dialog.close()
  dialog.querySelector('[data-confirm-reset]').onclick=()=>{
    shortcutChanges.clear()
    persistAppKeys()
    shortcutPrefix=''
    dialog.close()
    refresh('Default shortcuts restored.')
  }
  dialog.querySelector('[data-cancel-reset]').focus()
}
