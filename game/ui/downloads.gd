extends RefCounted
## The transfer belongs to its originating project. Its delivery remembers an
## object ID, so a later move to a shelf, frame or USB changes the shortcut too.
const U=preload("res://ui/paint.gd")
var browser
var db
var app
var jobs:Dictionary={}
var results:Dictionary={}
var transfers:VBoxContainer
var records:VBoxContainer
var search:LineEdit
var update_due:=false
var indicator:Panel
var slow_id:=""
var note:Label

func setup(controller):
    browser=controller
    db=browser.db
    app=browser.app
    app.service.inventory_changed.connect(_on_inventory)
    app.service.notice.connect(_on_notice)

func attach(button:Button):
    indicator=U.panel(button,U.TEAL,U.R_TRACK)
    U.anchor(indicator,Control.PRESET_TOP_RIGHT,Vector2(10.,10.),Vector2(-3.,4.))
    indicator.mouse_filter=Control.MOUSE_FILTER_IGNORE
    indicator.visible=not browser.state.get("downloads",[]).is_empty()
    slow_id=""

func panel(parent:Control,col:Control):
    transfers=U.col(parent,U.SNUG)
    var hint=L10n.text("New files go to ")+db.title(app.service.inbox())+"."
    note=U.wrap(U.txt(parent,hint,U.SMALL,U.SOFT,U.REGULAR))
    search=U.input(parent,L10n.text("Find a download"),"",U.TOOL)
    search.text_changed.connect(_filter)
    records=U.col(parent,U.SNUG)
    U.stretch(records)
    U.button(col,L10n.text("Open pockets"),app.open.bind("bag"),U.PINE,U.WHITE,"bag")
    jobs.clear()
    _filter("")
    sync()

func _visible()->bool:
    return browser.focused and browser.side=="downloads" and is_instance_valid(records) and records.is_inside_tree()

func receive(event:Dictionary):
    if event.get("ok",false) and event.get("path",""):
        var corner:String=event.get("workspace","")
        var destination:String=app.service.inbox(corner)
        var row:Dictionary={"id":db.native.uid(),"path":event.path,"title":event.path.get_file(),"time":Time.get_unix_time_from_system(),"workspace":corner,"bytes":event.get("bytes",0),"host":event.get("host","")}
        var activity:Dictionary=browser.profile_activity(browser.profile_for(corner))
        activity.deliveries.push_front(row)
        if activity.deliveries.size()>120:activity.deliveries.pop_back()
        browser._needs_save=true
        browser._save()
        app.service.deliveries.append({"op":"import","params":{"path":event.path},"holder":destination,"id":row.id})
        app.toast((L10n.text("Saved ") if event.get("print",false) else L10n.text("Downloaded "))+row.title+" · "+db.title(destination),"download")
        if _visible():_filter(search.text)
    else:
        var error:String=event.get("error",L10n.text("Could not save this PDF.") if event.get("print",false) else L10n.text("Download didn’t finish."))
        if _visible():note.text=error
        app.toast(error,"download" if event.get("cancelled",false) else "help")
    if is_instance_valid(indicator) and not _visible():
        indicator.visible=true
        indicator.add_theme_stylebox_override("panel",U.plate(U.TEAL if event.get("ok",false) else U.CORAL,U.R_TRACK))

func _on_notice(_message:String,_kind:String):
    if _visible():update_due=true

func _on_inventory():
    if _visible():update_due=true

func sync():
    var active:Array=browser.state.get("downloads",[])
    if is_instance_valid(indicator):
        if active:
            indicator.visible=true
            var paused=active.all(func(d):return d.paused)
            var current=active[0]
            var percent=roundi(current.bytes*100./maxf(1.,current.total)) if current.total>0 else -1
            var identity:String=current.id+str(paused)+str(active.size())+str(percent)
            if identity!=slow_id:
                slow_id=identity
                indicator.add_theme_stylebox_override("panel",U.plate(U.TANGERINE if paused else U.TEAL,U.R_TRACK))
                browser.downloads_button.tooltip_text=(L10n.text("Paused") if paused else L10n.text("Downloading"))+" · "+current.title+(" · %d%%"%percent if percent>=0 else "")
        elif slow_id:
            slow_id=""
            browser.downloads_button.tooltip_text=L10n.text("Downloads    Ctrl + J")
        if _visible() and not active:indicator.visible=false
    if not _visible():return
    if jobs.size()!=active.size() or active.any(func(d):return not jobs.has(d.id)):
        U.clear(transfers)
        jobs.clear()
        for d in active:_line(d)
    for d in active:
        var ui:Dictionary=jobs[d.id]
        var paused:bool=d.paused
        if ui.state!=paused:
            ui.state=paused
            U.glyph_icon(ui.toggle,"play" if paused else "pause",U.PINE)
            ui.toggle.tooltip_text=L10n.text("Resume") if paused else L10n.text("Pause")
        var status="" if not paused else (L10n.text("Interrupted   ·   ") if d.interrupted else L10n.text("Paused   ·   "))
        var ratio=clampf(float(d.bytes)/maxf(1.,float(d.total)),0.,1.) if d.total>0 else 0.
        ui.progress.visible=d.total>0
        U.progress_to(ui.progress,ratio)
        var size=String.humanize_size(int(d.bytes))
        if d.total>0:size+=" / "+String.humanize_size(int(d.total))+"   ·   %d%%"%roundi(ratio*100.)
        ui.info.text=status+size
    if update_due:_filter(search.text)

