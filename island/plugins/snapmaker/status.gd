extends Node
## Shared live snapshot for the printer dashboard, HUD and island prop.
signal updated

const U = preload("res://ui/paint.gd")
const Colors = preload("res://plugins/snapmaker/colors.gd")
const Reading = preload("res://plugins/snapmaker/reading.gd")
const Instrument = preload("res://plugins/snapmaker/instrument.gd")
const Poll = preload("res://plugins/snapmaker/poll.gd")
const Camera = preload("res://plugins/snapmaker/camera.gd")

var app
var db
var ui
var directory
var links
var service
var poll := Poll.new()
var clock := Timer.new()
var readings: Dictionary[String, Reading] = {}
var empty := Reading.new()
var selected := ""
var live: VBoxContainer
var _live_progress: ProgressBar
var update_button: Button
var refresh_note: Label

func source() -> Dictionary:
    return {"group": "printers", "type": "moonraker", "address_field": "host",
        "address_error": "Use a private IPv4 address and optional port.",
        "validate": Poll.printer_host, "title": "3D printers", "pair": "Pair printer",
        "submit": "Pair", "label": "printer", "link_title": "Link a printer",
        "subtitle": "Moonraker  ·  Read only", "welcome": "Pair this 3D printer",
        "welcome_note": "Connect to Moonraker over your local network. Printing progress and the current model will appear here.",
        "form_note": "Use a local IPv4 address. The default port is 7125. Choose Pair to check this printer.",
        "edit_note": "Use a local IPv4 address. The default port is 7125. Save to check a new address.",
        "example_name": "Workshop printer", "address_label": "Printer address",
        "example_address": "Local IPv4 or IPv4:port", "address_length": 32,
        "icon": "plus", "palette": Colors.GROUP}

func start(controller) -> void:
    app = controller
    db = app.db
    ui = app.ui
    service = app.service
    directory = app.modules.devices
    links = directory.links
    poll.setup(links, service)
    poll.received.connect(_received)
    directory.register_provider("printer", self)
    # Older saves stored a slicer index on the starter printer.
    for item: Dictionary in db.objects.values():
        if item.kind != "printer" or not item.has("printer") or db.devices.bindings.has(item.id): continue
        var index := int(item.printer)
        db.devices.bindings[item.id] = db.devices.printers[index].id if index >= 0 and index < db.devices.printers.size() else ""
    links.changed.connect(_forget_old)
    U.watch_palette(self,_refresh_palette)
    add_child(clock)
    clock.ignore_time_scale = true
    clock.timeout.connect(_auto_query)
    clock.start(0.25)
    _auto_query()

func stop(redraw: bool) -> void:
    clock.stop()
    poll.stop()
    links.changed.disconnect(_forget_old)
    for id: String in app.stage.nodes:
        if links.prop_kind(id) == "printer":
            Instrument.reset(app.stage.nodes[id])
    directory.unregister_provider("printer",redraw)

func _forget_old() -> void:
    for uid: String in readings.keys():
        if not poll.readings.has(uid): readings.erase(uid)
    updated.emit()

func _refresh_palette() -> void:
    for id: String in app.stage.nodes:
        var node: Node3D = app.stage.nodes[id]
        if links.prop_kind(id) != "printer" or not node.has_meta("snapshot"): continue
        var reading: Reading = node.get_meta("snapshot")
        if reading != empty: Instrument.printer(node, reading, false)

func _auto_query() -> void:
    if service.auto_query: poll.query_all()

func _reading(uid: String) -> Reading:
    return readings.get(uid, empty)

func _received(uid: String, data: Dictionary) -> void:
    var current := Reading.new(data, Time.get_time_string_from_system())
    readings[uid] = current
    updated.emit()
    directory.provider_updated(uid)
    if app.mode == "devices" and directory.selected == uid: _render_live()
    elif app.mode == "device_preview" and app.args.get("device") == uid:
        if not current.preview or current.image_path != app.args.get("image"): app.back()

func update_prop(node: Node3D, uid: String, animate: bool) -> void:
    var reading := _reading(uid)
    if node.has_meta("snapshot") and node.get_meta("snapshot") == reading: return
    if reading != empty:
        Instrument.printer(node,reading,animate)
        node.set_meta("snapshot",reading)
    else:
        Instrument.reset(node)

func summary(record: Dictionary) -> Array:
    var snapshot := _reading(record.id)
    var busy := poll.jobs.has(record.id)
    return [snapshot.status(busy) + ("  ·  " + snapshot.percent() if snapshot.working() else ""),
        Colors.RUST if snapshot.error else Colors.PINE]

