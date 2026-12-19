extends Node
## All cabinets and the pocket shortcut open the same durable collection.
## Archive and restore are single island revisions, including mixed selections.
const U = preload("res://ui/paint.gd")
const PAGE = 20
var app
var db
var ui
var search:LineEdit
var results:VBoxContainer
var preview:VBoxContainer
var count:Label
var next_btn:Button
var previous:Button
var all_btn:Button
var original_btn:Button
var pockets_btn:Button
var confirm_btn:Button
var error_label:Label
var visible_ids:Array=[]
var cards:Dictionary={}
var selected:Dictionary={}
var anchor:=""
var page:=0

func setup(controller):
    app=controller
    ui=app.ui
    db=app.db
    app.pages.merge({"archive":browse,"shelve":review})

func can_archive(id:String)->bool:
    return db.objects.has(id) and db.file_or_link(db.objects[id])

func single(id:String):
    if can_archive(id):
        app.open("shelve",{"items":{id:db.parent(id)}})

func review(params:Dictionary):
    var items:Dictionary=params.get("items",{})
    if not items or items.keys().any(func(id):return not can_archive(id)):
        app.back.call_deferred()
        return
    var n:=items.size()
    var body=ui.window("Put away %d files?"%n if n>1 else "Put this away?",610,506,"Island archive")
    var shelf=U.row(U.sheet(body,U.WHITE,23,12,12,0),8,BoxContainer.ALIGNMENT_CENTER)
    for i in mini(n,4):
        var item:Dictionary=db.objects[items.keys()[i]]
        U.texture(shelf,U.Art.item(db,item),104.,111.)
    if n>4:U.txt(shelf,"+%d"%(n-4),18,U.PINE,830)
    var label:String=db.title(items.keys()[0]) if n==1 else "Everything you selected"
    U.trim(U.txt(body,label,22,U.INK,930,HORIZONTAL_ALIGNMENT_CENTER)).tooltip_text=label
    U.wrap(U.txt(body,"Keep the files and their versions on disk. You can restore them to their original places or to your pockets from any archive cabinet or Pockets → Archive.",18,U.INK,730))
    U.wrap(U.txt(body,"Open editors can still save changes to these files.",16,U.SOFT,760))
    U.gap(body)
    var bar=U.row(body,9)
    U.stretch(U.button(bar,"Cancel",app.back,U.FOG,U.INK,"back",50)).name="CancelArchive"
    confirm_btn=U.button(bar,"Archive",_store.bind(items),U.PINE,U.WHITE,"folder",50)
    U.stretch(confirm_btn)

func _store(items:Dictionary):
    if app.mode!="shelve":return
    var issue:String=db.shelve(items)
    if issue:
        app.toast(issue,"help")
        return
    db.remember()
    var ids:=items.keys()
    for step in app.trail:
        if step[0]=="organize":step[1].selection={}
    while app.trail and app.trail.back()[0]=="item" and app.trail.back()[1].get("id","") in ids:
        app.trail.pop_back()
    app.sound.cue("drop")
    app._navigate("archive",{"ids":ids})
    app.toast("Saved in the island archive.","check")

func browse(params:Dictionary):
    selected={}
    anchor=""
    page=0
    for id in params.get("ids",[]):
        if db.archive.has(id):selected[id]=true
    var body=ui.window("Island archive",1048,754,"Find files you’ve put away. Every cabinet opens the same archive.")
    var menu=U.row(body,9)
    search=U.input(menu,"Search by file, date or former location",params.get("query",""))
    all_btn=U.button(menu,"Select all",_all,U.FOG,U.INK,"",46,12)
    U.button(menu,"Add files",app.open.bind("organize",{"from":"bag","anywhere":true}),U.MINT,U.PINE,"plus").name="AddToArchive"
    var row=U.row(body,15)
    U.stretch(row,true)
    var stack=U.col(row,10)
    U.stretch(stack,true)
    results=U.col(U.scroll(stack,243.),8)
    U.stretch(results)
    var bar=U.row(stack,10)
    previous=U.round_btn(bar,"left","Previous page",_list.bind(-1),40,U.FOG)
    next_btn=U.round_btn(bar,"right","Next page",_list.bind(1),40,U.FOG)
    count=U.txt(bar,"",17,U.SOFT,790)
    U.gap(bar)
    U.button(bar,"Clear",_clear,U.FOG,U.INK,"close",40,10,15,16)
    var panel=U.sheet(row,U.WHITE,22,16,16,0)
    panel.custom_minimum_size.x=347
    preview=U.col(panel,9)
    search.text_changed.connect(_filter)
    _filter(search.text)
    if selected:
        var index=visible_ids.find(selected.keys()[0])
        if index>=0:
            page=index/PAGE
            _list(0)
            call_deferred("_reveal",selected.keys()[0])

