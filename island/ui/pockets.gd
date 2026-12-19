extends Node
## The same objects appear in pockets, devices, on shelves and out in the
## world. No second copy is made by rearranging them.
const U=preload("res://ui/paint.gd")
const Props=preload("res://world/props.gd")
var app
var db
var ui
var list:Control
var search_bar:LineEdit
var grid:GridContainer
var selected:=""
var holder:=""
var page_filter:=""
var category:=""
var last_search:=""
var _refresh_scheduled:=false
var _filtered:Array=[]
var _limit:=84
var item_buttons:Dictionary={}
const FileLabel=preload("res://ui/file_label.gd")
const StoragePane=preload("res://ui/storage_pane.gd")
var panes:=[]
var paper=preload("res://ui/pocket_paper.gd").new()

func setup(controller):
    app=controller;db=app.db;ui=app.ui
    app.pages.merge({"item":item,"bag":bag,"storage":storage,"search":search,"rename":rename_item,"album":album,"send_to":send_to,
        "customize":customize,"import_issues":import_issues,"pocket_slots":pocket_slots})
    app.screen_change.connect(func(prev,_to):
        if prev=="storage":panes.clear())
    paper.setup(controller)
    app.service.inventory_changed.connect(inventory_updated)

func inventory_updated():
    if app.mode in ["bag","storage","search","album"] and not _refresh_scheduled:
        _refresh_scheduled=true
        _refresh.call_deferred()

func _refresh():
    _refresh_scheduled=false
    if app.mode in ["bag","storage","search","album"]:app.redraw()

func _new_list(parent:Control,cols:int,height:=336.):
    var scroll=U.scroll(parent,height)
    list=U.col(scroll,8)
    U.stretch(list)
    grid=U.grid(list,cols,10)
    U.stretch(grid)
    _limit=cols*14
    item_buttons.clear()

func _tile(target:Control,o:Dictionary,callback:Callable,special:="",w:=130,h:=128):
    var belongs:bool=db.hand==o.id
    var tile=U.button(target,"",callback,U.SUN if belongs else U.WHITE,U.INK,"",h,0,19)
    tile.custom_minimum_size.x=w
    U.stretch(tile)
    tile.tooltip_text=db.title(o.id)+"   ·   "+db.location(o.id)
    if app.mode in ["bag","storage"] and app.carry.portable(o.id):
        tile.set_meta("carry_id",o.id)
        tile.tooltip_text+="\nDrag onto the island"
    var contents=U.col(tile,2,BoxContainer.ALIGNMENT_CENTER)
    U.fill(contents,7)
    var caption:=FileLabel.fit(db.title(o.id),U.font(870),w-17.)
    tile.accessibility_name=db.title(o.id)
    U.texture(contents,U.Art.item(db,o),h-(61. if "\n" in caption else 52.))
    var label=U.txt(contents,caption,16,U.INK,870,HORIZONTAL_ALIGNMENT_CENTER)
    label.name="FileTitle"
    label.add_theme_constant_override("line_spacing",-1)
    U.trim(label)
    if special:
        var dot=U.badge(tile,special,U.DARK,U.WHITE,13)
        U.anchor(dot,Control.PRESET_TOP_RIGHT,Vector2.ZERO,Vector2(-5,5))
    if app.mode in ["storage","album"]:
        tile.gui_input.connect(_inspect_button.bind(tile,o.id))
        tile.tooltip_text+="\nRight-click for details"
    item_buttons[o.id]=tile
    return tile

func _inspect_button(event:InputEvent,tile:Button,id:String):
    if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_RIGHT:
        tile.accept_event()
        app.open("item",{"id":id})

func _footer(frame:Control):
    var row=U.row(frame,8)
    U.button(row,"Bring files",app.import_files.bind(db.LOCKER if app.args.get("locker",false) else "bag"),U.PINE,U.WHITE,"download",47,16)
    U.button(row,"Resume note" if paper.drafts.has(db.active) else "Write a note",app.open.bind("note"),U.MINT,U.PINE,"edit",47,16).name="NewPaper"
    var paste=U.button(row,"Paste",paper.paste,U.MINT,U.PINE,"copy",47,13)
    paste.name="PasteClipping"
    paste.tooltip_text="Review a picture, address or text before saving. Ctrl + V pastes directly."
    U.gap(row)
    U.button(row,"Archive",app.open.bind("archive"),U.FOG,U.INK,"folder").name="IslandArchive"
    U.button(row,"Locate",app.open.bind("search"),U.FOG,U.INK,"find")
    U.button(row,"Build",app.open.bind("build"),U.FOG,U.INK,"build")

func bag(params:Dictionary):
    var here:bool=params.get("deliver",false)
    var locker:bool=params.get("locker",false)
    var caption:="Choose an item to take it out. Stored items stay here until you move them." if locker else "Each circle holds one item. Drag to move it or click an empty slot to bring a file."
    var stored: int=db.inside(db.LOCKER).size()
    var rows:=clampi(ceili((stored if locker else db.pocket_slots)/6.),1,3)
    var frame=ui.window("Deliveries" if here else "Pockets",962,319+rows*138,caption)
    var tabs=U.row(frame,8)
    for section in [false,true]:
        var active:bool=locker==section
        var label:String="Locker   %d"%stored if section else "Pockets   %d / %d"%[db.inside("bag").size(),db.pocket_slots]
        var tab=U.button(tabs,label,app.open.bind("bag",{"locker":section}),U.PINE if active else U.FOG,U.WHITE if active else U.INK,"folder" if section else "bag",43,15,16,17)
        tab.name="LockerTab" if section else "PocketsTab"
    U.gap(tabs)
    if not db.has_debug_console():
        U.button(tabs,"Replace Debug Console",_replace_console,U.SUN,U.INK,"terminal",43,14,16,17).name="ReplaceDebugConsole"
    U.button(tabs,"Pocket slots",app.open.bind("pocket_slots"),U.MINT,U.PINE,"sliders",43,14,16,17).name="PocketSettings"
    var toolbar=U.row(frame,10)
    search_bar=U.input(toolbar,"Search the locker" if locker else "Find something in your pockets",params.get("query",""))
    var skipped:int=app.service.skipped_files.size()
    if skipped:
        U.button(toolbar,"%d skipped"%skipped,app.open.bind("import_issues"),U.SUN,U.INK,"help",45,11,16,16).name="SkippedFiles"
    if not locker:U.button(toolbar,"Organize",app.open.bind("organize",{"from":"bag"}),U.MINT,U.PINE,"group",45,13)
    if db.hand:U.button(toolbar,"Free hands",app.equip.bind(""),U.FOG,U.INK,"bag")
    _new_list(frame,6,rows*138)
    _footer(frame)
    search_bar.text_changed.connect(_filter)
    search_bar.text_submitted.connect(_first.bind(false))
    _filter(search_bar.text)

