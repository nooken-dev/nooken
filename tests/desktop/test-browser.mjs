// Fixtures only, ephemeral loopback. Two separate Godot processes verify disk cookies.
import {createServer} from 'node:http';
import {spawn, execFileSync} from 'node:child_process';
import {readFileSync, mkdirSync} from 'node:fs';
import path from 'node:path';
import {randomUUID} from 'node:crypto';
import {fileURLToPath} from 'node:url';

const dir = fileURLToPath(new URL('../../', import.meta.url));
const godot = process.env.GAMEOS_GODOT || path.join(process.env.LOCALAPPDATA,'GameOSTools','Godot_v4.8-stable_win64_console.exe');
const folder=path.join(process.env.PUFFIN_QA_PROFILES||path.join(dir,'target/godot/web'),randomUUID());
mkdirSync(folder,{recursive:true});
const token = randomUUID();
const video = path.join(folder,'fixture.mp4');
execFileSync('ffmpeg',['-loglevel','error','-f','lavfi','-i','testsrc2=size=480x270:rate=24',...(process.argv.includes('--mix')?['-stream_loop','-1','-ss','40','-i',path.join(dir,'plugins/phone/godot/songs/sprout.ogg'),'-af','acompressor=threshold=0.016:ratio=5:attack=5:release=200:makeup=2,volume=-25dB','-c:a','aac']:[]),'-t','14','-pix_fmt','yuv420p','-vcodec','libx264','-preset','ultrafast','-movflags','+faststart', video], {windowsHide:true});
const movie=readFileSync(video);
const requested=[];
let draftLoads=0;
let switched=false;
let uploads=0;
const samples=['Pier','Spring'].map(name=>readFileSync(path.join(dir,'game/assets/art/samples',name+'.bin')));
const localBuilds=[];
const server=createServer((req,res)=>{
    if (process.argv.includes('--photo') && req.url === '/pier.jpg') {
        res.writeHead(200, {'Content-Type':'image/jpeg'})
        return res.end(samples[0])
    }
    if (process.argv.includes('--photo') && req.url.startsWith('/storybook')) {
        res.writeHead(200, {'Content-Type':'text/html; charset=utf-8','Cache-Control':'no-store'})
        return res.end(`<!doctype html><meta name="viewport" content="width=device-width"><title>South pier</title>
        <style>
        *{box-sizing:border-box}body{margin:0;height:100vh;display:flex;color:#153f45;font:16px 'Segoe UI',sans-serif;background:#fffdf2}
        aside{width:34%;padding:4vw;align-self:center}b{display:block;font-size:1vw;color:#2a7160;text-transform:uppercase;letter-spacing:.16em}
        h1{margin:.8em 0 .44em;font-size:4vw;line-height:1.1;letter-spacing:-.04em}
        p{font-size:1.34vw;line-height:1.5;color:#526d67}
        main{width:66%;background:center center / cover url(/pier.jpg)}
        footer{position:fixed;right:0;bottom:0;background:#d94a36;height:18px;width:29px}
        </style>
        <aside><b>Island field notes</b><h1>South pier</h1><p>A long stretch of timber, a weathered skiff and the first boat out to the headland.</p></aside><main></main><footer></footer>`)
    }
    if(process.argv.includes('--integrity')) {
        res.setHeader('Cache-Control','no-store');
        if(req.url==='/depart'){
            switched=true;
            return res.end('<title>Working elsewhere</title>');
        }
        if(req.url==='/departed')return res.end(JSON.stringify(switched));
        if(req.url==='/floating'){
            res.setHeader('Content-Type','text/html; charset=utf-8');
            return res.end(`<!doctype html><title>Floating journal</title><script>
            const initial = location.hash;
            if(initial) document.title='Restored '+initial;
            else (async function waitForSwitch(){
                if(await (await fetch('/departed')).json()) {
                    history.pushState(null, '', '#chapter2');
                    document.title='Reading chapter two';
                } else setTimeout(waitForSwitch,130);
            })();
            </script>`);
        }
    }
    if(req.url==='/pier.jpg' && process.argv.includes('--profiles')){
        res.writeHead(200,{'Content-Type':'image/jpeg'});
        return res.end(samples[0]);
    }
    if(process.argv.includes('--links')) {
        res.setHeader('Cache-Control','no-store');
        res.setHeader('Content-Security-Policy',"default-src 'none'; script-src 'self'; img-src 'self'; style-src 'unsafe-inline'");
        if(req.url==='/pier.jpg'){
            res.setHeader('Content-Type','image/jpeg');
            return res.end(samples[0]);
        }
        if(req.url==='/postcard.js'){
            try {
                const script=readFileSync(path.join(folder,'Studio','postcard.js'),'utf8');
                localBuilds.push(script.includes('Seabird watch')?'second':'first');
                res.setHeader('Content-Type','text/javascript');
                return res.end(script);
            } catch {res.writeHead(404);return res.end('Missing fixture');}
        }
        if(req.url==='/field') {
            res.setHeader('Content-Type','text/html; charset=utf-8');
            return res.end(`<!doctype html><title>Loading field guide</title><style>
            *{box-sizing:border-box}html{background:#f3f4eb;color:#183c3a;font:17px "Segoe UI",sans-serif}
            body{margin:0 auto;max-width:970px;padding:0 7vw 7vw}header{padding:27px 0;border-bottom:1px solid #cdd9cd;display:flex;justify-content:space-between;align-items:center}
            b{letter-spacing:-.6px;font-size:21px}small{font-weight:650;font-size:13px;letter-spacing:2px;text-transform:uppercase}
            main{margin:40px auto 0}img{width:100%;max-height:385px;object-fit:cover;display:block;border-radius:14px;margin-bottom:32px}
            h1{font:600 clamp(37px,7vw,68px)/1.1 Georgia,serif;letter-spacing:-2px;margin:14px 0}p{max-width:48ch;color:#4a625f;line-height:1.55}
            @media(max-width:490px){small{font-size:11px}main{margin-top:24px}b{font-size:17px}}
            </style><header><b>Puffin Bay</b><small>Field journals</small></header>
            <main><img src="/pier.jpg" alt="The wooden pier on a sunny day"><small>Issue 04 &nbsp; / &nbsp; South pier</small><h1></h1><p></p></main><script src="/postcard.js"></script>`);
        }
        res.writeHead(404);return res.end();
    }
    if(req.url==='/drop' && process.argv.includes('--uploads')) {
        res.setHeader('Content-Type','text/html; charset=utf-8');
        res.setHeader('Content-Security-Policy',"default-src 'self'; img-src blob:; style-src 'unsafe-inline'; script-src 'unsafe-inline'");
        res.end(`<!doctype html><title>Field notes</title><style>
        html {background:#f4f6f4;font:16px "Segoe UI",sans-serif;color:#293847}
        body {margin:0} header {display:flex;justify-content:space-between;font-weight:700;letter-spacing:1px;background:#223243;color:white;padding:22px 6vw}
        header span{font-weight:400;font-size:14px;color:#bed1dc}
        main {margin:7vh 8vw} h1 {font:600 clamp(24px,4.2vw,45px) Georgia, serif;margin:0 0 10px}
        article {display:flex;justify-content:center;gap:18px;flex-wrap:wrap;background:#fff;border-radius:14px;border:2px dashed #9cafbc;min-height:150px;text-align:center;align-items:center;padding:32px;margin:28px 0;color:#4e6477}
        figure {margin:0;max-width:44%} img {width:100%;height:22vw;max-height:260px;object-fit:cover;border-radius:9px} figcaption {margin-top:8px;font-weight:600}
        footer {color:#237363;font-size:15px;font-weight:600}p{color:#4b5e68}</style>
        <header>FIELD NOTES<span>Local test site</span></header><main><h1>The view from the pier</h1>
        <p>A collection of photographs from the south coast.</p>
        <article>Drop photographs here</article><footer>Waiting for photographs</footer></main>
        <script>
        const zone=document.querySelector('article'),statusLine=document.querySelector('footer');
        window.ondragover=e=>{e.preventDefault();e.dataTransfer.dropEffect='copy'};
        window.ondrop=async e=>{
            e.preventDefault(); const batch=[...e.dataTransfer.files];
            document.title='Received '+batch.length; zone.replaceChildren();
            for(const [i,file] of batch.entries()){
                const fig=document.createElement('figure'), img=document.createElement('img'),caption=document.createElement('figcaption');
                img.src=URL.createObjectURL(file);caption.textContent=file.name;fig.append(img,caption);zone.append(fig);
                const r=await fetch('/upload/'+i,{method:'POST',body:file});
                if(!r.ok){document.title='Contents rejected';return}
            }
            statusLine.textContent=batch.length+' photographs saved on this computer';
            document.title='Filed '+batch.map(f=>f.name).join(', ');
        }
        </script>`);return
    }
    if(req.url.startsWith('/upload/')&&req.method==='POST'&&process.argv.includes('--uploads')){
        const expected=samples[Number(req.url.slice(8))];
        if(!expected||Number(req.headers['content-length'])!==expected.length){res.writeHead(400).end();return}
        const data=[];
        req.on('data',chunk=>data.push(chunk));
        req.on('end',()=>{const valid=Buffer.concat(data).equals(expected);if(valid)uploads++;res.writeHead(valid?200:422).end()});
        return;
    }
    if (req.url==='/draft' && process.argv.includes('--transfer')) {
        res.setHeader('Content-Type','text/html; charset=utf-8');
        res.setHeader('Cache-Control','no-store');
        return res.end(`<!doctype html><title>Pier notebook · ${++draftLoads}</title>
        <style>body{margin:0;background:#fffefa;font:17px "Segoe UI",sans-serif;color:#323633}button{height:66px;width:208px;border:0;color:white;background:#206761;font:600 17px "Segoe UI",sans-serif}header{background:#193d42;color:#faf8eb;font-weight:600;display:flex;align-items:center;gap:25px}
        main{margin:8vh 9vw}p{color:#48665d}h1{font:600 49px Georgia,serif}textarea{width:100%;height:29vh;padding:17px;background:#f3f2ea;border:0;border-radius:12px;font:20px "Segoe UI",sans-serif;color:#21423b}</style>
        <header><button>Start draft</button>Field log · Local test site</header>
        <main><h1>South pier</h1><p>Morning field notes</p><textarea autocomplete="off"></textarea></main>
        <script>const pad=document.querySelector("textarea"),btn=document.querySelector("button");
        btn.onclick=()=>{
          if(!pad.value){pad.value="Two puffins returned to the pier this morning.";btn.textContent="Download postcard";document.title="Unsaved draft · ${draftLoads}";return}
          document.title="Sent from draft · ${draftLoads}";
          const a=document.createElement("a");a.href="/download";a.download="Postcard.txt";document.body.append(a);a.click();
        };</script>`)
    }
    if(process.argv.includes('--profiles') && /^\/profiles\/(studio|paper|view)$/.test(req.url)){
        const mark=req.url.split('/').pop();
        const current=(req.headers.cookie??'').match(/(?:^|; *)island=(studio|paper)(?:;|$)/)?.[1]??'empty';
        res.setHeader('Content-Type','text/html; charset=utf-8');
        res.setHeader('Cache-Control','no-store');
        if(mark!=='view')res.setHeader('Set-Cookie','island='+mark+'; Max-Age=86400; Path=/; HttpOnly; SameSite=Lax');
        return res.end(`<!doctype html><html lang="en"><meta charset="utf-8">
        <title>Harbour log</title>
        <style>body{margin:0;background:#f7f4e8;color:#183e41;font:19px Segoe UI;padding:6%}main{margin:auto;max-width:740px}img{border-radius:22px;width:100%;margin:24px 0}h1{font:700 44px Georgia;margin:.35em 0}small{letter-spacing:.15em}p{margin:0;color:#175866}</style>
        <main><small>HARBOUR LOG &nbsp; / &nbsp; LOCAL TEST SITE</small>
        <h1>Letters from the pier</h1><p></p><img src="/pier.jpg" alt="Looking out across the sea"></main>
        <script>
        const previous=localStorage.getItem('island')||'empty';
        if('${mark}'!=='view') localStorage.setItem('island','${mark}');
        document.title='${mark} · ${current} · '+previous;
        document.querySelector('p').textContent='Viewing as ' + ({empty:'a visitor',paper:'Field Notes',studio:'Seaside Studio'}['${mark==='view'?current:mark}'])
        </script></html>`);
    }
    if (req.url.startsWith('/doc/')) {
        const id=parseInt(req.url.substring(5),10)
        requested.push(id)
        res.setHeader('Content-Type','text/html; charset=utf-8');
        return res.end(`<title>Document ${id} · Request ${requested.length}</title><main><h1>Research ${id}</h1><p>The selected tide is at 07:29.</p><aside>Private margin</aside></main><script>const range=document.createRange();range.selectNodeContents(document.querySelector("p"));getSelection().removeAllRanges();getSelection().addRange(range);
        const original=document.title;
        function report(){document.title=original+(location.pathname==='/doc/110'?' · '+document.visibilityState:'')}
        report();document.addEventListener('visibilitychange',report);</script>`);
    }
    if (req.url==='/video') {
        const m=req.headers.range?.match(/^bytes=(\d+)-/);
        const start=m?Number(m[1]):0;
        if (start>=movie.length) {res.writeHead(416).end();return}
        res.writeHead(m?206:200,{'content-type':'video/mp4','accept-ranges':'bytes',
          ...(m?{'content-range':'bytes '+start+'-'+(movie.length-1)+'/'+movie.length}:{}),
          'content-length':movie.length-start});
        return res.end(movie.subarray(start));
    }
    if(req.url==='/favicon.ico'){
        res.setHeader('Content-Type','image/svg+xml');
        res.end('<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64"><circle cx="32" cy="32" r="32" fill="#23ad89"/></svg>');return;
    }
    if(req.url==='/stream') {
        const length=3*1024*1024;
        const match=req.headers.range?.match(/^bytes=(\d+)-/);
        let offset=match?Number(match[1]):0;
        if(offset>=length) {res.writeHead(416).end();return}
        res.writeHead(match?206:200,{
            'content-type':'text/plain; charset=utf-8','content-disposition':'attachment; filename="Sea log.txt"',
            'content-length':length-offset,'accept-ranges':'bytes','etag':'"Puffin-04"',
            ...(match?{'content-range':'bytes '+offset+'-'+(length-1)+'/'+length}:{})
        });
        const chunk=Buffer.alloc(32*1024,0x50)
        const timer=setInterval(()=>{
           const count=Math.min(chunk.length,length-offset);
           res.write(chunk.subarray(0,count));
           offset+=count;
           if(offset===length){clearInterval(timer);res.end()}
        },55)
        res.once("close",()=>clearInterval(timer));
        return;
    }
    if(req.url==='/download'){
        res.writeHead(200,{'content-type':'text/plain','content-disposition':'attachment; filename="Postcard.txt"'});
        return res.end('Postcard from the bay');
    }
    res.setHeader('Content-Type','text/html; charset=utf-8');
    if(req.url==='/materials')return res.end('<title>Download a log</title><a style="display:block;width:240px;height:105px" href="/stream">Pick up the log</a>');
    if(req.url==='/monitor' && process.argv.includes('--mix'))return res.end('<title>Quiet movie</title><button style="display:block;width:250px;height:112px" onclick="document.querySelector(\'video\').play().then(()=>document.title=\'Playing quietly\')">Test audio</button><video src="/video" loop controls></video>');
    if(req.url==='/start')return res.end('<title>Open a tool</title><button style="width:220px;height:112px" onclick="window.open(\'/child\',\'auth\')">Open linked tab</button><p>Bay sunset. Sunset over the water. Morning sunrise.</p><script>window.onmessage=event=>{if(event.data==="done"&&event.origin===location.origin)document.title="Callback returned"}</script>');
    if(req.url==='/child')return res.end('<title>Child window</title><script>window.opener?.postMessage("done",location.origin);setTimeout(()=>window.close(),1350)</script>');
    if(req.url==='/cookie'){
        res.setHeader('Set-Cookie','check='+token+'; SameSite=Lax; Max-Age=180; Path=/; HttpOnly');
        return res.end('<title>Signed in</title><h1>Hello</h1>');
    }
    if(req.url==='/return') return res.end('<title>'+((req.headers.cookie||'').includes(token)?'Welcome back':'No cookie')+'</title>');
    if(req.url==='/other') return res.end('<title>Other corner</title>');
    res.end('<title>Beach movie</title><video src="/video" autoplay muted loop controls></video><script>const video=document.querySelector("video");setInterval(()=>{document.title="Beach movie " + (video.hasAttribute("data-puffin-video")?"pip ":"main ") + video.currentTime.toFixed(2)},100)</script>');
});
server.listen(0,'127.0.0.1');
await new Promise(r=>server.once('listening',r));
try{
    const suites={
        mix:['mix_test','mix'],
        windows:['window_media_test','windows','windows-again'],
        photo:['web_photo_test','photo','photo-again'],
        jump:['jump_test','jump'],
        links:['link_test','links'],
        transfer:['transfer_test','transfer','transfer-again'],
        profiles:['profiles_test','profiles','profiles-again'],
        integrity:['integrity_test','integrity','integrity-again'],
        sites:['site_test','sites','sites-again'],
        seat:['island_view_test','seat','seat-again'],
        dock:['chat_dock_test','dock','dock-again'],
        uploads:['upload_test','uploads'],
        downloads:['download_test','downloads','downloads-again'],
        tabs:['tabs_test','tabs','tabs-again'],
        ui:['apps_test','ui','ui-resume'],
        pip:['pip_test','start','resume']
    };
    const [script,...steps]=suites[Object.keys(suites).find(k=>process.argv.includes('--'+k))??'pip'];
    for (const step of steps) {
        const args=['--path',path.join(dir,'game'),'--position','4350,250','--audio-driver','Dummy','--disable-crash-handler','--script',
         'res://qa/'+script+'.gd',
         ...(process.argv.includes('--compact')?['--resolution','1000x654']:[]),'--log-file',path.join(folder,step+'.log'),'--',step,folder,'http://127.0.0.1:'+server.address().port];
        const result=await new Promise((resolve,reject)=>{
           const child=spawn(godot,args,{cwd:dir,windowsHide:true,stdio:'inherit',timeout:85000});
           child.on('close',resolve);child.on('error',reject);
        });
        const log=readFileSync(path.join(folder,step+'.log'),'utf8');
        if(step==='jump'&&requested.join(',')!=='5,30,90,20'){
            console.error('Jumping between corners woke extra tabs',requested);
            process.exitCode=1;
        }
        if(step==='links'&&localBuilds.join(',')!=='first,second,second'){
            console.error('Unexpected served revisions',localBuilds);
            process.exitCode=1;
        }
        if(step==='uploads' && uploads!==2){console.error('Expected exactly two matching photo uploads. Received',uploads);process.exitCode=1}
        if(step.startsWith('transfer')){
            const expected=[32,22];
            if(JSON.stringify(expected)!==JSON.stringify(requested)||draftLoads!==(step==='transfer'?1:2)){
                console.error("Unexpected network request during live tab move",requested,draftLoads);
                process.exitCode=1;
            }
        }
        if(step.startsWith('tabs')){
            const expected=step==='tabs'?[44,109,110,177,40]:[44,109,110,177,40,40];
            if(JSON.stringify(expected)!==JSON.stringify(requested)) {
                console.error('Unexpected traffic on restored tabs',requested);
                process.exitCode=1;
            }
        }
        if(result!==0||/^(?:SCRIPT ERROR|ERROR|FAIL)/m.test(log)){console.error("Test process failed",step,result,folder);process.exitCode=1;break}
    }
}finally{server.close();server.closeAllConnections()}
