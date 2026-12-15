import { directory, game, save } from './session.mjs'
import { browser, play } from './browser.mjs'
import { buildProbe, calculator, codeWindow, until } from './apps.mjs'
import { readFile } from 'node:fs/promises'
import { join } from 'node:path'
import { setTimeout as delay } from 'node:timers/promises'
import assert from 'node:assert/strict'
const path=await directory('trio')
console.log('Test',path)
await buildProbe()
const apps=[]
try{
  const calc=await calculator(path)
  apps.push(calc)
  const code=await codeWindow(path)
  apps.push(code)
  const web=await browser(path,'chrome',true)
  apps.unshift(web)
  const g=await game(path,apps)
  try {
    const [x,y]=[60,62]
    await web.place(x+105,y+128,1024,732)
    await g.act('open')
    await g.image('pick')
    for(let id=0;id<3;id++)await g.bind(id,apps[id],true)
    const list=async()=> (await g.act('status')).list.sort((a,b)=>a.id-b.id)
    const original=await list()
    assert.ok(original.every(it=>it.path==='GPU'&&it.state==='live'))
    assert.equal(new Set(original.map(it=>it.pid)).size,3,'Three native processes')
    assert.equal((await g.act('walk_up',{id:0})).active,0)
    console.log('Isolated background-playback profile',web.latest().visible)
    await play(g,web)
    const started=web.latest().videoFrames
    const previous=(await list())[0].frames
    assert.equal((await g.act('focus',{id:1})).active,1)
    const controls=await calc.inspect()
    const result=async()=> (await calc.inspect()).find(c=>c.id==='CalculatorResults')?.label
    for(const key of ['clearButton','num7Button','multiplyButton','num3Button','equalButton']){
      const target=controls.find(it=>it.id===key)
      assert.ok(target,key)
      await g.click(target.center,{id:1})
    }
    await until(async()=>/21$/.test(await result()),'7 × 3 = 21')
    console.log('Calculator',await result())
    assert.equal((await g.act('focus',{id:2})).active,2)
    await g.click([356,174],{id:2})
    await g.key('home',2)
    await g.text('Dock test ')
    await g.key('s',2)
    await until(async()=>/^Dock test First island/.test(await readFile(code.a,'utf8')),'VS Code saved')
    assert.match(await result(),/21$/)
    console.log('Editor saved, calculator unchanged')
    const after=(await list())[0].frames
    console.log('Background video',web.latest().videoFrames-started,'monitor updates',after-previous)
    assert.ok(web.latest().videoFrames>started+10 && after-previous>10)
    assert.ok((await g.key('escape')).gameplay)
    await delay(640)
    await g.image('three')
    await web.place(x+111,y+70,1216,810)
    const changed=await until(async()=>{
      const fresh=await list()
      return fresh[0].width!==original[0].width && fresh[0].state==='live' && fresh[0].frames>after+6&&fresh
    },'Resized screen')
    console.log('Resized',changed.map(v=>[v.width,v.height]))
    for(const i of [1,2]){
      assert.equal(original[i].width,changed[i].width)
      assert.equal(original[i].height,changed[i].height)
      assert.equal(changed[i].state,'live')
    }
    const metrics=await g.act('benchmark',{seconds:6,warmup:1.5,overlay:true},18000)
    await save(join(path,'mixed.json'),metrics)
    console.log('Mixed',metrics.game_fps,'game fps, updates',metrics.monitors.map(m=>m.update_fps))
    await g.key('f9')
    await g.act('release',{id:1})
    const rest=await list()
    assert.deepEqual(rest.map(m=>m.id),[0,2])
    assert.ok(rest.every(m=>m.state==='live'))
    assert.match(await result(),/21$/)
    await g.act('focus',{id:0})
    await g.click([148,624],{button:5,count:4})
    await until(()=>web.latest().scroll>120,'scroll resized browser')
    console.log('PASS three processes, walking click, switched focus, preserved state, live resize, independent release and scroll')
  } finally {await g.close()}
} finally {
  for (const item of apps) await (item.source?item.stop():item.close()).catch(e=>console.error('Test cleanup',item.kind,e.message))
}
