extends Node
## Move files and links among actual objects. Each selection remembers its
## starting location so a late delivery can't sneak into a pending move.
const U=preload("res://ui/paint.gd")
const PER_PAGE=12
var app
var db
var ui
var search:LineEdit
var target_search:LineEdit
var select_all:Button
var move_btn:Button
var undo_btn:Button
var export_btn:Button
var archive_btn:Button
var grid:GridContainer
var destinations:VBoxContainer
var count:Label
var page_text:Label
var status:Label
var previous:Button
var next:Button
var source:=""
var selected:Dictionary={}
var target:=""
var filtered:Array=[]
var cards:={}
var places:={}
var anchor:=""
var anywhere:=false
var page:=0
var undo_entry:Array=[]
var body:Control

func setup(controller):
    app=controller
    db=app.db
    ui=app.ui
    app.pages.organize=show_files
    app.service.inventory_changed.connect(_received)
    app.screen_change.connect(func(before,after):
        if before=="organize" and after!="organize":
            undo_entry=[]
            body=null)

func show_files(params:Dictionary):
    source=params.get("from","bag")
    if source!="bag" and not db.objects.has(source):
        app.back.call_deferred()
        return
    if not params.has("selection"):
        params.selection={}
        anchor=""
    selected=params.selection
    target=params.get("target","")
    anywhere=params.get("anywhere",false)
    page=int(params.get("page",0))
    body=ui.window("Organize files",1196,819,"Select prints, tapes, documents and bookmarks. Hold Shift to include a range.")
    var split=U.row(body,18)
    U.stretch(split,true)
    var left=U.col(split,12)
    U.stretch(left,true)
    var bar=U.row(left,7)
    var scope=U.button(bar,"All locations" if anywhere else db.title(source).left(20),_toggle,U.MINT,U.PINE,"location",47,12,16,17)
    scope.tooltip_text="Look in "+(db.title(source) if anywhere else "all locations")
    search=U.input(bar,"Filter files",params.get("query",""))
    select_all=U.button(bar,"Select all",_all,U.FOG,U.INK,"",47,14,16,17)
    select_all.tooltip_text="Select the filtered results    Ctrl + A"
    var area=U.scroll(left,260.)
    grid=U.grid(area,4,10)
    U.stretch(grid)
    var footer=U.row(left,8)
    previous=U.round_btn(footer,"left","Previous page",_page.bind(-1),41,U.FOG)
    page_text=U.txt(footer,"",16,U.SOFT,800)
    next=U.round_btn(footer,"right","Next page",_page.bind(1),41,U.FOG)
    U.gap(footer)
    count=U.txt(footer,"",19,U.PINE,930)
    U.button(footer,"Clear",_clear,U.FOG,U.INK,"close",41,10,13,16)
    var pane=U.sheet(split,U.WHITE,25,15,14,0)
    pane.custom_minimum_size.x=378
    var col=U.col(pane,10)
    U.txt(col,"Move to",22,U.DARK,920)
    target_search=U.input(col,"Find a drive, case or shelf",params.get("dest_query",""),46)
    destinations=U.col(U.scroll(col,206.),7)
    U.stretch(destinations)
    status=U.trim(U.txt(col,"",16,U.SOFT,750))
    move_btn=U.button(col,"Move files",_move,U.PINE,U.WHITE,"right",53)
    var actions=U.row(body,8)
    undo_btn=U.button(actions,"Undo move",_undo,U.FOG,U.INK,"undo",47)
    export_btn=U.button(actions,"Export ZIP",_export,U.MINT,U.PINE,"upload",47)
    archive_btn=U.button(actions,"Archive",_archive,U.FOG,U.INK,"folder",47)
    U.gap(actions)
    U.button(actions,"Done",app.back,U.PINE,U.WHITE,"check",47)
    search.text_changed.connect(_query)
    target_search.text_changed.connect(_dest_query)
    _filter()

func _received():
    if app.mode=="organize" and is_instance_valid(body):_filter()

func _toggle():
    app.args.anywhere=not anywhere
    app.args.page=0
    app.redraw()

func _query(text:String):
    app.args.query=text
    page=0
    _filter()

func _dest_query(text:String):
    app.args.dest_query=text
    _targets()

func _filter():
    filtered=[]
    var src:Array=db.objects.values() if anywhere else db.inside(source)
    var query:=search.text.strip_edges().to_lower()
    for item in src:
        if not db.file_or_link(item):continue
        if query:
            var text:String=db.title(item.id)+" "+item.kind+" "+db.catalog[item.kind].name+" "+db.location(item.id)+" "+item.get("filename","")+" "+db.source_name(item)
            if not query in text.to_lower():continue
        filtered.append(item.id)
    if anywhere:
        filtered.sort_custom(func(a,c):return db.title(a).naturalnocasecmp_to(db.title(c))<0)
    _page(0)

