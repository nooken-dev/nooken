// Stock settings are a typed, session-only draft. Always keep the literal and the help from the source.
const stockEnums={...gameData.choices,'preferences.display.quality':[-1,0,1,2,3]}
const indexLabels=gameData.indices
for(const [path,names] of Object.entries(indexLabels))stockEnums[path]??=names.map((_,i)=>i)
const stockHex=/^#?(?:[0-9a-f]{6}|[0-9a-f]{8})$/i
const stockRows=config.map(([section,key,raw,desc,file],i)=>{
  const path=section+'.'+key,initial=JSON.parse(raw),options=stockEnums[path]
  const firstFloat=typeof initial?.[0]==='number'&&/[.eE]/.test(raw.slice(1).split(',')[0])
  const kind=path==='preferences.agents.agent_characters'?'characters':options?'enum':
    Array.isArray(initial)?(initial.length===3&&firstFloat?'rgb':'list'):
    typeof initial==='string'&&(stockHex.test(initial)||initial.startsWith('$')||path==='desktop.windows.border_color')?'color':typeof initial
  const ints=typeof initial==='number'?!/[.eE]/.test(raw):kind==='list'&&typeof initial[0]==='number'&&!firstFloat
  const labels=indexLabels[path]?.map((label,j)=>options[j]+' · '+label)||options?.map(option=>
    String(option).split('_').filter(Boolean).map(word=>word[0].toUpperCase()+word.slice(1)).join(' '))
  return {i,section,key,raw,desc,file,path,initial,kind,ints,options,labels}
})
const stockByPath=new Map(stockRows.map(r=>[r.path,r]))
const windowGroups=new Map(Object.entries(gameData.windowGroups).flatMap(([group,keys])=>keys.map(key=>[key,group])))
const windowFields=stockRows.filter(r=>['desktop.windows','desktop.layout'].includes(r.section))
const windowRows=[...windowGroups.keys()].flatMap(key=>windowFields.filter(r=>r.key===key))
  .concat(windowFields.filter(r=>!windowGroups.has(r.key)))
