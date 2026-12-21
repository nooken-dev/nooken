// Fresh local applications only. This tool never enumerates document titles
// from unrelated processes and never sends synthetic global Windows input.
import { execFile, spawn } from 'node:child_process'
import { promisify } from 'node:util'
import { writeFile, readFile, stat,mkdir } from 'node:fs/promises'
import { setTimeout as delay } from 'node:timers/promises'
import { basename,join } from 'node:path'
import assert from 'node:assert/strict'
import { base, out } from './session.mjs'

const execute=promisify(execFile)
export const sys=join(process.env.SystemRoot,'System32')
export const probe=join(out,'WindowProbe.exe')
export async function buildProbe(){
  const src=join(base,'scripts','desktop','WindowProbe.cs')
  if ((await stat(probe).catch(()=>({mtimeMs:0}))).mtimeMs >= (await stat(src)).mtimeMs)return
  const fx=join(process.env.SystemRoot,'Microsoft.NET','Framework64','v4.0.30319')
  await execute(join(fx,'csc.exe'),['/nologo','/optimize+','/target:exe','/out:'+probe,'/r:System.Web.Extensions.dll',
    ...['UIAutomationClient','UIAutomationTypes','WindowsBase'].map(n=>'/r:'+join(fx,'WPF',n+'.dll')),src],{windowsHide:true})
}
export async function native(kind, label, action, pid=0, hwnd=0, ...values) {
  const {stdout} = await execute(probe,[action,kind,label,pid,hwnd,...values].map(String),{windowsHide:true,timeout:9000,maxBuffer:2**21})
  return JSON.parse(stdout)
}
export async function until(check,description='native update',limit=9000){
  const end=Date.now()+limit
  do{
    const r=await check()
    if(r)return r
    await delay(95)
  }while(Date.now()<end)
  throw new Error('Timed out waiting for '+description)
}
export function open(exe,args,extra={}){
  const env={}
  for (const key of ['USERPROFILE','APPDATA','LOCALAPPDATA','TEMP','TMP','SystemDrive','SystemRoot','WINDIR','windir','COMSPEC','ComSpec','ProgramData','ProgramFiles','ProgramFiles(x86)','OS','NUMBER_OF_PROCESSORS','PROCESSOR_ARCHITECTURE','Path','PATHEXT','USERNAME']) {
    if(process.env[key])env[key]=process.env[key]
  }
  const app=spawn(exe,args,{stdio:'ignore',env,windowsHide:false,...extra})
  app.on('error',e=>console.error(e.message))
  app.unref()
  return app
}
export async function windowOf(kind,label,pid=0,limit=12500){
  const w=await until(async()=>{
    const rows=await native(kind,label,'list',pid)
    if(kind==='calculator'){
      const loaded=rows.filter(w=>w.kind==='ApplicationFrameWindow'&&w.children.some(c=>c.kind==='Windows.UI.Core.CoreWindow'))
      if(loaded.length===1)return loaded[0]
      return rows.length===1&&rows[0].exe.toLowerCase().startsWith('calculator')?rows[0]:null
    }
    if(rows.length>1)throw Error('More than one matching test window')
    return rows[0]
  },kind+' test window',limit)
  const run=(action,...args)=>native(kind,label,action,w.pid,w.hwnd,...args)
  const placement=w.outer
  return {...w,label,kind,run,
    status:()=>run('status'), inspect:()=>run('inspect'),
    async place(x,y,width,height){
      assert.ok(await run('position',x,y,width,height))
      await delay(290)
      return run('status')
    },
    async reset(){await run('position',...placement);await delay(120)},
    async close(){await run('close');await delay(220)}
  }
}
export async function guard(...processNames){
  const names=(await execute(join(sys,'tasklist.exe'),['/fo','csv','/nh'],{windowsHide:true,maxBuffer:2**23})).stdout
  const active=names.split(/\r?\n/).map(s=>s.split('"')[1]?.toLowerCase())
  if(processNames.some(n=>active.includes(n.toLowerCase()+'.exe')))throw Error('Existing '+processNames[0]+' session, skipping to protect other windows.')
}
export async function notepad(path){
  const label='Puffin-'+basename(path)
  const file=join(path,label+'.txt')
  const known=await native('notepad',label,'list')
  if(!known.length){
    await guard('notepad')
    const body=['Island window test / '+label,'This is a temporary local QA file.',...Array.from({length:164},(_,i)=>'Line '+(i+1)+' on the shore')].join('\r\n')
    await writeFile(file,body,{flag:'wx'})
    open(join(sys,'notepad.exe'),[file])
  }
  const w=await windowOf('notepad',label)
  w.file=file
  const saved=join(path,'initial.json')
  if(!known.length)await writeFile(saved,JSON.stringify(w.outer),{flag:'wx'})
  w.original=await readFile(saved,'utf8').then(s=>JSON.parse(s)).catch(()=>w.outer)
  const before=await until(async()=>{
    const state=await w.status()
    return state.edit?.verified && state
  },'the uniquely marked Notepad editor',5600)
  assert.ok(before.edit.verified)
  return w
}
export async function cleanupNote(w,g){
  const state=await w.status()
  if(!state.edit?.verified)throw Error('The marked test editor is no longer selected.')
  const disk=await readFile(w.file,'utf8')
  if (!disk.includes(w.label))throw Error('The fixture was replaced.')
  // Modern Notepad may restore other tabs even in a new process. Close
  // only our uniquely named, saved document while it is still selected.
  if (state.edit.preview!==disk.slice(0,state.edit.preview.length))throw Error('The test edit remains unsaved.')
  await w.place(...w.original)
  await delay(600)
  await g.act('focus')
  const active=await w.status()
  if(!active.edit?.verified)throw Error('Test tab changed.')
  await g.key('w',2)
}

