import {mkdir,writeFile} from 'node:fs/promises'
import {directory,game} from './session.mjs'
import {buildProbe,open,windowOf,until,native} from './apps.mjs'
import {setTimeout as delay} from 'node:timers/promises'
import {join,basename} from 'node:path'
import assert from 'node:assert/strict'

const path=await directory('folder')
const label='Nooken-'+basename(path)
const outer=join(path,label)
const inner=join(outer,label+'-inside')
const marker=label+'-test'
await mkdir(inner,{recursive:true})
await writeFile(join(inner,marker+'.txt'),'A temporary test of File Explorer.\r\n'+marker+'\r\n')
await buildProbe()
assert.equal((await native('explorer',label,'list')).length,0)
open(join(process.env.SystemRoot,'explorer.exe'),['/n,',outer])
console.log('Test',path)
const w=await windowOf('explorer',label)
try{
  await delay(680)
  const row=async suffix=>until(async()=>{
    const all=await w.inspect()
    const matches=all.filter(c=>c.label.includes(suffix))
    return matches.find(c=>c.kind==='ListItem') || matches.find(c=>c.kind==='Text')
  },'a test item in Explorer',7000)
  const dir=await row(label+'-inside')
  console.log('Explorer folder',dir.kind,dir.center,(await w.status()).size)
  const g=await game(path,[w])
  try{
    await g.act('open')
    await g.bind(0,w,true)
    await g.click(dir.center,{double:true,count:2})
    await delay(510)
    const item=await row(marker)
    console.log('Explorer file',item.kind,item.center)
    const here=await g.act('status')
    assert.ok(here.list[0].title.includes(label+'-inside'))
    assert.equal((await native('notepad',marker,'list')).length,0)
    await g.click(item.center,{double:true,count:2})
    const note=await windowOf('notepad',marker)
    const contents=await until(async()=>(await note.status()).edit?.verified,'new tab matched test content')
    assert.ok(contents)
    console.log('PASS Explorer opened test folder and file in Notepad')
    await g.setApps([w,note])
    await g.bind(1,note)
    const before=await note.status()
    if(before.edit?.verified)await g.key('w',2)
    await g.key('escape')
    await g.act('release',{id:1})
    await g.act('release')
  }finally{await g.close()}
}finally{
  // Only this uniquely named disposable folder may be closed.
  if(await w.status().catch(()=>null))await w.close()
}
