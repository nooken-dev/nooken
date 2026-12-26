// The bar HUD that interface packages with [layout.hud] style = "bars" use (Clearline does).
// A port of game/ui/bars (kit.gd, layout.gd, hud_bars.gd, dock_view.gd) as far as the preview
// needs: sizes come from [ui.bars] and colors from the bars palette, both through gameData.
const barsKit=gameData.bars
const barsActive=()=>activeInterface()?.layout.hud?.style==='bars'

// kit.gd measure(), n(), of() and type(): one CSS pixel is one screen pixel.
function barsMeasure(){
  const s=barsKit.sizes,[low,high]=barsKit.scale
  const scale=Math.min(high,Math.max(low,Math.min(innerWidth/s.reference_width_px,innerHeight/s.reference_height_px)))
  const of=reference=>Math.round(reference*scale)
  return {scale,of,n:key=>of(s[key]),type:reference=>Math.max(barsKit.typeFloor,of(reference)),
    narrow:innerWidth<s.narrow_width_px}
}

// kit.gd window_rect(): the reference frame grows on large screens and, on small ones,
// takes the room between the top and bottom bar bands.
function barsWindowRect([width,height]=barsKit.window){
  const k=barsMeasure(),edge=k.n('edge_px'),[barBand,barGap,dockBand,dockGap]=barsKit.windowBands
  let top=edge+k.of(barBand)+k.of(barGap),bottom=edge+k.of(dockBand)+k.of(dockGap)
  // Phone-width previews only: the game's window never gets this narrow, but here the bars
  // stack into extra rows. The window then keeps clear of them and of the preview's own buttons.
  const clearance=side=>parseFloat(body.style.getPropertyValue(`--bars-${side}-clearance`))||0
  // Stacked means a second row of bars, not a pixel of rounding.
  const row=k.n('bar_height_px')/2
  if(clearance('top')-top>row||clearance('bottom')-bottom>row){
    const buttons=document.querySelector('#dock')?.offsetHeight
    top=Math.max(top,clearance('top'))
    bottom=Math.max(bottom,clearance('bottom')+(buttons?buttons+k.n('gap_px'):0))
  }
  const grow=Math.max(k.scale,1)
  const w=Math.min(width*grow,innerWidth-2*edge),h=Math.min(height*grow,innerHeight-top-bottom)
  return {x:Math.round((innerWidth-w)/2),y:Math.round(top+(innerHeight-top-bottom-h)/2),w:Math.round(w),h:Math.round(h)}
}

// kit.gd path(): the package's ui_<name> symbol, else a stock Ink symbol.
function barsPath(id){
  const custom=activeInterface()?.icons['ui_'+id]
  return custom||paths[barsKit.fallback[id]??id]||paths.help
}
const barsGlyph=(id,small=false)=>`<svg class="bars-glyph${small?' small':''}" viewBox="0 0 24 24" aria-hidden="true"><path d="${barsPath(id)}"/></svg>`
const barsTone=tone=>barsKit.tones[tone]||'tile_system'
// kit.gd tile(): a symbol on a rounded tile in one of the spec's five tones.
function barsTile(id,tone,numbered=false){
  const role='--bars-'+barsTone(tone).replaceAll('_','-')
  return `<span class="bars-tile${numbered?' numbered':''}" style="--tile:var(${role});--tile-ink:var(${role}-ink)">${barsGlyph(id)}</span>`
}
const barsDivider='<span class="bars-divider" aria-hidden="true"></span>'
const barsKey=words=>`<kbd class="bars-key">${esc(words)}</kbd>`

// kit.gd content(): icon, words with an optional second line, then a keycap.
function barsButton(attrs,{icon:id='',words='',second='',key='',art='',chevron=false,label=''},kind='plain'){
  const k=barsMeasure()
  const lines=words?(second&&!k.narrow?`<span class="bars-lines"><b>${esc(words)}</b><small>${esc(second)}</small></span>`:`<b>${esc(words)}</b>`):''
  return `<button type="button" class="bars-button ${kind}${words?'':' square'}" ${attrs} aria-label="${esc(label||words)}">`+
    `${art}${id?barsGlyph(id):''}${lines}${chevron?barsGlyph('dn',true):''}${key?barsKey(key):''}</button>`
}

