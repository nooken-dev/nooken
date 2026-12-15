import {directory,game} from './session.mjs'
import {buildProbe,calculator} from './apps.mjs'
import {setTimeout as delay} from 'node:timers/promises'
import assert from 'node:assert/strict'
const path=await directory('calc')
console.log('Test',path)
await buildProbe()
const w=await calculator(path)
try{
  console.log('Calculator controls',JSON.stringify(w.children.map(c=>c.kind)),w.exe,w.size)
  const g=await game(path,[w])
  try{
    await g.act('open')
    await g.bind(0,w,true)
    const controls=await w.inspect()
    const key=id=>{
      const point=controls.find(c=>c.id===id)
      if(!point) throw Error('Missing button '+id)
      return g.click(point.center)
    }
    const result=async()=> (await w.inspect()).find(c=>c.id==='CalculatorResults')?.label
    await g.act('metrics')
    console.log('Before',await result())
    for(const id of ['clearButton','num4Button','num2Button','plusButton','num8Button','equalButton']){
      await key(id)
      console.log('Pressed',id,await result())
    }
    const answer=await result()
    await delay(350)
    await g.image('calc')
    console.log('Metrics',JSON.stringify((await g.act('metrics')).metrics))
    assert.match(answer||'',/50$/)
    await g.key('escape')
    await w.close()
    await delay(450)
    const state=await g.act('status')
    assert.equal(state.list[0].state,'closed')
    console.log('PASS 42 + 8 = 50, closed monitor stops')
  }finally{await g.close()}
}finally{if(await w.status().catch(()=>false))await w.close()}