func _replace_console():
    var issue:String=db.replace_debug_console()
    if issue:app.toast(issue,"help");return
    for item in db.objects.values():
        if item.kind=="debug_console":
            app.open("item",{"id":item.id})
            return

func pocket_slots(params:Dictionary):
    var id:String=params.get("id","")
    var choosing:=not id.is_empty()
    if choosing and db.objects.get(id,{}).get("holder")!="bag":
        app.back.call_deferred()
        return
    var help:String="Choose where to put "+db.title(id)+". Occupied slots swap places." if choosing else "Choose how many circles to show. Using an item leaves its slot empty."
    var frame=ui.window("Move to slot" if choosing else "Pocket slots",790,292 if choosing else 403,help)
    var panel=U.col(frame,14)
    U.stretch(panel,true)
    _slot_controls(panel,params.get("count",db.pocket_slots),id)

func _slot_controls(panel:Control,count:int,id:String):
    var choosing:=not id.is_empty()
    var card=U.col(U.sheet(panel,U.WHITE,22,16,16,0),16,BoxContainer.ALIGNMENT_CENTER)
    var bar:Array=db.pocket_bar()
    var plan:Dictionary=db.pocket_resize(count)
    for o:Dictionary in plan.put:bar[int(db.objects[o.id].slot)]=""
    if not choosing:
        var choices=U.row(card,8,BoxContainer.ALIGNMENT_CENTER)
        for n in range(1,db.MAX_POCKETS+1):
            var on:bool=n==count
            var size_btn=U.button(choices,str(n),_preview.bind(panel,n),U.PINE if on else U.FOG,U.WHITE if on else U.INK,"",44,10,15)
            size_btn.name="PocketCount%d"%n
            size_btn.accessibility_name="%d pocket slots"%n
            U.stretch(size_btn)
    var row=U.row(card,10,BoxContainer.ALIGNMENT_CENTER)
    for i in count:
        var current:String=bar[i] if i<bar.size() else ""
        var on:bool=choosing and id==current
        var circle=U.button(row,"",_move_slot.bind(id,i) if choosing else Callable(),U.SUN if on else U.PAPER,U.PINE,"",57,0,29)
        circle.custom_minimum_size.x=57
        circle.name="ChoosePocket%d"%(i+1)
        circle.tooltip_text=db.title(current) if current else "Empty slot"
        if not choosing:circle.mouse_filter=Control.MOUSE_FILTER_IGNORE
        var picture := U.texture(circle,U.Art.item(db,db.objects[current]),0) if current else U.glyph(circle,"plus",0,U.PINE)
        U.fill(picture,6 if current else 19)
        U.anchor(U.key(circle,str(i+1),U.DARK,U.WHITE),Control.PRESET_BOTTOM_RIGHT,Vector2.ZERO,Vector2(5,6))
    if choosing:
        U.gap(panel)
        U.button(panel,"Cancel",app.back)
        return
    var moved:int=plan.put.size()
    var status:="New slots start empty. You can bring items back from Locker." if count>db.pocket_slots else "Items keep their slot numbers. Press 0 to use slot 10."
    if moved:status="This moves %d %s to Locker. Nothing will be deleted."%[moved,"item" if moved==1 else "items"]
    var notice=U.row(panel,10)
    U.glyph(notice,"folder" if moved else "bag",23,U.PINE)
    U.txt(notice,status,17,U.INK,760)
    U.gap(panel)
    var actions=U.row(panel,10,BoxContainer.ALIGNMENT_END)
    U.button(actions,"Cancel",app.back)
    var apply=U.button(actions,"Move to Locker & apply" if moved else "Apply",_resize.bind(plan),U.PINE,U.WHITE,"check",48,22)
    apply.name="ApplyPockets"
    apply.disabled=count==db.pocket_slots

func _preview(panel:Control,count:int):
    app.args.count=count
    U.clear(panel)
    _slot_controls(panel,count,"")

func _resize(plan:Dictionary):
    if db.pocket_resize(plan.pocket_slots)!=plan:
        app.redraw()
        app.toast("Your items changed. Check the new preview.","help")
        return
    var issue:String=db.change(plan)
    if issue:app.toast(issue,"help");return
    db.remember()
    app.back()
    app.toast("Pocket slots   ·   %d"%db.pocket_slots,"bag")

func _move_slot(id:String,index:int):
    var plan:Dictionary=db.pocket_move(id,index)
    if plan.has("error"):app.toast(plan.error,"help");return
    var issue:String=db.change(plan,true,false,false,{"direct":true})
    if issue:app.toast(issue,"help");return
    app.back()
    app.toast(db.title(id)+"   ·   Slot %d"%[index+1],"bag")

