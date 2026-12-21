extends CanvasLayer
## Live counters are deliberately independent from the app picker. Only
## numeric values, the transfer path and monitor numbers enter a report.
const U=preload("res://ui/paint.gd")
var enabled:=false
var pending:=PackedInt64Array()
var values:Dictionary={}
var history:Dictionary={}
var interval:Dictionary={}
var latest:Dictionary={}
var measuring:=false
var last_tick:=0
var caption:Label
var detail:Label
var per_monitor:Label
var box:PanelContainer

func _ready():
    layer=43
    hide()
    set_process(false)

func _layout():
    if box:return
    box=U.sheet(self,&"desktop.performance_panel",U.R_CONTROL,U.LG,U.MD)
    box.name="DesktopPerformance"
    box.mouse_filter=Control.MOUSE_FILTER_IGNORE
    box.position=Vector2(18,92)
    var col:=U.col(box,U.XXS)
    col.mouse_filter=Control.MOUSE_FILTER_IGNORE
    caption=U.txt(col,"Measuring…",U.SMALL,U.MINT,U.HEAVY)
    detail=U.txt(col,"",U.CAPTION,U.WHITE,U.REGULAR)
    per_monitor=U.txt(col,"",U.CAPTION,U.SUN)
    for text:Label in [caption,detail,per_monitor]:
        text.mouse_filter=Control.MOUSE_FILTER_IGNORE
        U.separation(text, U.HAIR, &"line_spacing")

func start(clients:Dictionary):
    if enabled:return
    _layout()
    enabled=true
    last_tick=0
    interval=_new(clients)
    values={}
    RenderingServer.frame_post_draw.connect(_drawn)
    show()

func stop():
    enabled=false
    measuring=false
    pending.clear()
    if RenderingServer.frame_post_draw.is_connected(_drawn):RenderingServer.frame_post_draw.disconnect(_drawn)
    hide()

func _new(clients:Dictionary)->Dictionary:
    var initial:={}
    for id:int in clients:
        var v:Dictionary=clients[id]
        initial[id]=[int(v.get("received",0)),int(v.get("dropped",0)),int(v.get("busy",0)),int(v.get("frames",0))]
    return {"start":Time.get_ticks_usec(),"baseline":initial,"frames":[],"cost":[],"age":[],"xfer":[],"bytes":0,
        "cpu":[],"gpu":[],"vram":[],"renders":0,"packets":{}}

func begin_measurement(clients:Dictionary):
    history=_new(clients)
    measuring=true
    pending.clear()

func finish_measurement(clients:Dictionary)->Dictionary:
    measuring=false
    return _summary(history,clients,Time.get_ticks_usec())

func begin(now:int):
    if last_tick:
        var ms:=(now-last_tick)*.001
        interval.frames.push_back(ms)
        if measuring:history.frames.push_back(ms)
    last_tick=now

func received(id:int,size:Vector2i,age:int,stamp:int,cost:int,bytes:=-1):
    var total:=bytes if bytes>=0 else size.x*size.y*4
    if age>=-1000000:pending.push_back(stamp-age)
    _record(interval,id,total,cost)
    if measuring:_record(history,id,total,cost)

func _record(set_:Dictionary,id:int,total:int,cost:int):
    set_.xfer.append(cost*.001)
    set_.bytes+=total
    set_.packets[id]=set_.packets.get(id,0)+1

func _drawn():
    if not enabled:return
    var done:=Time.get_ticks_usec()
    interval.renders+=1
    if measuring:history.renders+=1
    for stamp:int in pending:
        var ms:=(done-stamp)*.001
        if ms<0.:continue # the compositor timestamp is still in the future
        interval.age.push_back(ms)
        if measuring:history.age.push_back(ms)
    pending.clear()

func resources(sample:Dictionary):
    if not sample.has("serial") or sample.serial==values.get("serial",-1):return
    values=sample
    for key:String in ["cpu","gpu","vram"]:
        var v=sample.get(key+("_bytes" if key=="vram" else "_percent"))
        if v!=null:
            var value:float=float(v)/(1048576. if key=="vram" else 1.)
            interval[key].append(value)
            if measuring:history[key].append(value)

