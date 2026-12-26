// The offline inventory shares the same Pockets and album as the island sample.
const inventoryRecords=new Map([
  ['floor_notes',{kind:'paper',name:'Island notes.md',location:'Landside  (16.1, -5.6)',size:'6 B'}],
  ['lightstation_compass',{kind:'link',name:'Lightstation',url:'https://lightstation.example/log',location:'Pockets'}],
  ['trunk',{kind:'case',name:'Travel chest',location:'Landside  (-2.2, 5.2)'}],
  ['daylight',{kind:'frame',name:'The first day',location:'Seaside Studio'}],
  ['wall-print',{kind:'wall_frame',name:'Gallery frame',location:'Seaside Studio'}],
  ['rack-frame',{kind:'frame',name:'Photo frame',location:'Display rack · The Bindery'}],
  ['rack-radio',{kind:'tuner',name:'Radio dial',location:'Display rack · The Bindery'}],
  ['rack-drive',{kind:'usb',name:'USB drive',location:'Display rack · The Bindery'}],
  ['shore',{kind:'computer',name:'Garden desk',location:'Landside'}],
  ['shore-stick',{kind:'usb',name:'Studio drive',location:'Landside'}],
  ['tides',{kind:'code',name:'tides.ts'}],
  ['harbor-report',{kind:'paper',name:'Quarterly harbor maintenance and ferry scheduling review for the western landing 013.md'}],
  ['studio-record',{kind:'disc',name:'Pier sessions.ogg'}],
  ['studio-tape',{kind:'tape',name:'Moon comets.webm'}]
])
const inventoryBoxes=new Map([
  ['trunk',['tides','harbor-report']],['usb',[]],['case',[]],['basket',[]],['frame',[]],
  ['daylight',['album-photo-0']],['wall-print',[]],['rack-frame',[]],['rack-drive',[]],['shore-stick',[]],
  ['tv',['studio-tape']],['radio',['studio-record']],['wall_cinema',[]],['plotter',[]],['sorter',[]],['shelf',[]]
])
const boxState=new Map()
const groundItems=new Map()
const televisions=['tv','wall_cinema']
const players=[...televisions,'radio']
const photoFrames=['frame','wall_frame','wall_cinema']
const albumSource=index=>gameData.album[index]?.[3]||albumId(index)
const deskObjects=['tv','wall_cinema','radio','frame','wall_frame']
const storagePageSize=9
let inventoryBox='trunk',nextInventoryBox='',sendItem='usb',sendDevice='',requestedSend=null
let builtContainerSerial=0
const importedBytes=new Map()