func import_issues(params:Dictionary):
    var items:Array=app.service.skipped_files
    if not items:app.back.call_deferred();return
    var frame=ui.window("Skipped files",782,689,"These items couldn’t be copied. Your original files are unchanged.")
    var listbox=U.col(U.scroll(frame,321),8)
    U.stretch(listbox)
    var page:=clampi(int(params.get("page",0)),0,ceili(items.size()/48.)-1)
    var first:=page*48
    var end:=mini(items.size(),first+48)
    for i in range(first,end):
        var issue:Dictionary=items[i]
        var pair=U.col(U.sheet(listbox,U.WHITE,15,13,8,0),3)
        U.trim(U.txt(pair,issue.name,18,U.INK,910)).tooltip_text=issue.name
        U.wrap(U.txt(pair,issue.error,16,U.SOFT,770))
    var line=U.row(frame,8)
    U.round_btn(line,"left","Previous files",app.open.bind("import_issues",{"page":page-1}),42).disabled=first==0
    U.txt(line,"%d – %d of %d"%[first+1,end,items.size()],17,U.INK,820)
    U.round_btn(line,"right","Next files",app.open.bind("import_issues",{"page":page+1}),42).disabled=end==items.size()
    U.gap(line)
    U.button(line,"Clear list",func():
        items.clear()
        app.back()
    ,U.FOG,U.INK).name="ClearSkipped"
    U.button(line,"Done",app.back,U.PINE,U.WHITE,"check")

func album(params:Dictionary):
    var key:String=params.get("print_for","")
    var choose:bool=db.projects.has(key)
    var title:String="Choose a picture" if choose else "Photo album"
    var subtitle:String="Make a postcard for "+db.projects[key].name+" from an island photo." if choose else "Select a print to view it or put it into a frame."
    var frame=ui.window(title,970,748,subtitle)
    var line=U.row(frame,10)
    search_bar=U.input(line,"Find a photo",params.get("query",""))
    if not choose:
        U.button(line,"Postcards",app.open.bind("postcards",{"key":db.active}),U.MINT,U.PINE,"pin").name="AlbumPostcards"
    U.button(line,"New photo",app.open.bind("camera"),U.PINE,U.WHITE,"camera")
    _new_list(frame,4,420)
    _footer(frame)
    search_bar.text_changed.connect(_filter)
    _filter(search_bar.text)

func _first(_text:String,travel:bool):
    if not _filtered:return
    var id:String=_filtered[0].id
    if travel and not db.stored(id):visit(id)
    else:app.open("item",{"id":id})

func search(params:Dictionary):
    var frame=ui.window("Locate",925,774,"Search names, kinds and places anywhere in your world.")
    search_bar=U.input(frame,"Try photo, desk, USB or a file name",params.get("query",""))
    var row=U.row(frame,6)
    category=params.get("category","")
    for k in ["","Files","Computers","Devices","Homes","Storage"]:
        var on:bool=category==k
        U.button(row,k if k else "All",_category.bind(k),U.PINE if on else U.FOG,U.WHITE if on else U.INK,"",41,15,16,17)
    U.gap(row)
    U.button(row,"Quick find",_quick_search,U.MINT,U.PINE,"find",41,12,16,16).tooltip_text="Across work corners, tabs and items    "+app.ui.key_hint("quick_find","Ctrl + Alt + K")
    if db.archive:
        U.button(row,"Archive",_archived,U.MINT,U.PINE,"folder",41,13,16,17)
    _new_list(frame,1,487)
    search_bar.text_changed.connect(_filter)
    search_bar.text_submitted.connect(_first.bind(true))
    _filter(search_bar.text)
    search_bar.grab_focus.call_deferred()
    search_bar.caret_column=search_bar.text.length()

func _quick_search():
    app.args.query=search_bar.text
    app.open("quick_find",{"query":search_bar.text})

func _archived():
    app.open("archive",{"query":search_bar.text})

func _category(key:String):
    category=key
    app.args.category=key
    app.args.query=search_bar.text
    app.redraw()

func _filter(text:String):
    if not is_instance_valid(grid):return
    app.args.query=text
    U.clear(grid)
    item_buttons.clear()
    _filtered.clear()
    var needle:=text.strip_edges().to_lower()
    var searching:bool=app.mode=="search"
    var locker:bool=app.mode=="bag" and app.args.get("locker",false)
    var entries:Array=db.inside(db.LOCKER if locker else "bag") if app.mode=="bag" else db.objects.values()
    if app.mode=="bag" and not locker and not needle:
        for i in ui.quick.size():
            var id:String=ui.quick[i]
            if id:
                _filtered.append(db.objects[id])
                _tile(grid,db.objects[id],app.open.bind("item",{"id":id}),str(i+1))
            else:
                var empty=U.button(grid,"",app.import_files.bind("bag",false,i),U.FOG,U.PINE,"plus",128,0,19)
                empty.set_meta("empty_pocket",i)
                empty.custom_minimum_size.x=130
                empty.tooltip_text="Import into slot %d"%(i+1)
                U.stretch(empty)
                U.anchor(U.badge(empty,str(i+1),U.PAPER,U.SOFT,13),Control.PRESET_TOP_RIGHT,Vector2.ZERO,Vector2(-5,5))
        return
    for o:Dictionary in entries:
        if app.mode=="album" and o.kind!="photo":continue
        if searching:
            var spec:Dictionary=db.catalog[o.kind]
            match category:
                "Files":
                    if not db.file_or_link(o):continue
                "Computers":
                    if o.kind!="computer":continue
                "Devices":
                    if o.kind not in ["printer","hub","fan","tv","wall_cinema","radio","computer"]:continue
                "Homes":
                    if not spec.get("room",false):continue
                "Storage":
                    if spec.get("capacity",0)<2 and o.kind!="cabinet":continue
        if needle:
            var label:String=(db.title(o.id)+" "+db.catalog[o.kind].name+" "+o.kind+" "+db.location(o.id)+" "+o.get("filename","")+" "+db.source_name(o)).to_lower()
            if not needle in label:continue
        _filtered.append(o)
    if searching:
        _filtered.sort_custom(func(a,b):return _sort_order(a)<_sort_order(b))
    if not _filtered:
        U.txt(grid,"Locker is empty." if locker and not needle else "No matches here.",19,U.SOFT,800)
        return
    for i in mini(_limit,_filtered.size()):
        var o:Dictionary=_filtered[i]
        if searching:_result(o)
        else:
            var action=app.open.bind("photo" if app.mode=="album" else "item",{"id":o.id})
            var quick:int=ui.quick.find(o.id)+1
            var badge: String=str(quick) if quick>0 and app.mode=="bag" else ""
            if app.mode=="album":
                var project:String=app.args.get("print_for","")
                if db.projects.has(project):action=app.open.bind("postcard",{"id":o.id,"key":project})
                if o.has("postcard"):badge="Postcard"
                _tile(grid,o,action,badge,195,186)
            else:_tile(grid,o,action,badge)
    if _filtered.size()>_limit:
        U.button(grid,"More…",_more,U.MINT,U.PINE,"down",48)

