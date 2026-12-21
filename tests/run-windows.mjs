// Windows native end-to-end checks. Uses isolated game profiles and temporary
// loopback servers. No signed-in agent calls or appliance commands here.
import { spawn, spawnSync } from 'node:child_process'
import { mkdtempSync, realpathSync, mkdirSync, readdirSync, readFileSync, writeFileSync, existsSync } from 'node:fs'
import { rm } from 'node:fs/promises'
import { join, resolve, dirname, basename } from 'node:path'
import { fileURLToPath } from 'node:url'
import { stageExtras } from '../scripts/stage-extras.mjs'

const root = resolve(fileURLToPath(new URL('../', import.meta.url)))
const flags = new Set(process.argv.slice(2))
const godot = process.env.GAMEOS_GODOT || join(process.env.LOCALAPPDATA, 'GameOSTools', 'Godot_v4.8-stable_win64_console.exe')
const project = join(root, 'game')
const destination = join(root, 'target/godot')
const report = join(destination,'checks',new Date().toISOString().replace(/[:.]/g,'-'))
mkdirSync(report, {recursive:true})
if (!existsSync(godot) || !existsSync(join(project,'bin','gameos_bridge.dll'))) {
    throw Error('Build the development version first with scripts/launch/windows/Setup.cmd --dev.')
}
console.log('Logs',report)
// Only this invocation owns this directory. Keep profiles on a failed run
// for reproduction. Captures and logs are written separately.
const profiles=mkdtempSync(join(report,'profiles-'))
const env={...process.env,APPDATA:join(profiles,'appdata'),PUFFIN_QA_PROFILES:profiles.replaceAll('\\','/')}
mkdirSync(env.APPDATA)
const plugins = stageExtras(process.env.PUFFIN_EXTERNAL_PLUGINS || 'all', true)
const importLog = join(report,'import-godot.log')
const imported = spawnSync(godot,['--headless','--path',project,'--disable-crash-handler','--log-file',importLog,'--import'],{
    cwd:root,env,windowsHide:true,encoding:'utf8',timeout:240000,maxBuffer:64*1024*1024
})
if (imported.error) throw imported.error
const importOutput = imported.stdout + imported.stderr
writeFileSync(join(report,'import.log'),importOutput)
if (imported.status!==0 || /^(?:(?:SCRIPT |USER |SHADER )?ERROR:|FAIL(?:ED)?\b)/m.test(importOutput)) {
    throw Error('Cannot import the staged game. See '+importLog)
}
const runs = []
function inspect(output) {
  const results = []
  for (const part of output.split(/\r?\n/)) {
    const palette = part.match(/^UI PALETTE (\d+) individual colors, (\d+) visible paint checks, (\d+) contrast checks, \d+ failures$/)
    if (palette) results.push(...palette.slice(1).map(Number))
    const count = part.match(/^(?:QA checks|Checks)\s+(\d+)/i) || part.match(/(\d+) checks, \d+ (?:errors|failures)/i) || part.match(/ECOLOGY QA \d+\/(\d+)/) || part.match(/^(?:Reply QA|DESKS)\s+(\d+) passed, 0 failed/) || part.match(/^(?:Cabinet QA|Mail run|Shelf) \d+\/(\d+)/)
    if (count) results.push(Number(count[1]))
  }
  return results.reduce((n,k)=>n+k,0) || (output.match(/^PASS\b/gm)||[]).length
}
async function execute(name, file, args, cap=120000) {
  const start = Date.now()
  let log = ''
  const child = spawn(file,args,{cwd:root,windowsHide:true,env,stdio:['ignore','pipe','pipe']})
  for (const stream of [child.stdout,child.stderr]){
    stream.setEncoding('utf-8')
    stream.on('data',data=>{log+=data})
  }
  const timer=setTimeout(()=>{log+='\nTIMEOUT\n';child.kill()},cap)
  let exit
  try {
    exit=await new Promise((ok,fail)=>{child.on('error',fail);child.on('close',ok)})
  } finally {clearTimeout(timer)}
  const errors = log.split(/\r?\n/).filter(line=>/^(?:(?:SCRIPT |USER |SHADER )?ERROR:|FAIL(?:ED)?\b|TIMEOUT|WARNING:)/.test(line))
  const count=inspect(log)
  const passed=exit===0 && !errors.length && (count>0 || name==='seed_test' && log.includes('Save revision 1'))
  const result={name,passed,seconds:((Date.now()-start)/1000),count,exit,errors:errors.slice(0,10)}
  writeFileSync(join(report,name+'.log'),log)
  runs.push(result)
  writeFileSync(join(report,'results.json'),JSON.stringify(runs,null,2))
  console.log(passed?'ok':'FAIL',name,count,'checks',result.seconds.toFixed(1)+'s')
  if(!passed)console.error(errors.slice(0,4).join('\n') || log.slice(-550))
  return passed
}


