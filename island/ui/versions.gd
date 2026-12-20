extends Node
## An earlier edition belongs to its island object through every move.
## Request numbers keep late responses off the next document's page.
const U=preload("res://ui/paint.gd")
var app
var db
var file:Dictionary
var revisions:Array=[]
var snapshot:Dictionary={}
var shell:Control
var list:VBoxContainer
var before:TextEdit
var now:TextEdit
var status:Label
var older_size:Label
var current_size:Label
var restore:Button
var rows:Array=[]
var generation:=0
var selected:=-1
var copying:=false

func setup(controller):
    app=controller
    db=app.db
    app.pages.versions=open_page

func open_page(params:Dictionary):
    generation+=1
    var id=params.get("id","")
    if not db.objects.has(id) or not db.objects[id].get("text",false):
        app.back.call_deferred()
        return
    file=db.objects[id]
    var view=app.get_viewport().get_visible_rect().size
    shell=app.ui.window(file.name,clampi(int(view.x)-58,900,1390),clampi(int(view.y)-68,550,856),"Version history   ·   "+db.location(id))
    var header=U.row(shell,U.SM)
    U.glyph(header,"history",U.ICON,U.PINE)
    status=U.trim(U.txt(header,"Checking versions…",U.BODY,U.PINE))
    U.round_btn(header,"reload","Refresh",open_again,U.COMPACT,U.FOG)
    var main=U.row(shell)
    U.stretch(main,true)
    var strip=U.col(main,U.SM)
    U.min_width(strip, U.PICKER)
    U.txt(strip,"Saved versions",U.SMALL,U.SOFT,U.HEAVY)
    list=U.col(U.scroll(strip),U.SNUG)
    U.stretch(list)
    var a=panel(main,"Earlier",U.color(&"versions.open_page_paint"))
    var b=panel(main,"Current file",U.MINT)
    before=a.text
    now=b.text
    older_size=a.info
    current_size=b.info
    var footer=U.row(shell)
    U.wrap(U.txt(footer,"Each island document keeps up to 20 earlier versions or 32 MiB. Recovering adds a new file and leaves the current one intact.",U.SMALL,U.SOFT,U.REGULAR))
    restore=U.button(footer,"Copy to pockets",_copy,U.PINE,U.WHITE,"bag",U.LARGE)
    restore.disabled=true
    rows.clear()
    snapshot={}
    revisions=[]
    selected=-1
    app.service.request("versions",{"asset":file.asset,"action":"list"},_listed.bind(generation))

func open_again():
    app.redraw()

func panel(parent:Control,title:String,color:Variant)->Dictionary:
    var col=U.col(parent,U.SM)
    U.stretch(col,true)
    var head=U.row(col,U.SNUG)
    U.badge(head,title,color,U.DARK,U.SMALL)
    var label=U.trim(U.txt(head,"",U.CAPTION,U.SOFT,U.REGULAR,HORIZONTAL_ALIGNMENT_RIGHT))
    var text=U.text_box(col,"",U.EDIT_TALL,title+" contents")
    text.editable=false
    text.selecting_enabled=true
    U.type_size(text, U.SMALL)
    text.add_theme_stylebox_override("read_only",U.plate(U.WHITE,U.R_CONTROL,U.MD,U.GAP))
    U.stretch(text,true)
    return {"text":text,"info":label}

func active(token:int)->bool:
    return token==generation and app.mode=="versions" and is_instance_valid(shell) and shell.is_inside_tree()

func _timestamp(ms:float)->String:
    var unix=int(ms*.001)+int(Time.get_time_zone_from_system().bias)*60
    var d=Time.get_datetime_dict_from_unix_time(unix)
    return "%04d-%02d-%02d     %02d:%02d:%02d"%[d.year,d.month,d.day,d.hour,d.minute,d.second]

func _listed(result:Dictionary,token:int):
    if not active(token):return
    if result.has("error"):status.text=result.error;return
    revisions=result.versions
    if not revisions:
        status.text="Earlier versions will appear here when you save changes."
        before.placeholder_text="No previous saves"
        app.service.request("read",{"asset":file.asset},_latest.bind(token))
        return
    for i in revisions.size():
        var change:Dictionary=revisions[i]
        var label=U.button(list,"",choose.bind(i),U.WHITE,U.INK,"",U.ROW_MD,0,U.R_CONTROL,U.SMALL)
        var col=U.col(label,U.HAIR,BoxContainer.ALIGNMENT_CENTER)
        U.fill(col,U.SM)
        var time=_timestamp(change.time)
        label.tooltip_text=time+"   ·   "+String.humanize_size(int(change.bytes))
        U.trim(U.txt(col,time.left(10),U.SMALL,U.DARK,U.HEAVY))
        U.trim(U.txt(col,time.right(8)+"   ·   "+String.humanize_size(int(change.bytes)),U.CAPTION,U.PINE))
        rows.append(label)
    choose(0)

func _latest(result:Dictionary,token:int):
    if not active(token):return
    if result.has("error"):status.text=result.error;return
    now.text=result.text.left(48000)
    current_size.text=_size(result.bytes,result.text.length()>48000)

func choose(index:int):
    if index<0 or index>=rows.size():return
    generation+=1
    selected=index
    for i in rows.size():
        rows[i].add_theme_stylebox_override("normal",U.plate(U.MINT if i==index else U.WHITE,U.R_CONTROL,0,0,0,U.TEAL if i==index else U.CLEAR,U.FOCUS))
    status.text="Comparing with "+_timestamp(revisions[index].time)
    restore.disabled=true
    snapshot={}
    app.service.request("versions",{"asset":file.asset,"action":"show","version":revisions[index].id},_show.bind(generation))

func _size(size:float,cut:bool)->String:
    return String.humanize_size(int(size))+(" · excerpt" if cut else "")

func _show(result:Dictionary,token:int):
    if not active(token):return
    if result.has("error"):status.text=result.error;return
    snapshot=result
    older_size.text=_size(revisions[selected].bytes,result.earlier.clipped)
    current_size.text=_size(result.bytes,result.current.clipped)
    status.text="Same contents" if result.identical else "First change on line %d"%int(result.line)
    if result.earlier.clipped or result.current.clipped:status.text+="  ·  Copy for the complete document"
    _text(before,result.earlier,U.color(&"versions.show_paint"))
    _text(now,result.current,U.MINT)
    restore.disabled=copying

func _text(view:TextEdit,part:Dictionary,tint:Variant):
    view.clear()
    view.text=part.excerpt
    var row=clampi(int(part.row),0,view.get_line_count()-1)
    if not snapshot.identical:view.set_line_background_color(row,U.color(tint))
    view.set_caret_line(row)
    view.center_viewport_to_caret()

func _copy():
    if copying or not snapshot or selected<0:return
    copying=true
    restore.disabled=true
    var edition:Dictionary=revisions[selected]
    app.service.request("versions",{"asset":file.asset,"action":"copy","version":edition.id},_received.bind(generation))

func _received(meta:Dictionary,token:int):
    copying=false
    if app.mode=="versions" and is_instance_valid(restore):restore.disabled=snapshot.is_empty()
    if meta.has("error"):
        app.toast(meta.error,"help")
        return
    var recovered=db.incoming(db.file_item(meta))
    var problem:String=db.change({"put":[recovered]})
    if problem:
        app.toast(problem,"help")
        return
    app.service.inventory_changed.emit()
    app.toast("Recovered in "+db.title(recovered.holder)+" · "+recovered.name,"bag")
    if active(token):app.open("item",{"id":recovered.id})