func _more():
    _limit+=70
    _filter(search_bar.text)

func _sort_order(o:Dictionary):
    if db.file_or_link(o):return 0
    if o.kind in ["computer","house","shop","printer","tv","wall_cinema","hub","usb"]:return 1
    if o.name:return 2
    return 3

func _result(o:Dictionary):
    var result=U.sheet(grid,U.WHITE,19,11,7,0)
    U.stretch(result)
    var row=U.row(result,12)
    U.texture(row,U.Art.item(db,o),60)
    var labels=U.col(row,-1)
    U.stretch(labels)
    U.trim(U.txt(labels,db.title(o.id),19,U.INK,890))
    U.trim(U.txt(labels,db.location(o.id),16,U.SOFT,690))
    if o.kind=="code_pin":U.button(row,"Open source",app.open_source.bind(o),U.PINE,U.WHITE,"terminal",43)
    var travel_label:String=app.modules.travel.label(o.id)
    if travel_label:U.button(row,travel_label,visit.bind(o.id),U.MINT,U.PINE,"location",43)
    var button=U.round_btn(row,"right","Details",app.open.bind("item",{"id":o.id}),44,U.FOG)
    item_buttons[o.id]=button

func visit(id:String):
    await app.modules.travel.visit(id)

func storage(params:Dictionary):
    holder=params.get("id","")
    if not db.objects.has(holder):app.back.call_deferred();return
    var o:Dictionary=db.objects[holder]
    if o.kind=="case" or o.kind in Props.Interiors.DRAWERS:app.stage.open_case(holder)
    var contents:Array=db.inside(holder)
    var storage_spec:Dictionary=db.spec(holder)
    var cap:int=storage_spec.capacity
    var sub:="Items stay here when you move this container."
    match o.kind:
        "wall_cinema":sub="Insert a photo for still art or a videotape for a moving picture."
        "tv":sub="Insert a videotape to watch it on this TV."
        "radio":sub="Place a record in the stereo to listen."
        "frame","wall_frame":sub="Choose a photograph to display in this frame."
        "usb":
            sub="Carry files between computers or export them as a ZIP."
            if contents.any(func(item):return item.kind=="code_pin"):sub="Source pins stay here. ZIP export includes only files and bookmarks."
        "computer":sub="Drop Windows files here to copy them to the connected drive." if contents else "Plug in a USB drive. Dropped files go to Pockets until you do."
    var shell=ui.window(db.title(holder),953,751,sub)
    var line=U.row(shell,10)
    U.texture(line,U.Art.icon(o.kind,int(o.style)),78)
    U.badge(line,"%d of %d slots"%[contents.size(),cap])
    U.gap(line)
    if o.kind=="usb":
        if db.objects.has(o.holder) and db.objects[o.holder].kind=="computer":
            U.button(line,"Eject",_take.bind(holder,true),U.FOG,U.INK,"eject")
        U.button(line,"Open ZIP",app.import_files.bind(holder,true),U.MINT,U.PINE,"folder")
    if o.kind not in ["computer","tv","wall_cinema","radio","frame","wall_frame","plotter"]:
        U.button(line,"Import",app.import_files.bind(holder),U.MINT,U.PINE,"download")
    if o.kind=="usb":
        var btn=U.button(line,"Export ZIP",_export.bind(holder),U.PINE,U.WHITE,"upload")
        btn.disabled=contents.all(func(item):return item.kind=="code_pin")
    var split=U.row(shell,14)
    U.stretch(split,true)
    item_buttons.clear()
    var eligible:Array=[]
    for obj in db.inside("bag"):
        if db.accepts(holder,obj):eligible.append(obj)
    panes=[StoragePane.new(),StoragePane.new()]
    panes[0].render(self,split,contents,true)
    panes[1].render(self,split,eligible,false)
    var nav=U.row(shell,9)
    U.button(nav,"Options",app.open.bind("item",{"id":holder}),U.FOG,U.INK,"more")
    if o.kind=="usb" and app.pages.has("drawer"):U.button(nav,"Project files",app.open.bind("drawer",{"id":holder}),U.MINT,U.PINE,"folder",44,11)
    if cap>1:U.button(nav,"Organize",app.open.bind("organize",{"from":holder}),U.MINT,U.PINE,"group",44,13)
    if o.kind in ["sorter","nas","plotter"]:
        U.button(nav,"Controls",app.open.bind("machine",{"id":holder}),U.MINT,U.PINE,"settings")
    if cap==1 and contents:
        if o.kind in db.PLAYERS and contents[0].kind!="photo":U.button(nav,"Play",_play.bind(holder),U.PINE,U.WHITE,"play")
        if o.kind in db.PHOTO_FRAMES and contents[0].kind=="photo":U.button(nav,"View",app.open.bind("photo",{"id":contents[0].id,"frame":holder}),U.PINE,U.WHITE,"eye")
        if o.kind=="computer":U.button(nav,"Open drive",app.open.bind("storage",{"id":contents[0].id}),U.PINE,U.WHITE,"folder")
    U.gap(nav)
    if o.holder=="bag":U.button(nav,"Hold",app.equip.bind(holder),U.MINT,U.PINE,"bag")
    U.button(nav,"Done",app.close_all,U.PINE,U.WHITE,"check")

func _play(target:String):
    app.modules.media.play(target,true)

func _insert(id:String,into:String):
    if not db.objects.has(into):return
    app.deliver(id,into,_store.bind(id,into))

