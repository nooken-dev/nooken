// Both pickers use the same anchored, dismissible popup as the rest of the guide.
function stockPopup(id,role){
  const el=document.createElement('div')
  el.id=id;el.className='flyout';el.popover='manual';el.setAttribute('role',role)
  body.append(el)
  return el
}
const variablesBox=stockPopup('stock-vars','listbox'),pickerBox=stockPopup('stock-picker','dialog')
variablesBox.setAttribute('aria-label','Color variables')
pickerBox.setAttribute('aria-label','Color picker')
function attachStockPopup(panel,el){
  if(flyout!==panel||anchor!==el){
    closeFlyout(false);hideTip()
    anchor=el;flyout=panel;flyoutScroll=content.scrollTop
    el.setAttribute('aria-controls',panel.id);el.setAttribute('aria-expanded','true')
    panel.showPopover()
  }
  if(panel===pickerBox){placeStockPicker(el);return}
  const rect=el.getBoundingClientRect()
  const scale=anchorScale(el)
  const room=Math.max(rect.top,innerHeight-rect.bottom)-20
  const margin=14
  const maxHeight=(innerHeight-2*margin)/scale
  panel.style.maxHeight=Math.min(maxHeight,282,Math.max(120,room/scale))+'px'
  panel.style.maxWidth=(innerWidth-2*margin)/scale+'px'
  placeNear(panel,el)
}
function placeStockPicker(swatch){
  const rect=swatch.getBoundingClientRect(),scale=anchorScale(swatch)
  const margin=parseFloat(token('book-edge'))*scale,gap=parseFloat(token('icon-gap'))*scale
  pickerBox.style.zoom=scale
  pickerBox.style.maxHeight=(innerHeight-2*margin)/scale+'px'
  pickerBox.style.maxWidth=(innerWidth-2*margin)/scale+'px'
  const width=pickerBox.offsetWidth*scale,height=pickerBox.offsetHeight*scale
  const centerX=rect.left+rect.width/2,centerY=rect.top+rect.height/2
  let left=centerX-width/2,top=rect.top-gap-height
  if(top<margin){
    top=rect.bottom+gap
    if(top+height>innerHeight-margin){
      top=centerY-height/2
      if(rect.right+gap+width<=innerWidth-margin)left=rect.right+gap
      else if(rect.left-gap-width>=margin)left=rect.left-gap-width
    }
  }
  left=bound(left,margin,innerWidth-margin-width)
  pickerBox.style.left=Math.round(left/scale)+'px'
  pickerBox.style.top=Math.round(bound(top,margin,innerHeight-margin-height)/scale)+'px'
}
let possibleColors=[],activeColor=0
function chooseVariable(at){
  if(!possibleColors[at]||flyout!==variablesBox)return
  const el=anchor,row=el.closest('[data-stock]'),r=stockRows[row.dataset.stock]
  delete el.dataset.completing
  el.value=possibleColors[at];el.setAttribute('aria-invalid','false')
  updateStock(row,r,el.value)
  closeFlyout();el.setSelectionRange(el.value.length,el.value.length)
}
function highlightVariable(i,scroll=true){
  if(!possibleColors.length)return
  activeColor=(i+possibleColors.length)%possibleColors.length
  const node=variablesBox.children[activeColor]
  variablesBox.querySelector('[aria-selected=true]')?.setAttribute('aria-selected','false')
  node.setAttribute('aria-selected','true')
  anchor.setAttribute('aria-activedescendant',node.id)
  if(scroll)node.scrollIntoView({block:'nearest'})
}
function suggestColors(el,r,str){
  const needle=str.slice(1).toLowerCase()
  possibleColors=[...colorNames.keys()].filter(key=>key.includes(needle)&&resolveStockColor(r,key)).sort((a,b)=>Number(b.startsWith('$'+needle))-Number(a.startsWith('$'+needle)))
  variablesBox.innerHTML=possibleColors.map((name,j)=>`<div id="stock-opt-${j}" data-index="${j}" role="option" aria-selected="false">${chipColor(resolveStockColor(colorNames.get(name)))}<span>${esc(name)}</span></div>`).join('')||'<p>No matching colors</p>'
  attachStockPopup(variablesBox,el);variablesBox.scrollTop=0
  el.removeAttribute('aria-activedescendant');highlightVariable(0,false)
}
variablesBox.addEventListener('beforetoggle',e=>{
  if(e.newState!=='closed'||!anchor)return
  anchor.removeAttribute('aria-activedescendant')
  const input=anchor
  if(input.dataset.completing==='true'){
    delete input.dataset.completing
    const row=input.closest('[data-stock]')
    if(row){
      const r=stockRows[row.dataset.stock]
      input.value=currentValue(r)
      input.setAttribute('aria-invalid','false')
      stockStatus(row,r)
    }
  }
})
variablesBox.addEventListener('pointerdown',e=>{if(e.target.closest('[role=option]')&&e.pointerType==='mouse')e.preventDefault()})
variablesBox.addEventListener('pointermove',e=>{
  const option=e.target.closest('[role=option]')
  if(option&&flyout===variablesBox&&e.pointerType!=='touch')highlightVariable(+option.dataset.index,false)
})
variablesBox.addEventListener('click',e=>{
  const option=e.target.closest('[role=option]')
  if(option)chooseVariable(+option.dataset.index)
})
document.addEventListener('keydown',e=>{
  if(flyout!==variablesBox||e.target!==anchor)return
  if(e.key==='Tab'){closeFlyout(false);return}
  if(!['ArrowUp','ArrowDown','Enter','Escape'].includes(e.key))return
  e.stopImmediatePropagation();e.preventDefault()
  if(e.key==='Escape')closeFlyout()
  else if(e.key==='Enter')chooseVariable(activeColor)
  else highlightVariable(activeColor+(e.key==='ArrowDown'?1:-1))
},true)
function asHSV([red,green,blue],last=0){
  const [r,g,b]=[red,green,blue].map(x=>x/255),v=Math.max(r,g,b),d=v-Math.min(r,g,b)
  const h=!d?last:((v===r?(g-b)/d:v===g?2+(b-r)/d:4+(r-g)/d)*60+360)%360
  return [h,v?d/v:0,v]
}
function asRGB(h,s,v){
  return [5,3,1].map(n=>{
    const k=(n+h/60)%6
    return Math.round(255*v*(1-s*Math.max(0,Math.min(k,4-k,1))))
  })
}