func _page(step:int):
    U.clear(grid)
    cards.clear()
    page=clampi(page+step,0,maxi(0,(filtered.size()-1)/PER_PAGE))
    app.args.page=page
    var offset=page*PER_PAGE
    var last=mini(offset+PER_PAGE,filtered.size())
    previous.disabled=page==0
    next.disabled=last==filtered.size()
    page_text.text="%d – %d of %d"%[offset+1,last,filtered.size()] if filtered else "0 files"
    if not filtered:
        U.txt(grid,"No matching files here.",18,U.SOFT,770)
    for n in range(offset,last):
        var id:String=filtered[n]
        var card=U.button(grid,"",_pick.bind(id),U.WHITE,U.INK,"",144,0,20)
        card.custom_minimum_size.x=158
        U.stretch(card)
        card.tooltip_text=db.title(id)+"\n"+db.location(id)
        var col=U.col(card,0,BoxContainer.ALIGNMENT_CENTER)
        U.fill(col,8)
        var caption:=preload("res://ui/file_label.gd").fit(db.title(id),U.font(860),139.)
        card.accessibility_name=db.title(id)
        U.texture(col,U.Art.item(db,db.objects[id]),66 if "\n" in caption else 83)
        U.trim(U.txt(col,caption,16,U.INK,860,HORIZONTAL_ALIGNMENT_CENTER)).add_theme_constant_override("line_spacing",-1)
        U.trim(U.txt(col,db.title(db.parent(id)) if anywhere else db.catalog[db.objects[id].kind].name,14,U.SOFT,710,HORIZONTAL_ALIGNMENT_CENTER))
        var check=U.panel(card,U.PINE,17)
        U.anchor(check,Control.PRESET_TOP_RIGHT,Vector2(28,28),Vector2(-7,7))
        var mark=U.glyph(check,"check",18,U.WHITE)
        U.anchor(mark,Control.PRESET_CENTER,Vector2(18,18))
        cards[id]=[card,check]
    grid.get_parent().scroll_vertical=0
    _sync()

func _sync():
    for id in cards:
        var on:bool=selected.has(id)
        var card:Button=cards[id][0]
        cards[id][1].visible=on
        if on:
            for state in ["normal","hover","pressed"]:card.add_theme_stylebox_override(state,U.plate(U.MINT,20,0,0,0,U.TEAL,2))
        else:
            card.add_theme_stylebox_override("normal",U.plate(U.WHITE,20))
            card.add_theme_stylebox_override("hover",U.plate(Color("ffedba"),20))
            card.add_theme_stylebox_override("pressed",U.plate(U.FOG,20))
    select_all.disabled=filtered.is_empty()
    select_all.text="Deselect all" if filtered and filtered.all(func(id):return selected.has(id)) else "Select all"
    count.text="%d selected"%selected.size()
    undo_btn.disabled=not _can_undo()
    var markers:=selected.keys().filter(func(id):return db.objects.get(id,{}).get("kind","")=="code_pin").size()
    export_btn.disabled=selected.is_empty() or markers>0
    export_btn.tooltip_text="Deselect source pins before exporting. They're shortcuts to live files." if markers else "Export the selected files to ZIP"
    archive_btn.disabled=selected.is_empty()
    _targets()

func _pick(id:String):
    var shift:=Input.is_key_pressed(KEY_SHIFT)
    _range(id,shift)

func _range(id:String,extend:bool):
    if not db.objects.has(id):return
    if extend and anchor in filtered and id in filtered:
        var i=filtered.find(anchor)
        var j=filtered.find(id)
        for key in filtered.slice(mini(i,j),maxi(i,j)+1):selected[key]=db.parent(key)
    elif selected.has(id):selected.erase(id)
    else:selected[id]=db.parent(id)
    anchor=id
    _sync()

func _clear():
    anchor=""
    selected.clear()
    _sync()

func _all():
    var checked=filtered.all(func(id):return selected.has(id))
    for id in filtered:
        if checked:selected.erase(id)
        else:selected[id]=db.parent(id)
    anchor=""
    _sync()