func end(started:int,clients:Dictionary):
    var now:=Time.get_ticks_usec()
    var ms:=(now-started)*.001
    interval.cost.push_back(ms)
    if measuring:history.cost.push_back(ms)
    if now-interval.start>=1000000:
        latest=_summary(interval,clients,now)
        _refresh()
        interval=_new(clients)

func _dist(samples:Array)->Dictionary:
    if not samples:return {"n":0,"mean":null,"median":null,"p95":null,"p99":null}
    samples.sort()
    var sum:=0.
    for value:float in samples:sum+=value
    var n:=samples.size()
    return {"n":n,"mean":sum/n,"median":samples[n/2],"p95":samples[ceili(n*.95)-1],"p99":samples[ceili(n*.99)-1]}

func _summary(data:Dictionary,clients:Dictionary,now:int)->Dictionary:
    var sec:=maxf(.000001,(now-data.start)*.000001)
    var detail_rows:=[]
    var dropped:=0
    var delivered:=0
    var captured:=0
    for id:int in clients:
        var record:Dictionary=clients[id]
        var initial:Array=data.baseline.get(id,[0,0,0,0])
        var count:=int(data.packets.get(id,0))
        var received_count:=maxi(0,int(record.get("received",0))-initial[0])
        var losses:=maxi(0,int(record.get("dropped",0))-initial[1])
        dropped+=losses
        delivered+=count
        captured+=received_count
        detail_rows.append({"monitor":id+1,"path":record.get("path",""),"state":record.state,
            "width":int(record.get("width",0)),"height":int(record.get("height",0)),
            "received":received_count,"presented":count,"dropped":losses,"capture_fps":received_count/sec,
            "update_fps":count/sec,"busy":maxi(0,int(record.get("busy",0))-initial[2])})
    return {"seconds":sec,"game_fps":data.renders/sec,"game_frames":data.renders,
        "frame_ms":_dist(data.frames),"processing_ms":_dist(data.cost),"transfer_ms":_dist(data.xfer),
        "latency_estimate_ms":_dist(data.age),"client_mib_s":data.bytes/sec/1048576.,
        "cpu_percent":_dist(data.cpu),"gpu_percent":_dist(data.gpu),"vram_mib":_dist(data.vram),
        "received":captured,"presented":delivered,"dropped":dropped,"monitors":detail_rows}

func _number(v,unit:String,places:=1)->String:
    return "—" if v==null else String.num(v,places)+unit

func _refresh():
    var l:=latest
    var hosted := preload("res://desktop/platform.gd").hosted()
    var label := "WSL" if hosted else ("Wayland" if OS.get_name()=="Linux" else "Windows")
    caption.text="%s     %s fps     ·     F9"%[label,_number(l.game_fps,"",0)]
    var resources_text:="CPU  %s      GPU  %s      VRAM  %s"%[
        _number(values.get("cpu_percent"),"%"),_number(values.get("gpu_percent"),"%"),
        _number(values.vram_bytes/1048576. if values.get("vram_bytes")!=null else null," MiB",0)]
    if hosted or OS.get_name()=="Linux":
        resources_text=("Linux service " if hosted else "Game ")+resources_text.replace("GPU ","Device GPU ")
    detail.text="Frame  %s   ·   Capture work  %s\nTransfer  %s   ·   Delay ≈ %s\n%s\n%s   ·   %d skipped"%[
        _number(l.frame_ms.mean," ms"),_number(l.processing_ms.mean," ms",2),
        _number(l.transfer_ms.mean," ms",2),_number(l.latency_estimate_ms.mean," ms"),
        resources_text,_number(l.client_mib_s," MiB/s",0),l.dropped]
    var lines:=PackedStringArray()
    for record:Dictionary in l.monitors:
        lines.append("%02d    %s    %d × %d    %s"%[record.monitor,record.path,record.width,record.height,
            "%d in    %d shown / s"%[roundi(record.capture_fps),roundi(record.update_fps)] if record.state=="live" else record.state])
    per_monitor.text="\n".join(lines) if lines else "F8    Choose a window"
    box.reset_size()
