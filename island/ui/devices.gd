extends Node
## A phone view and the physical machines share the same printer snapshots.
## Dashboards are user-launched bookmarks. The only background network traffic
## comes from the read-only Moonraker adapter in the application service.
const U=preload("res://ui/paint.gd")
const Reading=preload("res://devices/reading.gd")
const Instrument=preload("res://devices/instrument.gd")
const Links=preload("res://devices/links.gd")
const CREAM=Color("f6f3e6")
const PALE=Color("eaf5ef")
const PINK=Color("ffe0d4")
const RUST=Color("963c2e")
const DEEP=Color("134f50")

var app
var ui
var db
var service
var links:=Links.new()
var readings:Dictionary={}
var empty:=Reading.new()
var selected:=""
var context:=""
var cards:Dictionary={}
var details:VBoxContainer
var live:VBoxContainer
var update_button:Button
var scroll:ScrollContainer
var refresh_note:Label

func setup(controller):
    app=controller
    ui=app.ui
    db=app.db
    service=app.service
    app.pages.merge({"devices":devices,"device_edit":edit,"device_link":choose_prop,"device_preview":preview})
    links.setup(db,service)
    app.stage.regenerated.connect(_world)
    service.printer_changed.connect(_received)
    for i in service.printer_data:_received(i,service.printer_data[i])
    _world()

func _reading(uid:String)->Reading:
    return readings.get(uid,empty)

func _received(index:int,data:Dictionary):
    if index<0 or index>=db.devices.printers.size():return
    var uid:String=db.devices.printers[index].id
    readings[uid]=Reading.new(data,Time.get_time_string_from_system())
    _world(uid)
    if app.mode=="devices":
        _update_rows()
        if selected==uid:_render_live()
    elif app.mode=="device_preview" and app.args.get("device")==uid:
        var current:=_reading(uid)
        if not current.preview or current.image_path!=app.args.get("image"):app.back()

func _world(only:=""):
    for id in app.stage.nodes:
        var kind:=links.prop_kind(id)
        if not kind:continue
        var node:Node3D=app.stage.nodes[id]
        var uid:=links.linked(id)
        if only and only!=uid:continue
        if kind=="hub":
            Instrument.hub(node,not links.entry(uid).is_empty())
        else:
            var snapshot:=_reading(uid)
            if node.has_meta("snapshot") and node.get_meta("snapshot")==snapshot:continue
            if snapshot!=empty or node.has_meta("snapshot"):Instrument.printer(node,snapshot,not only.is_empty())
            node.set_meta("snapshot",snapshot)

func _user_refresh():
    if app.mode!="devices":return
    service.query_printer(selected)
    _update_rows()
    if is_instance_valid(update_button):
        update_button.disabled=service.printer_busy.has(links.index(selected))
        if update_button.disabled:
            update_button.text="Checking…"
            refresh_note.text="Requesting a new reading"

func _pair(kind:String):
    var here:=context if links.prop_kind(context)==kind else ""
    app.open("device_edit",{"kind":kind,"prop":here})