function inventoryKind(id){
  if(albumFile(id))return 'photo'
  if(inventoryRecords.has(id))return inventoryRecords.get(id).kind
  const filename=importedFiles.get(id)
  if(filename){
    const extension=filename.split('.').at(-1).toLowerCase()
    if(['mp4','webm','mov'].includes(extension))return 'tape'
    if(['ogg','mp3','wav','flac'].includes(extension))return 'disc'
    return 'paper'
  }
  return ({code:'paper',pdf:'paper',sheet:'paper',note:'paper'})[id]||id
}
const inventorySpec=id=>gameData.inventoryKinds[inventoryKind(id)]||{}
function storedIn(id){
  if(pockets.includes(id))return 'bag'
  if(unnumberedItems.includes(id))return 'unnumbered'
  for(const [box,inside] of inventoryBoxes)if(inside.includes(id))return box
  return ''
}
function storedOffIsland(id){
  for(let parent=storedIn(id);parent;parent=storedIn(parent))if(parent==='bag'||parent==='unnumbered')return true
  return false
}
function inventoryAccepts(box,id){
  if(box===id)return false
  for(let parent=storedIn(box);parent;parent=storedIn(parent))if(parent===id)return false
  const spec=inventorySpec(id),accept=inventorySpec(box).accept||[]
  return accept.includes(inventoryKind(id))||(spec.file&&accept.includes('file'))||(spec.small&&accept.includes('small'))
}
function detachInventory(id){
  groundItems.delete(id)
  const holder=storedIn(id)
  if(holder==='bag'){
    const slot=pockets.indexOf(id)
    pockets[slot]=null
    if(held===slot)held=-1
  }else if(holder){
    const group=holder==='unnumbered'?unnumberedItems:inventoryBoxes.get(holder)
    group.splice(group.indexOf(id),1)
  }else rackItems.delete(id)
}
function moveInventory(id,box,numberedOnly=false){
  const source=storedIn(id)
  if(!id||source===box)return false
  const spare=pockets.slice(0,values.pocket_slots).indexOf(null)
  if(box==='bag'){
    if(spare<0&&numberedOnly){toast('Numbered pocket slots are full. Free a slot or add one.');return false}
    if(source==='unnumbered'&&!numberedOnly)return false
    detachInventory(id)
    if(spare<0)unnumberedItems.push(id)
    else pockets[spare]=id
    return true
  }
  if(!inventoryAccepts(box,id)){toast('This doesn’t fit in '+pocketTitle(box)+'.');return false}
  const inside=inventoryBoxes.get(box),capacity=inventorySpec(box).capacity
  if(inside.length>=capacity){
    if(capacity!==1){toast(pocketTitle(box)+' is full.');return false}
    const returning=source==='bag'?pockets.indexOf(id):spare
    const unnumbered=unnumberedItems.indexOf(id)
    detachInventory(id)
    if(unnumbered>=0)unnumberedItems.splice(unnumbered,0,inside[0])
    else if(returning>=0)pockets[returning]=inside[0]
    else unnumberedItems.push(inside[0])
    inside[0]=id
  }else{
    detachInventory(id)
    inside.push(id)
  }
  return true
}
function storageRoute(){
  inventoryBox=nextInventoryBox||'trunk'
  nextInventoryBox=''
}
commands.openStorage=id=>{
  if(!inventoryBoxes.has(id))return
  nextInventoryBox=id
  if(view==='storage'){storageRoute();redraw()}
  else go('storage')
}
function refreshAfterTransfer(id,side){
  const row=document.activeElement?.closest('.storage-row')
  const index=row?[...row.parentElement.children].indexOf(row):-1
  redraw()
  if(index<0)return
  const pane=content.querySelector(`[data-storage-pane="${side}"]`)
  const rows=pane.querySelectorAll('.storage-row')
  const next=rows[Math.min(index,rows.length-1)]
  const target=next?.querySelector('.chunk:enabled')||next?.querySelector('.storage-item')||
    pane.querySelector('input')||content.querySelector(`[data-storage-item="${CSS.escape(id)}"]`)
  target?.focus()
}
commands.storageTake=id=>{
  if(moveInventory(id,'bag')){refreshAfterTransfer(id,'inside');toast(pocketTitle(id)+' · Pockets')}
}
commands.storageInsert=(id,box=inventoryBox)=>{
  if(!moveInventory(id,box))return
  const kind=inventoryKind(box)
  if(kind==='plotter'){go('machine');return}
  if(players.includes(kind)&&inventoryKind(id)!=='photo'){go(kind==='radio'?'media':'cinema');return}
  if(photoFrames.includes(kind)){go('hud');toast('Framed '+pocketTitle(id));return}
  if(view==='storage')refreshAfterTransfer(id,'pockets')
  else go('hud')
  toast('Stored in '+pocketTitle(box))
}
commands.storageView=()=>{
  const image=albumFile(inventoryBoxes.get(inventoryBox)[0])
  if(image)commands.photo(gameData.album.indexOf(image))
}