func _reveal(id:String):
    if app.mode=="archive" and cards.has(id):
        results.get_parent().ensure_control_visible(cards[id][0])

func _name_of(item:Dictionary)->String:
    if item.name:return item.name
    return item.get("filename",db.catalog[item.kind].name)

func _date(stamp:int)->String:
    return Time.get_date_string_from_unix_time(stamp+int(Time.get_time_zone_from_system().bias)*60)

func _filter(query:String):
    app.args.query=query
    page=0
    visible_ids=[]
    var q:=query.strip_edges().to_lower()
    for id in db.archive:
        var entry:Dictionary=db.archive[id]
        var item:Dictionary=entry.item
        if q and not q in (_name_of(item)+" "+entry.place+" "+item.get("filename","")+" "+db.catalog[item.kind].name+" "+db.source_name(item)+" "+_date(entry.stamp)).to_lower():continue
        visible_ids.append(id)
    visible_ids.sort_custom(func(a,b):
        var ea:Dictionary=db.archive[a]
        var eb:Dictionary=db.archive[b]
        if ea.stamp!=eb.stamp:return ea.stamp>eb.stamp
        return _name_of(ea.item).naturalnocasecmp_to(_name_of(eb.item))<0)
    _list(0)

func _list(step:int):
    U.clear(results)
    cards.clear()
    page=clampi(page+step,0,maxi(0,(visible_ids.size()-1)/PAGE))
    var start:=page*PAGE
    var end=mini(start+PAGE,visible_ids.size())
    previous.disabled=start==0
    next_btn.disabled=end==visible_ids.size()
    count.text="%d – %d of %d"%[start+1,end,visible_ids.size()] if visible_ids else "0 files"
    if not visible_ids:
        var empty=U.col(U.sheet(results,U.WHITE,20,26,22,0),12)
        U.txt(empty,"No matches" if db.archive else "Nothing filed away yet",21,U.INK,890)
        U.wrap(U.txt(empty,"Try a different name or earlier location." if db.archive else "Choose Add files, select an item and press Archive. You can also hold a file and use a cabinet.",18,U.SOFT,740))
    for i in range(start,end):
        var id:String=visible_ids[i]
        var record:Dictionary=db.archive[id]
        var file:Dictionary=record.item
        var title:=_name_of(file)
        var btn:=U.button(results,"",_pick.bind(id),U.WHITE,U.INK,"",81,0,18)
        btn.tooltip_text=title+"   ·   "+record.place
        var row=U.row(btn,12)
        U.fill(row,8)
        U.texture(row,U.Art.item(db,file),63.)
        var text=U.col(row,2,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(text)
        U.trim(U.txt(text,title,18,U.INK,890))
        U.trim(U.txt(text,record.place,16,U.SOFT,730))
        U.txt(row,_date(record.stamp),15,U.SOFT,740)
        var dot=U.sheet(row,U.FOG,14,4,4,0)
        dot.size_flags_vertical=U.MID
        var mark=U.glyph(dot,"check",20,U.PINE)
        cards[id]=[btn,mark]
    results.get_parent().scroll_vertical=0
    _sync()

func _pick(id:String):
    if Input.is_key_pressed(KEY_SHIFT) and anchor in visible_ids:
        var left:=visible_ids.find(anchor)
        var right:=visible_ids.find(id)
        for key in visible_ids.slice(mini(left,right),maxi(left,right)+1):selected[key]=true
    elif selected.has(id):selected.erase(id)
    else:selected[id]=true
    anchor=id
    _sync()

func _clear():
    selected.clear()
    anchor=""
    _sync()

func _all():
    var remove:=visible_ids.all(func(id):return selected.has(id))
    for id in visible_ids:
        if remove:selected.erase(id)
        else:selected[id]=true
    _sync()

func _sync():
    for id in cards:
        var on:=selected.has(id)
        var card:Button=cards[id][0]
        cards[id][1].modulate.a=1. if on else 0.
        card.add_theme_stylebox_override("normal",U.plate(U.MINT if on else U.WHITE,18,0,0,0,U.TEAL,2 if on else 0))
    all_btn.text="Deselect all" if visible_ids and visible_ids.all(func(id):return selected.has(id)) else "Select all"
    all_btn.disabled=not visible_ids
    U.clear(preview)
    original_btn=null
    pockets_btn=null
    app.args.ids=selected.keys()
    if not selected:
        U.gap(preview)
        U.texture(U.center(preview),U.Art.icon("cabinet"),202.)
        U.txt(preview,"%d archived"%db.archive.size(),23,U.INK,940,HORIZONTAL_ALIGNMENT_CENTER)
        U.wrap(U.txt(preview,"Select a file to restore it. Hold Shift to include a range.",17,U.SOFT,750,HORIZONTAL_ALIGNMENT_CENTER))
        U.gap(preview)
        return
    var total:=0
    var already_pockets:=true
    for id in selected:
        total+=int(db.archive[id].item.get("bytes",0))
        if db.archive[id].item.holder!="bag":already_pockets=false
    if selected.size()==1:
        var entry:Dictionary=db.archive[selected.keys()[0]]
        var item:Dictionary=entry.item
        U.texture(U.center(preview),U.Art.item(db,item),265.,154.)
        U.trim(U.txt(preview,_name_of(item),21,U.DARK,920,HORIZONTAL_ALIGNMENT_CENTER)).tooltip_text=_name_of(item)
        var sub:String=db.catalog[item.kind].name
        if total:sub+="   ·   "+String.humanize_size(total)
        U.trim(U.txt(preview,sub,16,U.SOFT,750,HORIZONTAL_ALIGNMENT_CENTER))
        var label=U.col(U.sheet(preview,U.FOG,15,12,8,0),1)
        U.txt(label,"Filed from",15,U.SOFT,740)
        U.trim(U.txt(label,entry.place,18,U.INK,890)).tooltip_text=entry.place
    else:
        var holder=U.center(preview)
        var stack=U.grid(holder,2,8)
        for id in selected.keys().slice(0,4):
            U.texture(stack,U.Art.item(db,db.archive[id].item),84.)
        U.txt(preview,"%d selected"%selected.size(),22,U.INK,920,HORIZONTAL_ALIGNMENT_CENTER)
        U.txt(preview,"When archived   ·   "+String.humanize_size(total),16,U.SOFT,710,HORIZONTAL_ALIGNMENT_CENTER)
    U.gap(preview)
    error_label=U.wrap(U.txt(preview,"",16,&"archive.sync_text",800))
    error_label.visible=false
    if not already_pockets:
        original_btn=U.button(preview,"Restore original places" if selected.size()>1 else "Restore original place",_restore.bind(false),U.MINT,U.PINE,"location",49)
    pockets_btn=U.button(preview,"Restore to pockets",_restore.bind(true),U.PINE,U.WHITE,"bag",51)

func _restore(pockets:bool):
    if app.mode!="archive" or not selected:return
    var n=selected.size()
    var issue:String=db.retrieve(selected.keys(),pockets)
    if issue:
        error_label.text=issue.left(130)
        error_label.tooltip_text=issue
        error_label.visible=true
        return
    db.remember()
    app.sound.cue("drop")
    selected.clear()
    anchor=""
    _filter(search.text)
    app.toast("Restored %d file%s%s."%[n,"" if n==1 else "s"," to pockets" if pockets else ""],"check")

func shortcut(event:InputEventKey)->bool:
    if event.ctrl_pressed and event.keycode==KEY_F:
        search.grab_focus()
        search.select_all()
        return true
    if get_viewport().gui_get_focus_owner() is LineEdit:return false
    if event.ctrl_pressed and event.keycode==KEY_A:_all();return true
    if event.keycode==KEY_PAGEUP:_list(-1);return true
    if event.keycode==KEY_PAGEDOWN:_list(1);return true
    return false