function openStockPicker(swatch,row,r){
  if(anchor===swatch){closeFlyout();return}
  const original=resolveStockColor(r),rgb=r.kind==='rgb'
  const bytes=parseHex(original),hasAlpha=!rgb&&bytes.length===4
  let [h,s,v]=asHSV(bytes),alpha=bytes[3]??255
  const slider=(part,title,max)=>`<div class="level cp-${part}"><label for="cp-${part}">${title}</label><output></output>
    <div class="range"><input type="range" id="cp-${part}" min="0" max="${max}" step="1" aria-label="${title}"></div></div>`
  pickerBox.innerHTML=`<div class="picker-top"><b>${esc(r.key)}</b>${round('data-cp-cancel','Cancel color','close')}</div>
    <div class="cp-square" tabindex="0" role="group" aria-label="Saturation and brightness. Use the arrow keys to adjust."><i></i></div>
    ${slider('hue','Hue',360)}${rgb?'':slider('alpha','Opacity',255)}
    <div class="cp-channels">${[...'RGB'+(rgb?'':'A')].map((letter,i)=>`<label>${letter}<input class="sink-text" type="number" min="0" max="255" step="1" aria-label="${['Red','Green','Blue','Alpha'][i]} from 0 to 255" aria-describedby="stock-picker-error" data-byte="${i}"></label>`).join('')}</div>
    <div class="cp-readout"><button class="round cp-before" aria-label="Restore opening color">${chipColor(original)}</button><button class="round cp-after" aria-label="New color" disabled>${chipColor(original)}</button><input class="sink-text" aria-label="Hex color" aria-describedby="stock-picker-error" spellcheck="false" maxlength="${rgb?7:9}"></div>
    <p class="cp-error" id="stock-picker-error" role="status" hidden></p>
    <div class="actions">${button('Cancel','data-cp-cancel','','cancel')}${button('Use color','data-cp-apply','check','primary')}</div>`
  const find=selector=>pickerBox.querySelector(selector)
  const square=find('.cp-square'),hue=find('#cp-hue'),opacity=find('#cp-alpha'),hex=find('.cp-readout input')
  const channels=[...pickerBox.querySelectorAll('[data-byte]')],apply=find('[data-cp-apply]'),error=find('.cp-error')
  function setColor(bytes){
    ;[h,s,v]=asHSV(bytes,h);alpha=bytes[3]??255
  }
  function paint(except){
    const parts=asRGB(h,s,v),base='#'+parts.map(asHex).join('')
    const color=base+(!rgb&&(alpha!==255||hasAlpha)?asHex(alpha):'')
    if(except!==hex)hex.value=color
    pickerBox.querySelectorAll('[aria-invalid=true]').forEach(node=>node.removeAttribute('aria-invalid'))
    apply.disabled=false
    if(!error.hidden){error.hidden=true;placeStockPicker(swatch)}
    channels.forEach((el,i)=>{if(except!==el)el.value=parts[i]??alpha})
    find('.cp-after .stock-chip').style.setProperty('--swatch',color)
    square.style.setProperty('--pure','hsl('+h+' 100% 50%)')
    square.style.setProperty('--x',s*100+'%');square.style.setProperty('--y',(1-v)*100+'%')
    hue.value=Math.round(h)
    find('.cp-hue output').textContent=hue.value+'°'
    if(opacity){
      opacity.value=alpha
      find('.cp-alpha output').textContent=Math.round(100*alpha/255)+'%'
      opacity.setAttribute('aria-valuetext',find('.cp-alpha output').textContent)
      pickerBox.style.setProperty('--opaque',base)
    }
  }
  function invalid(field,message){
    field.setAttribute('aria-invalid','true');apply.disabled=true
    error.textContent=message;error.hidden=false
    placeStockPicker(swatch)
  }
  square.onpointerdown=e=>{
    const area=square.getBoundingClientRect()
    square.setPointerCapture(e.pointerId)
    square.onpointermove=p=>{s=bound((p.clientX-area.x)/area.width,0,1);v=1-bound((p.clientY-area.y)/area.height,0,1);paint()}
    square.onlostpointercapture=()=>square.onpointermove=null
    square.onpointermove(e)
  }
  square.onkeydown=e=>{
    if(!e.key.startsWith('Arrow'))return
    const step=e.shiftKey ? .1 : .01
    s=bound(s+(e.key==='ArrowLeft'?-step:e.key==='ArrowRight'?step:0),0,1)
    v=bound(v+(e.key==='ArrowDown'?-step:e.key==='ArrowUp'?step:0),0,1)
    e.preventDefault();e.stopPropagation();paint()
  }
  pickerBox.oninput=e=>{
    const el=e.target
    if(el===hue)h=+el.value
    else if(el===opacity)alpha=+el.value
    else if(el===hex){
      if(!stockHex.test(hex.value)||rgb&&hex.value.replace('#','').length!==6){
        invalid(hex,rgb?'Use #RRGGBB.':'Use #RRGGBB or #RRGGBBAA.');return
      }
      setColor(parseHex(hex.value))
    }else{
      const bad=channels.find(n=>n.value===''||!n.validity.valid)
      if(bad){invalid(bad,'Use whole numbers from 0 to 255.');return}
      setColor(channels.map(n=>+n.value))
    }
    paint(el)
    // These two sliders have their own formatted outputs.
    e.stopPropagation()
  }
  pickerBox.onclick=e=>{
    const b=e.target.closest('button')
    if(!b)return
    if(b.matches('.cp-before')){setColor(bytes);paint()}
    if(b.hasAttribute('data-cp-cancel'))closeFlyout()
    if(b===apply){
      const parts=asRGB(h,s,v)
      const literal=(String(r.initial).startsWith('#')||variableAllowed(r)?'#':'')+parts.map(asHex).join('')+(alpha!==255||hasAlpha?asHex(alpha):'')
      const next=rgb?parts.map((n,i)=>n===bytes[i]?currentValue(r)[i]:byteToLinear(n/255)):literal
      closeFlyout(false)
      if(rgb||original.toLowerCase()!=='#'+literal.replace(/^#/,'').toLowerCase())updateStock(row,r,next,true)
      else updateStock(row,r,currentValue(r),true)
      row.querySelector('.stock-swatch').focus({preventScroll:true})
    }
  }
  pickerBox.onkeydown=e=>{if(e.key==='Enter'&&e.target.matches('input')){e.preventDefault();apply.click()}}
  paint();attachStockPopup(pickerBox,swatch);pickerBox.scrollTop=0
  square.focus({preventScroll:true})
}