function sideState(side){
  if(!boxState.has(inventoryBox))boxState.set(inventoryBox,{inside:{query:'',page:0},pockets:{query:'',page:0}})
  return boxState.get(inventoryBox)[side]
}
function storageItems(side){
  return side==='inside'?inventoryBoxes.get(inventoryBox):allPocketItems().filter(id=>inventoryAccepts(inventoryBox,id))
}
const storageTextMeasure=document.createElement('canvas').getContext('2d')
const storageLabelSizes=new ResizeObserver(entries=>{
  for(const {target} of entries)fitStorageTitle(target)
})
function fitStorageTitle(label){
  const title=label.parentElement.getAttribute('aria-label').replace(/[\r\n\t]/g,' ')
  const style=getComputedStyle(label)
  storageTextMeasure.font=`${style.fontWeight} ${style.fontSize} ${style.fontFamily}`
  const width=parseFloat(style.width)
  const measure=text=>storageTextMeasure.measureText(text).width
  if(measure(title)<=width){label.textContent=title;return}
  const chars=Array.from(title)
  const elide=keep=>{
    const tail=Math.floor(keep/2)
    return chars.slice(0,keep-tail).join('').trimEnd()+'…'+chars.slice(chars.length-tail).join('').trimStart()
  }
  let low=0,high=chars.length-1
  while(low<high){
    const keep=Math.ceil((low+high)/2)
    if(measure(elide(keep))<=width)low=keep
    else high=keep-1
  }
  label.textContent=elide(low)
}
function setupStorageLabels(){
  storageLabelSizes.disconnect()
  for(const label of content.querySelectorAll('.storage-title')){
    fitStorageTitle(label)
    storageLabelSizes.observe(label)
  }
}
document.fonts.ready.then(()=>{
  if(body.dataset.view==='storage')setupStorageLabels()
})
function storageResults(side){
  const state=sideState(side),items=storageItems(side).filter(compatiblePiece)
  const tokens=state.query.trim().toLowerCase().split(/\s+/).filter(Boolean)
  const filtered=items.filter(id=>tokens.every(word=>(pocketTitle(id)+' '+itemTitle(inventoryKind(id))).toLowerCase().includes(word)))
  const pages=Math.max(1,Math.ceil(filtered.length/storagePageSize))
  state.page=Math.max(0,Math.min(pages-1,state.page))
  const from=state.page*storagePageSize
  const visible=filtered.slice(from,from+storagePageSize)
  const inside=side==='inside',capacity=inventorySpec(inventoryBox).capacity
  const full=inventoryBoxes.get(inventoryBox).length>=capacity
  const empty=tokens.length?'No matches':inside?'Nothing stored here yet.':'No compatible items in your pockets.'
  const emptyAction=!inside&&!items.length&&!tokens.length&&inventoryKind(inventoryBox)==='computer'?
    act('Build a drive','place:usb','build'):''
  const searchTools=['inside','pockets'].some(name=>storageItems(name).filter(compatiblePiece).length>storagePageSize||sideState(name).query)
  return {searchTools,matches:filtered.length,counter:filtered.length?`${state.page+1} / ${pages}`:'0 / 0',
    previous:state.page>0,next:state.page<pages-1,
    tiles:visible.length?visible.map(id=>{
      const title=pocketTitle(id),op=inside?'storageTake':'storageInsert',swap=!inside&&full&&capacity===1
      const label=inside?'Move to Pockets':swap?'Swap':'Store here'
      const problem=!inside&&full&&!swap?pocketTitle(inventoryBox)+' is full.':''
      const tip=problem||(swap?'Move this item here and return the current item to Pockets.':label)
      const external=pocketUsesDefaultApp(id)
      const fileAction=external?'openDefaultFile':'item'
      const fileTip=external?'Open in default app':'View details'
      const details=external?gameIcon('Details · '+title,'item:'+id,'more'):''
      const fileHint=title+' · '+fileTip+(external?'\nRight-click or Shift + F10 for details':'')+'\nDrag to place'
      return `<div class="storage-row" ${swap?'data-swap':''}><button class="choice storage-item" data-storage-item="${id}" data-act="${fileAction}:${id}" aria-label="${esc(title)}" ${tooltipAttr(fileHint)}>${pocketArt(id)}<span class="storage-title">${esc(title)}</span></button>${details}
        ${gameAction(label,op+':'+id,inside?'forward':swap?'repeat':'back','',tip,`aria-label="${esc(label+' · '+title)}" ${problem?'disabled':''}`)}</div>`
    }).join(''):`<div class="storage-empty">${hint(empty)}${emptyAction}</div>`}
}
function storagePane(side){
  const label=side==='inside'?'Stored here':'In your pockets',results=storageResults(side),state=sideState(side)
  return `<section class="storage-pane" data-storage-pane="${side}" aria-label="${label}">
    <h3>${label}</h3>
    ${results.searchTools?`<div class="storage-search"><input class="sink-text" type="search" aria-label="Find in ${label}" placeholder="Find an item." data-storage-query="${side}" value="${esc(state.query)}" ${tooltipAttr(results.matches+' matching items')}>
      ${gameIcon('Previous page','storagePage:'+side+':-1','left',results.previous?'':'disabled')}<output>${results.counter}</output>
      ${gameIcon('Next page','storagePage:'+side+':1','right',results.next?'':'disabled')}</div>`:''}
    <div class="gameplay-scroll"><div class="storage-rows" data-storage-grid>${results.tiles}</div></div></section>`
}
function refreshStoragePane(side){
  const pane=content.querySelector(`[data-storage-pane="${side}"]`),results=storageResults(side)
  if(!pane)return
  pane.querySelector('.gameplay-scroll').scrollTop=0
  pane.querySelector('[data-storage-grid]').innerHTML=results.tiles
  pane.querySelector('[data-storage-query]').dataset.tooltip=results.matches+' matching items'
  pane.querySelector('output').textContent=results.counter
  pane.querySelector('[data-act$=":-1"]').disabled=!results.previous
  pane.querySelector('[data-act$=":1"]').disabled=!results.next
  setupStorageLabels()
}
commands.storagePage=(side,step)=>{
  sideState(side).page+=Number(step)
  refreshStoragePane(side)
  const pane=content.querySelector(`[data-storage-pane="${side}"]`)
  if(pane.querySelector(`[data-act$=":${step}"]`).disabled){
    pane.querySelector('.storage-item')?.focus()
  }
}
content.addEventListener('input',event=>{
  const side=event.target.dataset.storageQuery
  if(!side)return
  Object.assign(sideState(side),{query:event.target.value,page:0})
  refreshStoragePane(side)
})
const storageCaption={wall_cinema:'Insert a photo for still art or a videotape for a moving picture.',tv:'Insert a videotape to watch it on this TV.',
  radio:'Place a record in the stereo to listen.',frame:'Choose a photograph to display in this frame.',wall_frame:'Choose a photograph to display in this frame.',
  usb:'Keep island files together or export them as a ZIP.'}