const website=new Set(['compare_test','reader_test','resume_test','web_test','workflow_test'])
const headless=new Set(['people_test','seed_test','services_test','layout_window_test','desktop_geometry_test','spatial_gesture_test'])
const skip=new Set(['t3_test','apps_test','codex_test','tabs_test','pip_test','download_test','upload_test','chat_dock_test','island_view_test','site_test','transfer_test','link_test','jump_test','profiles_test','integrity_test','web_photo_test','mix_test','window_media_test'])
const clear=flags.has('--compact')?'1000x654':'1600x960'
const single=Array.from(flags).filter(s=>!s.startsWith('--'))
const picked=name=>!single.length||single.includes(name)||single.includes(name.replace(/_test$/,''))
const nightly=['play',...readdirSync(join(project,'qa')).filter(s=>s.endsWith('_test.gd')).map(s=>s.slice(0,-3))].sort()
const pluginSuites = {
    christmas: ['christmas_test'],
    hermes: ['hermes_test'],
    office: ['office_test','location_catalog_test'],
    moon: ['moon_test','location_catalog_test'],
    snapmaker: ['board_test','devices_test','hud_widgets_test','model_test','plugins_test','services_test'],
    tailscale: ['desktop_preferences_test','hud_widgets_test','tailscale_test']
}
for (const name of nightly) {
    if(!picked(name)||skip.has(name)||(website.has(name)&&!flags.has('--public')))continue
    const missing = Object.keys(pluginSuites).find(plugin => pluginSuites[plugin].includes(name) && !plugins.includes(plugin))
    if (missing) {
        console.log('skip',name,'requires the external',missing,'plugin')
        continue
    }
    const args=['--path',project,'--disable-crash-handler','--audio-driver','Dummy','--position','4300,200',
        '--resolution',clear,'--script','res://qa/'+name+'.gd']
    if(headless.has(name))args.push('--headless')
    const extra=name==='devices_test'?['--local-webview']:name==='keypad_test'?['--native']:[]
    const test=(label,task)=>execute(label,godot,[...args,'--log-file',join(report,label+'-godot.log'),'--',...task])
    if(!await test(name,extra))continue
    if(name==='options_test')await test(name+'-again',['restore'])
    if(['archive_test','chat_test','cinema_test','display_test','landing_test','home_test','project_home_test','islands_test','resume_test','source_test','radio_test'].includes(name))await test(name+'-again',['--restore'])
}
for(const [name,file,headless] of [['desks','scripts/people/desk_test.gd',true],['visitors','scripts/people/visitor_test.gd',true],['gestures','scripts/people/gestures/check.gd',true],['sound','scripts/audio/check.gd',true],['builder_probe','scripts/people/builder_probe/check.gd',true],['build_homes','scripts/build_homes/check.gd',false],['windows','scripts/views/check.gd',false],['rack_mesh','scripts/display_rack/check.gd',true],['cabinet','tests/game/archive_check.gd',false],['activity','scripts/activity/check.gd',false]]) {
    if(!picked(name))continue
    await execute(name,godot,['--path',project,'--disable-crash-handler','--audio-driver','Dummy','--position','4300,200',
        '--resolution',clear,...(headless?['--headless']:[]),'--script',join(root,file),'--log-file',join(report,name+'-godot.log')])
}
if(!flags.has('--no-browser')){
    for(const variant of ['pip','ui','tabs','downloads','uploads','dock','seat','sites','transfer','links','jump','profiles','integrity','photo',...(flags.has('--web-audio')?['mix']:[]),...(flags.has('--native-windows')||single.includes('browser-windows')?['windows']:[])]){
        if(!picked('browser')&&!single.includes('browser-'+variant))continue
        await execute('browser-'+variant,process.execPath,['tests/desktop/test-browser.mjs','--'+variant,...(flags.has('--compact')?['--compact']:[])],206000)
    }
}
if((flags.has('--t3')||single.includes('t3'))&&picked('t3')){
    await execute('t3',process.execPath,['tests/desktop/test-t3.mjs','--titlebar','--extended',...(flags.has('--compact')?['--compact','--close']:[])],145000)
}
const failed = runs.filter(r=>!r.passed)
if(!runs.length)throw Error('No suites selected. Add --public to allow live website tests.')
console.log(runs.length-failed.length+'/'+runs.length+' runs passed, '+runs.reduce((n,r)=>n+r.count,0)+' checks recorded.')
if(failed.length){console.error('Review',failed.map(s=>s.name).join(', '));process.exitCode=1}
if(failed.length || flags.has('--keep-profiles')){
    console.log('Isolated profiles retained in',profiles)
}else{
    const here=realpathSync(profiles)
    if(dirname(here)!==realpathSync(report) || basename(here)!==basename(profiles) || !/^profiles-[a-zA-Z0-9]{6}$/.test(basename(here)))throw Error('Unexpected test profile directory')
    await rm(here,{recursive:true,maxRetries:12,retryDelay:150})
}
