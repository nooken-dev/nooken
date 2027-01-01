// Collect each license shipped in the locked Rust packages on the target
// platform. Shared text is stored once with a per-package reference.
import { readFileSync, writeFileSync, copyFileSync, mkdirSync, readdirSync } from 'node:fs'
import { dirname, resolve, join } from 'node:path'
import { execFileSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'

const root = resolve(fileURLToPath(new URL('../',import.meta.url)))
const dir = join(root,'target/godot/pack/Notices')
const licenses = join(root,'licenses')
mkdirSync(dir,{recursive:true})
copyFileSync(join(root,'target/godot/Godot.txt'),join(dir,'Godot.txt'))
copyFileSync(join(root,'game/assets/art/fonts/Nunito-OFL.txt'),join(dir,'Nunito-OFL.txt'))
copyFileSync(join(root,'game/sandbox/type/Barlow-OFL.txt'),join(dir,'Barlow-OFL.txt'))

const packages=new Map()
for(const crate of ['platform/bridge','platform/windows/backup']){
    const graph=JSON.parse(execFileSync('cargo',['metadata','--manifest-path',crate+'/Cargo.toml','--format-version','1','--locked','--offline','--filter-platform','x86_64-pc-windows-msvc'],{cwd:root,maxBuffer:64*1024*1024,windowsHide:true}))
    for(const entry of graph.packages) packages.set(entry.id,entry)
}
const meta={packages:[...packages.values()].sort((a,b)=>a.id.localeCompare(b.id))}
const sources=new Map(), inventory=[]
const lookup = new Map(meta.packages.map(p=>[p.name,dirname(p.manifest_path)]))
for(const pkg of meta.packages){
    if(!pkg.source)continue
    const folder=dirname(pkg.manifest_path)
    const paths=[]
    function collect(directory, level=0) {
        for(const file of readdirSync(directory,{withFileTypes:true})){
            const name=join(directory,file.name)
            if(file.isFile() && /^(copying|licen[cs]e|notice|unlicense)(?:$|[._-])/i.test(file.name) && !/\.(?:c|h|go|rs|js|cc|cpp|inc|py|vcxproj)$/i.test(file.name))paths.push(name)
            if(file.isDirectory() && level<1 && /^(?:libgit2|libz|licenses|third_party|vendor)$/i.test(file.name))collect(name,level+1)
        }
    }
    collect(folder)
    if(!paths.length){
        if(pkg.name==='nanoserde-derive')collect(lookup.get('nanoserde'))
        else if(pkg.license==='MPL-2.0' && pkg.repository?.includes('godot-rust/gdext')) paths.push(join(licenses,'gdext.txt'))
        else if(pkg.name.startsWith('webview2-com'))paths.push(join(licenses,'webview2.txt'))
        else if(pkg.name.startsWith('include_dir'))paths.push(join(licenses,'include_dir.txt'))
        else if(pkg.repository==='https://github.com/wasmi-labs/wasmi' && pkg.version==='2.0.6')paths.push(join(licenses,'wasmi.txt'))
        else if(pkg.name==='wasmparser' && pkg.version==='0.228.0')paths.push(join(licenses,'wasmparser.txt'))
        else throw Error('Review notice for '+pkg.name)
    }
    const refs=new Set()
    for(const path of paths.sort()){
        const text=readFileSync(path,'utf8').replaceAll('\r','').trim()
        if(!sources.has(text))sources.set(text,sources.size+1)
        refs.add(sources.get(text))
    }
    inventory.push([pkg.name+' '+pkg.version,pkg.license || pkg.license_file, 'https://crates.io/crates/'+pkg.name+'/'+pkg.version,'See '+[...refs].join(', ')].join('\n'))
}
const text=['Rust package sources and licenses','This list includes build and test dependencies. Source releases are linked under the corresponding package.', ...inventory,...[...sources].map(([license,index])=>'==== '+index+' ====\n\n'+license)]
writeFileSync(join(dir,'Rust.txt'),text.join('\n\n')+'\n')
console.log('Notices collected for Godot, Nunito, Barlow and '+inventory.length+' Rust packages.')
