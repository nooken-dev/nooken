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
    var shelf=U.row(U.sheet(body,U.WHITE,U.R_GROUP,U.MD,U.MD),U.SM,BoxContainer.ALIGNMENT_CENTER)
    for i in mini(n,4):
        var item:Dictionary=db.objects[items.keys()[i]]
        U.texture(shelf,U.Art.item(db,item),104.,111.)
    if n>4:U.txt(shelf,"+%d"%(n-4),U.BODY,U.PINE)
    var label:String=db.title(items.keys()[0]) if n==1 else L10n.text("Everything you selected")
    U.trim(U.txt(body,label,U.LEAD,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)).tooltip_text=label
    U.wrap(U.txt(body,L10n.text("Keep these files on disk. Restore them from any archive cabinet or Pockets → Archive."),U.BODY,U.INK,U.REGULAR))
    U.wrap(U.txt(body,L10n.text("Open editors can still save changes to these files."),U.SMALL,U.SOFT,U.REGULAR))
    U.gap(body)
    var bar=U.row(body,U.SM)
    U.stretch(U.button(bar,L10n.text("Cancel"),app.back,U.FOG,U.INK,"back",U.LARGE)).name="CancelArchive"
    confirm_btn=U.button(bar,L10n.text("Archive"),_store.bind(items),U.PINE,U.WHITE,"folder",U.LARGE)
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
    app.toast(L10n.text("Saved in the island archive."),"check")

func browse(params:Dictionary):
    selected={}
    anchor=""
    page=0
    for id in params.get("ids",[]):
        if db.archive.has(id):selected[id]=true
    var body=ui.window("Island archive",1048,754,"Find files you’ve put away. Every cabinet opens the same archive.")
    var menu=U.row(body,U.SM)
    search=U.input(menu,L10n.text("Search by file, date or former location"),params.get("query",""))
    all_btn=U.button(menu,L10n.text("Select all"),_all,U.FOG,U.INK,"")
    U.button(menu,L10n.text("Add files"),app.open.bind("organize",{"from":"bag","anywhere":true}),U.MINT,U.PINE,"plus").name="AddToArchive"
    var row=U.row(body,U.LG)
    U.stretch(row,true)
    var stack=U.col(row)
    U.stretch(stack,true)
    results=U.col(U.scroll(stack,243.),U.SM)
    U.stretch(results)
    var bar=U.row(stack,U.GAP)
    previous=U.round_btn(bar,"left",L10n.text("Previous page"),_list.bind(-1),U.TOOL,U.FOG)
    next_btn=U.round_btn(bar,"right",L10n.text("Next page"),_list.bind(1),U.TOOL,U.FOG)
    count=U.txt(bar,"",U.SMALL,U.SOFT)
    U.gap(bar)
    U.button(bar,L10n.text("Clear"),_clear,U.FOG,U.INK,"close",U.TOOL)
    var panel=U.sheet(row,U.WHITE,U.R_CARD,U.LG,U.LG)
    panel.custom_minimum_size.x=347
    preview=U.col(panel,U.SM)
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

func _filed_from(entry:Dictionary)->String:
    return db.title("bag") if entry.item.holder==db.UNNUMBERED_POCKETS else entry.place