function storageImportTarget(box=inventoryBox){
  const kind=inventoryKind(box)
  return ['computer','tv','wall_cinema','radio','frame','wall_frame','plotter'].includes(kind)?'':box
}
function storageActions(kind,inside){
  const id=inventoryBox,media=inside[0],direct=storedIn(id)==='bag'
  return actions(act('Details','item:'+id,'more'),kind==='usb'?act('Project files','openDriveDrawer:'+id,'folder'):'',inventorySpec(id).capacity>1?to('organize','Organize','group'):'',
    ['sorter','nas','plotter'].includes(kind)?to('machine','Controls','settings'):'',
    photoFrames.includes(kind)&&media&&inventoryKind(media)==='photo'?act('View','storageView','eye'):'',
    players.includes(kind)&&media&&inventoryKind(media)!=='photo'?to(kind==='radio'?'media':'cinema','Play','play'):'',
    direct?act(pockets[held]===id?'Free hands':'Hold','hold:'+id,'bag'):'',to('hud','Done','check','primary'))
}
group('Pockets','bag')
register('storage','Storage','drawer',()=>{
  const kind=inventoryKind(inventoryBox),inside=inventoryBoxes.get(inventoryBox),count=inside.length
  const target=storageImportTarget()
  const caption=storageCaption[kind]||''
  const tools=actions(pocketArt(inventoryBox),`<span class="sink-tag storage-capacity">${count} of ${inventorySpec(inventoryBox).capacity} slots</span>`,
    kind==='usb'?act('Open ZIP','storageImport:zip','folder'):'',
    target?act('Import files',`storageImport::${target}`,'download'):'',
    kind==='usb'?gameAction('Export ZIP','storageExport','upload','',inside.length?'':'A ZIP needs files or bookmarks. Source pins stay on the island.',inside.length?'':'disabled'):'')
  const intro=hint(caption)+(target?hint('Choose Import files to copy from your computer. Files that don’t fit go to Pockets.'):'')
  return `<div class="gameplay-panel storage-screen">${intro?`<div class="storage-intro">${intro}</div>`:''}${tools}<div class="storage-panes">${storagePane('inside')}${storagePane('pockets')}</div>${storageActions(kind,inside)}</div>`
},'containers files inside transfer')
screens.get('storage').title=()=>pocketTitle(inventoryBox)