func _store(id:String,into:String):
    var kind:String=db.objects[into].kind
    var note:String=db.transfer(id,into,true)
    if note:app.toast(note,"help");return
    app.sound.inserted(db.objects[id].kind)
    db.remember()
    if kind=="plotter":app.open("machine",{"id":into});return
    if kind=="sorter":app.service.arrived.emit(into,[db.objects[id]])
    if kind in db.PLAYERS and db.objects[id].kind!="photo":_play(into);return
    if kind=="computer":app.open("storage",{"id":id});return
    if kind in db.PHOTO_FRAMES:
        app.close_all()
        app.toast("Framed "+db.title(id),"check")
        return
    if app.mode=="storage":app.redraw()
    else:
        app.close_all()
        app.toast("Stored in "+db.title(into),"check")

func _take(id:String,leave:bool):
    if not db.objects.has(id):return
    app.approach(id,_pocket.bind(id,leave))

func _pocket(id:String,leave:bool):
    var msg:String=db.transfer(id,"bag")
    if msg:app.toast(msg,"help");return
    app.sound.cue("pickup")
    app.stage.player.gesture("pickup")
    if leave:app.close_all()
    else:app.redraw()
    app.toast(db.title(id)+" · Pockets","bag")

func _export(id:String):
    var o:Dictionary=db.objects[id]
    var file:String=o.get("filename","")
    if o.kind=="usb":
        var items:Array=db.inside(id)
        if items.all(func(item):return item.kind=="code_pin"):
            app.toast("A ZIP needs files or bookmarks. Source pins stay on the island.","help")
            return
        file=db.title(id).validate_filename()+".zip"
    app.file_dialog(FileDialog.FILE_MODE_SAVE_FILE,"Export a copy",func(path):app.service.export_item(id,path),file)

func _stash(id:String,holder:String):
    if db.parent(id) not in ["bag",db.LOCKER] or db.parent(id)==holder:return
    var problem:String=db.move_stored_group(id,holder) if db.objects[id].group else db.transfer(id,holder)
    if problem:app.toast(problem,"help");return
    db.remember()
    app.back()
    app.toast(db.title(id)+"   ·   "+db.title(holder),"folder")

func send_to(params:Dictionary):
    var id:String=params.id
    if not db.objects.has(id):app.back.call_deferred();return
    var o:Dictionary=db.objects[id]
    var frame=ui.window("Send to…",649,729,db.title(id))
    var scroll=U.scroll(frame,380)
    var stack=U.col(scroll,9)
    U.stretch(stack)
    var destinations:Array=[]
    for target in db.objects.values():
        if not db.accepts(target.id,o) or target.id==o.holder:continue
        if db.stored(target.id) and target.kind in ["tv","wall_cinema","radio","computer","frame","wall_frame"]:continue
        if params.get("device","")=="tv":
            if target.kind not in db.TELEVISIONS:continue
        elif params.get("device","") and target.kind!=params.device:continue
        destinations.append(target)
    destinations.sort_custom(func(a,b):return int(db.spec(a.id).capacity)<int(db.spec(b.id).capacity))
    for target in destinations:
        var panel=U.sheet(stack,U.WHITE,19,12,8,0)
        var line=U.row(panel,10)
        U.texture(line,U.Art.icon(target.kind,int(target.style)),53)
        var labels=U.col(line,-1)
        U.stretch(labels)
        U.trim(U.txt(labels,db.title(target.id),20,U.INK,860))
        U.trim(U.txt(labels,db.location(target.id),16,U.SOFT,700))
        var cap:int=db.spec(target.id).capacity
        var swap:bool=cap==1 and db.inside(target.id).size()>0
        U.button(line,"Swap" if swap else "Insert",_insert.bind(id,target.id),U.PINE,U.WHITE,"right",43)
    if not destinations:U.wrap(U.txt(stack,"Add a compatible object in the builder first."))
    U.button(frame,"Open builder",app.open.bind("build"),U.FOG,U.INK,"build")

func _hold(id:String):
    app.approach(id,_equip.bind(id))

func _equip(id:String):
    if db.objects[id].holder!="bag":
        var error:String=db.transfer(id,"bag")
        if error:app.toast(error,"help");return
    app.equip(id)

func _use(id:String):
    app.close_all()
    app.use_world(id)


# Details can be opened from anywhere. Physical actions always require
# an approach, even for an object with a separate travel shortcut.
func _item_action(id:String,parent:Control,label:String,action:Callable,bg:Variant,fg:Variant,icon:String,height:=46,pad:=17)->Button:
    return U.button(parent,label,app.approach.bind(id,action),bg,fg,icon,height,pad)