func _targets():
    var list:Array=[]
    if source!="bag" or anywhere:list.append("bag")
    var query=target_search.text.strip_edges().to_lower()
    var counts:={}
    var home:={}
    for key in selected:
        if db.objects.has(key):
            var now:String=db.objects[key].holder
            home[now]=int(home.get(now,0))+1
    for o in db.objects.values():
        if o.holder:counts[o.holder]=int(counts.get(o.holder,0))+1
        if o.id==source and not anywhere:continue
        var spec:Dictionary=db.spec(o.id)
        if int(spec.get("capacity",0))>1 and ("file" in spec.accept or "small" in spec.accept):list.append(o.id)
    list.sort_custom(func(a,c):
        var ap:int=-1 if a=="bag" else (0 if db.objects[a].kind=="usb" else 1)
        var cp:int=-1 if c=="bag" else (0 if db.objects[c].kind=="usb" else 1)
        return ap<cp if ap!=cp else db.title(a).naturalnocasecmp_to(db.title(c))<0)
    var scroll:ScrollContainer=destinations.get_parent()
    var prior:int=scroll.scroll_vertical
    U.clear(destinations)
    places.clear()
    var valid:=false
    var message:="Choose a destination."
    for id in list:
        if not query.is_empty() and not query in (db.title(id)+" "+db.location(id)+" "+db.objects.get(id,{}).get("kind","")).to_lower():continue
        var held:int=home.get(id,0)
        var fits:int=int(db.spec(id).get("capacity",0))-int(counts.get(id,0))
        var needed:=selected.size()-held
        var selected_target:bool=id==target
        var enabled:bool=needed>0 and (id=="bag" or fits>=needed)
        if selected_target:
            valid=enabled
            if not needed:message="These files are already here."
            elif not enabled:message="Choose somewhere with more room."
            elif held:message="%d here already   ·   Move %d more"%[held,needed]
            elif id!="bag" and db.objects[id].kind=="sorter" and db.objects[id].get("automatic",false):message="The sorting rules will run."
            else:message="%d files ready to move"%needed if needed!=1 else "1 file ready to move"
        var card=U.button(destinations,"",_to.bind(id),U.PINE if selected_target else U.FOG,U.INK,"",80,0,18)
        U.stretch(card)
        var row=U.row(card,9)
        U.fill(row,9)
        U.texture(row,ui.badge("bag") if id=="bag" else U.Art.item(db,db.objects[id]),55)
        var col=U.col(row,0,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(col)
        U.trim(U.txt(col,db.title(id),17,U.WHITE if selected_target else U.INK,890))
        var info="Always with you" if id=="bag" else "%d free  ·  "%fits+db.location(id)
        U.trim(U.txt(col,info,14,U.MINT if selected_target else U.SOFT,740))
        card.tooltip_text=db.title(id)+"\n"+info
        U.glyph(row,"check" if selected_target else "right",18,U.WHITE if selected_target else U.PINE)
        places[id]=card
    if not places:U.txt(destinations,"No matching storage",17,U.SOFT)
    scroll.set_deferred("scroll_vertical",prior)
    move_btn.text="Move %d file%s"%[selected.size(),"" if selected.size()==1 else "s"] if selected else "Move files"
    move_btn.disabled=not valid
    status.text="Select files to move or export." if selected.is_empty() else message
    status.tooltip_text=status.text

func _to(id:String):
    target=id
    app.args.target=id
    _targets()

func _move():
    var result:Dictionary=db.transfer_files(selected,target)
    if result.has("error"):
        app.toast(result.error,"help")
        _filter()
        return
    var n=result.items.size()
    undo_entry=db.undo_stack.back()
    app.sound.cue("drop")
    db.remember()
    if target!="bag":app.service.arrived.emit(target,result.items)
    selected.clear()
    anchor=""
    _filter()
    app.toast("%d file%s moved to "%[n,"" if n==1 else "s"]+db.title(target),"check")

func _can_undo()->bool:
    return not undo_entry.is_empty() and not db.undo_stack.is_empty() and is_same(undo_entry,db.undo_stack.back())

func _undo():
    if not _can_undo():return
    var problem:String=db.undo(true)
    if problem:app.toast(problem,"help");return
    undo_entry=[]
    selected.clear()
    _filter()
    app.toast("Files returned to their previous locations.","undo")

func _archive():
    if selected:app.open("shelve",{"items":selected.duplicate()})

func _export():
    if export_btn.disabled:return
    var files:=[]
    for id in selected:
        if db.objects.has(id):files.append(db.objects[id].duplicate())
    if not files:return
    app.file_dialog(FileDialog.FILE_MODE_SAVE_FILE,"Export selected files as ZIP",func(path):
        app.service.request("export",{"items":files,"path":path},func(result):
            if result.has("error"):app.toast(result.error,"help")
            else:app.toast("Exported "+path.get_file(),"check"))
    ,"Puffin Bay files.zip",PackedStringArray(["*.zip ; ZIP archive"]))

func shortcut(event:InputEventKey)->bool:
    var focus=get_viewport().gui_get_focus_owner()
    if event.ctrl_pressed and event.keycode==KEY_F:
        search.grab_focus()
        search.select_all()
        return true
    if focus is LineEdit:return false
    if event.ctrl_pressed and event.keycode==KEY_A:_all();return true
    if event.ctrl_pressed and event.keycode==KEY_Z:_undo();return true
    if event.keycode==KEY_PAGEUP:_page(-1);return true
    if event.keycode==KEY_PAGEDOWN:_page(1);return true
    return false