func devices(params:Dictionary):
    context=params.get("id","")
    var wanted:=links.prop_kind(context)
    selected=params.get("device",links.linked(context))
    if not links.entry(selected):
        selected=""
        for kind in Links.KINDS:
            if wanted and kind!=wanted:continue
            if links.items(kind):
                selected=links.items(kind)[0].id
                break
    app.args.device=selected
    var viewport:=get_viewport().get_visible_rect().size
    var frame:VBoxContainer=ui.window("Devices",mini(1080,int(viewport.x)-50),mini(720,int(viewport.y)-50))
    var header:=frame.get_child(0)
    var emblem:=U.texture(header,ui.badge("devices"),51.)
    header.move_child(emblem,1 if app.trail else 0)
    var watch := U.button(header,"Puffin Watch",app.open.bind("watch"),U.FOG,U.INK,ui.badge("watch"),43)
    watch.name = "DeviceWatch"
    watch.tooltip_text = "CPU, memory and disk space    H"
    header.move_child(watch,header.get_child_count()-2)
    if app.pages.has("home_assistant"):
        var home:=U.button(header,"Home Assistant",app.open.bind("home_assistant"),U.MINT,U.PINE,"home",43)
        header.move_child(home,header.get_child_count()-2)
    var body:=U.row(frame,19)
    U.stretch(body,true)
    var side:=U.col(body,10)
    side.custom_minimum_size.x=278 if viewport.x>=1120 else 244
    var menu:=U.scroll(side,110)
    var rows:=U.col(menu,9)
    U.stretch(rows)
    cards.clear()
    for kind in Links.KINDS:
        if links.items(kind).is_empty():continue
        if cards:U.gap(rows,2,5)
        var heading:=U.row(rows,7)
        U.txt(heading,"3D printers" if kind=="printer" else "Web dashboards",18,U.SOFT,900)
        U.gap(heading)
        U.txt(heading,str(links.items(kind).size()),16,U.SOFT,860)
        for record in links.items(kind):_row(rows,record,kind)
    if cards.is_empty():
        var note:=U.col(rows,7)
        U.txt(note,"Pair your first device",21,U.INK,930)
        U.wrap(U.txt(note,"You can check your 3D printer or save a dashboard from your network.",17,U.SOFT,730))
    U.button(side,"Pair printer",_pair.bind("printer"),U.PINE,U.WHITE,"plus",49)
    U.button(side,"Add dashboard",_pair.bind("hub"),U.SEA,U.DARK,"link",49)
    var panel:=U.sheet(body,U.WHITE,26,20,18,0)
    U.stretch(panel,true)
    details=U.col(panel,12)
    _show()

