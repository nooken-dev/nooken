extends Node
## Notes stay with the island copy. Nested desktops open PDFs in a native
## application, while Windows keeps its embedded WebView2 reader.
const U=preload("res://ui/paint.gd")
const TOP=&"reader.top"
var app
var ui
var db
var state:Dictionary={}
var host:int
var last_bounds:=Rect2i()
var dock:Control
var panel:Control
var target:Dictionary
var timer:=0.
var save_after:=0.
var note:TextEdit
var mark:Label
var dirty:=false
var reading:=false
var current:=""

func setup(controller):
    app=controller
    db=app.db
    ui=app.ui
    app.pages.reader=show_report
    app.pages.report_notes=show_notes
    app.pages.document_link=link_sheet
    app.screen_change.connect(_leave)
    app.tick.connect(_tick)
    host=DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE) if OS.get_name()=="Windows" else 0
    if not db.journal.has("reports"):db.journal.reports={}

func command(action:String,param:="")->Dictionary:
    if reading and is_instance_valid(dock):last_bounds=U.pixel_rect(dock)
    var result:Dictionary=JSON.parse_string(db.native.reader(host,action,param,last_bounds))
    if result.has("error"):return result
    state=result
    for event in state.get("events",[]):
        if event.cmd=="back":app.back.call_deferred()
        elif event.cmd=="link":app.open.call_deferred("document_link",{"url":event.url})
    return result

func shutdown():
    _save()
    command("shutdown")

func _leave(old:String,_new:String):
    if old not in ["reader","report_notes"]:return
    _save()
    note=null
    if old=="reader":
        reading=false
        command("hide")

func _tick(dt:float):
    if dirty:
        save_after-=dt
        if save_after<0.:_save()
    if not reading:return
    timer-=dt
    if timer>0. and last_bounds==U.pixel_rect(dock):return
    timer=.10
    command("status")

func _save():
    if not dirty:return
    dirty=not db.persist("journal",db.journal)
    if is_instance_valid(mark):mark.text=L10n.text("Check your save") if dirty else L10n.text("Saved")
    save_after=5.

func _record():
    db.journal.reports[target.asset]=note.text
    dirty=true
    mark.text=L10n.text("Saving…")
    save_after=.45

func _toggle():
    panel.visible=not panel.visible
    dock.offset_right=-414. if panel.visible else 0.
    app.args.notes=panel.visible
    app.remember_project_surface("reader",app.args)
    command("resize")
    if panel.visible:note.grab_focus()

func _make_card():
    if not note.text.strip_edges():
        app.toast(L10n.text("Write a note first."),"note")
        return
    var name:String=db.title(current).get_basename().left(90).validate_filename()
    app.service.new_note(name+" notes.md","# "+db.title(current)+"\n\n"+note.text)
    app.toast(L10n.text("Copying your notes to pockets."),"file")

func link_sheet(p:Dictionary):
    var box=ui.window("Open a link from this PDF?",711,327,"The page will open in a separate browser tab.")
    var area=U.scroll(box,50)
    U.wrap(U.txt(area,p.url,U.BODY,U.DARK,U.REGULAR))
    var bar=U.row(box)
    U.button(bar,L10n.text("Back to report"),app.back)
    U.gap(bar)
    U.button(bar,L10n.text("Open in browser"),func():
        app.back()
        app.open("browser",{"url":p.url})
    ,U.PINE,U.WHITE,"browser")

func show_report(p:Dictionary):
    current=p.get("id","")
    if not db.objects.has(current):app.back.call_deferred();return
    target=db.objects[current]
    reading=true
    var frame=U.layer(ui.overlay)
    frame.mouse_filter=Control.MOUSE_FILTER_STOP
    U.fill(U.panel(frame,TOP,0))
    var line=U.row(frame,U.SM)
    U.fill(line,U.SNUG)
    line.anchor_bottom=0
    line.offset_bottom=47.
    U.gap(line,U.XXS)
    U.button(line,L10n.text("Back") if app.trail else L10n.text("Island"),app.back,U.GHOST,U.WHITE,"back" if app.trail else "home",U.TOOL).tooltip_text=L10n.text("Return    Ctrl + W")
    U.texture(line,U.Art.icon("pdf"),41,39)
    U.trim(U.txt(line,db.title(current),U.BODY,U.WHITE,U.HEAVY))
    U.button(line,L10n.text("Notes"),_toggle,U.GHOST,U.WHITE,"edit",U.TOOL)
    U.button(line,L10n.text("Send to"),app.open.bind("send_to",{"id":current}),U.CLEAR,U.WHITE,"send",U.TOOL)
    U.button(line,L10n.text("Export"),app.modules.pockets._export.bind(current),U.CLEAR,U.WHITE,"upload",U.TOOL)
    U.round_btn(line,"more",L10n.text("Item details"),app.open.bind("item",{"id":current}),U.TOOL,U.GHOST,U.WHITE)
    U.gap(line,U.XS)
    dock=U.layer(frame)
    dock.offset_top=54.
    var cover=U.center(dock)
    U.fill(cover)
    var col=U.col(cover,U.LG,BoxContainer.ALIGNMENT_CENTER)
    U.texture(col,U.Art.icon("pdf"),111)
    var notice=U.txt(col,L10n.text("Opening report…"),U.LEAD,U.PAPER,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
    notice.custom_minimum_size.x=552.
    U.wrap(notice)
    panel=U.panel(frame,U.PAPER,0)
    U.fill(panel);panel.anchor_left=1.;panel.offset_left=-414.;panel.offset_top=54.
    var pad=U.pad(panel,U.XL,U.XL)
    U.fill(pad)
    _notes(U.col(pad,U.MD),true)
    panel.visible=p.get("notes",false)
    dock.offset_right=-414. if panel.visible else 0.
    var result=command("open",target.asset)
    if result.has("error"):
        reading=false
        notice.text=result.error
        U.button(col,L10n.text("Export a copy"),app.modules.pockets._export.bind(current),U.MINT,U.PINE,"upload")

func show_notes(p:Dictionary):
    current=p.get("id","")
    target=db.objects.get(current,{})
    if not target.get("asset",""):app.back.call_deferred();return
    _notes(ui.window(db.title(current),620,536),false)
    note.grab_focus()

func _notes(box:VBoxContainer,embedded:bool):
    var head=U.row(box)
    U.txt(head,L10n.text("Reading notes"),U.LEAD,U.DARK,U.HEAVY)
    U.gap(head)
    mark=U.txt(head,L10n.text("Saved"),U.SMALL,U.PINE)
    if embedded:U.round_btn(head,"close",L10n.text("Hide notes"),_toggle,U.COMPACT,U.FOG)
    note=U.text_box(box,L10n.text("Notes stay with this report."))
    U.stretch(note,true)
    note.text=db.journal.reports.get(target.asset,"")
    note.text_changed.connect(_record)
    U.button(box,L10n.text("Copy as Markdown to pockets"),_make_card,U.PINE,U.WHITE,"bag")

