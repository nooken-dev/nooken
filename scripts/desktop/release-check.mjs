// Validate the exact packaged player with its real foreground restrictions.
// A foreground switch by the user is allowed to interrupt this check.
import { spawn } from 'node:child_process'
import { once } from 'node:events'
import { setTimeout as delay } from 'node:timers/promises'
import { readFile,copyFile,writeFile,unlink } from 'node:fs/promises'
import { basename,join } from 'node:path'
import assert from 'node:assert/strict'
import { base,directory,save } from './session.mjs'
import { buildMotion,buildProbe,guard,native,windowOf } from './apps.mjs'
const path=await directory('shipping')
const label='Nooken-'+basename(path)
const staged=process.argv.includes('--staged')
const calculator=process.argv.includes('--calculator')
if(!staged)await guard('Nooken')
await buildProbe()
console.log('Release check',path)
// No user window is a test target. Only inspect and close a new Calculator
// after confirming both the new HWND and exact resized dimensions.
const existing=calculator?await native('calculator',label,'list'):[]
let disposable
const motion=spawn(await buildMotion(),[label,1,960,540,process.pid].map(String),{windowsHide:true,stdio:'ignore'})
const done=once(motion,'exit')
try{
  const w=await windowOf('bench',label,motion.pid)
  const log=join(path,'shipping.log')
  const env={...process.env,NOOKEN_EXPORT_CHECK:path,NOOKEN_MOTION_PID:String(w.pid)}
  for(const key of ['NOOKEN_QA_PROFILES','NOOKEN_DESKTOP_QA','NOOKEN_QA_T3_PID'])delete env[key]
  env.NOOKEN_TEST_CALCULATOR=calculator?'1':'0'
  const payload=['Nooken.exe','Nooken.pck','nooken-tutorial.zip','gameos_bridge.release.dll','nooken_desk.exe']
  for(const file of payload)await copyFile(join(base,staged?'target/godot/pack':'dist',file),join(path,file))
  // Release templates ignore --script. In this disposable copy only, load a
  // different main scene via the documented project overrides mechanism.
  const scene=join(path,'start.tscn').replaceAll('\\','/')
  const script=join(base,'scripts','desktop','release-check.gd').replaceAll('\\','/')
  await writeFile(scene,'[gd_scene load_steps=2 format=3]\n[ext_resource type="Script" path="'+script+'" id="1"]\n[node name="ExportCheck" type="Node"]\nscript = ExtResource("1")\n')
  await writeFile(join(path,'override.cfg'),'[application]\nconfig/custom_user_dir_name="GameOS/Tests/'+label+'"\nrun/main_scene="'+scene+'"\n')
  const app=spawn(join(path,'Nooken.exe'),['--position',calculator?'840,420':'3620,1340','--audio-driver','Dummy',
    '--rendering-driver','d3d12','--log-file',log,'--quit-after',calculator?'5400':'2300'],{cwd:path,env,stdio:'ignore'})
  const ended=once(app,'exit')
  let host
  for(let t=0;t<160&&app.exitCode===null;t++){
    host=await readFile(join(path,'ready.txt'),'utf8').catch(()=>null)
    if(host){
      console.log('Controlled foreground',await w.run('gamefocus',Number(host),app.pid))
      await writeFile(join(path,'go.txt'),'ready')
      break
    }
    await delay(85)
  }
  let error
  if(calculator){
    const read=async file=>{
      for(let i=0;i<220&&app.exitCode===null;i++){
        const data=await readFile(join(path,file+'.json'),'utf8').catch(()=>null)
        if(data)return JSON.parse(data)
        await delay(90)
      }
      throw Error('Timed out waiting for '+file)
    }
    try{
      const bound=await read('resized')
      const fresh=(await native('calculator',label,'list')).filter(row=>!existing.some(old=>old.hwnd===row.hwnd))
      assert.equal(fresh.length,1,'expected exactly one new Calculator')
      const win=fresh[0]
      assert.equal(win.pid,bound.pid)
      assert.deepEqual(win.size,bound.pixels)
      const run=(action,...args)=>native('calculator',label,action,win.pid,win.hwnd,...args)
      disposable=run
      const check=async()=>{
        const pair=await run('paired',Number(host))
        console.log('Window state',pair)
        assert.ok(pair.gameActive&&!pair.appActive&&pair.inside&&pair.behind&&!pair.sourceMin)
      }
      await check()
      const controls=await run('inspect')
      const clicks=['clearButton','num4Button','num2Button','plusButton','num8Button','equalButton'].map(id=>{
        const key=controls.find(item=>item.id===id)
        assert.ok(key,'Missing Calculator button '+id)
        return key.center
      })
      await save(join(path,'points.json'),clicks)
      await read('clicked')
      await check()
      const answer=(await run('inspect')).find(item=>item.id==='CalculatorResults')?.label
      assert.match(answer||'',/50$/)
      console.log('Verified native Calculator result 42 + 8 = 50')
      await save(join(path,'continue.json'),true)
    }catch(e){
      error=e
      await save(join(path,'stop.json'),true)
    }
  }
  const [code]=await ended
  for (const file of payload)await unlink(join(path,file))
  const lines=(await readFile(log,'utf8')).split(/\r?\n/).filter(x=>/^(RELEASE CHECK|D3D|SCRIPT ERROR|ERROR|WARNING)/.test(x))
  console.log(lines.join('\n'))
  if(error)throw error
  assert.equal(code,0)
  assert.ok(lines.includes('RELEASE CHECK PASS'))
  assert.ok(lines.every(line=>!/ERROR|WARNING/.test(line)))
}finally{
  if(disposable)await disposable('close').catch(()=>{})
  if(motion.exitCode===null)motion.kill()
  await done
}
