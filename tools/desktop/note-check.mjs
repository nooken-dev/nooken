import {directory,game} from './session.mjs'
import {notepad,buildProbe,cleanupNote} from './apps.mjs'
import {readFile} from 'node:fs/promises'
import {join} from 'node:path'
import {setTimeout as delay} from 'node:timers/promises'
import assert from 'node:assert/strict'
const path=process.argv[2]||await directory('notepad')
console.log('Test',path)
await buildProbe()
const w=await notepad(path)
console.log('Initial',JSON.stringify(await w.status()))
const after=w.maximized?await w.status():await w.place(145,150,1040,757)
console.log('Placed',JSON.stringify(after))
const run=await directory('note-game')
console.log('Game',run)
const g=await game(run,[w])
try{
  await g.act('open')
  const record=await g.bind(0,w,true)
  console.log('Rendering',JSON.stringify(record))
  const original=await readFile(w.file,'utf8')
  await g.act('walk_up')
  const [x,y]=after.edit.client
  await g.click([x+72,y+18])
  console.log('Clicked',(await w.status()).edit)
  await g.key('home',2)
  await g.text('Blue tide')
  const typed=(await w.status()).edit
  console.log('Typed',typed)
  await g.key('backspace')
  await g.text('al')
  console.log('Edited',(await w.status()).edit)
  await g.key('s',2)
  await delay(500)
  const read=await readFile(w.file,'utf8')
  console.log('Saved',read.startsWith('Blue tidal'))
  await g.click([x+22,y+17],{to:[x+140,y+17]})
  const selected=(await w.status()).edit
  console.log('Selected',selected)
  await g.click([x+110,y+60],{button:5,count:6})
  const scrolled=(await w.status()).edit
  console.log('Scrolled',scrolled.first)

  console.log('Stats',JSON.stringify((await g.act('metrics')).metrics))
  assert.ok(typed.preview.startsWith('Blue tide'))
  assert.equal(read,'Blue tidal'+original)
  assert.ok(selected.select[1]>selected.select[0])
  assert.ok(scrolled.first>selected.first)
  assert.ok((await g.key('escape')).gameplay)
  await cleanupNote(w,g)
  await g.act('release')
}finally{await g.close()}