func item(params:Dictionary):
    var id:String=params.get("id","")
    if not db.objects.has(id):app.back.call_deferred();return
    var o:Dictionary=db.objects[id]
    var spec:Dictionary=db.spec(id)
    var shell=ui.window(db.title(id),588,694,db.location(id),true)
    var header=U.sheet(shell,U.WHITE,24,16,11,0)
    var body=U.row(header,17)
    U.texture(body,U.Art.item(db,o),139.,127.)
    var details=U.col(body,1)
    U.stretch(details)
    U.trim(U.txt(details,spec.name,22,U.INK,920))
    if o.get("bytes",0)>0:U.txt(details,String.humanize_size(int(o.bytes)),17,U.SOFT,690)
    elif spec.get("capacity",0):U.txt(details,"%d of %d slots"%[db.inside(id).size(),spec.capacity],17,U.SOFT,720)
    if o.kind=="link":U.trim(U.txt(details,o.get("url",""),16,U.PINE,700))
    elif o.kind=="code_pin":
        U.trim(U.txt(details,db.projects.get(o.project,{}).get("name","Missing corner"),17,U.PINE,820))
        var target:=U.trim(U.txt(details,o.relative,16,U.SOFT,700))
        target.mouse_filter=Control.MOUSE_FILTER_PASS
        target.tooltip_text=o.relative
        U.txt(details,"Line %d   ·   Column %d"%[o.line,o.column],16,U.INK,800)
    elif o.kind=="computer" and db.projects.has(o.get("project","")):U.trim(U.txt(details,db.projects[o.project].name,17,U.PINE,790))
    if o.holder=="bag" and db.hand==id:U.txt(details,"In hand",17,U.PINE,890)
    var options=U.scroll(shell,292)
    var buttons=U.col(options,8)
    U.stretch(buttons)
    var in_bag:bool=o.holder=="bag"
    var on_island:bool=not db.stored(id)
    var travel_label:String=app.modules.travel.label(id)
    var file:bool=spec.get("file",false)
    var viewer: Dictionary = app.plugins.file_viewers.match_file(o) if file else {}
    if viewer:
        var palette: String = "plugins." + viewer.plugin + "."
        U.button(buttons,viewer.label,app.plugins.file_viewers.open_file.bind(id),
            palette + "pine",palette + "white",viewer.icon,52)
    elif o.kind in ["tape","disc"]:
        var device:String="tv" if o.kind=="tape" else "radio"
        var label:String="Play on a TV" if o.kind=="tape" else "Play on a stereo"
        _item_action(id,buttons,label,app.open.bind("send_to",{"id":id,"device":device}),U.PINE,U.WHITE,"play",52)
    elif o.kind=="photo":
        U.button(buttons,"View photo",app.open.bind("photo",{"id":id}),U.PINE,U.WHITE,"eye",52)
    elif o.kind=="code_pin":
        U.button(buttons,"Open live file",app.open_source.bind(o),U.PINE,U.WHITE,"terminal",52).name="OpenSource"
        U.wrap(U.txt(buttons,"Saves go to the project file. Moving or removing this pin leaves that file in place.",17,U.SOFT,760))
    elif file and o.get("filename","").get_extension().to_lower()=="pdf":
        U.button(buttons,"Read report",app.open.bind("reader",{"id":id}),U.PINE,U.WHITE,"file",52).name="ReadReport"
        if app.feeds.nested:
            U.button(buttons,"Reading notes",app.open.bind("report_notes",{"id":id}),U.MINT,U.PINE,"edit").name="ReportNotes"
        if OS.get_name()=="Windows":
            U.button(buttons,"Open with Windows",_open_document.bind(id),U.MINT,U.PINE,"launch")
    elif file and app.pages.has("table") and o.get("filename","").get_extension().to_lower() in ["csv","tsv"]:
        U.button(buttons,"Edit table",app.open.bind("table",{"id":id}),U.PINE,U.WHITE,"edit",52)
        U.button(buttons,"Open as text",app.open.bind("editor",{"asset":o.asset,"name":o.filename}),U.MINT,U.PINE,"terminal")
    elif file and o.get("text",false):
        U.button(buttons,"Edit in Workbench",app.open.bind("editor",{"asset":o.asset,"name":o.filename}),U.PINE,U.WHITE,"terminal",52)
    elif file and OS.get_name()=="Windows" and o.get("filename","").get_extension().to_lower() in ["pdf","docx","xlsx","pptx","odt","ods","epub"]:
        U.button(buttons,"Open with Windows",_open_document.bind(id),U.PINE,U.WHITE,"launch",52)
    elif spec.get("room",false):
        var here:bool=id==db.area
        if here:
            U.button(buttons,"Step outside",_use.bind("@exit"),U.PINE,U.WHITE,"home",52).name="UseEntrance"
        elif travel_label:
            U.button(buttons,travel_label,visit.bind(id),U.PINE,U.WHITE,"home",52).name="UseEntrance"
            if app.modules.travel.distant_entrance(id):
                U.button(buttons,"Go to entrance",app.modules.travel.visit.bind(id,false),U.FOG,U.INK,"location").name="GoThere"
        _item_action(id,buttons,"Room finishes and size",app.open.bind("customize",{"id":id}),U.MINT,U.PINE,"paint")
    elif o.kind=="computer" and on_island:
        U.button(buttons,"Computer menu" if app.modules.screens.default_app(id) else "Work here",app.open.bind("computer",{"id":id}),U.PINE,U.WHITE,"laptop",52).name="ComputerMenu"
        _item_action(id,buttons,"USB port",app.open.bind("storage",{"id":id}),U.MINT,U.PINE,"folder")
    elif o.kind=="debug_console":
        _item_action(id,buttons,"Use console",app.use.bind(id),U.PINE,U.WHITE,"terminal",52).name="UseDebugConsole"
    elif o.kind=="tuner":
        _item_action(id,buttons,"Tune Cove Radio",app.open.bind("tuner",{"id":id}),U.PINE,U.WHITE,"note",52)
    elif o.kind=="cabinet":
        _item_action(id,buttons,"Island archive",app.open.bind("archive"),U.PINE,U.WHITE,"folder",52)
    elif o.kind in ["sorter","plotter","nas","toolbox"]:
        _item_action(id,buttons,app.label_for(id),app.open.bind("machine",{"id":id}),U.PINE,U.WHITE,"settings",52)
        if o.kind!="toolbox":_item_action(id,buttons,"Manage contents",app.open.bind("storage",{"id":id}),U.MINT,U.PINE,"folder")
    elif spec.get("capacity",0)>0 and (on_island or o.kind in ["case","basket","shelf","usb"]):
        _item_action(id,buttons,"Manage contents" if o.kind!="usb" else "Open drive",app.open.bind("storage",{"id":id}),U.PINE,U.WHITE,"folder",52)
    elif (app.modules.devices.handles(id) or o.kind in ["link","fan","lamp_desk","wall_light","door","gate"]) and not o.holder:
        U.button(buttons,app.label_for(id),_use.bind(id),U.PINE,U.WHITE,"right",52)
    if file and o.get("text",false) and app.pages.has("versions"):
        U.button(buttons,"Version history",app.open.bind("versions",{"id":id}),U.FOG,U.INK,"history")
    if app.pages.has("meeting") and o.kind in ["whiteboard","meeting_tv","meeting_banner","handout"]:
        U.button(buttons,app.modules.meeting.action(o.kind),app.open.bind("meeting",{"id":id}),U.PINE,U.WHITE,"edit",52)
    if app.pages.has("board"):
        if file or o.kind=="link":_item_action(id,buttons,"Pin to research board",app.modules.board.pin_item.bind(id),U.FOG,U.INK,"pin")
        elif o.kind=="board" and on_island:U.button(buttons,"Open board",app.open.bind("board",{"id":id}),U.PINE,U.WHITE,"pin",52)
    if (o.kind=="photo" or o.kind in Props.Patterns.IDS) and app.pages.has("patterns"):
        _item_action(id,buttons,"Make a pattern" if o.kind=="photo" else "Edit pattern",app.open.bind("patterns",{"id":id}),U.MINT,U.PINE,"paint")
    if o.kind in ["keypad","keyboard"] and app.pages.has("keypad"):
        _item_action(id,buttons,"Desk keys",app.open.bind("keypad",{"id":id}),U.MINT,U.PINE,"terminal")
    if file and o.has("asset") and app.pages.has("browser"):
        _item_action(id,buttons,"Use on a website",app.open.bind("browser",{"panel":"tray","tray_file":id}),U.FOG,U.INK,"upload")
    if file and (o.kind=="photo" or o.get("text",false)):
        _item_action(id,buttons,"Attach to Codex",app.open.bind("codex_files",{"id":id}),U.MINT,U.PINE,"agent")
    if o.kind=="link" and o.holder:U.button(buttons,"Open in browser",app.open.bind("browser",{"url":o.url}),U.PINE,U.WHITE,"browser",52)
    if o.kind in ["lamp","lamp_desk","wall_light","fan"] and app.pages.has("home_assistant"):
        _item_action(id,buttons,"Home Assistant",app.open.bind("home_assistant",{"id":id}),U.MINT,U.PINE,"wifi")
    if app.modules.devices.handles(id):_item_action(id,buttons,"Device settings",app.open.bind("devices",{"id":id}),U.MINT,U.PINE,"wifi")
    var can_carry=not spec.get("segment",false) and not spec.get("room",false) and not spec.get("roof",false) and not spec.get("wall",false)
    if can_carry and not o.group:
        var pair=U.row(buttons,9)
        U.stretch(U.button(pair,"Hold" if db.hand!=id else "Free hands",_hold.bind(id) if db.hand!=id else app.equip.bind(""),U.MINT,U.PINE,"bag"))
        if not in_bag:U.stretch(U.button(pair,"Pocket",_take.bind(id,true),U.MINT,U.PINE,"download"))
        else:
            U.stretch(U.button(pair,"Move to slot",app.open.bind("pocket_slots",{"id":id}),U.MINT,U.PINE,"move",46,10,16,16)).name="MovePocket"
            U.stretch(U.button(pair,"Store in Locker",_stash.bind(id,db.LOCKER),U.FOG,U.INK,"folder",46,10,16,16)).name="StoreInLocker"
    elif o.group and o.holder in ["bag",db.LOCKER]:
        U.button(buttons,"Store group in Locker" if in_bag else "Take group to Pockets",_stash.bind(id,db.LOCKER if in_bag else "bag"),U.MINT,U.PINE,"bag")
    if spec.get("small",false) and not o.group:_item_action(id,buttons,"Send to a container or device",app.open.bind("send_to",{"id":id}),U.FOG,U.INK,"send")
    if file or o.kind=="usb":U.button(buttons,"Export a copy" if file else "Export as ZIP",_export.bind(id),U.FOG,U.INK,"upload")
    if not file and not spec.get("room",false):_item_action(id,buttons,"Customize" if o.kind!="keyboard" else "Mix keycaps",app.open.bind("customize",{"id":id}),U.FOG,U.INK,"paint")
    if on_island and o.area==db.area and not o.holder and spec.get("seat",false):U.button(buttons,"Sit here",_use.bind(id),U.FOG,U.INK,"right")
    if travel_label and not spec.get("room",false):U.button(buttons,travel_label,visit.bind(id),U.FOG,U.INK,"location").name="GoThere"
    var foot=U.row(shell,10)
    _item_action(id,foot,"Rename" if o.kind!="link" else "Edit link",app.open.bind("rename",{"id":id}),U.FOG,U.INK,"edit",51)
    if db.file_or_link(o) and not o.group:
        _item_action(id,foot,"Archive",app.modules.archive.single.bind(id),U.FOG,U.INK,"folder",51,13).name="Shelve"
    elif not db.file_or_link(o) and not o.holder and db.objects.get(o.on,o).area==db.area:
        var despawn:=U.button(foot,"Despawn",app.builder.despawn.bind(id),&"pockets.item_button",&"pockets.item_button_2","trash",51,13)
        despawn.name="Despawn"
        if spec.get("room",false):
            despawn.tooltip_text="Move room contents to Pockets → Locker. Ctrl + Z to undo."
        elif db.inside(id) or db.mounted(id):
            despawn.tooltip_text="Leave the contents on the floor. Ctrl + Z to undo."
        else:
            despawn.tooltip_text="Remove from the world. Ctrl + Z to undo."
    if not spec.get("yard",false) or db.outdoors(db.area):
        U.stretch(_item_action(id,foot,"Place" if o.holder else "Move",app.open.bind("build",{"id":id,"only":true}),U.PINE,U.WHITE,"move",51))