export async function calculator(path){
  const label='Puffin-'+basename(path)
  await guard('Calculator','CalculatorApp')
  if((await native('calculator',label,'list')).length)throw Error('Calculator is already open')
  open(join(sys,'calc.exe'),[])
  const w=await windowOf('calculator',label)
  delete w.label
  const nodes=await until(async()=>{
    const rows=await w.inspect()
    return rows.find(it=>it.id==='num4Button') && rows
  },'Calculator keypad')
  w.nodes=nodes
  return w
}

export async function codeWindow(path){
  const token='Puffin-'+basename(path)
  const a=join(path,token+'-a.txt'),b=join(path,token+'-b.txt')
  const root=join(path,'private-code')
  const dir=join(root,'User')
  await mkdir(dir,{recursive:true})
  await writeFile(a,'First island note\r\n')
  await writeFile(b,'Second island note\r\n')
  const prefs={'workbench.startupEditor':'none','window.menuBarVisibility':'classic',
    'window.title':'${activeEditorShort} - '+token,'workbench.tips.enabled':false,
    'editor.minimap.enabled':false,'editor.fontSize':18,'editor.accessibilitySupport':'on',
    'files.autoSave':'off','window.titleBarStyle':'custom','update.mode':'none',
    'telemetry.telemetryLevel':'off','window.restoreWindows':'none','workbench.editor.enablePreview':false,
    'security.workspace.trust.startupPrompt':'never','workbench.secondarySideBar.defaultVisibility':'hidden'}
  await writeFile(join(dir,'settings.json'),JSON.stringify(prefs))
  const exe=join(process.env.LOCALAPPDATA,'GameOSTools','VSCode','Code.exe')
  const child=open(exe,['--user-data-dir='+root,'--extensions-dir='+join(path,'private-ext'),'--disable-extensions',
    '--skip-welcome','--skip-release-notes','--force-renderer-accessibility','--new-window',a])
  const w=await windowOf('code',token,child.pid,28000)
  await delay(760)
  if(w.maximized||w.minimized){await w.run('restore');await delay(400)}
  await w.place(4229,220,1280,800)
  await delay(1050)
  return {...w,a,b,token,child}
}

export async function buildMotion(){
  const fixture=join(out,'DesktopMotion.exe')
  const src=join(base,'scripts','desktop','DesktopMotion.cs')
  if((await stat(fixture).catch(()=>({mtimeMs:0}))).mtimeMs < (await stat(src)).mtimeMs){
    const csc=join(process.env.SystemRoot,'Microsoft.NET','Framework64','v4.0.30319','csc.exe')
    await execute(csc,['/nologo','/optimize+','/target:exe','/r:System.Drawing.dll','/r:System.Windows.Forms.dll','/out:'+fixture,src],{windowsHide:true})
  }
  return fixture
}
