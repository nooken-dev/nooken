extends CanvasLayer
## Live counters are deliberately independent from the app picker. Only
## numeric values, the transfer path and monitor numbers enter a report.
const U=preload("res://ui/paint.gd")
const Platform=preload("res://desktop/platform.gd")
var enabled:=false
var pending:=PackedInt64Array()
var values:Dictionary={}
var history:Dictionary={}
var interval:Dictionary={}
var latest:Dictionary={}
var measuring:=false
var last_tick:=0
var box:PanelContainer
var _title_bar:Control
var _scroll:ScrollContainer
var _content:VBoxContainer
var _screens:VBoxContainer
var _empty:Label
var _shortcut:Label
var _readings:Dictionary[String,Label]={}
var _screen_rows:Array[Dictionary]=[]
var _mono:=SystemFont.new()
var _bold_mono:=SystemFont.new()
var _position:=Vector2.INF
var _grab:=Vector2.INF

func _ready():
    layer=43
    hide()
    set_process(false)

func _layout():
    if box:return
    _mono.font_names=PackedStringArray(["DejaVu Sans Mono","Cascadia Mono","Menlo","Consolas","monospace"])
    _bold_mono.font_names=_mono.font_names
    U.bind_appearance(_mono,^"font_weight",U.metric.bind(U.TEXT))
    U.bind_appearance(_bold_mono,^"font_weight",U.metric.bind(U.STRONG))
    box=PanelContainer.new()
    box.name="DesktopPerformance"
    box.mouse_filter=Control.MOUSE_FILTER_IGNORE
    box.add_theme_stylebox_override("panel",U.plate(&"desktop.performance_panel",U.R_SMALL,0,0,0,
        U.CARD_OUTLINE,U.FOCUS,true,"card"))
    add_child(box)
    var stack:=U.col(box,0)

    var hosted:=Platform.hosted()
    var system:=OS.get_name()
    _title_bar=U.pad(stack,U.LG,U.MD)
    _title_bar.name="PerformanceTitle"
    _title_bar.mouse_filter=Control.MOUSE_FILTER_STOP
    _title_bar.mouse_default_cursor_shape=Control.CURSOR_MOVE
    _title_bar.tooltip_text=L10n.text("Drag to move the performance panel")
    _title_bar.accessibility_description=_title_bar.tooltip_text
    _title_bar.gui_input.connect(_drag_input)
    get_window().focus_exited.connect(_end_drag)
    var header:=U.row(_title_bar,U.SM)
    U.glyph(header,"move",U.ICON_SM,U.SOFT).size_flags_vertical=U.MID
    U.stretch(_label(header,L10n.text("Performance"),U.LEAD,U.HEADING_INK,U.STRONG))
    var platform_name:="WSL" if hosted or OS.has_environment("WSL_DISTRO_NAME") else (
        "Wayland" if system=="Linux" else system)
    _label(header,platform_name,U.SMALL)

    _scroll=U.scroll(stack)
    _scroll.theme=U.theme()
    var padding:=U.stretch(U.pad(_scroll,U.LG,0))
    U.bind_appearance(padding,^"theme_override_constants/margin_bottom",U.px.bind(U.LG))
    _content=U.col(padding,U.SM)

    var summary:=U.row(U.sheet(_content,U.WHITE,U.R_SMALL,U.MD,U.SM),U.MD)
    summary.get_parent().mouse_filter=Control.MOUSE_FILTER_IGNORE
    _tile(summary,"fps",L10n.text("Game FPS"),U.CLOCK)
    _tile(summary,"frame",L10n.text("Mean frame time"),U.HEADING)

    var hardware:=_section(L10n.text("Hardware"))
    var meters:=U.row(hardware,U.MD)
    _tile(meters,"cpu",L10n.text("Linux service CPU") if hosted else L10n.text("Game CPU"),U.LEAD)
    _tile(meters,"gpu",L10n.text("Device GPU"),U.LEAD)
    _tile(meters,"vram",L10n.text("Video memory"),U.LEAD)

    var capture:=_section(L10n.text("App capture"))
    _line(capture,"processing",L10n.text("Capture processing"))
    _line(capture,"transfer",L10n.text("Transfer time"))
    _line(capture,"delay",L10n.text("Estimated delay"))
    _line(capture,"rate",L10n.text("Data rate"))
    _line(capture,"drops",L10n.text("Dropped frames"))

    _screens=_section(L10n.text("Screens"))
    _empty=U.wrap(_label(_screens,"",U.SMALL))
    _shortcut=U.wrap(_label(_content,"",U.CAPTION))

    get_viewport().size_changed.connect(_fit)
    padding.minimum_size_changed.connect(_fit)
    _title_bar.minimum_size_changed.connect(_fit)
    U.watch_palette(self,_fit)