func _open_document(id:String):
    if OS.get_name()!="Windows":return
    var entry:Dictionary=db.objects[id]
    var name:String=entry.filename
    if name.get_extension().to_lower() not in ["pdf","docx","xlsx","pptx","odt","ods","epub"]:return
    app.service.request("info",{"asset":entry.asset},func(meta):
        if meta.has("error"):app.toast(meta.error,"help")
        elif meta.filename==name:
            var path: String = db.native.host_path(meta.path) if preload("res://desktop/platform.gd").hosted() else meta.path
            var err=OS.shell_open(path)
            if err!=OK:app.toast("Choose a corresponding default app in Windows.","help")
    )

func rename_item(params:Dictionary):
    var id:String=params.id
    var o:Dictionary=db.objects[id]
    var link:bool=o.kind=="link"
    var shell=ui.window("Edit link" if link else "Rename",552,352 if link else 257,"Use a label you’ll recognize in the world.")
    var edit=U.input(shell,"Name",db.title(id))
    edit.max_length=96
    var address:LineEdit
    if link:address=U.input(shell,"https://…",o.get("url",""))
    var submit=func():
        var changed=o.duplicate(true)
        changed.name=edit.text.strip_edges()
        if not changed.name:
            app.toast("Enter a name.","help")
            return
        if link:
            var url=address.text.strip_edges()
            if not "://" in url:url="https://"+url
            if not (url.begins_with("https://") or url.begins_with("http://")):
                app.toast("Use a web link starting with http or https.","help")
                return
            changed.url=url
        var err:String=db.change({"put":[changed]})
        if err:app.toast(err,"help")
        else:app.back()
    U.gap(shell)
    U.button(shell,"Save",submit,U.PINE,U.WHITE,"check")
    edit.text_submitted.connect(func(_s):submit.call())
    edit.select_all()
    edit.grab_focus.call_deferred()

