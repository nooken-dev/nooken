extends Node
## One isolated, offline viewer. Document links are offered to the user
## before passing them to the ordinary browser.
const U=preload("res://ui/paint.gd")
const TOP=Color("173f42")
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
var cover:CenterContainer
var notice:Label
var export_copy:Button
var page_view:TextureRect
var scroll:ScrollContainer
var controls:Dictionary={}
var zoom:=1.

func setup(controller):
    app=controller
    db=app.db
    ui=app.ui
    app.pages.reader=show_report
    app.pages.document_link=link_sheet
    app.screen_change.connect(_leave)
    app.tick.connect(_tick)
    host=DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE) if OS.get_name()=="Windows" else 0
    if not db.journal.has("reports"):db.journal.reports={}

func command(action:String,param:="")->Dictionary:
    if reading and is_instance_valid(dock):last_bounds=U.pixel_rect(dock)
    var result:Dictionary=JSON.parse_string(db.native.reader(host,action,param,last_bounds))
    state=result
    if not reading:return result
    if result.has("error"):
        cover.show()
        notice.text=result.error
        export_copy.show()
        if is_instance_valid(page_view):
            page_view.texture=null
            scroll.get_parent().hide()
        return result
    # Linux supplies an offline page image. Windows owns its native viewer.
    if result.has("pages"):
        if action=="open":_build_pages()
        _display_page()
    for event in state.get("events",[]):
        if event.cmd=="back":app.back.call_deferred()
        elif event.cmd=="link":app.open.call_deferred("document_link",{"url":event.url})
    return result

func shutdown():
    _save()
    reading=false
    command("shutdown")

func _leave(old:String,_new:String):
    if old!="reader":return
    _save()
    reading=false
    command("hide")
    note=null
    page_view=null
    controls.clear()

func _tick(dt:float):
    if not reading:return
    if dirty:
        save_after-=dt
        if save_after<0.:_save()
    if state.has("error") or (state.has("pages") and state.ready):return
    timer-=dt
    if timer>0. and last_bounds==U.pixel_rect(dock):return
    timer=.10
    command("status")

func _save():
    if not dirty:return
    dirty=not db.persist("journal",db.journal)
    if is_instance_valid(mark):mark.text="Check your save" if dirty else "Saved"
    save_after=5.

func _record():
    db.journal.reports[target.asset]=note.text
    dirty=true
    mark.text="Saving…"
    save_after=.45

func _toggle():
    panel.visible=not panel.visible
    dock.offset_right=-414. if panel.visible else 0.
    app.args.notes=panel.visible
    app.modules.studio.remember("reader",app.args)
    if not state.has("pages") and not state.has("error"):command("resize")
    if panel.visible:note.grab_focus()

func _build_pages():
    zoom=1.
    var stack=U.col(dock,6)
    U.fill(stack,8.)
    scroll=U.scroll(stack)
    scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
    var center=U.center(scroll)
    U.stretch(center,true)
    page_view=TextureRect.new()
    page_view.name="PDFPage"
    page_view.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    page_view.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    page_view.mouse_filter=Control.MOUSE_FILTER_IGNORE
    center.add_child(page_view)
    scroll.resized.connect(_layout_page)
    scroll.gui_input.connect(_wheel)
    var bottom=U.row(stack,0,BoxContainer.ALIGNMENT_CENTER)
    var bar=U.row(U.sheet(bottom,U.NIGHT,23,7,5,2),5)
    controls.previous=U.round_btn(bar,"left","Previous page  ·  Page Up",_turn.bind(-1),34,U.GHOST,U.WHITE)
    controls.previous.name="PDFPrevious"
    controls.number=U.txt(bar,"",16,U.WHITE,800,HORIZONTAL_ALIGNMENT_CENTER)
    controls.number.custom_minimum_size.x=66.
    controls.next=U.round_btn(bar,"right","Next page  ·  Page Down",_turn.bind(1),34,U.GHOST,U.WHITE)
    controls.next.name="PDFNext"
    U.gap(bar,6.)
    controls.less=U.round_btn(bar,"minus","Zoom out",_magnify.bind(.8),34,U.GHOST,U.WHITE)
    controls.less.name="PDFZoomOut"
    controls.level=U.txt(bar,"",15,U.WHITE,800,HORIZONTAL_ALIGNMENT_CENTER)
    controls.level.custom_minimum_size.x=53.
    controls.more=U.round_btn(bar,"plus","Zoom in",_magnify.bind(1.25),34,U.GHOST,U.WHITE)
    controls.more.name="PDFZoomIn"
    U.button(bar,"Fit page",_magnify.bind(0.),U.MINT,U.PINE,"",34,12,15,15).name="PDFFit"
    stack.hide()

func _display_page():
    if state.has("png"):
        var image=Image.new()
        var decoded=image.load_png_from_buffer(Marshalls.base64_to_raw(state.png))
        state.erase("png")
        if decoded!=OK:
            state={"error":"This page could not be displayed.","ready":false}
            scroll.get_parent().hide()
            cover.show()
            notice.text=state.error
            export_copy.show()
            return
        page_view.texture=ImageTexture.create_from_image(image)
        cover.hide()
        scroll.get_parent().show()
        scroll.scroll_vertical=0
        _layout_page()
    page_view.modulate.a=1. if state.ready else .6
    controls.number.text="%d  /  %d"%[state.page,state.pages] if state.ready else "Loading…"
    controls.previous.disabled=not state.ready or state.page<=1
    controls.next.disabled=not state.ready or state.page>=state.pages

