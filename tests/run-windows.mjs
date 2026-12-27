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
const env={...process.env,APPDATA:join(profiles,'appdata'),NOOKEN_QA_PROFILES:profiles.replaceAll('\\','/')}
mkdirSync(env.APPDATA)
const plugins = stageExtras(process.env.NOOKEN_EXTERNAL_PLUGINS || 'all', true)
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
    const count = part.match(/^(?:Dwindle|Window layout) checks (\d+) failures 0$/) || part.match(/^(?:QA checks|Checks)\s+(\d+)/i) || part.match(/(\d+) checks, \d+ (?:errors|failures)/i) || part.match(/ECOLOGY QA \d+\/(\d+)/) || part.match(/^(?:Reply QA|DESKS)\s+(\d+) passed, 0 failed/) || part.match(/^(?:Cabinet QA|Mail run|Shelf) \d+\/(\d+)/)
    if (count) results.push(Number(count[1]))
  }
  return results.reduce((n,k)=>n+k,0) || (output.match(/^PASS\b/gm)||[]).length
}
async function execute(name, file, args, {cap=120000, childEnv=env}={}) {
  const start = Date.now()
  let log = ''
  const child = spawn(file,args,{cwd:root,windowsHide:true,env:childEnv,stdio:['ignore','pipe','pipe']})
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
  // These suites deliberately trigger a warning in the HUD log or break
  // two TOML inputs. Retain the raw log and fail on any extra occurrence.
  if (name==='debug_console_test') {
    const probe=errors.indexOf('WARNING: Console QA warning message')
    if (probe!==-1) errors.splice(probe,1)
  } else if (name==='game_config_test') {
    const prefix='WARNING: Nooken config kept its previous settings. '+childEnv.NOOKEN_QA_PROFILES+'/appdata/GameOS/Puffin Bay/'
    for (const file of [/^game-config-qa-\d+\/config\.d\/10-overrides\.toml$/, /^game-config-qa-\d+\/game\.local\.toml$/]) {
      const probe=errors.findIndex(line=>line.startsWith(prefix) && file.test(line.slice(prefix.length)))
      if (probe!==-1) errors.splice(probe,1)
    }
  }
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


const headless=new Set(['people_test','seed_test','services_test','job_dispatch_test','window_layout_test','dwindle_test','desktop_geometry_test','spatial_gesture_test'])
const clear=flags.has('--compact')?'1000x654':'1600x960'
const single=Array.from(flags).filter(s=>!s.startsWith('--'))
const picked=name=>!single.length||single.includes(name)||single.includes(name.replace(/_test$/,''))
const nightly=['play',...readdirSync(join(project,'qa')).filter(s=>s.endsWith('_test.gd')).map(s=>s.slice(0,-3))].sort()
const scenarioArgs = { layout_window_test: ['--native'], carry_test: ['--resize'] }
const pluginSuites = {
    christmas: ['christmas_test'],
    hermes: ['hermes_test'],
    office: ['office_test','location_catalog_test'],
    moon: ['moon_test','location_catalog_test'],
    snapmaker: ['board_test','devices_test','hud_widgets_test','model_test','plugins_test','services_test'],
    tailscale: ['desktop_preferences_test','hud_widgets_test','tailscale_test']
}
// Some test entry points require a different project or a launcher that
// installs fixtures. Invoking those scripts directly can start a real updater.
const separateLaunchers = {
    player_update_test: 'the isolated scripts/launch/play.sh update and restart test',
    public_trial_test: 'the staged website trial in scripts/ui_runtime_export.py',
    tailscale_test: 'the executable Linux CLI fixture in tests/game/tailscale_test.gd',
    tutorial_test: 'scripts/launch/linux.sh --test-tutorial with its multi-launch and terminal fixtures',
}
for (const name of nightly) {
    if(!picked(name)||['t3_test','linux_pdf_test'].includes(name))continue
    if (separateLaunchers[name]) {
        const reason = name+' requires '+separateLaunchers[name]
        if (single.length) throw Error(reason)
        console.log('skip',reason)
        continue
    }
    // Only the Linux player provides the nested workspace and Wayland seat.
    const source = readFileSync(join(project,'qa',name+'.gd'),'utf8')
    if (['crew_cast_test','displays_test','sound_sources_test','worker_attention_test'].includes(name)
        || /^extends "res:\/\/qa\/(?:managed_windows|desktop_shortcuts|app_pacing)\.gd"/.test(source)) {
        const reason = name+' needs a Wayland workspace. See tests/linux/window_management/README.md and scripts/launch/linux.sh.'
        if (single.length) throw Error(reason)
        console.log('skip',reason)
        continue
    }
    const missing = Object.keys(pluginSuites).find(plugin => pluginSuites[plugin].includes(name) && !plugins.includes(plugin))
    if (missing) {
        console.log('skip',name,'requires the external',missing,'plugin')
        continue
    }
    const args=['--path',project,'--disable-crash-handler','--audio-driver','Dummy','--position','4300,200',
        '--resolution',clear,'--script','res://qa/'+name+'.gd']
    if(headless.has(name))args.push('--headless')
    // These suites validate the workspace name before writing an island or
    // managed settings. Only the restore pass shares the initial workspace.
    let childEnv=['gust_test','hud_shortcuts_test'].includes(name)
        ? {...env,NOOKEN_WORKSPACE_QA:mkdtempSync(join(profiles,'workspace.')).replaceAll('\\','/')}
        : env
    if(name==='launch_test'){
        // Match --test-launch. The loading screen runs against a real profile
        // in its own data directory, without an agent inbox or onboarding.
        const home=mkdtempSync(join(profiles,'launch.'))
        const config=join(home,'game.local.toml')
        const data=join(home,'data')
        mkdirSync(data)
        writeFileSync(config,'[game.session]\nagent_tools_enabled = false\ntutorial_enabled = false\n')
        childEnv={...env,APPDATA:data,NOOKEN_GAME_CONFIG:config,NOOKEN_QA_PROFILES:home.replaceAll('\\','/')}
    }
    const test=(label,task)=>execute(label,godot,[...args,'--log-file',join(report,label+'-godot.log'),'--',...task],{childEnv})
    if(!await test(name, scenarioArgs[name] ?? []))continue
    if(name==='window_media_test'){
        const profile=readFileSync(join(report,name+'.log'),'utf8').split(/\r?\n/).find(line=>line.startsWith('WINDOW_MEDIA_PROFILE '))
        if(!profile)throw Error('Missing isolated media test profile')
        await test(name+'-again',['--restore',profile.slice('WINDOW_MEDIA_PROFILE '.length)])
    }
    if(name==='options_test')await test(name+'-again',['restore'])
    if(name==='hud_shortcuts_test')await test(name+'-again',['--restore-hud'])
    if(['archive_test','cinema_test','display_test','landing_test','project_home_test','islands_test','source_test'].includes(name))await test(name+'-again',['--restore'])
}
for(const [name,file,headless] of [['desks','scripts/people/desk_test.gd',true],['visitors','scripts/people/visitor_test.gd',true],['gestures','scripts/people/gestures/check.gd',true],['sound','scripts/audio/check.gd',true],['builder_probe','scripts/people/builder_probe/check.gd',true],['build_homes','scripts/build_homes/check.gd',false],['windows','scripts/views/check.gd',false],['rack_mesh','scripts/display_rack/check.gd',true],['cabinet','tests/game/archive_check.gd',false],['activity','scripts/activity/check.gd',false]]) {
    if(!picked(name))continue
    await execute(name,godot,['--path',project,'--disable-crash-handler','--audio-driver','Dummy','--position','4300,200',
        '--resolution',clear,...(headless?['--headless']:[]),'--script',join(root,file),'--log-file',join(report,name+'-godot.log')])
}
// Keep installed app runtimes optional. The driver uses normal tool discovery
// for Electron and uv, then gives each app and the game their own empty profile.
const fixtures = {t3:'--titlebar', chrome:'--chrome', edge:'--edge', qt:'--wechat'}
for (const [name,option] of Object.entries(fixtures)) {
    const requested = single.includes('desktop_apps') || single.includes(name)
    if (!requested && !(name==='t3' && flags.has('--t3') && picked('t3'))) continue
    const args=['tests/desktop/test-t3.mjs',option,'--extended']
    if (flags.has('--compact')) args.push('--compact','--close')
    // The first Qt run may also need the driver's 20-minute wheel download.
    const cap = 200_000 + (name==='qt' && process.env.NOOKEN_QA_QT_OFFLINE!=='1' ? 1_200_000 : 0)
    await execute(name,process.execPath,args,{cap,childEnv:process.env})
}
const failed = runs.filter(r=>!r.passed)
if(!runs.length)throw Error('No suites selected.')
console.log(runs.length-failed.length+'/'+runs.length+' runs passed, '+runs.reduce((n,r)=>n+r.count,0)+' checks recorded.')
if(failed.length){console.error('Review',failed.map(s=>s.name).join(', '));process.exitCode=1}
if(failed.length || flags.has('--keep-profiles')){
    console.log('Isolated profiles retained in',profiles)
}else{
    const here=realpathSync(profiles)
    if(dirname(here)!==realpathSync(report) || basename(here)!==basename(profiles) || !/^profiles-[a-zA-Z0-9]{6}$/.test(basename(here)))throw Error('Unexpected test profile directory')
    await rm(here,{recursive:true,maxRetries:12,retryDelay:150})
}