const barsPlayer=()=>values.playerCharacter===1&&robotActive()?robotPlugin.label:'Kitt'
const barsPlaceArt=id=>barsTile({island:'palm',office:'bldg',moon:'moon'}[id]||'cols',id==='island'?'w':id==='moon'?'n':'k')
// hud_bars.gd adds a Project switcher once a save has several projects; this sample has one.
function barsContext(){
  const switcher=(go,kind,title,art)=>barsButton(`data-go="${go}" data-bars-switch`,{art,words:title,second:kind,chevron:true,label:kind+' · '+title})
  return `<div class="bars-bar" data-bar="context" role="toolbar" aria-label="${esc(barsKit.titles.context[0])}">`+
    barsButton(`data-act="barsMenu:home"`,{icon:'menu',words:'Menu',key:'Tab'})+barsDivider+
    switcher('islands','Place',locationName(),barsPlaceArt(values.location))+barsDivider+
    switcher('player_characters','Character',barsPlayer(),barsTile('user','r'))+'</div>'
}

function barsStatus(){
  const k=barsMeasure(),now=new Date()
  const time=now.toLocaleTimeString('en-GB',{hour:'2-digit',minute:'2-digit'})
  const date=now.toLocaleDateString('en-GB',{weekday:'short',day:'numeric',month:'short'}).replace(',','')
  return `<div class="bars-bar" data-bar="status" role="toolbar" aria-label="${esc(barsKit.titles.status[0])}">`+
    barsButton('data-go="launcher"',{icon:'srch',label:'Search'})+
    barsButton('data-go="agents"',{icon:'bell',label:'Notifications'})+
    barsDivider+`<button type="button" class="bars-button plain bars-clock" data-go="settings" aria-label="Time and weather"><span class="bars-lines"><b>${time}</b>${k.narrow?'':`<small>${esc(date)}</small>`}</span></button>`+
    barsDivider+barsButton('data-go="settings"',{icon:'gear',words:'Settings',key:'Esc'})+'</div>'
}

// dock_view.gd cell(): a 48 px cell with a tile, an item picture or a faint empty slot.
function barsCell(attrs,inner,label,extra=''){
  return `<button type="button" class="bars-cell${extra}" ${attrs} aria-label="${esc(label)}" ${tooltipAttr(label)}>${inner}</button>`
}
function barsPockets(){
  const cells=Array.from({length:values.pocket_slots},(_,i)=>{
    const id=pockets[i],number=`<span class="bars-number">${(i+1)%10}</span>`
    if(!id)return barsCell(`data-act="pocketImport:${i}"`,`<span class="bars-tile empty"></span>${number}`,`Pocket ${i+1} is empty · drop a file or item here`,' empty')
    if(!compatiblePiece(id))return barsCell('disabled',barsTile('lock','n',true)+number,`Pocket ${i+1} · reserved in another place`)
    return barsCell(`data-act="equip:${i}" aria-pressed="${held===i}"`,`<span class="bars-tile art">${pocketArt(id)}</span>${number}`,`${pocketTitle(id)}${held===i?' · in hand':''}`)
  }).join('')
  return `<div class="bars-bar dock" data-bar="pockets" role="toolbar" aria-label="${esc(barsKit.titles.pockets[0])}"><span class="bars-cells">${cells}</span>${barsDivider}`+
    barsButton('data-go="bag"',{icon:'archive',words:'Pockets',label:'Everything in your pockets'})+'</div>'
}

