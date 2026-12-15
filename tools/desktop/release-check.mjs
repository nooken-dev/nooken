// Validate the exact packaged player with its real foreground restrictions.
// A foreground switch by the user is allowed to interrupt this check.
import { spawn } from 'node:child_process'
import { once } from 'node:events'
import { setTimeout as delay } from 'node:timers/promises'
import { readFile,copyFile,writeFile,unlink } from 'node:fs/promises'
import { basename,join } from 'node:path'
import assert from 'node:assert/strict'
import { base,directory } from './session.mjs'
import { buildMotion,buildProbe,guard,windowOf } from './apps.mjs'
const path=await directory('shipping')
const label='Puffin-'+basename(path)
await guard('GameOS')
await buildProbe()
console.log('Release check',path)
const motion=spawn(await buildMotion(),[label,1,960,540,process.pid].map(String),{windowsHide:true,stdio:'ignore'})
const done=once(motion,'exit')
try{
  const w=await windowOf('bench',label,motion.pid)
  const log=join(path,'shipping.log')
  const env={...process.env,PUFFIN_EXPORT_CHECK:path,PUFFIN_MOTION_PID:String(w.pid)}
  for(const key of ['PUFFIN_QA_PROFILES','PUFFIN_DESKTOP_QA','PUFFIN_QA_T3_PID'])delete env[key]
  const payload=['GameOS.exe','GameOS.pck','gameos_bridge.release.dll','puffin_desk.exe']
  for(const file of payload)await copyFile(join(base,'dist',file),join(path,file))
  // Release templates ignore --script. In this disposable copy only, load a
  // different main scene via the documented project overrides mechanism.
  const scene=join(path,'start.tscn').replaceAll('\\','/')
  const script=join(base,'tools','desktop','release-check.gd').replaceAll('\\','/')
  await writeFile(scene,'[gd_scene load_steps=2 format=3]\n[ext_resource type="Script" path="'+script+'" id="1"]\n[node name="ExportCheck" type="Node"]\nscript = ExtResource("1")\n')
  await writeFile(join(path,'override.cfg'),'[application]\nconfig/custom_user_dir_name="GameOS/Tests/'+label+'"\nrun/main_scene="'+scene+'"\n')
  const app=spawn(join(path,'GameOS.exe'),['--position','3620,1340','--audio-driver','Dummy',
    '--rendering-driver','d3d12','--log-file',log,'--quit-after','2300'],{cwd:path,env,stdio:'ignore'})
  const ended=once(app,'exit')
  for(let t=0;t<160&&app.exitCode===null;t++){
    const host=await readFile(join(path,'ready.txt'),'utf8').catch(()=>null)
    if(host){
      console.log('Controlled foreground',await w.run('gamefocus',Number(host),app.pid))
      await writeFile(join(path,'go.txt'),'ready')
      break
    }
    await delay(85)
  }
  const [code]=await ended
  for (const file of payload)await unlink(join(path,file))
  const lines=(await readFile(log,'utf8')).split(/\r?\n/).filter(x=>/^(RELEASE CHECK|D3D|SCRIPT ERROR|ERROR|WARNING)/.test(x))
  console.log(lines.join('\n'))
  assert.equal(code,0)
  assert.ok(lines.includes('RELEASE CHECK PASS'))
  assert.ok(lines.every(line=>!/ERROR|WARNING/.test(line)))
}finally{
  if(motion.exitCode===null)motion.kill()
  await done
}
