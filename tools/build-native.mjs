// Windows release builder for the actual playable Godot + Rust application.
import { spawnSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { accessSync, constants, copyFileSync, existsSync, mkdirSync, readFileSync, readdirSync, renameSync, writeFileSync } from 'node:fs'
import { resolve, join, dirname } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = resolve(fileURLToPath(new URL('../',import.meta.url)))
const flags = new Set(process.argv.slice(2))
for (const flag of flags) if (!['--dev','--offline','--check','--compact','--web-audio','--t3','--native-windows','--stage-only','--verify-web','--publish-only','--refresh-art','--skip-npm-ci'].includes(flag))throw Error('Unknown argument '+flag)
if (process.platform!=='win32' || process.arch!=='x64')throw Error('Puffin Bay currently builds with Windows x64 Node.js.')
if (Number(process.versions.node.split('.')[0])<22)throw Error('Install Node 22.18 or newer.')
const dev=flags.has('--dev')
const offline=flags.has('--offline')
const target=join(root,'target','godot')
const staging=join(target,'pack')
const dest=join(root,'dist')
const editor=process.env.GAMEOS_GODOT || join(process.env.LOCALAPPDATA,'GameOSTools','Godot_v4.8-stable_win64_console.exe')
const extension='gameos_bridge'
const backup='PuffinBayBackup.exe'
const desktopHost='puffin_desk.exe'
const build=['GameOS.pck',extension+'.release.dll',desktopHost,backup,'Backup.cmd','Restore.cmd','GameOS.exe']
const ps=join(process.env.SystemRoot,'System32','WindowsPowerShell','v1.0','powershell.exe')
mkdirSync(staging,{recursive:true})
const hash=p=>createHash('sha256').update(readFileSync(p)).digest('hex')
function command(file,args,cwd=root,quiet=false,timeout=0) {
    const result=spawnSync(file,args,{cwd,encoding:'utf8',stdio:quiet?'pipe':'inherit',maxBuffer:64*1024*1024,windowsHide:true,timeout})
    if(result.error)throw result.error
    if(result.status!==0){
        if(quiet)console.error(result.stdout?.slice(-1200),result.stderr?.slice(-1200))
        throw Error(file+' failed with exit code '+result.status)
    }
    return ((result.stdout||'')+(result.stderr||'')).trim()
}
const cargo=(args,crate='bridge')=>command('cargo',[...args,'--locked','--manifest-path',crate+'/Cargo.toml',...(offline?['--offline']:[])])
function godot(label,args,engine=editor){
    const logfile=join(target,label+'.log')
    const result=command(engine,['--log-file',logfile,'--disable-crash-handler',...args],engine===editor?root:staging,true,240000)
    writeFileSync(join(target,label+'.out'),result)
    const log=readFileSync(logfile,'utf8')
    const errors=(log+'\n'+result).split(/\r?\n/).filter(line=>/^(?:(?:SCRIPT |USER |SHADER )?ERROR:|FAIL(?:ED)?\b)/.test(line))
    if(errors.length)throw Error(label+' failed. '+errors.slice(0,4).join('\n')+' See '+logfile)
    return log
}
function compile(release) {
    cargo(['build',...(release?['--release']:[])])
    const out=join(root,'island/bin',extension+(release?'.release.dll':'.dll'))
    mkdirSync(dirname(out),{recursive:true})
    copyFileSync(join(root,'bridge/target',release?'release':'debug',desktopHost),join(release?staging:dirname(out),desktopHost))
    const dll=join(root,'bridge/target',release?'release':'debug',extension+'.dll')
    if(!existsSync(out)||hash(dll)!==hash(out))copyFileSync(dll,out)
}
function npm(...args) {
    // All command names and arguments are fixed below. No paths are interpolated.
    command(process.env.ComSpec||'cmd.exe',['/d','/c','npm.cmd',...args],join(root,'workbench'))
}
function verify(){
    const log=godot('package-check',['--position','4300,200','--resolution','1600x960','--audio-driver','Dummy',
        '--','--verify-island',...(flags.has('--verify-web')?['--verify-web']:[])],join(staging,'GameOS.exe'))
    const diagnostics=log.split(/\r?\n/).find(l=>l.startsWith('DIAGNOSTIC '))
    if(!diagnostics)throw Error('No self-check report in package-check.log')
    const report=JSON.parse(diagnostics.slice('DIAGNOSTIC '.length))
    const minimum=flags.has('--verify-web')?47:44
    if(!Array.isArray(report.problems)||report.problems.length||!Number.isInteger(report.checks)||report.checks<minimum)
        throw Error('Package self-check incomplete. Expected at least '+minimum+' checks.')
    console.log('Exported game passed '+report.checks+' startup checks in a clean profile.')
}


function publish(){
    if(flags.has('--stage-only')){
        console.log('Checked build ready in '+staging)
        return
    }
    const running=command(ps,['-NoProfile','-NonInteractive','-Command',
        'Get-Process -Name GameOS,PuffinBayBackup,puffin_desk -ErrorAction SilentlyContinue | ForEach-Object { $_.Path }; exit 0'],root,true)
    if(running.split(/\r?\n/).some(s=>['GameOS.exe',desktopHost,backup].some(f=>s.toLowerCase()===join(dest,f).toLowerCase())))throw Error('Close the game and backup utility before replacing them. Run Setup.cmd --publish-only to retry.')
    mkdirSync(join(dest,'Notices'),{recursive:true})
    const names=[...readdirSync(join(staging,'Notices')).filter(name=>name.endsWith('.txt')).map(n=>join('Notices',n)), ...build]
    const replacements=[]
    const hashes=[]
    for(const name of names){
        const src=join(staging,name),dst=join(dest,name)
        const digest=hash(src)
        hashes.push(digest+'  '+name.replaceAll('\\','/'))
        if(existsSync(dst)){
            if(hash(dst)===digest)continue
            accessSync(dst,constants.W_OK)
        }
        const temp=dst+'.'+process.pid+'.new'
        copyFileSync(src,temp)
        if(hash(temp)!==digest)throw Error('Copy check failed for '+name)
        replacements.push([temp,dst])
    }
    for(const [temp,dst] of replacements)renameSync(temp,dst)
    writeFileSync(join(dest,'SHA256SUMS.txt'),hashes.join('\n')+'\n')
    console.log('Ready to play. '+join(dest,'GameOS.exe'))
}

if(!flags.has('--publish-only')){
    if(!offline)command(ps,['-NoProfile','-NonInteractive','-ExecutionPolicy','RemoteSigned','-File','tools/bootstrap.ps1',...(dev?[]:['-WithTemplates'])])
    if(!existsSync(editor))throw Error('Use Setup.cmd without --offline to install Godot.')
    if(!flags.has('--skip-npm-ci'))npm('ci','--no-audit','--no-fund',...(offline?['--offline']:[]))
    npm('run','check')
    if(flags.has('--check')){
        cargo(['test','--lib'])
        cargo(['test'],'backup')
        command('cargo',['fmt','--manifest-path','backup/Cargo.toml','--all','--','--check'])
        command('cargo',['clippy','--manifest-path','backup/Cargo.toml','--locked','--all-targets',...(offline?['--offline']:[]),'--','-D','warnings'])
        command('cargo',['fmt','--manifest-path','bridge/Cargo.toml','--all','--','--check'])
        command('cargo',['clippy','--manifest-path','bridge/Cargo.toml','--locked','--all-targets',...(offline?['--offline']:[]),'--','-D','warnings'])
    }
    compile(false)
    const warm=()=>godot('warmup',['--headless','--path','island','--import'])
    warm()
    if(flags.has('--refresh-art')){
        godot('portraits',['--path','island','--position','4300,200','--audio-driver','Dummy','--script','res://qa/miniatures.gd'])
        godot('home-tiles',['--path','island','--position','4300,200','--audio-driver','Dummy','--script',join(root,'tools','build_homes','bake.gd')])
        godot('floor-plans',['--path','island','--position','4300,200','--resolution','1440x906','--audio-driver','Dummy','--script','res://qa/home_art.gd','--','bake'])
        warm()
    }
    if(flags.has('--check'))command(process.execPath,['tools/verify.mjs',
        ...(flags.has('--verify-web')?['--public']:[]),
        ...['--compact','--web-audio','--t3','--native-windows'].filter(flag=>flags.has(flag))])
    if(dev){
        console.log('Development build ready. Open island/project.godot in Godot 4.8.')
        process.exit(0)
    }
    compile(true)
    cargo(['build','--release'],'backup')
    copyFileSync(join(root,'backup','target','release',backup),join(staging,backup))
    for(const name of ['Backup.cmd','Restore.cmd'])copyFileSync(join(root,name),join(staging,name))
    godot('notices',['--headless','--path','island','--script','res://qa/notices.gd'])
    command(process.execPath,['tools/notices.mjs'])
    godot('export',['--headless','--path','island','--export-release','Windows Desktop',join(staging,'GameOS.exe')])
}
verify()
publish()

