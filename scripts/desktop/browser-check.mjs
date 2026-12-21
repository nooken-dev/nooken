import { directory, game } from './session.mjs'
import { browser,play } from './browser.mjs'
import { buildProbe,until } from './apps.mjs'
import { setTimeout as delay } from 'node:timers/promises'
import assert from 'node:assert/strict'
const path=await directory('browser')
console.log('Test',path)
await buildProbe()
const w=await browser(path,process.argv.includes('--edge')?'edge':'chrome')
try {
  const covered=process.argv.includes('--covered')
  const g=await game(path,[w],covered?{position:'1100,235'}:{})
  try {
    const cover=async()=>{
      const {game:[x,y]}=await w.run('paired',g.ready.window)
      await w.place(x+120,y+102,1024,732)
    }
    if(covered)await cover()
    await g.act('open')
    await g.bind(0,w,true)
    console.log('Page',w.latest().page,w.latest().visible)
    if(covered)console.log('Geometry',JSON.stringify(await w.run('paired',g.ready.window)))
    await play(g,w)
    await g.image('video')
    await g.click([175,260],{button:5,count:4})
    await until(()=>w.latest().scroll>120,'wheel scroll')
    console.log('Scrolled',w.latest().scroll,'px')
    await g.key('home')
    await delay(490)
    const original=await w.status()
    const feed=async()=> (await g.act('status')).list[0]
    const measure=async name=>{
      await delay(1200)
      const start=await feed()
      const count=w.latest().videoFrames
      await delay(2300)
      const stop=await feed()
      console.log(name,stop.state,stop.path,stop.width+'x'+stop.height,'received',stop.received-start.received,
        'presented',stop.frames-start.frames,'video',w.latest().videoFrames-count,'visibility',w.latest().visible)
      return stop
    }
    await measure('On display')
    await w.place(4600,592,984,676)
    await measure('Off display')
    if(covered)await cover()
    else await w.place(...original.outer)
    await g.act('focus')
    const restored=await measure('Restored')
    await w.run('min')
    await measure('Minimized')
    await w.run('restore')
    await delay(525)
    if(covered)await cover()
    await g.act('focus')
    const after=await measure('Resumed')
    assert.ok(after.state==='live'&&after.frames>restored.frames)
    if(covered){
      const paired=await w.run('paired',g.ready.window)
      console.log('After resume',JSON.stringify(paired))
      assert.ok(paired.behind&&paired.inside,'Window is physically covered by Godot')
      assert.ok(after.frames-restored.frames>10 && w.latest().visible==='visible','Video continued behind the game')
    }
    console.log('PASS browser navigation + scrolling + playback + resume')
  } finally {await g.close()}
} finally {await w.stop()}