func _filter(query:String):
    app.args.query=query
    page=0
    visible_ids=[]
    var q:=query.strip_edges().to_lower()
    for id in db.archive:
        var entry:Dictionary=db.archive[id]
        var item:Dictionary=entry.item
        if q and not q in (_name_of(item)+" "+_filed_from(entry)+" "+item.get("filename","")+" "+db.catalog[item.kind].name+" "+db.source_name(item)+" "+_date(entry.stamp)).to_lower():continue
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
    count.text=L10n.text("%d – %d of %d")%[start+1,end,visible_ids.size()] if visible_ids else L10n.text("0 files")
    if not visible_ids:
        var empty=U.col(U.sheet(results,U.WHITE,U.R_CARD,U.XXL,U.XL),U.MD)
        U.txt(empty,L10n.text("No matches") if db.archive else L10n.text("Nothing filed away yet"),U.LEAD,U.INK,U.HEAVY)
        U.wrap(U.txt(empty,L10n.text("Try a different name or earlier location.") if db.archive else L10n.text("Choose Add files, select an item and press Archive. You can also hold a file and use a cabinet."),U.BODY,U.SOFT,U.REGULAR))
    for i in range(start,end):
        var id:String=visible_ids[i]
        var record:Dictionary=db.archive[id]
        var file:Dictionary=record.item
        var title:=_name_of(file)
        var place:=_filed_from(record)
        var btn:=U.button(results,"",_pick.bind(id),U.WHITE,U.INK,"",U.ROW_LG,0,U.R_CONTROL)
        btn.tooltip_text=title+"   ·   "+place
        var row=U.row(btn)
        U.fill(row,U.SM)
        U.texture(row,U.Art.item(db,file),U.EMBLEM)
        var text=U.col(row,U.XXS,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(text)
        U.trim(U.txt(text,title,U.BODY,U.INK,U.HEAVY))
        U.trim(U.txt(text,place,U.SMALL,U.SOFT,U.REGULAR))
        U.txt(row,_date(record.stamp),U.CAPTION,U.SOFT,U.REGULAR)
        var dot=U.sheet(row,U.FOG,U.R_SMALL,U.XS,U.XS)
        dot.size_flags_vertical=U.MID
        var mark=U.glyph(dot,"check",U.ICON_MD,U.PINE)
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
        card.add_theme_stylebox_override("normal",U.plate(U.MINT if on else U.WHITE,U.R_CONTROL,0,0,0,U.TEAL,U.FOCUS if on else 0))
    all_btn.text=L10n.text("Deselect all") if visible_ids and visible_ids.all(func(id):return selected.has(id)) else L10n.text("Select all")
    all_btn.disabled=not visible_ids
    U.clear(preview)
    original_btn=null
    pockets_btn=null
    app.args.ids=selected.keys()
    if not selected:
        U.gap(preview)
        U.texture(U.center(preview),U.Art.icon("cabinet"),202.)
        U.txt(preview,L10n.text("%d archived")%db.archive.size(),U.HEADING,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
        U.wrap(U.txt(preview,L10n.text("Select a file to restore it. Hold Shift to include a range."),U.SMALL,U.SOFT,U.REGULAR,HORIZONTAL_ALIGNMENT_CENTER))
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
        U.trim(U.txt(preview,_name_of(item),U.LEAD,U.DARK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)).tooltip_text=_name_of(item)
        var sub:String=db.catalog[item.kind].name
        if total:sub+="   ·   "+String.humanize_size(total)
        U.trim(U.txt(preview,sub,U.SMALL,U.SOFT,U.REGULAR,HORIZONTAL_ALIGNMENT_CENTER))
        var label=U.col(U.sheet(preview,U.FOG,U.R_CONTROL,U.MD,U.SM),U.HAIR)
        U.txt(label,L10n.text("Filed from"),U.CAPTION,U.SOFT,U.REGULAR)
        var place:=_filed_from(entry)
        U.trim(U.txt(label,place,U.BODY,U.INK,U.HEAVY)).tooltip_text=place
    else:
        var holder=U.center(preview)
        var stack=U.grid(holder,2,U.SM)
        for id in selected.keys().slice(0,4):
            U.texture(stack,U.Art.item(db,db.archive[id].item),84.)
        U.txt(preview,L10n.text("%d selected")%selected.size(),U.LEAD,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
        U.txt(preview,L10n.text("When archived   ·   ")+String.humanize_size(total),U.SMALL,U.SOFT,U.REGULAR,HORIZONTAL_ALIGNMENT_CENTER)
    U.gap(preview)
    error_label=U.wrap(U.txt(preview,"",U.SMALL,&"archive.sync_text"))
    error_label.visible=false
    if not already_pockets:
        original_btn=U.button(preview,L10n.text("Restore original places") if selected.size()>1 else L10n.text("Restore original place"),_restore.bind(false),U.MINT,U.PINE,"location",U.LARGE)
    pockets_btn=U.button(preview,L10n.text("Restore to pockets"),_restore.bind(true),U.PINE,U.WHITE,"bag",U.LARGE)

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
    var words := L10n.plural("Restored %d file to pockets.", "Restored %d files to pockets.", n) if pockets \
        else L10n.plural("Restored %d file.", "Restored %d files.", n)
    app.toast(words % n,"check")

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

