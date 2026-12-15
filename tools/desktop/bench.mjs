// Real native WGC sources with measured OnPaint rates. Each surface has an
// independent HWND, capture item, pool, material, shared textures and fences.
import { spawn, execFile } from 'node:child_process'
import { promisify } from 'node:util'
import { createInterface } from 'node:readline'
import { basename, join } from 'node:path'
import { once } from 'node:events'
import { stat } from 'node:fs/promises'
import assert from 'node:assert/strict'
import { base, out, directory, game, save } from './session.mjs'
import { buildProbe, until, native } from './apps.mjs'

const flag=(key,def)=>process.argv.find(a=>a.startsWith('--'+key+'='))?.split('=')[1]||def
const cases=flag('counts','1,3,5,10').split(',').map(Number)
const [width,height]=flag('size','1280x720').split('x').map(Number)
const seconds=Number(flag('seconds','10'))
const driver=flag('driver','d3d12')
assert.ok(cases.every(n=>Number.isInteger(n)&&n>=1&&n<=10)&&seconds>=2&&seconds<=90)
assert.ok(['vulkan','d3d12'].includes(driver))
const root=await directory('perf')
console.log('Benchmark',root)
await buildProbe()
const fixture=join(out,'DesktopMotion.exe')
const src=join(base,'tools','desktop','DesktopMotion.cs')
if((await stat(fixture).catch(()=>({mtimeMs:0}))).mtimeMs < (await stat(src)).mtimeMs){
  const csc=join(process.env.SystemRoot,'Microsoft.NET','Framework64','v4.0.30319','csc.exe')
  await promisify(execFile)(csc,['/nologo','/optimize+','/target:exe','/r:System.Drawing.dll','/r:System.Windows.Forms.dll','/out:'+fixture,src],{windowsHide:true})
}

async function measure(n){
  const path=await directory('motion'+n)
  const label='Puffin-'+basename(path)
  const child=spawn(fixture,[label,n,width,height,process.pid].map(String),{stdio:['ignore','pipe','pipe'],windowsHide:true})
  const done=once(child,'exit')
  let last
  createInterface({input:child.stdout}).on('line',line=>{last=line.trim().split(' ').map(Number)})
  child.stderr.on('data',b=>console.error(b.toString('utf8').slice(-640)))
  try{
    const windows=await until(async()=>{
      if(child.exitCode!==null)throw Error('Native motion source exited '+child.exitCode)
      const rows=await native('bench',label,'list',child.pid)
      return last && rows.length===n && rows
    },n+' animated Windows clients')
    assert.ok(windows.every(w=>w.size[0]===width&&w.size[1]===height))
    const g=await game(path,windows,{driver})
    try{
      await g.act('open')
      for(let i=2;i>=n;i--)await g.act('remove',{id:i})
      for(let i=0;i<n;i++){
        if(i>=3)assert.equal((await g.act('add')).id,i)
        const info=await g.bind(i,{pid:child.pid,label:label+' View '+String(i+1).padStart(2,'0')},i===0)
        assert.equal(info.width,width)
        assert.equal(info.height,height)
        assert.equal(info.path,driver==='d3d12'?'GPU':'CPU')
      }
      await g.act('leave')
      const before=last
      const report=await g.act('benchmark',{seconds,warmup:2.5,frame_group:true,overlay:true},seconds*1000+22000)
      const after=last
      report.source_paints_per_second=after.slice(1).map((v,i)=>1000*(v-before[i+1])/(after[0]-before[0]))
      console.log('Clients',n,'game',report.game_fps.toFixed(2),'FPS, input',report.monitors.map(m=>m.capture_fps.toFixed(1)).join(', '),'paint',report.source_paints_per_second[0].toFixed(1),'loss',report.dropped)
      console.log('Latency',report.latency_estimate_ms,'CPU/GPU/VRAM',report.cpu_percent.mean,report.gpu_percent.mean,report.vram_mib.mean)
      assert.equal(report.monitors.length,n)
      assert.ok(report.monitors.every(m=>m.state==='live'&&m.presented>0),'Every source updates')
      assert.ok(report.latency_estimate_ms.n>0 && report.game_frames>0)
      if(process.argv.includes('--image'))await g.image('workload')
      return report
    } finally {await g.close()}
  } finally {
    if(child.exitCode===null)child.kill()
    await done
  }
}
const results=[]
for(const n of cases){
  results.push(await measure(n))
  await save(join(root,'measurements.json'),results)
}
console.log('PASS',join(root,'measurements.json'))