func _fit() -> void:
    var room:=get_viewport().get_visible_rect().size
    var inset:=U.px(U.LG)
    var width:=2*U.px(U.PICKER)+2*inset
    var frame_height:=box.get_theme_stylebox("panel").get_minimum_size().y+_title_bar.get_combined_minimum_size().y
    var content_height:float=_content.get_parent().get_combined_minimum_size().y+frame_height
    var available_height:=minf(U.px(U.BOOK_HEIGHT),maxf(0,room.y-2*inset))
    box.size=Vector2(minf(width,room.x-2*inset),minf(available_height,content_height))
    var origin:=_position if _position.is_finite() else Vector2(inset,U.px(U.GUTTER))
    box.position=_clamp_position(origin)
    _scroll.mouse_filter=Control.MOUSE_FILTER_STOP if content_height>available_height else Control.MOUSE_FILTER_IGNORE

func _clamp_position(point:Vector2) -> Vector2:
    var inset:=Vector2.ONE*U.px(U.LG)
    var edge:=get_viewport().get_visible_rect().size-box.size-inset
    return point.clamp(inset,edge.max(inset))

func _drag_input(event:InputEvent) -> void:
    if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
        _grab=event.global_position-box.position if event.pressed else Vector2.INF
        _title_bar.accept_event()
    elif event is InputEventMouseMotion and _grab.is_finite():
        if not event.button_mask&MOUSE_BUTTON_MASK_LEFT:
            _end_drag()
            return
        _position=_clamp_position(event.global_position-_grab)
        box.position=_position
        _title_bar.accept_event()

func _end_drag() -> void:
    _grab=Vector2.INF

func routes_pointer(event:InputEventMouse) -> bool:
    if not visible:return false
    if _grab.is_finite() or _title_bar.get_global_rect().has_point(event.position):return true
    return _scroll.mouse_filter!=Control.MOUSE_FILTER_IGNORE and _scroll.get_global_rect().has_point(event.position)

func _label(parent:Control,words:String,size:StringName,ink:Variant=U.SOFT,weight:=U.TEXT,
        alignment:=HORIZONTAL_ALIGNMENT_LEFT) -> Label:
    var label:=U.txt(parent,words,size,ink,weight,alignment)
    var face:=_bold_mono if weight==U.STRONG else _mono
    U.bind_appearance(label,^"theme_override_fonts/font",func(): return face)
    return label

func _section(title:String) -> VBoxContainer:
    U.min_height(U.panel(_content,U.DIVIDER,U.R_TRACK),U.RULE)
    var group:=U.col(_content,U.XS)
    _label(group,title,U.BODY,U.HEADING_INK,U.STRONG)
    return group

func _tile(parent:Control,key:String,title:String,size:StringName) -> void:
    var col:=U.stretch(U.col(parent,U.XXS))
    U.wrap(_label(col,title,U.SMALL))
    _reading(col,key,size)

func _line(parent:Control,key:String,title:String) -> void:
    var row:=U.row(parent,U.MD)
    U.wrap(_label(row,title,U.SMALL))
    _reading(row,key,U.BODY,HORIZONTAL_ALIGNMENT_RIGHT)