func header(parent: Control, uid: String) -> void:
    selected = uid
    U.round_btn(parent, "video_camera", "View printer camera", app.open.bind("printer_camera", {"device": uid}),
        U.TOOL, Colors.FOG, Colors.INK)
    update_button = U.button(parent,"Refresh",_user_refresh,Colors.FOG,Colors.INK,"reload", U.TOOL)

func draw(parent: Control, _record: Dictionary) -> void:
    live = parent
    _render_live()

func draw_device_settings(page, parent: Control) -> void:
    var widgets = app.ui.widgets
    var change := func():
        widgets.set_hidden_card("printer", not widgets.hidden_ids.has("printer"))
        return not widgets.hidden_ids.has("printer")
    var card: VBoxContainer = page.section(parent, "Island HUD")
    page.preference(card, "Show printer widget", "Show your current print and filament on the HUD.",
        not widgets.hidden_ids.has("printer"), change, U.Config.prefers_file("preferences.hud_widgets", "hidden")).name = "ShowPrinter"

func address_saved(uid: String) -> void:
    poll.query(uid)

func ambience(point: Vector3, right: Vector3) -> Vector3:
    var gain := Vector3.ZERO
    var hearing := U.Config.vector2("audio.spatial","printer_range_m",Vector2(1.55,6.)).clamp(Vector2.ZERO,Vector2(10,10))
    hearing = Vector2(minf(hearing.x,maxf(0.,hearing.y-.01)),maxf(hearing.y,.01))
    for id: String in app.stage.nodes:
        var uid: String = links.linked(id)
        if not readings.has(uid) or readings[uid].state != "printing": continue
        var node: Node3D = app.stage.nodes[id]
        if not node.is_inside_tree(): continue
        var offset := node.global_position - point
        var distance := offset.length()
        var level := 1. - smoothstep(hearing.x,hearing.y,distance)
        var weight := level * level
        gain.x = maxf(gain.x,level)
        gain.y += weight
        gain.z += .63 * offset.dot(right) / maxf(1.25,distance) * weight
    return gain

func _user_refresh():
    if app.mode!="devices":return
    poll.query(selected)
    directory.provider_updated(selected)
    if is_instance_valid(update_button):
        update_button.disabled=poll.jobs.has(selected)
        if update_button.disabled:
            update_button.text="Checking…"
            refresh_note.text="Requesting a new reading"