func _layout_page():
    if not is_instance_valid(page_view) or not page_view.texture:return
    var dim=page_view.texture.get_size()
    var space=scroll.size-Vector2(12.,12.)
    page_view.custom_minimum_size=(dim*minf(space.x/dim.x,space.y/dim.y)*zoom).floor().max(Vector2.ONE)
    controls.level.text="%d%%"%roundi(zoom*100.)
    controls.less.disabled=zoom<=.5
    controls.more.disabled=zoom>=5.

func _turn(direction:int):
    if not state.get("ready",false):return
    var page:int=state.page+direction
    if page>=1 and page<=state.pages:command("page",str(page))

func _magnify(factor:float):
    var old=page_view.custom_minimum_size.max(scroll.size)
    var half=scroll.size*.5
    var center=(Vector2(scroll.scroll_horizontal,scroll.scroll_vertical)+half)/old
    zoom=clampf(zoom*factor,.5,5.) if factor else 1.
    _layout_page()
    var offset=center*page_view.custom_minimum_size-half
    scroll.set_deferred("scroll_horizontal",roundi(offset.x))
    scroll.set_deferred("scroll_vertical",roundi(offset.y))

func _wheel(event:InputEvent):
    if not event is InputEventMouseButton or not event.pressed:return
    if event.button_index not in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:return
    var up=event.button_index==MOUSE_BUTTON_WHEEL_UP
    if event.ctrl_pressed:_magnify(1.25 if up else .8)
    elif zoom<=1.:_turn(-1 if up else 1)
    else:return
    scroll.accept_event()

func _input(event:InputEvent):
    if not reading or not state.has("pages") or not state.ready:return
    if not event is InputEventKey or not event.pressed or event.echo or note.has_focus():return
    match event.keycode:
        KEY_PAGEUP,KEY_LEFT:_turn(-1)
        KEY_PAGEDOWN,KEY_RIGHT:_turn(1)
        KEY_PLUS,KEY_EQUAL,KEY_KP_ADD:_magnify(1.25)
        KEY_MINUS,KEY_KP_SUBTRACT:_magnify(.8)
        KEY_0,KEY_KP_0:_magnify(0.)
        _:return
    get_viewport().set_input_as_handled()

func _make_card():
    if not note.text.strip_edges():
        app.toast("Write a note first.","note")
        return
    var name:String=db.title(current).get_basename().left(90).validate_filename()
    app.service.new_note(name+" notes.md","# "+db.title(current)+"\n\n"+note.text)
    app.toast("Copying your notes to pockets.","file")

func link_sheet(p:Dictionary):
    var box=ui.window("Open a link from this PDF?",711,327,"The page will open in a separate browser tab.")
    var area=U.scroll(box,50)
    U.wrap(U.txt(area,p.url,18,U.DARK,720))
    var bar=U.row(box)
    U.button(bar,"Back to report",app.back)
    U.gap(bar)
    U.button(bar,"Open in browser",func():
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
    var line=U.row(frame,8)
    U.fill(line,7.)
    line.anchor_bottom=0
    line.offset_bottom=47.
    U.gap(line,3)
    U.button(line,"Back" if app.trail else "Island",app.back,U.GHOST,U.WHITE,"back" if app.trail else "home",40,14,14,16).tooltip_text="Return    Ctrl + W"
    U.texture(line,U.Art.icon("pdf"),41,39)
    U.trim(U.txt(line,db.title(current),18,U.WHITE,860))
    U.button(line,"Notes",_toggle,U.GHOST,U.WHITE,"edit",39,13,13,16)
    U.button(line,"Send to",app.open.bind("send_to",{"id":current}),U.CLEAR,U.WHITE,"send",39,12,13,16)
    U.button(line,"Export",app.modules.pockets._export.bind(current),U.CLEAR,U.WHITE,"upload",39,12,13,16)
    U.round_btn(line,"more","Item details",app.open.bind("item",{"id":current}),39,U.GHOST,U.WHITE)
    U.gap(line,4)
    dock=U.layer(frame)
    dock.offset_top=54.
    cover=U.center(dock)
    U.fill(cover)
    var col=U.col(cover,15,BoxContainer.ALIGNMENT_CENTER)
    U.texture(col,U.Art.icon("pdf"),111)
    notice=U.txt(col,"Opening report…",22,U.PAPER,940,HORIZONTAL_ALIGNMENT_CENTER)
    notice.custom_minimum_size.x=552.
    U.wrap(notice)
    export_copy=U.button(col,"Export a copy",app.modules.pockets._export.bind(current),U.MINT,U.PINE,"upload")
    export_copy.hide()
    panel=U.panel(frame,U.PAPER,0)
    U.fill(panel);panel.anchor_left=1.;panel.offset_left=-414.;panel.offset_top=54.
    var pad=U.pad(panel,21,20)
    U.fill(pad)
    var box=U.col(pad,13)
    var head=U.row(box)
    U.txt(head,"Reading notes",22,U.DARK,910)
    U.gap(head)
    mark=U.txt(head,"Saved",16,U.PINE,790)
    U.round_btn(head,"close","Hide notes",_toggle,38,U.FOG)
    note=U.text_box(box,"Notes stay with this report.")
    U.stretch(note,true)
    note.text=db.journal.reports.get(target.asset,"")
    note.text_changed.connect(_record)
    U.button(box,"Copy as Markdown to pockets",_make_card,U.PINE,U.WHITE,"bag")
    panel.visible=p.get("notes",false)
    dock.offset_right=-414. if panel.visible else 0.
    command("open",target.asset)