function sendRoute(previous){
  const fallback=previous==='photo'?albumSource(photo):selectedItem
  sendItem=requestedSend?.id||fallback
  sendDevice=requestedSend?.device||''
  requestedSend=null
}
commands.openSend=(id,device='')=>{
  requestedSend={id,device}
  go('send_to')
  content.querySelector('[data-destination-search]')?.focus()
}
function destinationsFor(id,device){
  const rank=box=>storedIn(box)==='bag'?0:storedOffIsland(box)?1:pocketLocation(box).startsWith('Landside')?2:3
  return [...inventoryBoxes].filter(([box])=>{
    const kind=inventoryKind(box)
    if(inventoryRecords.get(box)?.built&&!storedIn(box)&&!builderState.paint.some(piece=>piece.id===box))return false
    if(!inventoryAccepts(box,id)||storedIn(id)===box)return false
    if(storedOffIsland(box)&&deskObjects.includes(kind))return false
    if(device==='tv')return televisions.includes(kind)
    return !device||kind===device
  }).sort(([a],[b])=>rank(a)-rank(b)||inventorySpec(a).capacity-inventorySpec(b).capacity)
}
function createPlacedContainer(kind){
  if(!inventorySpec(kind).capacity)return kind
  const id='placed-container-'+ ++builtContainerSerial
  inventoryRecords.set(id,{kind:inventoryKind(kind),name:pocketTitle(kind),built:true,location:'Landside'})
  inventoryBoxes.set(id,[])
  return id
}
register('send_to','Send to…','send',()=>{
  const candidates=destinationsFor(sendItem,sendDevice)
  const entries=candidates.map(([id,inside])=>{
    const capacity=inventorySpec(id).capacity,swap=capacity===1&&inside.length>0
    const label=swap?'Swap':'Store here',name=pocketTitle(id),place=pocketLocation(id)
    const problem=!swap&&inside.length>=capacity?name+' is full.':''
    const summary=place+'   ·   '+inside.length+' of '+capacity+' slots'
    return card('',`<div class="transfer-target" data-destination="${esc(name+' '+itemTitle(inventoryKind(id))+' '+place)}">${pocketArt(id)}<div><strong>${esc(name)}</strong>${hint(problem||summary)}</div>
      ${gameAction(label,'storageInsert:'+sendItem+':'+id,swap?'repeat':'send','',problem||label+' · '+name+'\n'+summary,`aria-label="${esc(label+' · '+name)}" ${problem?'disabled':''}`)}</div>`)
  }).join('')
  const placeholder=sendDevice?'Find a device':'Find a drive, case or shelf'
  const filter=entries?`<input type="search" class="sink-text" data-destination-search placeholder="${placeholder}" aria-label="${placeholder}">`:''
  return `<div class="gameplay-panel transfer-screen">${hint('Choose where to move '+pocketTitle(sendItem)+'.')}${filter}<div class="gameplay-scroll transfer-targets">${entries||hint('Add a compatible object in the builder first.')}<p hidden data-destination-empty>No matches</p></div>${actions(act('Cancel','back','','cancel'),act('Open builder','startBuilder','build'))}</div>`
},'compatible destination insert swap')
content.addEventListener('input',event=>{
  if(!event.target.matches('[data-destination-search]'))return
  const terms=event.target.value.toLowerCase().split(/\s+/).filter(Boolean)
  const list=content.querySelector('.transfer-targets')
  let found=false
  for(const target of list.querySelectorAll('[data-destination]')){
    const visible=terms.every(term=>target.dataset.destination.toLowerCase().includes(term))
    target.closest('.bay-card').hidden=!visible
    if(visible)found=true
  }
  list.querySelector('[data-destination-empty]').hidden=found
  list.scrollTop=0
})