function barsDock(){
  // hud_bars.gd pinned_apps(): the bottom shortcuts, without the launcher entries the Apps button covers.
  const apps=lists.bottom.filter(id=>available(id)&&!['launcher','quick_find','app_library'].includes(id)).map(id=>{
    const art=barsAppIcon(id)
    return barsCell(`data-go="${id}"`,art?barsTile(art[0],art[1]):`<span class="bars-tile art">${badge(id)}</span>`,name(id))
  }).join('')
  return `<div class="bars-bar dock" data-bar="dock" role="toolbar" aria-label="${esc(barsKit.titles.dock[0])}">`+
    (apps?`<span class="bars-cells">${apps}</span>${barsDivider}`:'')+
    barsButton('data-go="launcher"',{icon:'grid',words:'Apps',label:'Apps'},'primary')+'</div>'
}
function barsAppIcon(kind){
  const key=kind.replace(/^app_/,'').replace(/^linux_app:/,'').toLowerCase()
  if(barsKit.apps[key])return barsKit.apps[key]
  const match=Object.keys(barsKit.apps).find(id=>key.includes(id))
  return match?barsKit.apps[match]:null
}

function barsFocus(){
  return `<div class="bars-bar" data-bar="focus" role="toolbar" aria-label="${esc(barsKit.titles.focus[0])}">`+
    barsButton('data-go="desktop"',{icon:'eye',words:'Focus',key:'F8',label:'Focus: hide the island and keep work on screen'})+'</div>'
}

// layout.gd place() and _resolve() for the default preset: bars that share a place line up
// on one band, a centred bar slides between corner bars, and a bar that still meets
// another steps inward by one band.
const barsZones={context:'top_left',status:'top_right',dock:'bottom_centre',pockets:'bottom_left',focus:'bottom_right'}
function barsPlace(sizes,edge,gap,dockGap){
  const width=innerWidth,height=innerHeight,out={}
  let topBand=0,bottomBand=0
  for(const [id,zone] of Object.entries(barsZones)){
    if(zone.startsWith('top'))topBand=Math.max(topBand,sizes[id].h)
    else bottomBand=Math.max(bottomBand,sizes[id].h)
  }
  for(const [id,zone] of Object.entries(barsZones)){
    const s=sizes[id],top=zone.startsWith('top'),band=top?topBand:bottomBand
    const x=zone.endsWith('left')?edge:zone.endsWith('right')?width-edge-s.w:(width-s.w)/2
    const y=s.h>band?(top?edge:height-edge-s.h):top?edge+(band-s.h)/2:height-edge-band+(band-s.h)/2
    out[id]={x,y,w:s.w,h:s.h}
  }
  const meets=(a,b)=>a.x-gap/2<b.x+b.w+gap/2&&b.x-gap/2<a.x+a.w+gap/2&&a.y-gap/2<b.y+b.h+gap/2&&b.y-gap/2<a.y+a.h+gap/2
  const ids=Object.keys(out)
  for(let pass=0;pass<3;pass++){
    let moved=false
    for(let i=0;i<ids.length;i++)for(let j=i+1;j<ids.length;j++){
      const a=out[ids[i]],b=out[ids[j]]
      if(!meets(a,b))continue
      const centre=barsZones[ids[i]].endsWith('centre')?ids[i]:barsZones[ids[j]].endsWith('centre')?ids[j]:''
      if(centre){
        const c=out[centre],o=centre===ids[i]?b:a,space=centre==='dock'?dockGap:gap
        const x=o.x+o.w/2<c.x+c.w/2?o.x+o.w+space:o.x-space-c.w
        if(x>=edge&&x+c.w<=width-edge){c.x=x;moved=true;continue}
      }
      b.y=b.y+b.h/2<height/2?a.y+a.h+gap:a.y-gap-b.h
      moved=true
    }
    if(!moved)break
  }
  return out
}