func _render_live():
    if not is_instance_valid(live) or not is_instance_valid(update_button):return
    var scroll := live.get_parent() as ScrollContainer
    var offset := scroll.scroll_vertical
    var s:=_reading(selected)
    # Each reading rebuilds the card. Start at the displayed value only when
    # the previous card belongs to this view and this print job.
    var start := s.progress * 100.
    if is_instance_valid(_live_progress) and live.is_ancestor_of(_live_progress):
        if _live_progress.get_meta(&"print_file") == s.filename: start = _live_progress.value
    U.clear(live)
    var busy:bool=poll.jobs.has(selected)
    update_button.disabled=busy
    update_button.text="Checking…" if busy else "Refresh"
    var hero:=U.sheet(live,Colors.DEEP,U.R_GROUP,U.LG,U.LG)
    var row:=U.row(hero,U.LG)
    if not s.has_job() or (not s.tools and not s.bed):U.stretch(hero,true)
    var icon:=U.button(row,"",app.open.bind("device_preview",{"device":selected,"image":s.image_path}),&"plugins.puffin.snapmaker.render_live_button",Colors.INK,"",U.TILE_XL,0,U.R_CARD)
    U.min_width(icon, U.WIDE)
    var art:=U.texture(icon,s.preview if s.preview else U.Art.icon("printer"),0)
    U.fill(art,U.GAP)
    if s.preview:
        icon.tooltip_text="Enlarge slicer preview"
        var expand:=U.panel(icon,Colors.DEEP,U.R_SMALL)
        U.anchor(expand,Control.PRESET_BOTTOM_RIGHT,Vector2(29,29),Vector2(-6,-6))
        var symbol:=U.glyph(expand,"full",U.ICON_SM,Colors.PAPER)
        U.anchor(symbol,Control.PRESET_CENTER,Vector2(16,16))
    else:
        icon.disabled=true
        icon.mouse_default_cursor_shape=Control.CURSOR_ARROW
        icon.add_theme_stylebox_override("disabled",U.plate(&"plugins.puffin.snapmaker.render_live_disabled",U.R_CONTROL))
    var info:=U.col(row,U.SNUG,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(info)
    var head:=U.row(info,U.SM)
    var trouble:bool=s.state in ["offline","not ready","error","cancelled"]
    U.badge(head,s.status(busy),Colors.PINK if trouble else (Colors.SUN if s.state=="paused" else Colors.MINT),Colors.RUST if trouble else Colors.DARK)
    U.gap(head)
    if s.has_job():
        U.txt(head,s.percent(),U.TITLE,Colors.PAPER,U.HEAVY)
        var file:=U.trim(U.txt(info,s.filename if s.filename else "Print job",U.LEAD,Colors.WHITE,U.HEAVY))
        file.mouse_filter=Control.MOUSE_FILTER_PASS
        file.tooltip_text=s.filename
        var bar:=U.progress_bar(info,U.MD,100.,.01,&"plugins.puffin.snapmaker.render_live_background",Colors.SUN)
        bar.value=start
        bar.set_meta(&"print_file",s.filename)
        _live_progress=bar
        U.progress_to(bar,s.progress*100.)
        var timing:=[]
        if s.elapsed:timing.append(s.elapsed+" elapsed")
        if s.estimate>s.seconds and s.seconds>=0 and s.working():timing.append("~"+Reading.duration(s.estimate-s.seconds)+" left")
        if timing:U.trim(U.txt(info,"   ·   ".join(timing),U.SMALL,Colors.PAPER))
        var summary:=[]
        if s.layer_caption():summary.append(s.layer_caption())
        if s.height>0:summary.append("%.1f mm tall"%s.height)
        if s.layer_height>0:summary.append("%.2f mm layers"%s.layer_height)
        if summary:U.trim(U.txt(info,"  ·  ".join(summary),U.CAPTION,Colors.MINT,U.REGULAR))
    else:
        var headline:="No active print"
        var detail:="New prints will appear here, including a preview when your slicer supplies one."
        match s.state:
            "unknown":
                headline="Checking the printer" if busy else "Waiting for a reading"
                detail="Asking Moonraker for the latest status." if busy else "Use Refresh to request printer status."
            "offline":
                headline="Can’t reach this printer"
                detail=s.error
            "not ready","error":
                headline="Printer needs attention"
                detail="Check the printer’s own display and refresh when it’s ready."
        U.trim(U.txt(info,headline,U.HEADING,Colors.PAPER,U.HEAVY))
        U.wrap(U.txt(info,detail,U.SMALL,Colors.MINT,U.REGULAR))
    if s.tools or s.bed:_temperatures(s)
    var note:=U.row(live,U.SM)
    U.glyph(note,"history",U.ICON_SM,Colors.SOFT)
    var update:="Checked "+s.received if s.received else "No reading yet"
    if busy:update="Requesting a new reading"
    elif not service.auto_query:update+="  ·  Manual refresh"
    refresh_note=U.trim(U.txt(note,update,U.CAPTION,Colors.SOFT,U.REGULAR))
    if s.speed>0.:U.txt(note,"%d%% speed"%roundi(s.speed*100.),U.CAPTION,Colors.SOFT,U.REGULAR)
    scroll.set_deferred("scroll_vertical",offset)

func _temperatures(s:Reading):
    var header:=U.row(live,U.SNUG)
    U.txt(header,"Temperatures",U.BODY,Colors.INK,U.HEAVY)
    U.gap(header)
    var position:=s.position_caption()
    if position:U.txt(header,position,U.SMALL,Colors.SOFT)
    var slots:=U.row(live,U.SM)
    if s.bed:_temperature(slots,"Bed",s.bed,false)
    for i in s.tools.size():
        if s.tools[i] is Dictionary:_temperature(slots,"Tool "+str(i+1),s.tools[i],s.active_tool==i,s.reel_paint(i),s.material(i))

func _temperature(parent:Control,label:String,reading:Dictionary,active:bool,reel: Variant = Colors.CLEAR,material:=""):
    var tile:=U.sheet(parent,Colors.MINT if active else Colors.CREAM,U.R_CONTROL,U.GAP,U.GAP)
    U.stretch(tile)
    if active:tile.add_theme_stylebox_override("panel",U.plate(Colors.MINT,U.R_CONTROL,U.GAP,U.GAP,0,Colors.TEAL,U.FOCUS))
    var column:=U.col(tile,U.TIGHT)
    var top:=U.row(column,U.XS,BoxContainer.ALIGNMENT_CENTER)
    if U.color(reel).a>0:
        var swatch:=U.panel(top,reel,U.R_CHIP)
        U.min_width(swatch, U.ICON_XS)
        U.min_height(swatch, U.ICON_XS)
        swatch.size_flags_vertical=U.MID
        swatch.add_theme_stylebox_override("panel",U.plate(reel,U.R_CHIP,0,0,0,&"plugins.puffin.snapmaker.temperature_panel",U.RULE,false))
    U.txt(top,label,U.SMALL,Colors.PINE if active else Colors.SOFT,U.HEAVY)
    var now:=Reading.number(reading.get("temperature"),INF)
    var target:=Reading.number(reading.get("target"),INF)
    U.txt(column,"%d°"%roundi(now) if is_finite(now) else "—",U.HEADING,Colors.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
    var goal:="Target %d°"%roundi(target) if target>0. and is_finite(target) else ("Off" if target==0. else "—")
    U.trim(U.txt(column,goal,U.CAPTION,Colors.PINE if active else Colors.SOFT,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER))
    if material:U.trim(U.txt(column,material,U.CAPTION,Colors.SOFT,U.REGULAR,HORIZONTAL_ALIGNMENT_CENTER))
    tile.tooltip_text=("Active tool   ·   " if active else "")+("Temperature %.1f °C"%now if is_finite(now) else "No reading")
    if material:tile.tooltip_text+="   ·   "+material

func camera(params: Dictionary) -> void:
    var uid: String = params.get("device", "")
    var record: Dictionary = links.entry(uid)
    var host := Poll.printer_host(record.get("host", ""))
    if links.kind_for(uid) != "printer" or not host:
        app.back.call_deferred()
        return
    var bounds := get_viewport().get_visible_rect().size - Vector2.ONE * U.px(U.XXL) * 2.
    var frame: VBoxContainer = ui.window("Printer camera", mini(1024, int(bounds.x)), mini(720, int(bounds.y)),
        record.name, false, Colors.GROUP)
    var viewer := Camera.new()
    frame.add_child(viewer)
    viewer.start(host)
    links.changed.connect(viewer.check_pairing.bind(links, uid, record.host, app.back))

func preview(params:Dictionary):
    var current:=_reading(params.get("device",""))
    if not current.preview:
        app.back.call_deferred()
        return
    var bounds:=get_viewport().get_visible_rect().size
    var frame:VBoxContainer=ui.window("Slicer preview",mini(772,int(bounds.x)-48),mini(800,int(bounds.y)-48),"",false,Colors.GROUP)
    var backing:=U.sheet(frame,Colors.PALE,U.R_DIALOG,U.XL,U.XL)
    U.stretch(backing,true)
    var photo:=U.texture(backing,current.preview,0)
    U.stretch(photo,true)
    U.trim(U.txt(frame,current.filename,U.BODY,Colors.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER))

func _available_printers(candidates: Array)->Array:
    var available:=[]
    var seen:={}
    for stored in db.devices.printers:seen[Poll.printer_host(stored.host)]=true
    for known: Dictionary in candidates:
        var host:=Poll.printer_host(known.host)
        if not host or seen.has(host):continue
        seen[host]=true
        available.append({"name":known.name,"host":host})
    return available

func _fill_printer(records:Array,label:LineEdit,address:LineEdit,saved:Button,count:Label):
    var index:int=saved.get_meta("next",0)
    label.text=records[index].name.left(48)
    address.text=records[index].host
    if records.size()>1:
        saved.text="Next saved printer"
        count.text="%d of %d from slicer"%[index+1,records.size()]
        saved.set_meta("next",(index+1)%records.size())
    address.grab_focus()

func suggest(fields: Control, label: LineEdit, address: LineEdit) -> void:
    service.request("printer_suggestions",{},_suggestions.bind(weakref(fields),label,address))

func _suggestions(result: Dictionary, container: WeakRef, label: LineEdit, address: LineEdit) -> void:
    var fields: Control = container.get_ref()
    if not is_instance_valid(fields) or fields.is_queued_for_deletion(): return
    var available := _available_printers(result.get("printers",[]))
    if available.is_empty(): return
    var suggestions := U.row(fields)
    var saved := U.button(suggestions,"Use saved printer from slicer",Callable(),Colors.MINT,Colors.PINE,"download", U.COMPACT)
    var count := U.txt(suggestions,"%d available"%available.size() if available.size()>1 else "",U.SMALL,Colors.SOFT,U.REGULAR)
    saved.pressed.connect(_fill_printer.bind(available,label,address,saved,count))