const desktopStockScopes={window_appearance_stock:windowRows,window_settings_stock:windowFields,dock_settings_stock:stockRows.filter(r=>r.section==='desktop.dock')}
const isWindowStock=()=>view==='window_settings_stock'||view==='window_appearance_stock'
const stockScope=()=>desktopStockScopes[view]||stockRows
const inStockScope=r=>stockScope().includes(r)
const stockScroller=()=>$('#desktop-stock-scroll')||content
const colorNames=new Map(stockRows.filter(r=>r.section==='ui.colors').map(r=>['$'+r.key,r]).sort(([a],[b])=>a.localeCompare(b)))
const stockDraft=new Map()
const stockApplied=new Map()
function appliedStock(path){
  const row=stockByPath.get(path)
  return stockApplied.get(row.i)??row.initial
}
function windowValue(key,overrides=stockDraft){
  const row=stockByPath.get('desktop.windows.'+key)||stockByPath.get('desktop.layout.'+key)
  return overrides.get(row.i)??activeInterface()?.layout.window?.[key]??row.initial
}
const currentValue=r=>stockDraft.has(r.i)?stockDraft.get(r.i):r.initial
const hasRestorableFields=()=>[...stockDraft.keys()].some(i=>inStockScope(stockRows[i]))
const charField=stockByPath.get('preferences.agents.agent_characters')
const variableAllowed=r=>r.section.startsWith('ui.')||r.path==='desktop.windows.border_color'
const asHex=n=>bound(Math.round(n),0,255).toString(16).padStart(2,'0')
const linearToByte=x=>255*(x<=.0031308?12.92*x:1.055*x**(1/2.4)-.055)
const byteToLinear=x=>+(x<=.04045?x/12.92:((x+.055)/1.055)**2.4).toFixed(5)
const parseHex=s=>s.replace(/^#/,'').match(/../g).map(hex=>parseInt(hex,16))
function resolveStockColor(r,value=currentValue(r)){
  if(Array.isArray(value))return '#'+value.map(n=>asHex(linearToByte(n))).join('')
  if(r.path==='desktop.windows.border_color'){
    if(value==='accent')return gameplayColor('active')
    if(value==='palette')value=currentValue(stockByPath.get('ui.palette.shared.desktop.window_border'))
  }
  if(value.startsWith('$')){
    const visited=new Set([r.i])
    while(value.startsWith('$')){
      const ref=colorNames.get(value)
      if(!ref||visited.has(ref.i))return ''
      visited.add(ref.i);value=currentValue(ref)
    }
  }
  return stockHex.test(value)?'#'+value.replace(/^#/,''):''
}
function noteDraft(r,value){
  if(JSON.stringify(r.initial)===JSON.stringify(value))stockDraft.delete(r.i)
  else stockDraft.set(r.i,value)
}
const stockSearch=r=>r.path+' '+r.file+' '+r.key.replaceAll('_',' ')+' '+r.desc+' '+r.raw+' '+JSON.stringify(currentValue(r))
const stockInput=(r,v,index=-1,label='',props='')=>{
  const number=typeof v==='number',num=number?`type="number" step="${r.ints?'1':'any'}" inputmode="${r.ints?'numeric':'decimal'}"`:'type="text"'
  const id='value-'+r.i+'-'+(index+1)
  return `<input id="${id}" class="sink-text" ${num} data-stock-input="${index}" value="${esc(number&&index<0&&!stockDraft.has(r.i)?r.raw:v)}" autocomplete="off" autocapitalize="off" spellcheck="false" aria-label="${esc(r.key+(label?' '+label:''))}" aria-describedby="desc-${r.i}" ${props}>`
}
const chipColor=color=>`<i class="stock-chip" style="--swatch:${color}"></i>`
function stockBounds(r){
  if(r.path==='preferences.display.frame_limit')return [0,240]
  if(r.section==='ui.metrics')return Object.values(gameData.paint.metrics).find(([key])=>key===r.key)?.slice(2,4)
  if(r.kind!=='number'&&!(r.kind==='list'&&!r.ints&&typeof r.initial[0]==='number'))return null
  const range=r.desc.match(/(?:^|[^\d.−-])(-?\d+(?:\.\d+)?)(?:–| to )(-?\d+(?:\.\d+)?)(?![\d.]\d)/)
  if(!range)return null
  const min=Number(range[1]),max=Number(range[2])
  return min<max&&[r.initial].flat().every(value=>min<=value&&value<=max)?[min,max]:null
}
function stockControl(r){
  const v=currentValue(r),label=esc(r.key)
  if(r.kind==='boolean')return `<button class="switch" role="switch" data-stock-bool aria-label="${label}" aria-checked="${v}">${v?'On':'Off'}</button>`
  if(r.kind==='enum')return `<button class="field" data-stock-enum aria-label="${label}" aria-haspopup="listbox" aria-expanded="false"><span>${esc(r.labels[r.options.indexOf(v)])}</span>${icon('down')}</button>`
  if(r.kind==='characters')return `<div class="stock-rules">${rulesList()}</div>`
  if(r.kind==='color'||r.kind==='rgb'){
    const color=resolveStockColor(r)
    const swatch=`<button class="round stock-swatch" aria-label="Pick color for ${label}" aria-haspopup="dialog" aria-expanded="false" title="${color}">${chipColor(color)}</button>`
    if(r.kind==='rgb')return swatch+v.map((n,j)=>`<label class="rgb-part"><span>${'RGB'[j]}</span>${stockInput(r,n,j,'RGB'[j],'min="0" max="'+(r.key==='marker_inlay'?2:1)+'"')}</label>`).join('')
    return swatch+stockInput(r,v,-1,'',variableAllowed(r)?'role="combobox" aria-description="Type $ to choose a color variable" aria-haspopup="listbox" aria-controls="stock-vars" aria-autocomplete="list" aria-expanded="false"':'')
  }
  if(r.kind==='list'){
    const rates=r.path==='media.playback.rates'
    const dynamic=rates||typeof r.initial[0]==='string'||!r.initial.length
    const max=rates?16:r.section==='preferences.hud_shortcuts'?(r.key==='top'?16:24):Infinity
    const bounds=rates?[.25,3]:stockBounds(r)
    const limits=bounds?`min="${bounds[0]}" max="${bounds[1]}"`:''
    return v.map((n,j)=>`<label class="stock-part"><span>${j+1}</span>${stockInput(r,n,j,'item '+(j+1),limits)}${dynamic?round('data-cut="'+j+'"'+(rates&&v.length===1?' disabled':''),'Remove item '+(j+1),'minus'):''}</label>`).join('')+
      (dynamic?button('Add item','data-stock-add'+(v.length>=max?' disabled':''),'plus'):'')
  }
  const range=stockBounds(r)
  const limits=range?`min="${range[0]}" max="${range[1]}"`:''
  return stockInput(r,v,-1,'',limits)
}
function pendingChanges(){
  const keys=new Set([...stockDraft.keys(),...stockApplied.keys()])
  return [...keys].filter(i=>inStockScope(stockRows[i])&&JSON.stringify(stockDraft.get(i))!==JSON.stringify(stockApplied.get(i)))
}
function countChanges(count){
  if(count)return count+' pending'
  return desktopStockScopes[view]?'Island defaults · Saved preferences and manual overrides take priority.':stockScope().length.toLocaleString('en-US')+' fields'
}
function stockPage(){
  const count=pendingChanges().length,rows=stockScope(),scoped=!!desktopStockScopes[view]
  const query=`<div class="bay-search">${icon('find')}<div class="stock-search-field">
    <input class="sink-text" type="search" data-filter="stock" placeholder="Find a field, value or file" aria-label="Find a field, value or configuration file" autocomplete="off">
    <button type="button" id="stock-search-clear" aria-label="Clear search" hidden>${icon('close')}</button>
  </div></div>`
  const header=`<div class="bay-sticky stock-top">${query}
    <div><span id="stock-count" role="status">${countChanges(count)}</span>${scoped?'':'<span class="stock-info">Preview only · Reload to reset</span>'}</div></div>`
  const results=`<div id="stock-results" data-page="0">${stockResults(rows,0)}</div>`
  const pager=`<div class="stock-pager">${round('id="stock-prev" disabled','Previous page','left')}
      <span id="stock-range" role="status">${stockRange(rows,0)}</span>
      ${round('id="stock-next"'+(rows.length<=gameData.stockPageSize?' disabled':''),'Next page','right')}
      ${round('id="stock-clear"'+(hasRestorableFields()?'':' disabled'),'Restore stock values','undo')}
      ${button('Apply','id="stock-apply"'+(count?'':' disabled'),'check','primary')}</div>`
  return scoped?`<div class="desktop-stock">${header}<div id="desktop-stock-scroll">${results}</div>${pager}</div>`:header+results+pager
}
function stockRange(rows,page){
  const size=gameData.stockPageSize,start=page*size
  return rows.length?`${start+1}–${Math.min(start+size,rows.length)} / ${rows.length}`:'0 fields'
}
function stockResults(rows,page){
  if(!rows.length)return hint('No matching settings. Try a different field, file or value.')
  const start=page*gameData.stockPageSize
  const sections=[]
  for(const r of rows.slice(start,start+gameData.stockPageSize)){
    const group=(isWindowStock()&&windowGroups.get(r.key))||r.section
    if(sections.at(-1)?.[0]!==group)sections.push([group,[]])
    sections.at(-1)[1].push(r)
  }
  return sections.map(([section,rows])=>`<section class="bay-card stock-section" data-cluster><header><h3>${esc(isWindowStock()?gameData.windowSections[section]||section:section)}</h3>${hint(rows[0].file)}</header>${rows.map(row=>stockMarkup(row)).join('')}</section>`).join('')
}
function renderStockResults(query,page=0){
  const term=query.trim().toLowerCase(),target=$('#stock-results')
  $('#stock-search-clear').hidden=!query
  const scope=stockScope(), rows=term?scope.filter(r=>stockSearch(r).toLowerCase().includes(term)):scope
  const last=Math.max(0,Math.ceil(rows.length/gameData.stockPageSize)-1)
  page=Math.min(last,Math.max(0,page))
  target.dataset.page=page
  target.innerHTML=stockResults(rows,page)
  $('#stock-range').textContent=stockRange(rows,page)
  $('#stock-prev').disabled=!page
  $('#stock-next').disabled=page===last
  stockSummary()
  const scroller=stockScroller()
  scroller.scrollTop=0
  if((term||page)&&target.previousElementSibling?.classList.contains('window-example'))
    scroller.scrollTop=target.getBoundingClientRect().top-scroller.getBoundingClientRect().top
}
function stockSummary(){
  if(!$('#stock-count'))return
  const count=pendingChanges().length
  const invalid=content.querySelector('.stock-error:not([hidden]),[data-completing]')
  $('#stock-count').textContent=invalid?'Check the highlighted value.':countChanges(count)
  $('#stock-apply').disabled=!!invalid||!count
  $('#stock-clear').disabled=!hasRestorableFields()
}
function stockMarkup(r){
  const inWindowStyle=isWindowStock()
  const label=inWindowStyle?gameData.windowLabels[r.key]||r.key:r.key
  const desc=r.desc&&!(inWindowStyle&&windowGroups.has(r.key))
  const range=inWindowStyle&&stockBounds(r)
  let slider=''
  if(range){
    const [min,max]=range, value=currentValue(r)
    slider=`<div class="range" style="--fraction:${(value-min)/(max-min)}"><input type="range" data-stock-slider min="${min}" max="${max}" step="${max<=1?.01:1}" value="${value}" aria-label="${esc(label)}"></div>`
  }
  return `<div class="bay-setting stock-item stock-${r.kind}" data-stock="${r.i}" data-path="${esc(r.path)}" data-search="${esc(stockSearch(r))}">
    <div class="stock-line"><div class="stock-key"><b title="${esc(r.path+(r.desc?'\n'+r.desc:''))}">${esc(label)}</b><button data-stock-reset aria-label="Restore default for ${esc(label)}" title="Restore default" ${stockDraft.has(r.i)?'':'hidden'}>${icon('undo')}</button></div>
    <div class="stock-value">${stockControl(r)}</div></div>
    ${slider}<p id="desc-${r.i}" ${desc?'':'hidden'}>${esc(r.desc)}</p><span class="stock-error" role="status" hidden></span></div>`
}
function stockStatus(row,r,msg=''){
  const error=row.querySelector('.stock-error')
  error.textContent=msg;error.hidden=!msg
  row.querySelector('[data-stock-reset]').hidden=!stockDraft.has(r.i)
  row.dataset.search=stockSearch(r)
  stockSummary()
}
function paintStockChip(row,r){
  const swatch=row.querySelector('.stock-swatch')
  if(!swatch)return
  const color=resolveStockColor(r)
  swatch.title=color;swatch.firstElementChild.style.setProperty('--swatch',color)
}
function updateStock(row,r,value,replace=false){
  noteDraft(r,value)
  if(replace)row.querySelector('.stock-value').innerHTML=stockControl(r)
  const slider=row.querySelector('[data-stock-slider]')
  if(slider){
    slider.value=value
    slider.parentElement.style.setProperty('--fraction',(slider.value-slider.min)/(slider.max-slider.min))
  }
  stockStatus(row,r)
  if(isWindowStock())previewField(r)
  if(r.kind==='color'||r.kind==='rgb'){
    paintStockChip(row,r)
    if(r.section==='ui.colors'||r.key==='window_border'){
      const refs=new Set(['$'+r.key])
      let length
      do{
        length=refs.size
        for(const [name,other] of colorNames)if(refs.has(currentValue(other)))refs.add(name)
      }while(length!==refs.size)
      for(const f of stockRows)if(refs.has(currentValue(f))||f.path==='desktop.windows.border_color'){
        const el=content.querySelector('[data-stock="'+f.i+'"]')
        if(el)paintStockChip(el,f)
      }
    }
  }
}
function stockEdited(el){
  const row=el.closest('[data-stock]'),r=stockRows[row.dataset.stock]
  let v=el.value,err=''
  if(el.type==='number'){
    if(!v||!Number.isFinite(el.valueAsNumber))err='Enter a number.'
    else if(r.ints&&!/^[+-]?\d+$/.test(v))err='Enter a whole number.'
    else if(r.path==='media.playback.rates'&&(!el.validity.valid||currentValue(r).some((value,index)=>
      index!==Number(el.dataset.stockInput)&&value===el.valueAsNumber)))err='Use distinct rates from 0.25 to 3.'
    else if(!el.validity.valid)err='Use a value from '+el.min+' to '+el.max+'.'
    else v=el.valueAsNumber
  }
  if(r.kind==='color'){
    v=v.trim()
    delete el.dataset.completing
    if(v.startsWith('$')&&variableAllowed(r)){
      suggestColors(el,r,v)
      if(possibleColors.length&&!resolveStockColor(r,v)){
        el.dataset.completing='true'
        el.setAttribute('aria-invalid','false')
        stockStatus(row,r)
        return
      }
    }
    else if(anchor===el)closeFlyout(false)
    if(!resolveStockColor(r,v)||v.startsWith('$')&&!variableAllowed(r))err=v.startsWith('$')?'Choose a valid color variable without a circular reference.':'Enter RRGGBB or RRGGBBAA.'
  }
  el.setAttribute('aria-invalid',String(!!err))
  if(err){stockStatus(row,r,err);return}
  if(+el.dataset.stockInput>=0){
    const items=currentValue(r).slice()
    items[+el.dataset.stockInput]=v;v=items
  }
  updateStock(row,r,v)
  if(row.querySelector('[aria-invalid=true]'))stockStatus(row,r,'Check the highlighted value.')
}
document.addEventListener('beforeinput',e=>{
  if(e.data==='$'&&e.target.matches('.stock-color [role=combobox]'))e.target.select()
})
document.addEventListener('input',e=>{
  if(e.target.hasAttribute('data-stock-input'))stockEdited(e.target)
  if(e.target.hasAttribute('data-stock-slider')){
    const field=e.target.closest('[data-stock]').querySelector('[data-stock-input]')
    field.value=e.target.value
    stockEdited(field)
  }
})
document.addEventListener('focusin',e=>{
  if(e.target.matches('.stock-color input,.stock-number input,.rgb-part input'))e.target.select()
})
document.addEventListener('click',e=>{
  const b=e.target.closest('button')
  if(!b||b.disabled)return
  if(b.id==='stock-search-clear'){
    const field=$('[data-filter=stock]')
    field.value='';field.focus({preventScroll:true});renderStockResults('')
    return
  }
  if(b.id==='stock-prev'||b.id==='stock-next'){
    renderStockResults($('[data-filter=stock]').value,Number($('#stock-results').dataset.page)+(b.id==='stock-next'?1:-1))
    return
  }
  if(b.id==='stock-apply'){
    let reorder=false
    for(const i of pendingChanges()){
      const r=stockRows[i]
      if(r.kind==='list')noteDraft(r,currentValue(r).filter(value=>typeof value!=='string'||value.trim()))
      const v=currentValue(r)
      if(stockDraft.has(i))stockApplied.set(i,v)
      else stockApplied.delete(i)
      if(r.path==='preferences.hud_widgets.width_px')values.widgetWidth=bound(v,widgetMin,widgetMax)
      if(r.path==='preferences.hud_widgets.game_style')values.gameWidgets=v
      if(r.path==='preferences.hud_widgets.show_widgets')values.showWidgets=v
      if(r.section==='preferences.hud_widgets'&&['order','hidden'].includes(r.key))reorder=true
    }
    applyWatchMetricPreferences()
    if(reorder){
      const order=currentValue(stockByPath.get('preferences.hud_widgets.order'))
      const hidden=currentValue(stockByPath.get('preferences.hud_widgets.hidden'))
      hudWidgetOrder=[...new Set([...order,...gameData.widgetDefaults.order])]
        .filter(id=>Object.hasOwn(widgetIds,id))
        .map(id=>widgetIds[id])
      lists.widgets=hudWidgetOrder.filter(id=>!hidden.some(key=>widgetIds[key]===id))
    }
    const scroll=stockScroller().scrollTop
    renderStockResults($('[data-filter=stock]').value,Number($('#stock-results').dataset.page))
    stockScroller().scrollTop=scroll
    toast('Applied to this preview. Reload to reset.');return
  }
  if(b.id==='stock-clear'){
    const restoreLayout=stockDraft.has(stockByPath.get('desktop.layout.default_window_layout').i)
    for(const r of stockScope())stockDraft.delete(r.i)
    const scroll=stockScroller().scrollTop
    renderStockResults($('[data-filter=stock]').value,Number($('#stock-results').dataset.page))
    stockScroller().scrollTop=scroll
    if(isWindowStock())runExample('frame',restoreLayout?'default_window_layout':'')
    toast('Stock values restored');return
  }
  const row=b.closest('[data-stock]')
  if(!row)return
  const r=stockRows[row.dataset.stock],v=currentValue(r)
  if(b.hasAttribute('data-stock-reset')){
    updateStock(row,r,r.initial,true)
    row.querySelector('.stock-value :is(input,button)')?.focus({preventScroll:true})
  }else if(b.hasAttribute('data-stock-bool')){
    updateStock(row,r,!v)
    b.setAttribute('aria-checked',String(!v));b.textContent=v?'Off':'On'
  }else if(b.hasAttribute('data-stock-enum')){
    openOptions(b,r.key,r.labels,r.options.indexOf(v),i=>{
      updateStock(row,r,r.options[i]);b.firstElementChild.textContent=r.labels[i]
    })
  }else if(b.matches('.stock-swatch'))openStockPicker(b,row,r)
  else if(b.hasAttribute('data-stock-add')||b.hasAttribute('data-cut')){
    const items=v.slice()
    if(b.hasAttribute('data-cut'))items.splice(+b.dataset.cut,1)
    else if(r.path==='media.playback.rates'){
      for(let n=.25;n<=3;n+=1/16)if(!items.includes(n)){items.push(n);break}
    }
    else items.push('')
    updateStock(row,r,items,true)
    row.querySelector('[data-stock-input="'+(items.length-1)+'"]')?.focus()
  }
})