function barsHUD(){
  return `<div class="bars-hud" data-bars data-narrow="${barsMeasure().narrow}" aria-label="Bar HUD">${barsContext()}${barsStatus()}${barsPockets()}${barsDock()}${barsFocus()}</div>`
}
// Size the bars from [ui.bars] at this window size, then place them as layout.gd does.
function fitBars(){
  let root=world.querySelector('.bars-hud')
  if(!root||!root.offsetParent)return
  const k=barsMeasure(),s=barsKit.sizes
  // The narrow layout drops second lines and the date, so crossing narrow_width_px redraws the bars.
  if(root.dataset.narrow!==String(k.narrow)){
    root.outerHTML=barsHUD()
    root=world.querySelector('.bars-hud')
  }
  const sizes={bar:'bar_height_px',radius:'bar_radius_px',pad:'bar_padding_px',spacing:'bar_spacing_px',
    dock:'dock_height_px','dock-radius':'dock_radius_px','dock-pad':'dock_padding_px','dock-spacing':'dock_spacing_px',
    cell:'cell_px','cell-gap':'cell_gap_px',tile:'cell_tile_px',control:'control_px','control-radius':'control_radius_px',
    icon:'icon_px','icon-small':'icon_small_px','divider-margin':'divider_margin_px',divider:'divider_px',
    'widget-width':'widget_width_px',edge:'edge_px',gap:'gap_px'}
  for(const [name,key] of Object.entries(sizes))body.style.setProperty('--b-'+name,k.n(key)+'px')
  // kit.gd label(): no bar text under the type floor.
  for(const name of ['control','label','key'])body.style.setProperty('--b-type-'+name,Math.max(barsKit.typeFloor,k.n('type_'+name+'_px'))+'px')
  // Fixed reference sizes from hud_bars.gd, dock_view.gd and kit.gd.
  for(const [name,reference] of Object.entries({unit2:2,unit3:3,unit4:4,unit5:5,unit6:6,unit8:8,unit10:10,unit12:12,unit32:32,shadow:10,lift:4}))
    body.style.setProperty('--b-'+name,k.of(reference)+'px')
  body.style.setProperty('--b-stroke',s.icon_stroke)
  for(const kind of ['body','secondary','control','title'])body.style.setProperty('--b-weight-'+kind,s['weight_'+kind])
  body.style.setProperty('--b-tile-radius',barsTileRadius(k.n('cell_tile_px'),k)+'px')
  // Every [ui.bars] size as --bk-<name>, for the Menu window's shell (type sizes keep the floor).
  for(const [key,value] of Object.entries(s))if(key.endsWith('_px'))
    body.style.setProperty('--bk-'+key.slice(0,-3).replaceAll('_','-'),(key.startsWith('type_')?k.type(value):k.of(value))+'px')
  const bars=Object.fromEntries([...root.querySelectorAll('[data-bar]')].map(bar=>[bar.dataset.bar,bar]))
  // Bars are whole pixels wide, as Godot's minimum sizes are, so edges land on the edge gap.
  const measured=Object.fromEntries(Object.entries(bars).map(([id,bar])=>{
    bar.style.width=''
    const w=Math.ceil(bar.getBoundingClientRect().width)
    bar.style.width=w+'px'
    return [id,{w,h:bar.offsetHeight}]
  }))
  const rects=barsPlace(measured,k.n('edge_px'),k.n('gap_px'),k.n('dock_gap_px'))
  for(const [id,r] of Object.entries(rects)){
    bars[id].style.left=Math.round(r.x)+'px'
    bars[id].style.top=Math.round(r.y)+'px'
  }
  const top=Math.max(...['context','status'].map(id=>rects[id].y+rects[id].h))
  root.style.setProperty('--b-below-top',top+k.n('gap_px')+'px')
  const bottom=Math.min(...['pockets','dock','focus'].map(id=>rects[id].y))
  root.style.setProperty('--b-above-bottom',innerHeight-bottom+k.n('gap_px')+'px')
  // Stock HUD extras (widgets, plugin status, the preview's screen links) keep clear of the bars.
  body.style.setProperty('--bars-top-clearance',top+k.n('gap_px')+'px')
  body.style.setProperty('--bars-bottom-clearance',innerHeight-bottom+k.n('gap_px')+'px')
  body.style.setProperty('--bars-edge',k.n('edge_px')+'px')
  body.style.setProperty('--bars-widget-width',k.n('widget_width_px')+'px')
}
// kit.gd tile_radius(): 40 → 11 and 48 → 12 at the reference size.
const barsTileRadius=(side,k)=>Math.round(side*(side<=k.of(32)?.29:side<=k.of(40)?.275:.25))
function syncBars(){
  const root=world.querySelector('.bars-hud')
  if(!root)return
  root.outerHTML=barsHUD()
  fitBars()
}
addEventListener('resize',fitBars)