func _reading(parent:Control,key:String,size:StringName,alignment:=HORIZONTAL_ALIGNMENT_LEFT) -> void:
    var value:=_label(parent,"—",size,U.INK,U.STRONG,alignment)
    if alignment==HORIZONTAL_ALIGNMENT_LEFT: U.wrap(value)
    _readings[key]=value

func start(clients:Dictionary,shortcut:="F9"):
    if enabled:return
    _layout()
    enabled=true
    last_tick=0
    interval=_new(clients)
    values={}
    for value:Label in _readings.values(): value.text="—"
    _update_screens([])
    _empty.text=L10n.text("Checking app screens…") if not clients.is_empty() else L10n.text("No app screens connected.")
    _shortcut.text=L10n.text("%s to hide")%shortcut if not shortcut.is_empty() else ""
    _shortcut.visible=not shortcut.is_empty()
    _scroll.scroll_vertical=0
    RenderingServer.frame_post_draw.connect(_drawn)
    show()
    _fit()

func stop():
    enabled=false
    _end_drag()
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
    _readings.fps.text=_number(latest.game_fps,"",0)
    _readings.frame.text=_number(latest.frame_ms.mean," ms")
    _readings.cpu.text=_hardware(values.get("cpu_percent"),"%")
    _readings.gpu.text=_hardware(values.get("gpu_percent"),"%")
    var video_bytes: Variant=values.get("vram_bytes")
    _readings.vram.text=_hardware(float(video_bytes)/1048576. if video_bytes!=null else null," MiB",0)
    _readings.processing.text=_number(latest.processing_ms.mean," ms",2)
    _readings.transfer.text=_number(latest.transfer_ms.mean," ms",2)
    _readings.delay.text=_number(latest.latency_estimate_ms.mean," ms")
    _readings.rate.text=_number(latest.client_mib_s," MiB/s",0)
    _readings.drops.text=str(latest.dropped)
    _update_screens(latest.monitors)

func _hardware(value:Variant,unit:String,places:=1) -> String:
    return "Unavailable" if value==null else _number(value,unit,places)

func _update_screens(monitors:Array) -> void:
    _empty.text=L10n.text("No app screens connected.")
    _empty.visible=monitors.is_empty()
    while _screen_rows.size()<monitors.size():
        var row:=U.row(_screens,U.MD)
        var left:=U.stretch(U.col(row,U.XXS))
        var right:=U.stretch(U.col(row,U.XXS))
        _screen_rows.append({"row":row,"title":_label(left,"",U.SMALL,U.INK,U.STRONG),
            "detail":U.wrap(_label(left,"",U.SMALL)),"received":_label(left,"",U.SMALL),
            "state":_label(right,"",U.SMALL,U.INK,U.STRONG,HORIZONTAL_ALIGNMENT_RIGHT),
            "path":U.wrap(_label(right,"",U.SMALL,U.SOFT,U.TEXT,HORIZONTAL_ALIGNMENT_RIGHT)),
            "shown":_label(right,"",U.SMALL,U.SOFT,U.TEXT,HORIZONTAL_ALIGNMENT_RIGHT)})
    for i in _screen_rows.size():
        var screen:=_screen_rows[i]
        screen.row.visible=i<monitors.size()
        if not screen.row.visible: continue
        var record:Dictionary=monitors[i]
        screen.title.text=L10n.text("Screen %d")%record.monitor
        screen.detail.visible=record.width>0 and record.height>0 or not record.path.is_empty()
        screen.detail.text=L10n.text("%d × %d")%[record.width,record.height] if record.width>0 and record.height>0 else ""
        screen.path.visible=screen.detail.visible
        screen.path.text=record.path
        screen.state.text=record.state.capitalize()
        screen.received.visible=record.state=="live"
        screen.shown.visible=screen.received.visible
        if screen.received.visible:
            screen.received.text=L10n.text("Received %d/s")%roundi(record.capture_fps)
            screen.shown.text=L10n.text("Shown %d/s")%roundi(record.update_fps)
