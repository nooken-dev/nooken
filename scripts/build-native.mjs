// Windows release builder for the actual playable Godot + Rust application.
import { spawnSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { accessSync, constants, copyFileSync, existsSync, mkdirSync, readFileSync, readdirSync, renameSync, writeFileSync } from 'node:fs'
import { resolve, join, dirname } from 'node:path'
import { fileURLToPath } from 'node:url'
import { stageExtras, tutorialArchive } from './stage-extras.mjs'

const root = resolve(fileURLToPath(new URL('../',import.meta.url)))
const flags = new Set(process.argv.slice(2))
for (const flag of flags) if (!['--dev','--offline','--check','--compact','--t3','--stage-only','--publish-only','--refresh-art','--skip-npm-ci'].includes(flag))throw Error('Unknown argument '+flag)
if (process.platform!=='win32' || process.arch!=='x64')throw Error('Nooken currently builds with Windows x64 Node.js.')
if (Number(process.versions.node.split('.')[0])<22)throw Error('Install Node 22.18 or newer.')
const dev=flags.has('--dev')
const offline=flags.has('--offline')
const target=join(root,'target','godot')
const staging=join(target,'pack')
const dest=join(root,'dist')
const editor=process.env.GAMEOS_GODOT || join(process.env.LOCALAPPDATA,'GameOSTools','Godot_v4.8-stable_win64_console.exe')
const extension='gameos_bridge'
const backup='NookenBackup.exe'
const desktopHost='nooken_desk.exe'
const backupLaunchers=['Backup.cmd','Restore.cmd']
const build=['Nooken.pck',tutorialArchive,extension+'.release.dll',desktopHost,backup,...backupLaunchers,'Nooken.exe']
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
const bridgeCrate='platform/bridge'
const backupCrate='platform/windows/backup'
const cargo=(args,crate=bridgeCrate)=>command('cargo',[...args,'--locked','--manifest-path',crate+'/Cargo.toml',...(offline?['--offline']:[])])
const cargoOutput=crate=>resolve(root,process.env.CARGO_TARGET_DIR || join(crate,'target'))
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
    const out=join(root,'game/bin',extension+(release?'.release.dll':'.dll'))
    mkdirSync(dirname(out),{recursive:true})
    copyFileSync(join(cargoOutput(bridgeCrate),release?'release':'debug',desktopHost),join(release?staging:dirname(out),desktopHost))
    const dll=join(cargoOutput(bridgeCrate),release?'release':'debug',extension+'.dll')
    if(!existsSync(out)||hash(dll)!==hash(out))copyFileSync(dll,out)
}
function verify(){
    const log=godot('package-check',['--position','4300,200','--resolution','1600x960','--audio-driver','Dummy',
        '--','--verify-island'],join(staging,'Nooken.exe'))
    const diagnostics=log.split(/\r?\n/).find(l=>l.startsWith('DIAGNOSTIC '))
    if(!diagnostics)throw Error('No self-check report in package-check.log')
    const report=JSON.parse(diagnostics.slice('DIAGNOSTIC '.length))
    const minimum=36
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
        'Get-Process -Name Nooken,GameOS,NookenBackup,NookenBackup,nooken_desk -ErrorAction SilentlyContinue | ForEach-Object { $_.Path }; exit 0'],root,true)
    if(running.split(/\r?\n/).some(s=>['Nooken.exe','GameOS.exe','NookenBackup.exe',desktopHost,backup].some(f=>s.toLowerCase()===join(dest,f).toLowerCase())))throw Error('Close the game and backup utility before replacing them. Run scripts/launch/windows/Setup.cmd --publish-only to retry.')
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
    console.log('Ready to play. '+join(dest,'Nooken.exe'))
}

if(!flags.has('--publish-only')){
    if(!offline)command(ps,['-NoProfile','-NonInteractive','-ExecutionPolicy','RemoteSigned','-File','scripts/bootstrap.ps1',...(dev?[]:['-WithTemplates'])])
    if(!existsSync(editor))throw Error('Use scripts/launch/windows/Setup.cmd without --offline to install Godot.')
    if(flags.has('--check')){
        cargo(['test','--lib'])
        cargo(['test'],backupCrate)
        command('cargo',['fmt','--manifest-path','platform/windows/backup/Cargo.toml','--all','--','--check'])
        command('cargo',['clippy','--manifest-path','platform/windows/backup/Cargo.toml','--locked','--all-targets',...(offline?['--offline']:[]),'--','-D','warnings'])
        command(process.execPath,['scripts/format-bridge.mjs','--check',...(offline?['--offline']:[])])
        command('cargo',['clippy','--manifest-path','platform/bridge/Cargo.toml','--locked','--all-targets',...(offline?['--offline']:[]),'--','-D','warnings'])
    }
    compile(false)
    const releasePlugins=process.env.NOOKEN_EXTERNAL_PLUGINS || 'none'
    const developmentPlugins=process.env.NOOKEN_EXTERNAL_PLUGINS || 'all'
    const warm=()=>godot('warmup',['--headless','--path','game','--import'])
    if(flags.has('--refresh-art')){
        const staged=stageExtras(developmentPlugins,true)
        warm()
        const portraits=['--path','game','--position','4300,200','--audio-driver','Dummy','--script','res://qa/miniatures.gd']
        godot('portraits',portraits)
        for (const group of ['console','furniture']) godot(group+'-portraits',[...portraits,'--','--'+group])
        // Refresh plugin portraits only when using the bundled development collection.
        if (!process.env.NOOKEN_PLUGIN_SOURCE) for (const plugin of ['christmas','office','moon']) {
            if (!staged.includes(plugin)) continue
            godot(plugin+'-portraits',[...portraits,'--','--'+plugin])
            copyFileSync(join(root,'game','plugins','external',plugin,'miniatures.png'),join(root,'plugins','plugins',plugin,'godot','miniatures.png'))
        }
        godot('home-tiles',['--path','game','--position','4300,200','--audio-driver','Dummy','--script',join(root,'scripts','build_homes','bake.gd')])
        godot('floor-plans',['--path','game','--position','4300,200','--resolution','1440x906','--audio-driver','Dummy','--script','res://qa/home_art.gd','--','bake'])
    }
    if(flags.has('--check'))command(process.execPath,['tests/run-windows.mjs',
        ...['--compact','--t3'].filter(flag=>flags.has(flag))])
    if(dev){
        if(!flags.has('--check')){
            stageExtras(developmentPlugins,true)
            warm()
        }
        console.log('Development build ready. Open game/project.godot in Godot 4.8.')
        process.exit(0)
    }
    stageExtras(releasePlugins,false)
    copyFileSync(join(root,'game',tutorialArchive),join(staging,tutorialArchive))
    warm()
    compile(true)
    cargo(['build','--release'],backupCrate)
    copyFileSync(join(cargoOutput(backupCrate),'release',backup),join(staging,backup))
    for(const name of backupLaunchers)copyFileSync(join(root,'scripts','launch','windows',name),join(staging,name))
    godot('notices',['--headless','--path','game','--script',join(root,'tests','game','notices.gd')])
    command(process.execPath,['scripts/notices.mjs'])
    godot('export',['--headless','--path','game','--export-release','Windows Desktop',join(staging,'Nooken.exe')])
}
verify()
publish()
