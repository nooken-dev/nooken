import {directory,game} from './session.mjs'
import {codeWindow,buildProbe} from './apps.mjs'
import {readFile} from 'node:fs/promises'
import {setTimeout as delay} from 'node:timers/promises'
import assert from 'node:assert/strict'
const path=await directory('editor')
console.log('Test',path)
await buildProbe()
const w=await codeWindow(path)
try{
  console.log('Controls',JSON.stringify(await w.inspect()).slice(0,820))
  const g=await game(path,[w])
  try{
    const current=await w.status()
    if(current.minimized){await w.run('restore');await delay(440);await w.place(4229,220,1280,800)}
    console.log('Ready', (await w.status()).size)
    await g.act('open')
    const record=await g.bind(0,w,true)
    console.log('VS Code initial',record.title)
    await g.image('code')
    const title=async()=> (await g.act('status')).list[0].title
    await g.click([472,163])
    await g.key('home',2)
    await g.text('Harbor 42 ')
    await delay(250)
    await g.image('typed')
    console.log('After typing',await title())
    const file=(await w.inspect()).find(i=>i.label==='File')
    await g.click(file?.center||[52,18])
    await delay(350)
    const menu=await w.inspect()
    console.log('Menu',JSON.stringify(menu.filter(i=>i.label.includes('Save'))).slice(0,490))
    await g.image('file')
    const save=menu.find(i=>i.label==='Save'||i.label.startsWith('Save ')&&i.label.includes('Ctrl+S'))
    // Electron may mark the popup subtree offscreen. This is the Save
    // row at the fixture's pinned zoom, confirmed in the game render.
    await g.click(save?.center || [109,344])
    await delay(580)
    const result=await readFile(w.a,'utf8')
    console.log('On disk',JSON.stringify(result).slice(0,74))
    await g.key('p',2)
    await delay(310)
    await g.text(w.b.replaceAll('\\','/'))
    await delay(600)
    await g.image('search')
    await g.key('enter')
    await delay(850)
    console.log('File title',await title())
    await g.image('opened')
    assert.match(result,/^Harbor 42 First island note/)
    // No save shortcut or disk write in the driver. The content check above
    // proves that both File and its actual Save row were clicked.
    assert.ok((await title()).includes('-b.txt'),'Opened B through Quick Open')
    console.log('PASS real VS Code menu, editing, save and second file')
  }finally{await g.close()}
}finally{
  // Only the dedicated profile created for this run.
  await w.close().catch(()=>{})
}