// ---------- The Menu window (menu_window.gd) ----------
// Its sidebar and header replace the book's own. Pages, groups, where each entry goes,
// Home's tiles and each page's heading come from the game's own source.
const barsMenu=gameData.menuShell
let barsMenuPage='home'
function barsMenuCount(id){
  if(id==='apps')return barsMenuApps().length
  if(id==='pockets')return pockets.slice(0,values.pocket_slots).filter(Boolean).length
  return ''
}
const barsMenuApps=()=>[...new Set([...lists.top,...lists.bottom])].filter(id=>available(id)&&screens.has(id)&&!['launcher','quick_find','app_library','settings'].includes(id))
function barsSidebar(current){
  const entry=([id,words,ic],key='')=>{
    const count=barsMenuCount(id)
    return `<button type="button" class="bars-shell-nav" data-act="barsMenu:${id}"${id===current?' aria-current="page"':''}>`+
      `${barsGlyph(ic)}<span>${esc(words)}</span>${count!==''?`<small>${count}</small>`:''}${key?barsKey(key):''}</button>`
  }
  return `<nav class="bars-shell-side" aria-label="Menu"><div class="bars-shell-top"><b>Menu</b>${barsKey('Tab')}</div>`+
    `<button type="button" class="bars-shell-search" data-go="launcher">${barsGlyph('srch')}<span>Search</span></button>`+
    barsMenu.pages.map(page=>(page[3]?`<h4>${esc(page[3])}</h4>`:'')+entry(page)).join('')+
    `<span class="bars-shell-rule" aria-hidden="true"></span>${barsMenu.footer.map(page=>entry(page,page[3])).join('')}</nav>`
}
function barsShellHead(title){
  const [words,key]=barsMenu.search
  return `<div class="bars-shell-head"><h2 id="bars-shell-title">${esc(title)}</h2>`+
    `<button type="button" class="bars-shell-find" data-go="launcher" aria-label="${esc(words)}">${barsGlyph('srch')}<span>${esc(words)}</span>${barsKey(key)}</button></div>`
}
function barsGreeting(){
  const hour=new Date().getHours()
  return `Good ${hour>=5&&hour<12?'morning':hour<18&&hour>=12?'afternoon':'evening'}, ${barsPlayer()}`
}
commands.barsMenu=id=>{
  const route=barsMenu.routes[id]
  if(route!=='menu')return go(route)
  barsMenuPage=id
  if(view==='menu')render(false)
  else go('menu')
}

