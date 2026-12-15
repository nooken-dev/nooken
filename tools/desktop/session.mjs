// Debug-only game runner. No global keyboard/mouse or web debugging endpoint.
// Every app is a disposable fixture, explicitly named in allowed.json by HWND/PID.
import { spawn } from 'node:child_process'
import { mkdir, readFile, writeFile, rename, mkdtemp } from 'node:fs/promises'
import { setTimeout as delay } from 'node:timers/promises'
import { once } from 'node:events'
import { resolve, join } from 'node:path'
import { fileURLToPath } from 'node:url'
import assert from 'node:assert/strict'

export const base = resolve(fileURLToPath(new URL('../../', import.meta.url)))
export const out = join(base, 'target', 'desktop')
const engine = process.env.GAMEOS_GODOT || join(process.env.LOCALAPPDATA, 'GameOSTools', 'Godot_v4.8-stable_win64_console.exe')
export async function directory (name) {
  await mkdir(out,{recursive:true})
  return mkdtemp(join(out, name + '-'))
}
export async function save(file, value) {
  await writeFile(file+'.tmp', JSON.stringify(value), 'utf8')
  await rename(file+'.tmp', file)
}
export async function game(path, initial = [], options = {}) {
  const allow = join(path,'allowed.json')
  const setApps = entries=>save(allow,entries.map(w=>({pid:w.pid,hwnd:w.hwnd})))
  await setApps(initial)
  const child=spawn(engine,[
    '--path',join(base,'island'),'--position',options.position||'4380,196','--disable-crash-handler',
    '--audio-driver','Dummy','--rendering-driver',options.driver||'d3d12','--resolution',options.resolution||'1600x960',
    '--log-file',join(path,'godot.log'),'--script','res://qa/desktop_lab.gd','--','--puffin-monitor-test'
  ],{cwd:base,env:{...process.env,PUFFIN_QA_PROFILES:path.replaceAll('\\','/'),PUFFIN_DESKTOP_QA:allow},
      windowsHide:true,stdio:['ignore','pipe','pipe']})
  let log='',seq=0
  for(const stream of [child.stdout,child.stderr]) stream.on('data',chunk=>{log+=chunk.toString('utf8')})
  const exited=once(child,'exit').then(([code])=>code)
  async function waitFor(label,ms=23000) {
    const end=Date.now()+ms
    do{
      const raw=await readFile(join(path,label+'.json'),'utf8').catch(()=>null)
      if(raw)return JSON.parse(raw)
      if(child.exitCode!==null||/^(?:SCRIPT ERROR|FATAL|ERROR):/m.test(log))break
      await delay(28)
    }while(Date.now()<end)
    throw Error('Game did not acknowledge '+label+'\n'+log.slice(-1900))
  }
  async function act(action,args={},ms=23000){
    const id=++seq
    await save(join(path,'request'+id+'.json'),{action,...args})
    const reply=await waitFor('answer'+id,ms)
    if(reply.error)throw Error(action+': '+reply.error)
    return reply
  }
  async function close(){
    if(child.exitCode===null)await act('quit',{},3500).catch(()=>{})
    const status=await Promise.race([exited,delay(6000,null,{ref:false})])
    if(status===null)throw Error('The QA game has not exited at '+path)
    assert.equal(status,0,log.slice(-2100))
    assert.doesNotMatch(log,/^(?:(?:SCRIPT |USER |SHADER )?ERROR:|FAIL\b|WARNING:)/m)
  }
  const ready=await waitFor('ready',85000).catch(async e=>{await close().catch(()=>{});throw e})
  console.log('Game started',ready.driver,ready.gpu)
  return {ready,path,act,setApps,close,
    async bind(index,source,ui=false){
      const {windows}=await act('list')
      const row=windows.find(w=>Number(w.pid)===Number(source.pid)&&(!source.label || w.title.includes(source.label)))
      assert.ok(row,'Chosen fixture is listed')
      const state=await act('bind',{id:index,token:row.token,ui})
      const m=state.list.find(m=>m.id===index)
      assert.ok(m,'Monitor is bound')
      assert.equal(m.state,'live',JSON.stringify(m))
      console.log('Bound',index+1,m.exe,m.width+'x'+m.height,m.path,m.fallback||'')
      return m
    },
    async image(label){assert.ok((await act('capture',{label})).saved)},
    async click(pos,options={}){
      const [x,y]=pos
      const reply=await act('pointer',{x:Math.round(x),y:Math.round(y),...options})
      assert.equal(reply.active,options.id??0,'Input focus belongs to chosen monitor')
      return reply
    },
    async key(key,mods=0,unicode=0){return act('key',{key,mods,unicode})},
    async text(value){return act('text',{value})}
  }
}
