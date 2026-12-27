// Both Settings and the structured agent_characters field edit the same list.
const {characters,portraits,apps:agentApps,runtimes:agentRuntimes}=gameData.agentRules
const runtimeNames={codex:'Codex',claude:'Claude Code',opencode:'OpenCode'}
const agentPortrait=id=>`<img src="${portraits[id]}" alt="" draggable="false">`
const characterPool=()=>currentValue(charField)
let ruleDraft={index:-1,app:'t3',runtime:'',model:null,characters:[]}
const ruleLine=r=>[agentApps[r.app],runtimeNames[r.runtime]||'Any runtime'].join(' · ')
function rulesList(){
  const rules=characterPool()
  return `<div class="cast-list">
    ${rules.map((r,i)=>`<button class="entry cast-row" data-act="editCharacter:${i}">
      <span class="cast-bunch">${r.characters.slice(0,3).map(agentPortrait).join('')}</span>
      <span><b>${esc(r.model||'Any model')}</b><small>${esc(ruleLine(r))}</small><small>${r.characters.map(id=>characters[id]).join(', ')}</small></span>
      ${icon('right')}</button>`).join('')}
    ${rules.length?'':hint('Automatic appearance')}
    ${actions(act('Add rule','editCharacter:-1','plus','primary'))}
    </div>`
}
function characterRules(){
  return `<section class="cast-intro"><div class="cast-band">${Object.keys(characters).map(agentPortrait).join('')}</div>
    <h2>Meet the crew</h2>${hint('Choose who arrives for each app, model or runtime. Workers without a matching rule get an automatic appearance.')}</section>`+
    card('Character rules',rulesList())+hint('Rules with a matching model take priority over runtime-only rules. Edits stay in this preview.')
}
commands.editCharacter=index=>{
  const rule=characterPool()[+index]||{app:'t3',model:null,runtime:'',characters:[]}
  ruleDraft={...rule,index:+index,characters:rule.characters.slice()}
  go('character_rule')
}
function castChoice(key,label,data){
  const val=key==='model'&&ruleDraft.manual?'*':ruleDraft[key]
  const selected=val===null?'Choose a model':data[val]
  return sub(label,'',`<button class="field" aria-haspopup="listbox" aria-expanded="false" aria-label="${label}, ${esc(selected)}" data-cast-pick="${key}">${esc(selected)}${icon('down')}</button>`)
}
function castChoices(key){
  if(key==='app')return agentApps
  if(key==='runtime')return {'':'Any runtime',...Object.fromEntries((agentRuntimes[ruleDraft.app]||[]).map(id=>[id,runtimeNames[id]]))}
  const ids=characterPool().filter(r=>r.app===ruleDraft.app&&r.model).map(r=>r.model)
  if(ruleDraft.app==='t3')ids.unshift('gpt-6.3-astra')
  if(ruleDraft.model&&!ruleDraft.manual)ids.push(ruleDraft.model)
  return {'':'Any model',...Object.fromEntries(ids.map(id=>[id,id])),'*':'Enter model ID…'}
}
group('Settings','settings')
register('character_rule','Character rule','agent',()=>{
  const d=ruleDraft,selected=d.characters
  return card(d.index<0?'Add rule':'Edit rule',
    rows(castChoice('app','Agent app',agentApps),
      castChoice('model','Model',castChoices('model')),
      d.manual?`<label class="sink-field"><span class="sink-label">Full model ID</span><input id="model-id" placeholder="provider/model-id" class="sink-text" autocomplete="off" spellcheck="false" maxlength="128" value="${esc(d.model)}"></label>`:'',
      agentRuntimes[d.app]?castChoice('runtime','Runtime',castChoices('runtime')):''))+
    title('Characters')+hint('Choose one or more. New workers favor characters that are free.')+
    `<div class="cast-tiles">${Object.entries(characters).map(([id,name])=>`<button class="choice cast-tile" data-cast-id="${id}" aria-pressed="${selected.includes(id)}">${agentPortrait(id)}<span>${name}</span>${mark}</button>`).join('')}</div>
    <div class="cast-result"><span id="cast-sample" aria-live="polite"></span>${act('Preview pick','previewCharacter','eye')}</div>
    <p class="cast-error" role="alert" hidden></p>`+
    actions(d.index<0?'':act('Remove rule','deleteCharacter','trash','danger'),act('Cancel','back','','cancel'),act('Save rule','saveCharacter','check','primary'))
},'agent model runtime')
function refreshCharacterActions(){
  const sample=$('#cast-sample')
  if(!sample)return
  sample.textContent=ruleDraft.characters.length?ruleDraft.characters.length+' selected':'Select a character'
  content.querySelector('[data-act="previewCharacter"]').disabled=!ruleDraft.characters.length
  content.querySelector('[data-act="saveCharacter"]').disabled=!ruleDraft.characters.length||ruleDraft.model===null||(ruleDraft.manual&&!ruleDraft.model.trim())
  content.querySelector('.cast-error').hidden=true
}
document.addEventListener('input',e=>{
  if(e.target.id==='model-id'){ruleDraft.model=e.target.value;refreshCharacterActions()}
})
document.addEventListener('click',e=>{
  const tile=e.target.closest('[data-cast-id]'),select=e.target.closest('[data-cast-pick]')
  if(tile){
    const id=tile.dataset.castId,chosen=ruleDraft.characters,idx=chosen.indexOf(id)
    if(idx<0)chosen.push(id);else chosen.splice(idx,1)
    tile.setAttribute('aria-pressed',String(idx<0));refreshCharacterActions()
  }
  if(select){
    const key=select.dataset.castPick,items=castChoices(key),ids=Object.keys(items)
    const active=key==='model'&&ruleDraft.manual?'*':ruleDraft[key]
    openOptions(select,select.getAttribute('aria-label').split(',')[0],Object.values(items),ids.indexOf(active),i=>{
      if(key==='app'&&ids[i]!==ruleDraft.app)Object.assign(ruleDraft,{model:null,runtime:'',manual:false})
      if(key==='model')ruleDraft.manual=ids[i]==='*'
      ruleDraft[key]=ids[i]==='*'?'':ids[i]
      redraw()
      content.querySelector(ids[i]==='*'?'#model-id':'[data-cast-pick="'+key+'"]')?.focus({preventScroll:true})
    })
  }
})
commands.previewCharacter=()=>{
  const pool=ruleDraft.characters
  const id=pool[Math.floor(Math.random()*pool.length)]
  if(id)$('#cast-sample').innerHTML=agentPortrait(id)+characters[id]
}
commands.deleteCharacter=()=>{
  const rules=characterPool().slice()
  rules.splice(ruleDraft.index,1);noteDraft(charField,rules);back();toast('Rule removed')
}
commands.saveCharacter=()=>{
  if(ruleDraft.model===null)return
  const {app,runtime,index,manual,characters}=ruleDraft,model=ruleDraft.model.trim()
  const rules=characterPool().slice()
  const err=msg=>{const el=content.querySelector('.cast-error');el.textContent=msg;el.hidden=false}
  if(!characters.length)return err('Choose at least one character.')
  if((manual&&!model)||!/^[\w./:@+\[\] -]{0,128}$/.test(model))return err('Enter the full model ID reported by the app.')
  if(rules.some((r,n)=>n!==index&&r.app===app&&r.runtime===runtime&&r.model===model))return err('A rule already matches this app, model and runtime. Edit that rule to change its characters.')
  rules[index<0?rules.length:index]={app,runtime,model,characters:characters.slice()}
  noteDraft(charField,rules);back();toast('Rule saved in this preview')
}