func customize(params:Dictionary):
    var id:String=params.id
    if not db.objects.has(id):app.back.call_deferred();return
    var o:Dictionary=db.objects[id]
    var room:bool=db.spec(id).get("room",false)
    var keys:bool=o.kind=="keyboard"
    var frame=ui.window("Mix keycaps" if keys else db.title(id),573,730 if room or keys else 443,"Select a finish to apply it immediately.",true)
    if keys:
        var preview=U.sheet(frame,U.WHITE,23,8,4,0)
        _keyboard_preview(preview,o)
    else:U.texture(frame,U.Art.icon(o.kind,int(o.style)),164)
    _swatches(frame,"Cabinet" if keys else ("Exterior" if room else "Finish"),o,"style")
    if keys:
        for i in 3:_swatches(frame,["Letter keys","Modifiers","Accent keys"][i],o,["letters","modifiers","accent"][i],i)
    if room:
        _swatches(frame,"Wall panels",o,"wall_style")
        _swatches(frame,"Flooring",o,"floor_style")
        U.txt(frame,"Room size",18,U.SOFT,790)
        var row=U.row(frame,7)
        for i in 3:
            var active:bool=int(o.get("size",1))==i
            U.stretch(U.button(row,["8 × 8 m","12 × 10 m","16 × 12 m"][i],_style.bind(o,"size",i),U.PINE if active else U.FOG,U.WHITE if active else U.INK,"",42,9,13,17))
    if keys:
        var extra=U.row(frame,8)
        var corner=preload("res://keypad/layout.gd").corner_for(db,o)
        U.stretch(U.button(extra,"Workbench",app.modules.studio.activate.bind(corner,"editor"),U.MINT,U.PINE,"terminal",46,10,16,16))
        var audio=U.button(extra,"Key sounds",app.open.bind("sound_detail",{"corner":corner}),U.FOG,U.PINE,"volume",46,10,16,16)
        audio.name="MixKeyboard"
        audio.tooltip_text="Try typing sounds for "+db.projects[corner].name
        if app.pages.has("keypad"):U.stretch(U.button(extra,"Desk keys",app.open.bind("keypad",{"id":id}),U.MINT,U.PINE,"edit"))
    U.gap(frame)
    U.button(frame,"Done",app.back,U.PINE,U.WHITE,"check")

func _swatches(frame:Control,title:String,o:Dictionary,field:String,group:=-1):
    var line=U.row(frame,7)
    var label=U.txt(line,title,18,U.INK,840)
    label.custom_minimum_size.x=145.
    var index:int=int(o.get(field,o.style))
    for i in 6:
        var paint: Variant = app.build_ui.COLOURS[i] if o.kind in Props.OUTDOOR else app.build_ui.SWATCHES[i]
        var col := U.color(paint)
        if group>=0:col=Props.Kit.keycap_color(group,i)
        var chosen:bool=index==i
        var check=U.round_btn(line,"check" if chosen else "",Props.Kit.STYLES[i],_style.bind(o,field,i),46,paint,U.WHITE if col.get_luminance()<.43 else U.INK)
        check.add_theme_stylebox_override("normal",U.plate(paint,23,0,0,1,U.PINE if chosen else &"pockets.swatches_panel",3 if chosen else 1))
        if not chosen:check.icon=null

func _style(o:Dictionary,field:String,index:int):
    var edit=o.duplicate(true)
    edit[field]=index
    var updates=[edit]
    if field=="size":
        var limit:Vector2=[Vector2(4,4),Vector2(6,5),Vector2(8,6)][index]
        for item in db.objects.values():
            if item.area!=o.id or item.on or not db.spec(item.id).get("wall",false):continue
            var moved:Dictionary=item.duplicate(true)
            var forward:=Vector2.DOWN.rotated(-item.yaw)
            if absf(forward.x)>.5:moved.x=-forward.x*(limit.x-.051)
            else:moved.z=-forward.y*(limit.y-.051)
            updates.append(moved)
    var problem:String=db.change({"put":updates},true)
    if problem:app.toast(problem,"help")
    else:
        app.sound.cue("build")
        app.redraw()

func _keyboard_preview(parent:Control,o:Dictionary):
    var viewport=SubViewportContainer.new()
    viewport.custom_minimum_size=Vector2(408,196)
    viewport.stretch=true
    viewport.mouse_filter=Control.MOUSE_FILTER_IGNORE
    parent.add_child(viewport)
    var sub=SubViewport.new()
    sub.own_world_3d=true
    sub.msaa_3d=Viewport.MSAA_4X
    sub.transparent_bg=true
    viewport.add_child(sub)
    var obj:=Props.make(o.kind,o.style)
    sub.add_child(obj)
    Props.update_model(db,obj,o)
    var light=DirectionalLight3D.new()
    light.rotation_degrees=Vector3(-52.,-27.,0.)
    light.light_energy=1.16
    sub.add_child(light)
    var world=WorldEnvironment.new()
    world.environment=Environment.new()
    world.environment.background_mode=Environment.BG_COLOR
    world.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
    world.environment.ambient_light_color=Color("ffecdd")
    world.environment.ambient_light_energy=.73
    sub.add_child(world)
    var lens=Camera3D.new()
    sub.add_child(lens)
    lens.position=Vector3(.12,.86,.45)
    lens.projection=Camera3D.PROJECTION_ORTHOGONAL
    lens.size=.437
    lens.look_at(Vector3(0,.045,0))
    lens.current=true
    sub.render_target_update_mode=SubViewport.UPDATE_ONCE


