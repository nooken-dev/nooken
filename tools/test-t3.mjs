// Native integration checks target only a new, blank Electron test window.
// The game never shares a profile, focus events, or identity with a live T3.
import { spawn } from 'node:child_process'
import { mkdir } from 'node:fs/promises'
import { join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import assert from 'node:assert/strict'
import { withFixture } from './test-t3-fixture.mjs'

const root = resolve(fileURLToPath(new URL('../', import.meta.url)))
const godot = process.env.GAMEOS_GODOT || join(process.env.LOCALAPPDATA, 'GameOSTools', 'Godot_v4.8-stable_win64_console.exe')
const compact = process.argv.includes('--compact')
const close = process.argv.includes('--close')
const extended = process.argv.includes('--extended')
const browser = process.argv.includes('--edge') ? 'edge' : process.argv.includes('--chrome') ? 'chrome' : ''
const wechat = process.argv.includes('--wechat')
const fixture = browser ? (await import('./test-browser-fixture.mjs')).withBrowserFixture
    : wechat ? (await import('./test-qt-fixture.mjs')).withQtFixture : withFixture
const kind = browser || (wechat?'wechat':'t3')
const size = compact ? '1000x654' : process.argv.includes('--span') ? '3040x1320' : process.argv.includes('--wide') ? '1920x874' : '1600x960'
const output = join(root, 'target/godot')
await mkdir(output,{recursive:true})
await fixture(async ({env,initial,command}) => {
    const profiles=join(env.PUFFIN_QA_T3_DIR,'islands')
    await mkdir(profiles)
    for (const restart of (extended?[false,true]:[false])) {
    // A tiny part of the test pair may be placed on the primary monitor
    // when checking unmodified Chromium occlusion and desktop composition.
    const screenEdge=process.argv.includes('--monitor-edge')
    const args = ['--path','island','--position','4800,165','--disable-crash-handler','--audio-driver','Dummy','--resolution',size,
        '--log-file',join(output,kind+'-'+size+(restart?'-again':'')+'.log'),'--script','res://qa/t3_test.gd','--','--t3-fixture',
        ...(screenEdge?['--monitor-edge']:[]), ...process.argv.filter(s=>['--in-display','--focus-test'].includes(s)),...(extended?['--extended']:[]),...(close?['--close']:[]),...(restart?['--again']:[])]
    const child=spawn(godot,args,{cwd:root,windowsHide:true,env:{...process.env,...env,PUFFIN_QA_PROFILES:profiles.replaceAll('\\','/')},
        stdio:['ignore','pipe','pipe']})
    let outputText=''
    for(const stream of [child.stdout,child.stderr]){
        stream.setEncoding('utf-8')
        stream.on('data',chunk=>{ outputText+=chunk;process.stdout.write(chunk) })
    }
    const stop=setTimeout(()=>child.kill(),80000)
    try{
        const code=await new Promise((done,fail)=>{child.on('error',fail);child.on('close',done)})
        assert.equal(code,0,'Native '+kind+' integration run')
        assert.match(outputText,/QA checks \d+ issues 0/)
        assert.doesNotMatch(outputText,/^(?:(?:SCRIPT |USER |SHADER )?ERROR:|FAIL\b|WARNING:)/m)
    }finally{clearTimeout(stop)}
    const last=await command('ping')
    if(close){
        assert.ok(last.closed,'Closing the Electron app releases its desk')
    }else{
        assert.equal(last.hwnd,initial.hwnd,'No replacement app')
        assert.equal(last.text,'Tide pool · 北岸','An unsent draft survived the game')
        assert.deepEqual(last.bounds,initial.bounds,'Original window placement after quitting the game')
        assert.ok(last.visible && !last.minimized && !last.maximized,'Normal presentation after exit')
    }
    console.log('Verified the external window after game shutdown.')
    }
},{compact,browser,titlebar:process.argv.includes('--titlebar')})