// open(): Home's tiles, then the page the sidebar picked.
function barsMenuContent(){
  const page=barsMenuPage
  const details={places:'Here: '+locationName(),characters:'Playing as '+barsPlayer(),apps:barsMenuApps().length+' installed',
    pockets:barsMenuCount('pockets')+' in pockets',build:'Pieces and saved layouts',devices:'Printers, watch and more'}
  const heading=([title,words,ic,label,route])=>`<div class="bars-menu-heading"><div>${title?`<h3>${esc(title)}</h3>`:''}<p>${esc(words.replace('%d',values.pocket_slots))}</p></div>`+
    (label&&routeAvailable(route)?`<button type="button" class="bars-menu-button" data-go="${route}">${barsGlyph(ic)}<span>${esc(label)}</span></button>`:'')+'</div>'
  const card=(art,title,detail,current,pill,words,action)=>`<div class="bars-menu-card"${current?' data-current':''}>${art}<div class="bars-menu-line"><span><b>${esc(title)}</b>${detail?`<small>${esc(detail)}</small>`:''}</span>`+
    (current?`<span class="bars-menu-pill">${esc(pill)}</span>`:`<button type="button" class="bars-menu-button primary" ${action} aria-label="${words} · ${esc(title)}">${words}</button>`)+'</div></div>'
  let body=''
  if(page==='places')body=heading(barsMenu.headings.places)+`<div class="bars-menu-grid three">${dockPlaces().map(place=>
    card(`<span class="bars-menu-art">${barsPlaceArt(place.id)}</span>`,place.name,{island:'Island',office:'Office',moon:'Moon'}[place.id],place.id===values.location,'Here','Go',`data-act="chooseLocation:${place.id}"`)).join('')}</div>`
  else if(page==='characters')body=heading(barsMenu.headings.characters)+`<div class="bars-menu-grid four">`+
    [['Kitt','Your character',gameData.kittPortrait],...(robotActive()?[[robotPlugin.label,'Plugin character',gameData.harborRobot.portrait]]:[])].map(([who,kind,portrait],i)=>
      card(`<span class="bars-menu-art face"><img src="${portrait}" alt="" draggable="false"></span>`,who,kind,who===barsPlayer(),'You','Play as',`data-act="barsPlayAs:${i}"`)).join('')+'</div>'
  else if(page==='apps')body=heading(barsMenu.headings.apps)+`<div class="bars-menu-grid six">${barsMenuApps().map(id=>{
    const art=barsAppIcon(id)
    return `<button type="button" class="bars-menu-app" data-go="${id}">${art?barsTile(art[0],art[1]):`<span class="bars-tile art">${badge(id)}</span>`}<small>${esc(name(id))}</small></button>`}).join('')}</div>`
  else if(page==='pockets')body=heading(barsMenu.headings.pockets)+`<div class="bars-menu-pockets">${barsPockets()}</div>`+
    heading(['Everything you carry','Items beyond the numbered slots stay in Pockets too.'])+`<button type="button" class="bars-menu-button primary wide" data-go="bag">${barsGlyph('bag')}<span>Open Pockets</span></button>`
  else body=`<div class="bars-menu-grid three">${barsMenu.tiles.map(([ic,tone,words,target])=>
    `<button type="button" class="bars-menu-tile" data-act="barsMenu:${target}">${barsTile(ic,tone)}<b>${esc(words)}</b><small>${esc(details[target]||'')}</small></button>`).join('')}</div>`+
    `<p class="bars-menu-label">Jump back in</p><div class="bars-menu-grid three">`+
    `<button type="button" class="bars-menu-jump" data-go="desktop">${barsTile('code','k')}<span><b>${esc(desks[values.selectedDesk])}</b><small>Your desks and apps</small></span>${barsGlyph('right',true)}</button>`+
    `<button type="button" class="bars-menu-jump" data-go="islands">${barsTile(onMoon()?'palm':'moon','n')}<span><b>Travel</b><small>Every place you can go</small></span>${barsGlyph('right',true)}</button></div>`
  return `<div class="bars-menu-page" data-menu-page="${page}">${body}</div>`
}
commands.barsPlayAs=i=>{values.previewCharacter=+i;commands.playCharacter()}

// The Menu window's sidebar and header, in place of the book's rail, bookmark and heading.
function syncBarsShell(){
  const page=view==='menu'&&barsActive()&&!guide&&!closed?barsMenuPage:null,sheet=book.querySelector('.sheet')
  book.toggleAttribute('data-bars-shell',page!==null)
  sheet.querySelector('.bars-shell-side')?.remove()
  book.querySelector('.bars-shell-head')?.remove()
  if(page===null)return
  const title=page==='home'?barsGreeting():barsMenu.pages.find(([id])=>id===page)[1]
  sheet.insertAdjacentHTML('afterbegin',barsSidebar(page))
  book.querySelector('.head').insertAdjacentHTML('afterbegin',barsShellHead(title))
}