function rememberImportedFile(file){
  const id='import-'+importedFiles.size
  importedFiles.set(id,file.name)
  importedBytes.set(id,file)
  if(file.type.startsWith('image/')||/\.(png|jpeg|jpg|webp|gif)$/i.test(file.name))
    appendAlbumPhoto(id,file.name,URL.createObjectURL(file),'Landside')
  return id
}
commands.storageImport=(type,box=inventoryBox)=>{
  const field=document.createElement('input')
  field.type='file';field.multiple=true
  if(type==='zip')field.accept='.zip,application/zip'
  field.addEventListener('change',async()=>{
    try{
      const files=type==='zip'?await unpackStorageZip(field.files[0],inventorySpec(box).capacity):[...field.files]
      for(const file of files){
        const id=rememberImportedFile(file)
        if(inventoryAccepts(box,id)&&inventoryBoxes.get(box).length<inventorySpec(box).capacity)moveInventory(id,box)
        else if(pockets.slice(0,values.pocket_slots).includes(null))moveInventory(id,'bag')
        else unnumberedItems.push(id)
      }
      if(view==='storage'||view==='machine'&&box==='sorter')redraw()
    }catch{toast('Couldn’t open this ZIP.')}
  },{once:true})
  field.click()
}
const zipCrcTable=Uint32Array.from({length:256},(_,i)=>{
  for(let bit=0;bit<8;bit++)i=(i>>>1)^((i&1)?0xedb88320:0)
  return i
})
function zipCrc(bytes){
  let crc=0xffffffff
  for(const byte of bytes)crc=(crc>>>8)^zipCrcTable[(crc^byte)&255]
  return (crc^0xffffffff)>>>0
}
function packStorageZip(files){
  const body=[],directory=[],encoder=new TextEncoder()
  let offset=0,directoryLength=0
  for(const [label,bytes] of files){
    const name=encoder.encode(label),local=new DataView(new ArrayBuffer(30)),entry=new DataView(new ArrayBuffer(46))
    const values=[zipCrc(bytes),bytes.length,bytes.length]
    local.setUint32(0,0x04034b50,true);local.setUint16(4,20,true);local.setUint16(6,0x800,true)
    local.setUint16(12,0x21,true);local.setUint16(26,name.length,true)
    entry.setUint32(0,0x02014b50,true);entry.setUint16(4,20,true);entry.setUint16(6,20,true);entry.setUint16(8,0x800,true)
    entry.setUint16(14,0x21,true);entry.setUint16(28,name.length,true);entry.setUint32(42,offset,true)
    for(const [i,value] of values.entries()){local.setUint32(14+i*4,value,true);entry.setUint32(16+i*4,value,true)}
    body.push(local.buffer,name,bytes)
    directory.push(entry.buffer,name)
    offset+=local.byteLength+name.length+bytes.length
    directoryLength+=entry.byteLength+name.length
  }
  const end=new DataView(new ArrayBuffer(22))
  end.setUint32(0,0x06054b50,true);end.setUint16(8,files.length,true);end.setUint16(10,files.length,true)
  end.setUint32(12,directoryLength,true);end.setUint32(16,offset,true)
  return new Blob([...body,...directory,end.buffer],{type:'application/zip'})
}
async function unpackStorageZip(file,limit){
  const raw=await file.arrayBuffer(),directory=new DataView(raw),decoder=new TextDecoder(),files=[]
  let end=raw.byteLength-22
  while(end>=Math.max(0,raw.byteLength-65557)){
    if(directory.getUint32(end,true)===0x06054b50&&end+22+directory.getUint16(end+20,true)===raw.byteLength)break
    end--
  }
  if(end<Math.max(0,raw.byteLength-65557))throw Error('ZIP directory missing')
  const count=directory.getUint16(end+10,true)
  let entry=directory.getUint32(end+16,true)
  for(let i=0;i<count&&files.length<limit;i++){
    if(directory.getUint32(entry,true)!==0x02014b50)throw Error('ZIP entry missing')
    const method=directory.getUint16(entry+10,true),crc=directory.getUint32(entry+16,true)
    const length=directory.getUint32(entry+20,true),size=directory.getUint32(entry+24,true),nameLength=directory.getUint16(entry+28,true)
    const name=decoder.decode(new Uint8Array(raw,entry+46,nameLength)).split(/[\\/]/).at(-1)
    const start=directory.getUint32(entry+42,true)
    entry+=46+nameLength+directory.getUint16(entry+30,true)+directory.getUint16(entry+32,true)
    if(!name)continue
    if(directory.getUint32(start,true)!==0x04034b50||![0,8].includes(method))throw Error('Unsupported ZIP entry')
    const data=start+30+directory.getUint16(start+26,true)+directory.getUint16(start+28,true)
    let bytes=new Uint8Array(raw,data,length)
    if(method===8){
      let expanded=0
      const checkSize=new TransformStream({transform(chunk,controller){
        expanded+=chunk.byteLength
        if(expanded>size)throw Error('ZIP entry is larger than declared')
        controller.enqueue(chunk)
      }})
      const stream=new Blob([bytes]).stream().pipeThrough(new DecompressionStream('deflate-raw')).pipeThrough(checkSize)
      bytes=new Uint8Array(await new Response(stream).arrayBuffer())
    }
    if(bytes.length!==size||zipCrc(bytes)!==crc)throw Error('Invalid ZIP entry')
    files.push(new File([bytes],name))
  }
  return files
}
commands.storageExport=async(box=inventoryBox)=>{
  const list=inventoryBoxes.get(box),files=[]
  for(const id of list){
    if(!inventorySpec(id).file&&inventoryKind(id)!=='link')continue
    const asset=albumFile(id)?.[1]
    const local=importedBytes.get(id),name=pocketTitle(id)
    const source=local?await local.arrayBuffer():asset?await (await fetch(asset)).arrayBuffer():null
    const bytes=source?new Uint8Array(source):new TextEncoder().encode(id==='link'?(values.itemUrl||'https://godotengine.org/'):name+'\nLandside sample file\n')
    files.push([name,bytes])
  }
  if(!files.length){toast('A ZIP needs files or bookmarks. Source pins stay on the island.');return}
  const file=packStorageZip(files)
  const url=URL.createObjectURL(file),link=document.createElement('a')
  link.href=url;link.download=pocketTitle(box)+'.zip';link.click()
  setTimeout(()=>URL.revokeObjectURL(url),1000)
}