func _line(d:Dictionary):
    var layout=U.col(U.sheet(transfers,U.WHITE,U.R_CONTROL,U.MD,U.MD),U.SNUG)
    var row=U.row(layout,U.XS)
    var column=U.col(row,U.HAIR,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(column)
    U.trim(U.txt(column,d.title,U.BODY,U.DARK,U.HEAVY)).tooltip_text=d.title
    var corner:String=db.projects.get(d.workspace,{}).get("name","")
    U.trim(U.txt(column,d.host+"  ·  "+corner,U.CAPTION,U.SOFT,U.REGULAR))
    var toggle=U.round_btn(row,"play",L10n.text("Resume"),_toggle.bind(d.id),U.COMPACT,U.MINT,U.PINE)
    var stop=U.round_btn(row,"close",L10n.text("Cancel download"),_command.bind("cancel_download",d.id),U.COMPACT,U.FOG)
    var track=U.progress_bar(layout,U.SM,1.,.001)
    if d.total>0:track.value=float(d.bytes)/float(d.total)
    var info=U.trim(U.txt(layout,"",U.CAPTION,U.PINE))
    jobs[d.id]={"progress":track,"info":info,"toggle":toggle,"cancel":stop,"state":null}

func _toggle(id:String):
    for job in browser.state.get("downloads",[]):
        if job.id==id:_command("resume_download" if job.paused else "pause_download",id);return

func _command(action:String,id:String):
    var result=browser.command(action,id)
    if result.has("error") and _visible():note.text=result.error
    sync()

func _busy(id:String)->bool:
    if not id:return false
    if app.service.delivering and app.service.pending.get("id","")==id:return true
    return app.service.deliveries.any(func(item):return item.get("id","")==id)

func _filter(query:String):
    if not is_instance_valid(records):return
    update_due=false
    U.clear(records)
    results.clear()
    search.visible=browser.activity.deliveries.size()>4 or not query.is_empty()
    var count:=0
    for entry in browser.activity.deliveries:
        var id:String=entry.get("id","")
        var name:String=entry.title
        var corner=db.projects.get(entry.get("workspace",""),{}).get("name","")
        var description:String=entry.get("host","")
        if corner:description+=("  ·  " if description else "")+corner
        var here:bool=not db.lookup_item(id).is_empty()
        var pending=_busy(id)
        var site:String=db.location(id) if here else ("Adding to the island…" if pending else "Copy to Pockets")
        if query and not query.to_lower() in (name+" "+description+" "+site).to_lower():continue
        var line=U.row(records,U.XS)
        var btn=U.button(line,"",_open.bind(entry),U.WHITE,U.INK,"",U.ROW_LG if description else U.ROW_MD,0,U.R_CONTROL)
        btn.disabled=pending
        btn.tooltip_text=(L10n.text("Show island file") if here else L10n.text("Make another copy"))+"   ·   "+entry.title
        U.stretch(btn)
        var row=U.row(btn,U.SNUG)
        U.fill(row,U.SNUG)
        if here:U.texture(row,U.Art.item(db,db.lookup_item(id)),U.ICON_HERO)
        else:U.glyph(row,"download",U.ICON,U.PINE)
        var stack=U.col(row,0,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(stack)
        U.trim(U.txt(stack,name,U.SMALL,U.INK,U.HEAVY))
        U.trim(U.txt(stack,site,U.CAPTION,U.PINE))
        if description:U.trim(U.txt(stack,description,U.CAPTION,U.SOFT,U.REGULAR))
        if here:
            results[id]=btn
            U.round_btn(line,"copy",L10n.text("Make a fresh copy in pockets"),browser._download.bind(entry),U.COMPACT,U.FOG)
        count+=1
    if count==0 and (query or not browser.state.get("downloads",[])):
        U.txt(records,L10n.text("No matches.") if query else L10n.text("No downloads yet."),U.SMALL,U.SOFT)

func _open(entry:Dictionary):
    var id:String=entry.get("id","")
    if db.objects.has(id):app.open("item",{"id":id})
    elif db.archive.has(id):app.open("archive",{"ids":[id]})
    else:browser._download(entry)

