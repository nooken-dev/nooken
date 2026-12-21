// A local two-page site gives a real Chrome/Edge renderer something to
// navigate, scroll and play. The page reports only its own DOM events.
// No CDP, no user cookies and no browser navigation/input outside the game.
import { createServer } from 'node:http'
import { createReadStream,statSync } from 'node:fs'
import { once } from 'node:events'
import { join,basename } from 'node:path'
import { setTimeout as delay } from 'node:timers/promises'
import assert from 'node:assert/strict'
import { open, until, windowOf } from './apps.mjs'
import { base } from './session.mjs'

function page(label,film){
  return '<!doctype html><html><head><meta charset="utf-8"><title>'+label+' '+(film?'Cinema':'Library')+'</title>'+
  '<style>body{margin:0;background:#fff9e9;color:#194848;font:20px Segoe UI;min-height:220vh}'+
  'header{display:flex;align-items:center;justify-content:space-between;padding:24px 7%;background:#164e53;color:white}'+
  'main{margin:0 7%}h1{font-size:33px;margin:30px 0 10px}span{color:#b7efc8;font-weight:bold}a,button{background:#ffcd64;color:#173d3b;border:none;border-radius:22px;padding:12px 25px;font:600 19px Segoe UI;cursor:pointer;text-decoration:none}'+
  'video{width:100%;height:54vh;display:block;margin:2vh auto;background:#143a3d;border-radius:18px} #stripes{padding:16px 0;border-bottom:1px solid #ccdace}</style></head>'+
  '<body><header><b>Bay Journal</b>'+(film?'<button id="go" onclick="document.querySelector(\'video\').play()">Play film</button>':'<a id="go" href="film">Visit the cinema</a>')+'</header>'+
  '<main>'+(film?'<video src="tour.mp4" loop muted controls preload="auto"></video>':'<h1>On the island</h1>')+
  Array.from({length:24},(_,i)=>'<div id="stripes">Island notes &nbsp; · &nbsp; Chapter '+(i+1)+'</div>').join('')+
  '</main><script>const player=document.querySelector("video");function sample(){const b=document.querySelector("#go").getBoundingClientRect();fetch("report",{method:"POST",body:JSON.stringify({page:player?"film":"library",scroll:Math.round(scrollY),visible:document.visibilityState,playing:!!player&&!player.paused,time:player?.currentTime||0,videoFrames:player?.getVideoPlaybackQuality().totalVideoFrames||0,ratio:devicePixelRatio,height:innerHeight,width:innerWidth,x:b.left+b.width*.5,y:b.top+b.height*.5})}).catch(()=>{})}'+
  'for(const ev of ["load","scroll","resize","visibilitychange"])addEventListener(ev,sample);if(player){for(const ev of ["playing","timeupdate","pause","loadeddata"])player.addEventListener(ev,sample)}sample();</script></body></html>'
}

export async function browser(path,kind='chrome',backgroundExercise=false){
  const marker='Puffin-'+basename(path)
  const movie=join(base,'game/assets/art/samples/Tour.bin')
  const size=statSync(movie).size
  const reports=[]
  const server=createServer((req,res)=>{
    res.setHeader('Cache-Control','no-store')
    if(req.url==='/report' && req.method==='POST'){
      let data=''
      req.on('data',d=>{if(data.length<1000)data+=d})
      req.on('end',()=>{try {if(data.length<1000)reports.push(JSON.parse(data))}catch{}
        res.writeHead(204);res.end()})
    }else if(req.url==='/tour.mp4'){
      const match=req.headers.range?.match(/^bytes=(\d+)-(\d*)$/)
      const start=Number(match?.[1]||0)
      const end=Math.min(size-1,Number(match?.[2]||size-1))
      if(start>end){res.writeHead(416);res.end();return}
      res.writeHead(match?206:200,{'Accept-Ranges':'bytes','Content-Type':'video/mp4',
        'Content-Length':end-start+1,...(match?{'Content-Range':'bytes '+start+'-'+end+'/'+size}:{})})
      createReadStream(movie,{start,end}).pipe(res)
    }else if(req.url==='/'||req.url==='/film'){
      res.writeHead(200,{'Content-Type':'text/html; charset=utf-8'})
      res.end(page(marker,req.url==='/film'))
    }else{res.writeHead(404);res.end()}
  })
  server.listen(0,'127.0.0.1')
  await once(server,'listening')
  const url='http://127.0.0.1:'+server.address().port+'/'
  const edge=kind==='edge'
  const exe=edge?join(process.env['ProgramFiles(x86)'],'Microsoft/Edge/Application/msedge.exe'):join(process.env.ProgramFiles,'Google/Chrome/Application/chrome.exe')
  const child=open(exe,['--user-data-dir='+join(path,'private-'+kind),'--new-window','--window-position=85,124','--window-size=1024,732',
    // Only for the unattended three-app workload under unrelated windows.
    // Omitted from the occlusion / minimize / recovery checks and the game.
    ...(backgroundExercise?['--disable-backgrounding-occluded-windows','--disable-features=CalculateNativeWinOcclusion']:[]),
    '--no-first-run','--disable-first-run-ui','--disable-sync','--disable-default-apps','--disable-extensions',
    '--no-default-browser-check','--disable-background-mode','--disable-background-networking','--disable-component-update','--no-pings',
    '--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1',url])
  const end=()=>{server.closeAllConnections();server.close()}
  try{
    const w=await windowOf('browser',marker,child.pid,19000)
    await until(()=>reports.length>0,'initial browser render')
    await delay(350)
    const fileTitle=w.label
    await w.place(90,120,1024,732)
    return {...w,source:kind,reports,latest:()=>reports.at(-1),
      point(record){
        const page=reports.at(-1)
        return [Math.round(page.x*page.ratio),Math.round(record.height-(page.height-page.y)*page.ratio)]
      },
      async stop(){
        try{await w.close()}catch{if(child.exitCode==null)throw Error('Check isolated browser '+fileTitle)}
        finally{end()}
      }}
  }catch(e){end();throw e}
}
export async function play(g,w,id=0){
  const record=(await g.act('status')).list.find(c=>c.id===id)
  assert.ok(w.latest().page==='library')
  await g.click(w.point(record),{id})
  await until(()=>w.latest()?.page==='film','link to second page')
  await delay(440)
  const info=(await g.act('status')).list.find(c=>c.id===id)
  assert.ok(info.title.endsWith('Cinema - Google Chrome') || info.title.includes('Cinema'),'Live window title changed')
  await g.click(w.point(info),{id})
  await until(()=>w.latest().playing && w.latest().time>.65,'video playback',5500).catch(async error=>{
    console.log('Playback state',w.latest(),await w.run('paired',g.ready.window))
    await g.image('film_wait')
    throw error
  })
  const initial=w.latest()
  await delay(1200)
  const next=w.latest()
  const state=(await g.act('status')).list.find(c=>c.id===id)
  console.log('Video',initial.time,next.time,'decoded',next.videoFrames-initial.videoFrames,'monitor',state.frames-info.frames)
  assert.ok(next.time>initial.time && next.videoFrames>initial.videoFrames && state.frames-info.frames>=5)
  return state
}