const savedLayouts=new Map()
let layoutSerial=0,layoutDraft=null,layoutRemoval=''
const layoutKind=id=>inventoryKind(id)
function selectionLayout(){
  const selected=builderState.groupSelection.length?builderState.groupSelection:[builderState.selection]
  const furniture=selected.filter(piece=>piece&&!inventorySpec(piece.id).file&&!['link','code_pin'].includes(layoutKind(piece.id)))
  if(!furniture.length)return null
  const first=furniture[0],kind=layoutKind(first.id)
  const pieces=furniture.map(piece=>({id:layoutKind(piece.id),x:piece.x-first.x,y:piece.y-first.y,angle:piece.angle,finish:piece.finish||0}))
  const omitted=furniture.reduce((count,piece)=>count+(inventoryBoxes.get(piece.id)?.length||0),selected.length-pieces.length)
  return {name:itemTitle(kind)+' set',icon:kind,pieces,yard:pieces.some(piece=>inventorySpec(piece.id).yard),omitted}
}
function beginLayoutEdit(layout){
  layoutDraft=layout
  values.layoutNameDraft=layout.name
  go('name_layout')
  const field=content.querySelector('[data-store=layoutNameDraft]')
  field?.focus()
  field?.select()
}
commands.saveSelectedLayout=()=>{
  const layout=selectionLayout()
  if(layout)beginLayoutEdit(layout)
  else toast('Select furniture or scenery to copy. Files and links keep their own identity.')
}
commands.copyBuildSelection=()=>{
  const plan=selectionLayout()
  if(!plan)return
  clearBuild()
  Object.assign(builderState,{plan,mode:'place',piece:plan.icon})
  redraw()
}
commands.renameLayout=id=>{const layout=savedLayouts.get(id);if(layout)beginLayoutEdit(layout)}
commands.storeLayout=()=>{
  const label=(values.layoutNameDraft||'').trim().slice(0,48)
  if(!label){toast('Give your layout a name.');content.querySelector('[data-store=layoutNameDraft]')?.focus();return}
  const layout=layoutDraft||fallbackLayout(),id=layout.id||'layout-'+ ++layoutSerial
  if(layout.id)savedLayouts.set(id,{...layout,name:label})
  else{
    const previous=[...savedLayouts]
    savedLayouts.clear();savedLayouts.set(id,{...layout,id,name:label})
    for(const [key,value] of previous)savedLayouts.set(key,value)
  }
  layoutDraft=null
  back()
  if(view==='builder'){
    builderState.group='Sets'
    builderState.open=true
    redraw()
  }
  toast('Saved '+label+' in Sets.')
}
commands.askForgetLayout=id=>{layoutRemoval=id;go('remove_layout')}
commands.forgetLayout=()=>{
  savedLayouts.delete(layoutRemoval)
  buildPins.delete(layoutRemoval)
  layoutRemoval=''
  back()
}
commands.layoutsBuilder=()=>{
  if(history.at(-1)?.view==='builder'){back();return}
  commands.startBuilder()
}
commands.placeLayout=id=>{
  const plan=savedLayouts.get(id)
  if(!plan||!compatiblePiece(id))return
  clearBuild()
  Object.assign(builderState,{plan,mode:'place',piece:id,group:'Sets',open:true,planFinish:null})
  if(view==='builder')redraw()
  else{history.length=0;go('builder',true)}
}
commands.originalFinishes=()=>{builderState.planFinish=null;redraw()}
function layoutPieces(plan,x,y,angle,finish){
  const radians=angle*Math.PI/180,cos=Math.cos(radians),sin=Math.sin(radians)
  return plan.pieces.map(piece=>({...piece,id:createPlacedContainer(piece.id),x:x+piece.x*cos-piece.y*sin,y:y+piece.x*sin+piece.y*cos,
    angle:(piece.angle+angle)%360,finish:finish??piece.finish}))
}
const fallbackLayout=()=>({name:'Oak workbench set',icon:'desk',pieces:[{id:'desk',x:0,y:0,angle:0,finish:0}],yard:false,omitted:0})
group('Build','build')
register('my_layouts','Your layouts','grid',()=>{
  const list=[...savedLayouts].filter(([id])=>compatiblePiece(id)).map(([id,layout])=>`<div class="layout-entry">${pocketArt(layout.icon)}<div><strong>${esc(layout.name)}</strong>${hint(layout.pieces.length+' pieces'+(layout.yard?'   ·   Outdoors':''))}</div>
    ${gameIcon('Rename layout','renameLayout:'+id,'edit')}${gameIcon('Forget this layout','askForgetLayout:'+id,'trash')}${act('Place','placeLayout:'+id,'build')}</div>`).join('')
  const empty=`<div class="layout-empty">${pocketArt('toolbox',2)}<h3>Start with your favorite pieces</h3>${hint('Select furniture in Builder. Hold Shift to include more pieces, then press Ctrl + S to save the set here.')}</div>`
  return `<div class="gameplay-panel layout-library"><div class="gameplay-scroll">${list||empty}</div>
    <footer class="actions gameplay-commit">${act('Builder','layoutsBuilder','build')}${act('Done','back','check','primary')}</footer></div>`
},'saved sets furniture arrangements templates')
screens.get('my_layouts').subtitle=()=> 'Choose a set to place. Each copy can be edited independently.'
register('name_layout','Save layout','edit',()=>{
  const plan=layoutDraft||fallbackLayout()
  const name=plan.id?'Save name':'Save in Sets'
  return `<div class="gameplay-panel layout-form">${hint('Use this arrangement in another room or work corner.')}
    <div class="layout-summary"><div>${plan.pieces.slice(0,6).map(piece=>pocketArt(piece.id)).join('')}</div><div><span class="sink-tag">${plan.pieces.length} pieces</span>
    ${plan.yard?'<span class="sink-tag">Outdoors</span>':''}${plan.omitted?`<span class="sink-tag">${plan.omitted} items stay behind</span>`:''}</div></div>
    ${hint('Computers open the active project. Files, web links and device connections stay with their originals.')}
    ${input('Name the layout','layoutNameDraft',plan.name,'Name the layout',false,48)}
    <footer class="actions">${act('Cancel','back','','cancel')}${act(name,'storeLayout','check','primary')}</footer></div>`
})
screens.get('name_layout').title=()=>layoutDraft?.id?'Rename layout':'Save layout'
register('remove_layout','Remove this layout?','trash',()=>`<div class="gameplay-panel layout-removal">
    ${hint('Every placed copy will stay on your island. Only this saved layout will be removed.')}
    <footer class="actions gameplay-commit">${act('Cancel','back','','cancel')}${gameAction('Remove layout','forgetLayout','trash','danger','',savedLayouts.has(layoutRemoval)?'':'disabled')}</footer></div>`)
screens.get('remove_layout').subtitle=()=>savedLayouts.get(layoutRemoval)?.name||fallbackLayout().name
content.addEventListener('keydown',event=>{
  if(view==='name_layout'&&event.key==='Enter'&&event.target.matches('[data-store=layoutNameDraft]')){
    event.preventDefault();event.stopPropagation();commands.storeLayout()
  }
})