func _row(parent:Control,record:Dictionary,kind:String):
    var tile:=U.button(parent,"",_select.bind(record.id),U.WHITE,U.INK,"",83,0,21)
    tile.tooltip_text=record.name
    var line:=U.row(tile,8)
    U.fill(line,10)
    U.texture(line,U.Art.icon(kind),57.)
    var text:=U.col(line,-1,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(text)
    U.trim(U.txt(text,record.name,18,U.DARK,920))
    var caption:=U.trim(U.txt(text,"",15,U.SOFT,795))
    U.glyph(line,"right",16,U.PINE)
    cards[record.id]={"tile":tile,"caption":caption,"kind":kind}

func _select(uid:String):
    if selected==uid:return
    selected=uid
    app.args.device=uid
    _show()

func _update_rows():
    for uid in cards:
        var card:Dictionary=cards[uid]
        var on:bool=uid==selected
        var plate:=U.plate(U.MINT if on else U.WHITE,21,0,0,0,U.TEAL,2 if on else 0)
        card.tile.add_theme_stylebox_override("normal",plate)
        card.tile.add_theme_stylebox_override("hover",U.plate(U.MINT if on else PALE,21,0,0,0,U.TEAL,2))
        if card.kind=="hub":
            card.caption.text="Linked" if links.attached(uid) else "Dashboard"
        else:
            var snap:=_reading(uid)
            var busy:bool=service.printer_busy.has(links.index(uid))
            card.caption.text=snap.status(busy)+("  ·  "+snap.percent() if snap.working() else "")
            card.caption.add_theme_color_override("font_color",RUST if snap.error else U.PINE)

func _show():
    _update_rows()
    U.clear(details)
    live=null
    update_button=null
    var record:=links.entry(selected)
    if record.is_empty():
        _welcome()
        return
    var printer:=links.index(selected)>=0
    var header:=U.row(details,10)
    var title:=U.col(header,0)
    U.stretch(title)
    U.trim(U.txt(title,record.name,27,U.INK,960))
    var subtitle:="Moonraker  ·  Read only" if printer else "Web dashboard"
    U.trim(U.txt(title,subtitle,16,U.SOFT,740))
    if printer:
        update_button=U.button(header,"Refresh",_user_refresh,PALE,U.PINE,"reload",43,15,16,17)
    U.round_btn(header,"edit","Edit or remove",app.open.bind("device_edit",{"device":selected}),43,U.FOG)
    scroll=U.scroll(details,120)
    live=U.col(scroll,13)
    U.stretch(live,true)
    if printer:_render_live()
    else:_dashboard(record)
    _location("printer" if printer else "hub")

func _welcome():
    var kind:=links.prop_kind(context)
    var middle:=U.col(details,12,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(middle,true)
    var art:=U.row(middle,15,BoxContainer.ALIGNMENT_CENTER)
    for k in Links.KINDS:
        if not kind or k==kind:U.texture(art,U.Art.icon(k),168)
    var heading:="Bring your workshop to the island"
    var note:="Use your phone to check on a print or visit a saved device. Link a machine in your room to open it from there too."
    if kind=="printer":
        heading="Pair this 3D printer"
        note="Connect to Moonraker over your local network. Printing progress and the current model will appear here."
    if kind=="hub":
        heading="Give this console a dashboard"
        note="Save a web address to open your device in the island browser whenever you visit this console."
    U.txt(middle,heading,26,U.INK,940,HORIZONTAL_ALIGNMENT_CENTER)
    var inset:=U.pad(middle,45,1)
    U.wrap(U.txt(inset,note,19,U.SOFT,750,HORIZONTAL_ALIGNMENT_CENTER))
    if kind:
        var action:=U.button(middle,"Pair printer" if kind=="printer" else "Add dashboard",_pair.bind(kind),U.PINE,U.WHITE,"plus",50)
        action.size_flags_horizontal=U.MID

func _dashboard(record:Dictionary):
    var panel:=U.sheet(live,PALE,24,24,19,0)
    U.stretch(panel,true)
    var box:=U.col(panel,10,BoxContainer.ALIGNMENT_CENTER)
    var icon:=U.texture(box,U.Art.icon("hub"),177)
    icon.size_flags_horizontal=U.MID
    var address:=Links.dashboard(record.url)
    var label:=U.trim(U.txt(box,address if address else "Edit this address before opening it.",19,U.DARK,850,HORIZONTAL_ALIGNMENT_CENTER))
    label.mouse_filter=Control.MOUSE_FILTER_PASS
    label.tooltip_text=address
    var button:=U.button(box,"Open dashboard",app.open.bind("browser",{"url":address}),U.PINE,U.WHITE,"browser",51)
    button.disabled=address.is_empty()
    button.size_flags_horizontal=U.MID
    U.txt(live,"Opens in your current work corner’s browser.",16,U.SOFT,750,HORIZONTAL_ALIGNMENT_CENTER)

func _location(kind:String):
    var props:=links.attached(selected)
    var here:bool=links.prop_kind(context)==kind
    var prop:String=context if here else (props.front() if props else "")
    var linked:bool=prop and prop in props
    var base:=U.row(details,9)
    U.glyph(base,"home",24,U.PINE)
    var where:=U.col(base,-2)
    U.stretch(where)
    var type_name:="printer" if kind=="printer" else "console"
    U.trim(U.txt(where,db.title(prop) if prop else "Phone only",18,U.INK,890))
    var subtitle:String=db.location(prop) if prop else "Link a "+type_name+" on the island"
    if props.size()>1 and not here:subtitle+="   +%d more"%(props.size()-1)
    U.trim(U.txt(where,subtitle,15,U.SOFT,745))
    if linked and app.modules.has("travel"):
        var travel_label:String=app.modules.travel.label(prop)
        if travel_label:U.round_btn(base,"location",travel_label,app.modules.travel.visit.bind(prop),43,PALE,U.PINE)
    if here and not linked:
        U.button(base,"Link here",_attach.bind(prop,selected),U.PINE,U.WHITE,"link",43,14,16,17)
    else:
        U.button(base,"Links" if props else "Link object",app.open.bind("device_link",{"device":selected,"kind":kind}),U.FOG,U.INK,"link",43,14,16,17)

func _render_live():
    if not is_instance_valid(live) or not is_instance_valid(update_button):return
    var offset:=scroll.scroll_vertical
    U.clear(live)
    var s:=_reading(selected)
    var busy:bool=service.printer_busy.has(links.index(selected))
    update_button.disabled=busy
    update_button.text="Checking…" if busy else "Refresh"
    var hero:=U.sheet(live,DEEP,24,16,16,0)
    var row:=U.row(hero,18)
    if not s.has_job() or (not s.tools and not s.bed):U.stretch(hero,true)
    var icon:=U.button(row,"",app.open.bind("device_preview",{"device":selected,"image":s.image_path}),Color("e5f4e7"),U.INK,"",185,0,18)
    icon.custom_minimum_size.x=185
    var art:=U.texture(icon,s.preview if s.preview else U.Art.icon("printer"),0.)
    U.fill(art,10)
    if s.preview:
        icon.tooltip_text="Enlarge slicer preview"
        var expand:=U.panel(icon,DEEP,14)
        U.anchor(expand,Control.PRESET_BOTTOM_RIGHT,Vector2(29,29),Vector2(-6,-6))
        var symbol:=U.glyph(expand,"full",16,U.PAPER)
        U.anchor(symbol,Control.PRESET_CENTER,Vector2(16,16))
    else:
        icon.disabled=true
        icon.mouse_default_cursor_shape=Control.CURSOR_ARROW
        icon.add_theme_stylebox_override("disabled",U.plate(Color("dcf0e2"),18))
    var info:=U.col(row,7,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(info)
    var head:=U.row(info,8)
    var trouble:bool=s.state in ["offline","not ready","error","cancelled"]
    U.badge(head,s.status(busy),PINK if trouble else (U.SUN if s.state=="paused" else U.MINT),RUST if trouble else U.DARK)
    U.gap(head)
    if s.has_job():
        U.txt(head,s.percent(),27,U.PAPER,960)
        var file:=U.trim(U.txt(info,s.filename if s.filename else "Print job",21,U.WHITE,880))
        file.mouse_filter=Control.MOUSE_FILTER_PASS
        file.tooltip_text=s.filename
        var bar:=ProgressBar.new()
        bar.show_percentage=false
        bar.custom_minimum_size.y=13
        bar.step=.01
        bar.value=s.progress*100.
        bar.add_theme_stylebox_override("background",U.plate(Color("347072"),8))
        bar.add_theme_stylebox_override("fill",U.plate(U.SUN,8))
        info.add_child(bar)
        var timing:=[]
        if s.elapsed:timing.append(s.elapsed+" elapsed")
        if s.estimate>s.seconds and s.seconds>=0 and s.working():timing.append("~"+Reading.duration(s.estimate-s.seconds)+" left")
        if timing:U.trim(U.txt(info,"   ·   ".join(timing),16,U.PAPER,810))
        var summary:=[]
        if s.layer_caption():summary.append(s.layer_caption())
        if s.height>0:summary.append("%.1f mm tall"%s.height)
        if s.layer_height>0:summary.append("%.2f mm layers"%s.layer_height)
        if summary:U.trim(U.txt(info,"  ·  ".join(summary),15,U.MINT,765))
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
        U.trim(U.txt(info,headline,23,U.PAPER,925))
        U.wrap(U.txt(info,detail,17,U.MINT,755))
    if s.tools or s.bed:_temperatures(s)
    var note:=U.row(live,8)
    U.glyph(note,"history",18,U.SOFT)
    var update:="Checked "+s.received if s.received else "No reading yet"
    if busy:update="Requesting a new reading"
    elif not service.auto_query:update+="  ·  Manual refresh"
    refresh_note=U.trim(U.txt(note,update,15,U.SOFT,730))
    if s.speed>0.:U.txt(note,"%d%% speed"%roundi(s.speed*100.),15,U.SOFT,760)
    scroll.set_deferred("scroll_vertical",offset)

func _temperatures(s:Reading):
    var header:=U.row(live,7)
    U.txt(header,"Temperatures",19,U.INK,925)
    U.gap(header)
    var position:=s.position_caption()
    if position:U.txt(header,position,16,U.SOFT,780)
    var slots:=U.row(live,8)
    if s.bed:_temperature(slots,"Bed",s.bed,false)
    for i in s.tools.size():
        if s.tools[i] is Dictionary:_temperature(slots,"Tool "+str(i+1),s.tools[i],s.active_tool==i,s.reel(i),s.material(i))

func _temperature(parent:Control,label:String,reading:Dictionary,active:bool,reel:=Color.TRANSPARENT,material:=""):
    var tile:=U.sheet(parent,U.MINT if active else CREAM,17,10,10,0)
    U.stretch(tile)
    if active:tile.add_theme_stylebox_override("panel",U.plate(U.MINT,17,10,10,0,U.TEAL,2))
    var column:=U.col(tile,-1)
    var top:=U.row(column,5,BoxContainer.ALIGNMENT_CENTER)
    if reel.a>0:
        var swatch:=U.panel(top,reel,7)
        swatch.custom_minimum_size=Vector2(13,13)
        swatch.size_flags_vertical=U.MID
        swatch.add_theme_stylebox_override("panel",U.plate(reel,7,0,0,0,Color("48231420"),1))
    U.txt(top,label,16,U.PINE if active else U.SOFT,880)
    var now:=Reading.number(reading.get("temperature"),INF)
    var target:=Reading.number(reading.get("target"),INF)
    U.txt(column,"%d°"%roundi(now) if is_finite(now) else "—",25,U.INK,955,HORIZONTAL_ALIGNMENT_CENTER)
    var goal:="Target %d°"%roundi(target) if target>0. and is_finite(target) else ("Off" if target==0. else "—")
    U.trim(U.txt(column,goal,15,U.PINE if active else U.SOFT,780,HORIZONTAL_ALIGNMENT_CENTER))
    if material:U.trim(U.txt(column,material,14,U.SOFT,720,HORIZONTAL_ALIGNMENT_CENTER))
    tile.tooltip_text=("Active tool   ·   " if active else "")+("Temperature %.1f °C"%now if is_finite(now) else "No reading")
    if material:tile.tooltip_text+="   ·   "+material

func preview(params:Dictionary):
    var current:=_reading(params.get("device",""))
    if not current.preview:
        app.back.call_deferred()
        return
    var bounds:=get_viewport().get_visible_rect().size
    var frame:VBoxContainer=ui.window("Slicer preview",mini(772,int(bounds.x)-48),mini(800,int(bounds.y)-48))
    var backing:=U.sheet(frame,PALE,27,22,19,0)
    U.stretch(backing,true)
    var photo:=U.texture(backing,current.preview,0.)
    U.stretch(photo,true)
    U.trim(U.txt(frame,current.filename,19,U.INK,880,HORIZONTAL_ALIGNMENT_CENTER))

func edit(params:Dictionary):
    var uid:String=params.get("device","")
    var previous:=links.entry(uid)
    var kind:String=params.get("kind","printer" if links.index(uid)>=0 else "hub")
    var prop:String=params.get("prop","")
    var printer:=kind=="printer"
    var title:="Edit device" if previous else ("Pair printer" if printer else "Add dashboard")
    var frame:VBoxContainer=ui.window(title,641,572)
    var body:=U.sheet(frame,PALE,21,14,9,0)
    var row:=U.row(body,11)
    U.texture(row,U.Art.icon(kind),88)
    var copy:=U.col(row,1,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(copy)
    U.txt(copy,"Moonraker  ·  Read only" if printer else "Web dashboard",19,U.DARK,920)
    var note:="Use a dashboard link without login details or tokens. Sign in through the island browser."
    if printer:
        note="Use a local IPv4 address. The default port is 7125. "
        note+="Save to check a new address." if previous else "Choose Pair to check this printer."
    U.wrap(U.txt(copy,note,16,U.INK,720))
    var fields:=U.col(frame,8)
    U.txt(fields,"Device name",17,U.INK,860)
    var label:=U.input(fields,"Workshop printer" if printer else "Home server",previous.get("name",""))
    label.max_length=48
    U.gap(fields,0,2)
    U.txt(fields,"Printer address" if printer else "Dashboard URL",17,U.INK,860)
    var address:=U.input(fields,"Local IPv4 or IPv4:port" if printer else "https://device.local/dashboard",previous.get("host" if printer else "url",""))
    address.max_length=32 if printer else 1024
    label.text_submitted.connect(func(_value):address.grab_focus())
    if printer and not previous:
        var available:=_available_printers()
        if available:
            var suggestions:=U.row(fields,12)
            var saved:=U.button(suggestions,"Use saved printer from slicer",Callable(),U.MINT,U.PINE,"download",38,11,15,16)
            var count:=U.txt(suggestions,"%d available"%available.size() if available.size()>1 else "",16,U.SOFT,750)
            saved.pressed.connect(_fill_printer.bind(available,label,address,saved,count))
    var issue:=U.wrap(U.txt(frame,"",16,RUST,830))
    if prop:
        issue.text="This will link to "+db.title(prop).left(36)+" on the island."
        issue.add_theme_color_override("font_color",U.PINE)
    U.gap(frame)
    var foot:=U.row(frame,9)
    var submit:=_save.bind(kind,uid,label,address,prop,issue)
    if previous:
        U.button(foot,"Remove",_confirm_remove.bind(uid,foot,issue),PINK,RUST,"trash",47,14)
    U.gap(foot)
    U.button(foot,"Cancel",app.back,U.FOG,U.INK)
    U.button(foot,"Save" if previous else ("Pair" if printer else "Add"),submit,U.PINE,U.WHITE,"check")
    address.text_submitted.connect(func(_value):submit.call())
    label.grab_focus.call_deferred()
    if previous:label.select_all()

func _available_printers()->Array:
    var available:=[]
    var seen:={}
    for stored in db.devices.printers:seen[Links.printer_host(stored.host)]=true
    for known in db.info.get("printers",[]):
        var host:=Links.printer_host(known.host)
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

func _save(kind:String,uid:String,label:LineEdit,address:LineEdit,prop:String,issue:Label):
    var response:=links.save(kind,uid,label.text,address.text,prop)
    if response.has("error"):
        issue.text=response.error
        issue.add_theme_color_override("font_color",RUST)
        return
    if response.changed:
        readings.erase(response.id)
        service.query_printer(response.id)
    _world()
    _return_to(response.id)

func _return_to(uid:String):
    if app.trail and app.trail[-1][0]=="devices":
        app.trail[-1][1]["device"]=uid
        app.back()
    else:app.open("devices",{"device":uid},false)

func _confirm_remove(uid:String,row:Control,issue:Label):
    U.clear(row)
    issue.text="Remove this saved device and its island links? Your real device won’t change."
    issue.add_theme_color_override("font_color",RUST)
    U.gap(row)
    U.button(row,"Keep device",app.back,U.FOG,U.INK)
    U.button(row,"Remove device",_remove.bind(uid),RUST,U.WHITE,"trash")

func _remove(uid:String):
    if not links.remove(uid):
        app.toast("Couldn’t remove this device.","help")
        return
    readings.erase(uid)
    _world()
    _return_to("")

func choose_prop(params:Dictionary):
    var uid:String=params.device
    var kind:String=params.kind
    var title:="Link a printer" if kind=="printer" else "Link a network console"
    var frame:VBoxContainer=ui.window(title,678,558,links.entry(uid).get("name",""))
    var menu:=U.scroll(frame,190)
    var list:=U.col(menu,10)
    U.stretch(list)
    for item:Dictionary in db.objects.values():
        if item.kind!=kind:continue
        var linked:=links.linked(item.id)
        var row:=U.row(U.sheet(list,U.WHITE,19,12,8,0),10)
        U.texture(row,U.Art.item(db,item),68)
        var title_col:=U.col(row,0,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(title_col)
        U.trim(U.txt(title_col,db.title(item.id),20,U.INK,890))
        U.trim(U.txt(title_col,db.location(item.id),15,U.SOFT,740))
        if linked:
            var device:=links.entry(linked)
            U.trim(U.txt(title_col,"Linked to "+device.get("name","another device"),15,U.PINE,795))
        if linked==uid:
            U.button(row,"Unlink",_attach.bind(item.id,""),U.FOG,U.INK,"minus",43)
        else:
            U.button(row,"Replace link" if linked else "Link",_attach.bind(item.id,uid),U.PINE,U.WHITE,"link",43)
    var has_props:=list.get_child_count()>0
    if not has_props:
        U.texture(list,U.Art.icon(kind),124)
        U.txt(list,"No matching object yet.",20,U.SOFT,810,HORIZONTAL_ALIGNMENT_CENTER)
    var footer:=U.row(frame,10)
    U.button(footer,"Build another" if has_props else "Build one",app.open.bind("build",{"kind":kind}),U.MINT,U.PINE,"build")
    U.gap(footer)
    U.button(footer,"Done",app.back,U.FOG,U.INK,"check")

func _attach(prop:String,uid:String):
    if not links.attach(prop,uid):
        app.toast("Couldn’t update the link.","help")
        return
    _world()
    if app.mode=="device_link":app.back()
    else:_show()
