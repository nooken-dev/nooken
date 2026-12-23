extends Node
## The same objects appear in pockets, devices, on shelves and out in the
## world. No second copy is made by rearranging them.
const U=preload("res://ui/paint.gd")
const Book=preload("res://ui/menu_book.gd")
const Layout=preload("res://ui/menu_layout.gd")
const Props=preload("res://world/props.gd")
const STORAGE_KINDS=["usb","shelf","basket","case","tea_table","workbench","book_divider"]
const INVENTORY_WINDOWS=["bag","storage","pocket_slots","import_issues","send_to"]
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
const StoragePane=preload("res://ui/storage_pane.gd")
var panes:=[]
var paper=preload("res://ui/pocket_paper.gd").new()

func setup(controller):
    app=controller;db=app.db;ui=app.ui
    app.pages.merge({"item":item,"bag":bag,"storage":storage,"search":search,"rename":rename_item,"send_to":send_to,
        "customize":customize,"import_issues":import_issues,"pocket_slots":pocket_slots})
    app.screen_change.connect(func(prev,_to):
        if prev=="storage":panes.clear())
    paper.setup(controller)
    app.service.inventory_changed.connect(inventory_updated)

func inventory_updated():
    if app.mode in ["bag","storage","search"] and not _refresh_scheduled:
        _refresh_scheduled=true
        _refresh.call_deferred()

func _refresh():
    _refresh_scheduled=false
    if app.mode in ["bag","storage","search"]:app.redraw()

func _menu(title:String,subtitle:="",scrollable:=false)->VBoxContainer:
    var book:=Book.new()
    var body:=book.setup(app,title,subtitle)
    return book.scroll_page() if scrollable else body

func _inventory_window(title:String,node_name:String,wide:=false)->VBoxContainer:
    var width:=U.BOOK_WIDE_WIDTH if wide else U.BOOK_WIDTH
    var frame:VBoxContainer=ui.window(title,roundi(U.px(width)),roundi(U.px(U.BOOK_HEIGHT)))
    frame.get_parent().name=node_name
    return frame

# A queued focus request can outlive a popup when another page replaces it.
func _focus_if_open(control,hide_focus:=false):
    if is_instance_valid(control) and control.is_visible_in_tree():control.grab_focus(hide_focus)

func _focus_popup(frame:Control):
    var controls:=frame.find_children("*","Control",true,false).filter(func(control):
        return control.focus_mode==Control.FOCUS_ALL and (not control is BaseButton or not control.disabled))
    var first:Control=controls.front()
    var last:Control=controls.back()
    first.focus_previous=first.get_path_to(last)
    last.focus_next=last.get_path_to(first)
    _focus_if_open.call_deferred(frame.find_child("WindowClose",true,false),true)

func opens_storage(id:String)->bool:
    var item:Dictionary=db.objects[id]
    return not item.get("packed",false) and (item.kind in STORAGE_KINDS or item.kind in ["nas","sorter"] or db.spec(id).has("storage_fixture"))

func storage_import_target(id:String)->String:
    match db.objects.get(id,{}).get("kind",""):
        "computer":
            var drives:Array=db.inside(id)
            return drives[0].id if drives else ""
        "","tv","wall_cinema","radio","frame","wall_frame","plotter":
            return ""
    return id

func _new_list(parent:Control,cols:int):
    var scroll=U.scroll(parent)
    U.min_height(scroll,U.TILE_LG)
    var inset=U.pad(scroll,U.SNUG,U.SNUG)
    U.stretch(inset)
    list=U.col(inset,U.SM)
    grid=Layout.tiles(list,cols,U.TILE_MD)
    _limit=cols*14
    item_buttons.clear()

func _slot_badge(tile:Button,number:String):
    var dot=U.badge(tile,number,U.FRAME_RIM,U.KEYCAP,U.MICRO)
    U.anchor(dot,Control.PRESET_TOP_RIGHT,Vector2.ZERO,Vector2(-U.px(U.XS),U.px(U.XS)))

func _tile(target:Control,o:Dictionary,callback:Callable,special:="",height:=U.NORMAL,art_size:=U.EMBLEM):
    var belongs:bool=db.hand==o.id
    var tile=U.button(target,"",callback,U.FACE,U.INK,"",height,0,U.R_CONTROL)
    U.style_shortcut(tile,belongs,U.R_CONTROL)
    U.stretch(tile)
    tile.tooltip_text=db.title(o.id)+"   ·   "+db.location(o.id)
    if app.mode in ["bag","storage"] and app.carry.portable(o.id):
        tile.set_meta("carry_id",o.id)
        tile.tooltip_text+=L10n.text("\nDrag to place")
    var contents=U.col(tile,U.XXS,BoxContainer.ALIGNMENT_CENTER)
    U.fill(contents,U.SNUG)
    var filename:String=db.title(o.id)
    tile.accessibility_name=filename
    U.texture(contents,U.Art.item(db,o),art_size)
    Layout.caption(tile,contents,filename,belongs).name="FileTitle"
    if special:_slot_badge(tile,special)
    item_buttons[o.id]=tile
    return tile

func _footer(frame:Control,show_import:=true):
    var row=Layout.tiles(frame,3,U.WIDE,U.SM)
    if show_import:U.button(row,L10n.text("Import files"),app.import_files,U.ACTIVE,U.ACTIVE_INK,"download")
    U.button(row,L10n.text("Resume note") if paper.drafts.has(db.active) else L10n.text("Write a note"),app.open.bind("note"),U.FACE,U.INK,"edit").name="NewPaper"
    var paste=U.button(row,L10n.text("Paste"),paper.paste,U.FACE,U.INK,"copy")
    paste.name="PasteClipping"
    paste.tooltip_text=L10n.text("Review a picture, address or text before saving. Ctrl + V pastes directly.")
    U.button(row,L10n.text("Archive"),app.open.bind("archive"),U.FACE,U.INK,"folder").name="IslandArchive"
    U.button(row,L10n.text("Locate"),app.open.bind("search"),U.FACE,U.INK,"find")
    U.button(row,L10n.text("Build"),app.open.bind("build_catalog"),U.FACE,U.INK,"build")
    for action in row.get_children():U.stretch(action)

func bag(params:Dictionary):
    var here:bool=params.get("deliver",false)
    var locker:bool=params.get("locker",false)
    var frame=_inventory_window(L10n.text("Locker") if locker else ("Deliveries" if here else "Pockets"),"PocketsWindow")
    var caption:=L10n.text("Choose Import files to copy files into the Locker.") if locker else L10n.text("Choose Import files or an empty slot to copy from your computer. To store an item, open a chest or choose a destination in the item’s details.")
    U.wrap(U.txt(frame,caption,U.SMALL,U.SOFT,U.REGULAR))
    var tools=Layout.flow(frame)
    var used:int=db.inside(db.LOCKER if locker else "bag").size()
    U.badge(tools,L10n.text("%d items")%used if locker else L10n.text("%d of %d slots")%[used,db.pocket_slots])
    U.button(tools,L10n.text("Import files"),app.import_files.bind(db.LOCKER if locker else "bag"),U.ACTIVE,U.ACTIVE_INK,"download",U.TOOL).name="ImportFiles"
    U.button(tools,L10n.text("Open Pockets") if locker else L10n.text("Open Locker"),app.open.bind("bag",{"locker":not locker}),U.FACE,U.INK,"bag" if locker else "folder",U.TOOL).name="PocketsTab" if locker else "LockerTab"
    if not locker:
        U.button(tools,L10n.text("Outfits"),app.open.bind("style"),U.FACE,U.INK,"shirt",U.TOOL).name="PocketOutfits"
        U.button(tools,L10n.text("Add-ons"),app.open.bind("plugin_content"),U.FACE,U.INK,"group",U.TOOL).name="PocketAddons"
    if not db.has_debug_console():
        U.button(tools,L10n.text("Replace Debug Console"),_replace_console,U.ACTIVE,U.ACTIVE_INK,"terminal",U.TOOL).name="ReplaceDebugConsole"
    if not locker:U.button(tools,L10n.text("Pocket slots"),app.open.bind("pocket_slots"),U.FACE,U.INK,"sliders",U.TOOL).name="PocketSettings"
    var toolbar=U.row(frame,U.GAP)
    search_bar=U.input(toolbar,L10n.text("Search the locker") if locker else L10n.text("Find something in your pockets"),params.get("query",""))
    var skipped:int=app.service.skipped_files.size()
    if skipped:
        U.button(toolbar,L10n.text("%d skipped")%skipped,app.open.bind("import_issues"),U.ACTIVE,U.ACTIVE_INK,"help",U.TOOL).name="SkippedFiles"
    if not locker:U.button(toolbar,L10n.text("Organize"),app.open.bind("organize",{"from":"bag"}),U.FACE,U.INK,"group")
    if db.hand:U.button(toolbar,L10n.text("Free hands"),app.equip.bind(""),U.FACE,U.INK,"bag")
    _new_list(frame,5)
    _footer(frame,false)
    search_bar.text_changed.connect(_filter)
    search_bar.text_submitted.connect(_first.bind(false))
    _filter(search_bar.text)
    _focus_popup(frame)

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
    if choosing and (db.objects.get(id,{}).get("holder")!="bag" or not db.item_available(id)):
        app.back.call_deferred()
        return
    var help:String=L10n.text("Choose where to put ")+db.title(id)+L10n.text(". Occupied slots swap places.") if choosing else L10n.text("Choose how many slots to show. Using an item leaves its slot empty.")
    var frame=_inventory_window(L10n.text("Move to slot") if choosing else L10n.text("Pocket slots"),"PocketSlotsWindow")
    U.wrap(U.txt(frame,help,U.SMALL,U.SOFT,U.REGULAR))
    var panel=U.col(U.scroll(frame),U.MD)
    U.stretch(panel,true)
    _slot_controls(panel,params.get("count",db.pocket_slots),id)
    _focus_popup(frame)

func _slot_controls(panel:Control,count:int,id:String):
    var choosing:=not id.is_empty()
    var card=U.col(U.sheet(panel,U.WHITE,U.R_CARD,U.LG,U.LG),U.LG,BoxContainer.ALIGNMENT_CENTER)
    var bar:Array=db.pocket_bar()
    var plan:Dictionary=db.pocket_resize(count)
    for o:Dictionary in plan.put:bar[int(db.objects[o.id].slot)]=""
    if not choosing:
        var choices=Layout.flow(card)
        choices.alignment=FlowContainer.ALIGNMENT_CENTER
        for n in range(1,db.MAX_POCKETS+1):
            var on:bool=n==count
            var size_btn=U.button(choices,str(n),_preview.bind(panel,n),U.FACE,U.INK,"",U.ACTION,U.XS)
            U.min_width(size_btn,U.ACTION)
            U.set_choice(size_btn,on,false)
            size_btn.name="PocketCount%d"%n
            size_btn.accessibility_name=L10n.text("%d pocket slots")%n
            U.stretch(size_btn)
    var row=Layout.flow(card)
    row.alignment=FlowContainer.ALIGNMENT_CENTER
    for i in count:
        var current:String=bar[i] if i<bar.size() else ""
        var reserved:bool=current!="" and not db.item_available(current)
        var on:bool=choosing and id==current
        var circle=U.button(row,"",_move_slot.bind(id,i) if choosing else Callable(),U.FACE,U.PINE,"",U.ACTION,0,U.R_FRAME)
        U.min_width(circle,U.ACTION)
        U.style_shortcut(circle,on,U.R_FRAME)
        circle.name="ChoosePocket%d"%(i+1)
        circle.disabled=reserved
        circle.tooltip_text=L10n.text("Reserved in another location") if reserved else (db.title(current) if current else "Empty slot")
        circle.accessibility_name=L10n.text("Slot %d, %s")%[i+1,circle.tooltip_text]
        if not choosing:circle.mouse_filter=Control.MOUSE_FILTER_IGNORE
        var picture := U.texture(circle,U.Art.item(db,db.objects[current]),0) if current and not reserved else U.glyph(circle,"lock" if reserved else "plus",0,U.PINE)
        U.fill(picture,U.SNUG if current and not reserved else U.MD)
        U.anchor(U.key(circle,str(i+1),U.FRAME_RIM,U.KEYCAP),Control.PRESET_BOTTOM_RIGHT,Vector2.ZERO,Vector2(U.px(U.XS),U.px(U.XS)))
    if choosing:
        U.gap(panel)
        U.button(panel,L10n.text("Cancel"),app.back)
        return
    var moved:int=plan.put.size()
    var status:=L10n.text("New slots start empty. You can bring items back from Locker.") if count>db.pocket_slots else L10n.text("Items keep their slot numbers. Press 0 to use slot 10.")
    if moved:status=L10n.text("This moves %d %s to Locker. Nothing will be deleted.")%[moved,"item" if moved==1 else "items"]
    var notice=U.row(panel,U.GAP)
    U.glyph(notice,"folder" if moved else "bag",U.ICON,U.PINE)
    U.wrap(U.txt(notice,status,U.SMALL,U.INK,U.REGULAR))
    U.gap(panel)
    var actions=U.row(panel,U.GAP,BoxContainer.ALIGNMENT_END)
    U.button(actions,L10n.text("Cancel"),app.back)
    var apply=U.button(actions,L10n.text("Move to Locker & apply") if moved else L10n.text("Apply"),_resize.bind(plan),U.ACTIVE,U.ACTIVE_INK,"check",U.LARGE)
    apply.name="ApplyPockets"
    apply.disabled=count==db.pocket_slots

func _preview(panel:Control,count:int):
    var focus:=panel.get_viewport().gui_get_focus_owner()
    var focused:=focus!=null and panel.is_ancestor_of(focus)
    app.args.count=count
    U.clear(panel)
    _slot_controls(panel,count,"")
    if focused:panel.find_child("PocketCount%d"%count,true,false).grab_focus()

func _resize(plan:Dictionary):
    if db.pocket_resize(plan.pocket_slots)!=plan:
        app.redraw()
        app.toast(L10n.text("Your items changed. Check the new preview."),"help")
        return
    var issue:String=db.change(plan)
    if issue:app.toast(issue,"help");return
    db.remember()
    app.back()
    app.toast(L10n.text("Pocket slots   ·   %d")%db.pocket_slots,"bag")

func _move_slot(id:String,index:int):
    var plan:Dictionary=db.pocket_move(id,index)
    if plan.has("error"):app.toast(plan.error,"help");return
    var issue:String=db.change(plan,true,false,false,{"direct":true})
    if issue:app.toast(issue,"help");return
    app.back()
    app.toast(db.title(id)+L10n.text("   ·   Slot %d")%[index+1],"bag")

func import_issues(params:Dictionary):
    var items:Array=app.service.skipped_files
    if not items:app.back.call_deferred();return
    var frame=_inventory_window(L10n.text("Skipped files"),"SkippedFilesWindow")
    U.wrap(U.txt(frame,L10n.text("These items couldn’t be copied. Your original files are unchanged."),U.SMALL,U.SOFT,U.REGULAR))
    var listbox=U.col(U.scroll(frame),U.SM)
    U.stretch(listbox)
    var page:=clampi(int(params.get("page",0)),0,ceili(items.size()/48.)-1)
    var first:=page*48
    var end:=mini(items.size(),first+48)
    for i in range(first,end):
        var issue:Dictionary=items[i]
        var pair=U.col(U.sheet(listbox,U.WHITE,U.R_CONTROL,U.MD,U.SM),U.XXS)
        U.trim(U.txt(pair,issue.name,U.BODY,U.INK,U.HEAVY)).tooltip_text=issue.name
        U.wrap(U.txt(pair,issue.error,U.SMALL,U.SOFT))
    var line=U.row(frame,U.SM)
    U.round_btn(line,"left",L10n.text("Previous files"),app.open.bind("import_issues",{"page":page-1}),U.TOOL).disabled=first==0
    U.txt(line,L10n.text("%d – %d of %d")%[first+1,end,items.size()],U.SMALL)
    U.round_btn(line,"right",L10n.text("Next files"),app.open.bind("import_issues",{"page":page+1}),U.TOOL).disabled=end==items.size()
    U.gap(line)
    U.button(line,L10n.text("Clear list"),func():
        items.clear()
        app.back()
    ,U.FOG,U.INK).name="ClearSkipped"
    U.button(line,L10n.text("Done"),app.back,U.PINE,U.WHITE,"check")
    _focus_popup(frame)

func _first(_text:String,travel:bool):
    if not _filtered:return
    var id:String=_filtered[0].id
    if travel and not db.stored(id):visit(id)
    else:app.open("item",{"id":id})

func search(params:Dictionary):
    var frame=_menu(L10n.text("Find a prop"),L10n.text("Search names, kinds and places anywhere in your world."))
    search_bar=U.input(frame,L10n.text("Try photo, desk, USB or a file name"),params.get("query",""))
    var row=Layout.flow(frame,U.SNUG)
    category=params.get("category","")
    if category=="Homes" and not db.kind_available("house"):category=""
    for k in ["","Files","Computers","Devices","Homes","Storage"]:
        if k=="Homes" and not db.kind_available("house"):continue
        var on:bool=category==k
        var chip=U.button(row,k if k else L10n.text("All"),_category.bind(k),U.FACE,U.INK,"",U.TOOL)
        U.set_choice(chip,on,false)
    U.button(row,L10n.text("Launcher"),_quick_search,U.MINT,U.PINE,"find",U.TOOL).tooltip_text=L10n.text("Search apps, windows, tabs and items    ")+app.ui.key_hint("quick_find",L10n.text("Ctrl + Alt + K"))
    if db.archive:
        U.button(row,L10n.text("Archive"),_archived,U.MINT,U.PINE,"folder",U.TOOL)
    _new_list(frame,1)
    search_bar.text_changed.connect(_filter)
    search_bar.text_submitted.connect(_first.bind(true))
    _filter(search_bar.text)
    _focus_if_open.call_deferred(search_bar)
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
            if id and not db.item_available(id):
                var locked=U.button(grid,"",Callable(),U.FACE,U.SOFT,"lock",U.NORMAL,0,U.R_CONTROL)
                U.style_shortcut(locked,false,U.R_CONTROL)
                locked.disabled=true
                locked.tooltip_text=L10n.text("Reserved in another location")
                locked.accessibility_name=L10n.text("Pocket %d   ·   ")%(i+1)+locked.tooltip_text
                U.stretch(locked)
                _slot_badge(locked,str(i+1))
            elif id:
                _filtered.append(db.objects[id])
                _tile(grid,db.objects[id],app.open.bind("item",{"id":id}),str(i+1))
            else:
                var empty=U.button(grid,"",app.import_files.bind("bag",false,i),U.FACE,U.PINE,"plus",U.NORMAL,0,U.R_CONTROL)
                empty.set_meta("empty_pocket",i)
                U.style_shortcut(empty,false,U.R_CONTROL)
                empty.tooltip_text=L10n.text("Import into slot %d")%(i+1)
                empty.accessibility_name=empty.tooltip_text
                U.stretch(empty)
                _slot_badge(empty,str(i+1))
        return
    for o:Dictionary in entries:
        if not db.item_available(o.id):continue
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
        if not matches_item(o, needle):continue
        _filtered.append(o)
    if searching:
        _filtered.sort_custom(func(a,b):return _sort_order(a)<_sort_order(b))
    if not _filtered:
        U.txt(grid,L10n.text("Locker is empty.") if locker and not needle else L10n.text("No matches here."),U.BODY,U.SOFT)
        return
    for i in mini(_limit,_filtered.size()):
        var o:Dictionary=_filtered[i]
        if searching:_result(o)
        else:
            var action=app.open.bind("item",{"id":o.id})
            var quick:int=ui.quick.find(o.id)+1
            var badge: String=str(quick) if quick>0 and app.mode=="bag" else ""
            _tile(grid,o,action,badge)
    if _filtered.size()>_limit:
        U.button(grid,L10n.text("More…"),_more,U.MINT,U.PINE,"down",U.LARGE)

func matches_item(item: Dictionary, needle: String) -> bool:
    if needle.is_empty(): return true
    var label: String = db.title(item.id) + " " + db.catalog[item.kind].name + " " + item.kind + " " \
        + db.location(item.id) + " " + item.get("filename", "") + " " + db.source_name(item)
    return needle in label.to_lower()


func _more():
    _limit+=70
    _filter(search_bar.text)

func _sort_order(o:Dictionary):
    if db.file_or_link(o):return 0
    if o.kind in ["computer","house","shop","printer","tv","wall_cinema","hub","usb"]:return 1
    if o.name:return 2
    return 3

func _result(o:Dictionary):
    var result=U.sheet(grid,U.WHITE,U.R_CARD,U.GAP,U.SNUG)
    U.stretch(result)
    var row=U.row(result)
    U.texture(row,U.Art.item(db,o),U.BADGE)
    var labels=U.col(row,U.TIGHT)
    U.stretch(labels)
    U.trim(U.txt(labels,db.title(o.id),U.BODY,U.INK,U.HEAVY))
    U.trim(U.txt(labels,db.location(o.id),U.SMALL,U.SOFT,U.REGULAR))
    if o.kind=="code_pin":U.button(row,L10n.text("Open source"),app.open_source.bind(o),U.PINE,U.WHITE,"terminal")
    var travel_label:String=app.modules.travel.label(o.id)
    if travel_label:U.button(row,travel_label,visit.bind(o.id),U.MINT,U.PINE,"location")
    var button=U.round_btn(row,"right",L10n.text("Details"),app.open.bind("item",{"id":o.id}),U.ACTION,U.FOG)
    item_buttons[o.id]=button

func visit(id:String):
    await app.modules.travel.visit(id)

func storage(params:Dictionary):
    holder=params.get("id","")
    if not db.item_available(holder):app.back.call_deferred();return
    var o:Dictionary=db.objects[holder]
    if o.kind=="case" or o.kind in Props.Interiors.DRAWERS:app.stage.open_case(holder)
    var contents:Array=db.inside(holder)
    var storage_spec:Dictionary=db.spec(holder)
    var cap:int=storage_spec.capacity
    var import_target:=storage_import_target(holder)
    var sub:="Use Store here or Move to Pockets to move an item between the two lists."
    match o.kind:
        "wall_cinema":sub="Insert a photo for still art or a videotape for a moving picture."
        "tv":sub="Insert a videotape to watch it on this TV."
        "radio":sub="Place a record in the stereo to listen."
        "frame","wall_frame":sub="Choose a photograph to display in this frame."
        "usb":
            sub="Carry files between computers or export them as a ZIP."
            if contents.any(func(item):return item.kind=="code_pin"):sub="Source pins stay here. ZIP export includes only files and bookmarks."
        "computer":sub="Import files copies to the connected USB drive." if contents else "Store a USB drive here before importing files."
    var shell=_inventory_window(db.title(holder),"StorageWindow",true)
    U.wrap(U.txt(shell,sub,U.SMALL,U.SOFT,U.REGULAR))
    if import_target and o.kind!="computer":
        U.wrap(U.txt(shell,L10n.text("Choose Import files to copy from your computer. Overflow goes to Pockets, then Locker."),U.SMALL,U.SOFT,U.REGULAR))
    var line=Layout.flow(shell)
    U.texture(line,U.Art.icon(o.kind,int(o.style)),U.BADGE)
    U.badge(line,L10n.text("%d of %d slots")%[contents.size(),cap])
    if o.kind=="usb":
        if db.objects.has(o.holder) and db.objects[o.holder].kind=="computer":
            U.button(line,L10n.text("Eject"),_take.bind(holder,true),U.FOG,U.INK,"eject")
        U.button(line,L10n.text("Open ZIP"),app.import_files.bind(holder,true),U.MINT,U.PINE,"folder")
    if import_target:
        U.button(line,L10n.text("Import files"),app.import_files.bind(import_target),U.ACTIVE,U.ACTIVE_INK,"download").name="ImportFiles"
    if o.kind=="usb":
        var btn=U.button(line,L10n.text("Export ZIP"),_export.bind(holder),U.PINE,U.WHITE,"upload")
        btn.disabled=contents.all(func(item):return item.kind=="code_pin")
    var split=BoxContainer.new()
    U.separation(split,U.MD)
    U.attach(shell,split)
    U.stretch(split,true)
    var fit:=func():
        split.vertical=split.size.x<U.px(U.PICKER)*2+U.px(U.MD)
    split.resized.connect(fit)
    U.watch_palette(split,fit)
    item_buttons.clear()
    var eligible:Array=[]
    for obj in db.inside("bag"):
        if db.accepts(holder,obj) and db.item_available(obj.id):eligible.append(obj)
    panes=[StoragePane.new(),StoragePane.new()]
    panes[0].render(self,split,contents,true)
    panes[1].render(self,split,eligible,false)
    var nav=Layout.flow(shell)
    U.button(nav,L10n.text("Options"),app.open.bind("item",{"id":holder}),U.FOG,U.INK,"more")
    if o.kind=="usb" and app.pages.has("drawer"):U.button(nav,L10n.text("Project files"),app.open.bind("drawer",{"id":holder}),U.MINT,U.PINE,"folder",U.ACTION)
    if cap>1:U.button(nav,L10n.text("Organize"),app.open.bind("organize",{"from":holder}),U.MINT,U.PINE,"group")
    if o.kind in ["sorter","nas","plotter"]:
        U.button(nav,L10n.text("Controls"),app.open.bind("machine",{"id":holder}),U.MINT,U.PINE,"settings")
    if cap==1 and contents:
        if o.kind in db.PLAYERS and contents[0].kind!="photo":U.button(nav,L10n.text("Play"),_play.bind(holder),U.PINE,U.WHITE,"play")
        if o.kind in db.PHOTO_FRAMES and contents[0].kind=="photo":U.button(nav,L10n.text("View"),app.open.bind("photo",{"id":contents[0].id,"frame":holder}),U.PINE,U.WHITE,"eye")
        if o.kind=="computer":U.button(nav,L10n.text("Open drive"),app.open.bind("storage",{"id":contents[0].id}),U.PINE,U.WHITE,"folder")
    if o.holder=="bag":U.button(nav,L10n.text("Hold"),app.equip.bind(holder),U.MINT,U.PINE,"bag")
    U.button(nav,L10n.text("Done"),app.close_all,U.ACTIVE,U.ACTIVE_INK,"check")
    _focus_popup(shell)

func _play(target:String):
    app.modules.media.play(target,true)

func _insert(id:String,into:String):
    if not db.objects.has(into):return
    app.deliver(id,into,_store.bind(id,into),Vector2.INF,app.mode=="storage")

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
        app.toast(L10n.text("Framed ")+db.title(id),"check")
        return
    if app.mode=="storage":app.redraw()
    else:app.close_all()
    app.toast(L10n.text("Stored in ")+db.title(into),"check")

func _take(id:String,leave:bool):
    if not db.objects.has(id):return
    app.approach(id,_pocket.bind(id,leave),Vector2.INF,-1,not leave and app.mode=="storage")

func _pocket(id:String,leave:bool):
    var msg:String=db.transfer(id,"bag")
    if msg:app.toast(msg,"help");return
    app.sound.cue("pickup")
    app.stage.player.gesture("pickup")
    if leave:app.close_all()
    else:app.redraw()
    app.toast(db.title(id)+L10n.text(" · Pockets"),"bag")

func _export(id:String):
    var o:Dictionary=db.objects[id]
    var file:String=o.get("filename","")
    if o.kind=="usb":
        var items:Array=db.inside(id)
        if items.all(func(item):return item.kind=="code_pin"):
            app.toast(L10n.text("A ZIP needs files or bookmarks. Source pins stay on the island."),"help")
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
    if not db.item_available(id):app.back.call_deferred();return
    var o:Dictionary=db.objects[id]
    var frame=_inventory_window(L10n.text("Send to…"),"SendToWindow")
    U.wrap(U.txt(frame,L10n.text("Choose where to move ")+db.title(id)+".",U.SMALL,U.SOFT,U.REGULAR))
    var scroll=U.scroll(frame)
    var stack=U.col(scroll,U.SM)
    U.stretch(stack)
    var destinations:Array=[]
    for target in db.objects.values():
        if not db.accepts(target.id,o) or target.id==o.holder:continue
        if not db.item_available(target.id):continue
        if db.stored(target.id) and target.kind in ["tv","wall_cinema","radio","computer","frame","wall_frame"]:continue
        if params.get("device","")=="tv":
            if target.kind not in db.TELEVISIONS:continue
        elif params.get("device","") and target.kind!=params.device:continue
        destinations.append(target)
    destinations.sort_custom(func(a,b):return int(db.spec(a.id).capacity)<int(db.spec(b.id).capacity))
    for target in destinations:
        var panel=U.sheet(stack,U.WHITE,U.R_CARD,U.MD,U.SM)
        var line=U.row(panel,U.GAP)
        U.texture(line,U.Art.icon(target.kind,int(target.style)),U.BADGE)
        var labels=U.col(line,U.TIGHT)
        U.stretch(labels)
        U.trim(U.txt(labels,db.title(target.id),U.LEAD,U.INK,U.HEAVY))
        U.trim(U.txt(labels,db.location(target.id),U.SMALL,U.SOFT,U.REGULAR))
        var cap:int=db.spec(target.id).capacity
        var swap:bool=cap==1 and db.inside(target.id).size()>0
        U.button(line,L10n.text("Swap") if swap else L10n.text("Store here"),_insert.bind(id,target.id),U.PINE,U.WHITE,"right")
    if not destinations:U.wrap(U.txt(stack,L10n.text("Add a compatible object in the builder first.")))
    U.button(frame,L10n.text("Open builder"),app.open.bind("build"),U.FOG,U.INK,"build")
    _focus_popup(frame)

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
func _item_action(id:String,parent:Control,label:String,action:Callable,bg:Variant,fg:Variant,icon:String,height: StringName = U.ACTION)->Button:
    return U.button(parent,label,app.approach.bind(id,action),bg,fg,icon,height)

func item(params:Dictionary):
    var id:String=params.get("id","")
    if not db.item_available(id):app.back.call_deferred();return
    var o:Dictionary=db.objects[id]
    var spec:Dictionary=db.spec(id)
    var file:bool=spec.get("file",false)
    var shell: VBoxContainer = ui.window("File details" if file else "Item details")
    shell.get_parent().name = "FileDetails" if file else "ItemDetails"
    var header=U.sheet(shell,U.WHITE,U.R_GROUP,U.LG,U.GAP)
    var body=U.row(header,U.LG)
    U.texture(body,U.Art.item(db,o),U.TILE_SM)
    var details=U.col(body,U.HAIR)
    U.stretch(details)
    var title := U.trim(U.txt(details,db.title(id),U.HEADING,U.PINE,U.HEAVY))
    title.mouse_filter=Control.MOUSE_FILTER_PASS
    title.tooltip_text=db.title(id)
    if file:
        var filename: String = o.get("filename","")
        if filename and filename!=db.title(id):
            var name := U.trim(U.txt(details,filename,U.SMALL,U.SOFT,U.REGULAR))
            name.mouse_filter=Control.MOUSE_FILTER_PASS
            name.tooltip_text=filename
        var metadata: String = spec.name
        if o.has("bytes"):metadata += " · " + String.humanize_size(int(o.bytes))
        U.trim(U.txt(details,metadata,U.SMALL,U.SOFT,U.REGULAR))
    else:U.trim(U.txt(details,spec.name,U.SMALL,U.SOFT))
    if o.get("packed",false) and not o.holder:
        U.trim(U.txt(details,db.location(id),U.SMALL,U.SOFT,U.REGULAR))
        var actions:=Layout.flow(shell)
        U.stretch(U.button(actions,L10n.text("Build"),app.open.bind("build",{"id":id,"only":true}),U.ACTIVE,U.ACTIVE_INK,"build"))
        U.stretch(U.button(actions,L10n.text("Pocket"),_take.bind(id,true),U.FOG,U.INK,"bag"))
        return
    if not file and o.get("bytes",0)>0:U.txt(details,String.humanize_size(int(o.bytes)),U.SMALL,U.SOFT,U.REGULAR)
    elif spec.get("capacity",0):U.txt(details,L10n.text("%d of %d slots")%[db.inside(id).size(),spec.capacity],U.SMALL,U.SOFT,U.REGULAR)
    U.trim(U.txt(details,db.location(id),U.SMALL,U.SOFT,U.REGULAR))
    if o.kind=="link":U.trim(U.txt(details,o.get("url",""),U.SMALL,U.PINE,U.REGULAR))
    elif o.kind=="code_pin":
        U.trim(U.txt(details,db.projects.get(o.project,{}).get("name",L10n.text("Missing corner")),U.SMALL,U.PINE))
        var target:=U.trim(U.txt(details,o.relative,U.SMALL,U.SOFT,U.REGULAR))
        target.mouse_filter=Control.MOUSE_FILTER_PASS
        target.tooltip_text=o.relative
        U.txt(details,L10n.text("Line %d   ·   Column %d")%[o.line,o.column],U.SMALL)
    elif o.kind=="computer" and db.projects.has(o.get("project","")):U.trim(U.txt(details,db.projects[o.project].name,U.SMALL,U.PINE))
    if o.holder=="bag" and db.hand==id:U.txt(details,L10n.text("In hand"),U.SMALL,U.PINE,U.HEAVY)
    var options=U.scroll(shell)
    U.min_height(options,U.ROW_SM if file else U.TILE_LG)
    var inset=U.pad(options,U.XS,U.XS)
    U.stretch(inset)
    var buttons=U.col(inset,U.GAP)
    var in_bag:bool=o.holder=="bag"
    var on_island:bool=not db.stored(id)
    var travel_label:String=app.modules.travel.label(id)
    if file and o.get("asset",""):
        U.button(buttons,L10n.text("Open in default app"),app.open_file.bind(id),U.ACTIVE,U.ACTIVE_INK,"launch",U.LARGE).name="OpenFile"
    var viewer: Dictionary = app.plugins.file_viewers.match_file(o) if file else {}
    if viewer:
        U.button(buttons,viewer.label,app.plugins.file_viewers.open_file.bind(id),
            U.FOG,U.INK,viewer.icon)
    elif o.kind in ["tape","disc"]:
        var device:String="tv" if o.kind=="tape" else "radio"
        var label:String=L10n.text("Play on a TV") if o.kind=="tape" else L10n.text("Play on a stereo")
        _item_action(id,buttons,label,app.open.bind("send_to",{"id":id,"device":device}),U.FOG,U.INK,"play")
    elif o.kind=="photo":
        U.button(buttons,L10n.text("View photo"),app.open.bind("photo",{"id":id}),U.FOG,U.INK,"eye")
    elif o.kind=="code_pin":
        U.button(buttons,L10n.text("Open live file"),app.open_source.bind(o),U.PINE,U.WHITE,"terminal",U.LARGE).name="OpenSource"
        U.wrap(U.txt(buttons,L10n.text("Saves go to the project file. Moving or removing this pin leaves that file in place."),U.SMALL,U.SOFT,U.REGULAR))
    elif file and o.get("filename","").get_extension().to_lower()=="pdf":
        U.button(buttons,L10n.text("Read report"),app.open.bind("reader",{"id":id}),U.FOG,U.INK,"file").name="ReadReport"
        if app.feeds.nested:
            U.button(buttons,L10n.text("Reading notes"),app.open.bind("report_notes",{"id":id}),U.FOG,U.INK,"edit").name="ReportNotes"
    elif file and app.pages.has("table") and o.get("filename","").get_extension().to_lower() in ["csv","tsv"]:
        U.button(buttons,L10n.text("Edit table"),app.open.bind("table",{"id":id}),U.FOG,U.INK,"edit")
    elif spec.get("room",false):
        var here:bool=id==db.area
        if here:
            U.button(buttons,L10n.text("Step outside"),_use.bind("@exit"),U.PINE,U.WHITE,"home",U.LARGE).name="UseEntrance"
        elif travel_label:
            U.button(buttons,travel_label,visit.bind(id),U.PINE,U.WHITE,"home",U.LARGE).name="UseEntrance"
            if app.modules.travel.distant_entrance(id):
                U.button(buttons,L10n.text("Go to entrance"),app.modules.travel.visit.bind(id,false),U.FOG,U.INK,"location").name="GoThere"
        _item_action(id,buttons,L10n.text("Room finishes and size"),app.open.bind("customize",{"id":id}),U.MINT,U.PINE,"paint")
    elif o.kind=="computer" and on_island:
        U.button(buttons,L10n.text("Computer menu") if app.modules.screens.default_app(id) else L10n.text("Work here"),app.open.bind("computer",{"id":id}),U.PINE,U.WHITE,"laptop",U.LARGE).name="ComputerMenu"
        _item_action(id,buttons,L10n.text("USB port"),app.open.bind("storage",{"id":id}),U.MINT,U.PINE,"folder")
    elif o.kind=="debug_console":
        _item_action(id,buttons,L10n.text("Use console"),app.use.bind(id),U.PINE,U.WHITE,"terminal",U.LARGE).name="UseDebugConsole"
    elif o.kind=="cabinet":
        _item_action(id,buttons,L10n.text("Island archive"),app.open.bind("archive"),U.PINE,U.WHITE,"folder",U.LARGE)
    elif o.kind in ["sorter","plotter","nas","toolbox"]:
        _item_action(id,buttons,app.label_for(id),app.open.bind("machine",{"id":id}),U.PINE,U.WHITE,"settings",U.LARGE)
        if o.kind!="toolbox":_item_action(id,buttons,L10n.text("Manage contents"),app.open.bind("storage",{"id":id}),U.MINT,U.PINE,"folder")
    elif spec.get("capacity",0)>0 and (on_island or o.kind in ["case","basket","shelf","usb"]):
        _item_action(id,buttons,L10n.text("Manage contents") if o.kind!="usb" else L10n.text("Open drive"),app.open.bind("storage",{"id":id}),U.PINE,U.WHITE,"folder",U.LARGE)
    elif (app.modules.devices.handles(id) or o.kind in ["link","fan","lamp_desk","wall_light","door","gate"]) and not o.holder:
        U.button(buttons,app.label_for(id),_use.bind(id),U.PINE,U.WHITE,"right",U.LARGE)
    var item_view: Dictionary = app.plugins.item_view(o.kind)
    if item_view:
        U.button(buttons,item_view.label,app.open.bind(item_view.page,{"id":id}),U.PINE,U.WHITE,item_view.icon,U.LARGE)
    if app.pages.has("board"):
        if file or o.kind=="link":_item_action(id,buttons,L10n.text("Pin to research board"),app.modules.board.pin_item.bind(id),U.FOG,U.INK,"pin")
        elif o.kind=="board" and on_island:U.button(buttons,L10n.text("Open board"),app.open.bind("board",{"id":id}),U.PINE,U.WHITE,"pin",U.LARGE)
    if o.kind in ["keypad","keyboard"] and app.pages.has("keypad"):
        _item_action(id,buttons,L10n.text("Desk keys"),app.open.bind("keypad",{"id":id}),U.MINT,U.PINE,"terminal")
    if file and o.has("asset") and app.pages.has("browser"):
        _item_action(id,buttons,L10n.text("Use on a website"),app.open.bind("browser",{"panel":"tray","tray_file":id}),U.FOG,U.INK,"upload")
    if o.kind=="link" and o.holder:U.button(buttons,L10n.text("Open in browser"),app.open.bind("browser",{"url":o.url}),U.PINE,U.WHITE,"browser",U.LARGE)
    var action: Dictionary = app.plugins.object_action(id)
    if action.get("label",""):
        _item_action(id,buttons,action.label,app.open.bind(action.page,{"id":id}),U.MINT,U.PINE,action.icon)
    if app.modules.devices.handles(id):_item_action(id,buttons,L10n.text("Device settings"),app.open.bind("device_detail",{"id":id}),U.MINT,U.PINE,"wifi")
    var can_carry=not spec.get("segment",false) and not spec.get("room",false) and not spec.get("roof",false) and not spec.get("wall",false)
    if can_carry and not o.group:
        var pair=Layout.flow(buttons)
        U.stretch(U.button(pair,L10n.text("Hold") if db.hand!=id else L10n.text("Free hands"),_hold.bind(id) if db.hand!=id else app.equip.bind(""),U.FOG,U.INK,"bag"))
        if not in_bag:U.stretch(U.button(pair,L10n.text("Pocket"),_take.bind(id,true),U.FOG,U.INK,"download"))
        else:
            U.stretch(U.button(pair,L10n.text("Move to slot"),app.open.bind("pocket_slots",{"id":id}),U.FOG,U.INK,"move",U.TOOL)).name="MovePocket"
            U.stretch(U.button(pair,L10n.text("Store in Locker"),_stash.bind(id,db.LOCKER),U.FOG,U.INK,"folder",U.TOOL)).name="StoreInLocker"
    elif o.group and o.holder in ["bag",db.LOCKER]:
        U.button(buttons,L10n.text("Store group in Locker") if in_bag else L10n.text("Take group to Pockets"),_stash.bind(id,db.LOCKER if in_bag else "bag"),U.MINT,U.PINE,"bag")
    if spec.get("small",false) and not o.group:_item_action(id,buttons,L10n.text("Send to a container or device"),app.open.bind("send_to",{"id":id}),U.FOG,U.INK,"send")
    if file or o.kind=="usb":U.button(buttons,L10n.text("Export a copy") if file else L10n.text("Export as ZIP"),_export.bind(id),U.FOG,U.INK,"upload")
    if not file and not spec.get("room",false):_item_action(id,buttons,L10n.text("Customize") if o.kind!="keyboard" else L10n.text("Mix keycaps"),app.open.bind("customize",{"id":id}),U.FOG,U.INK,"paint")
    if on_island and o.area==db.area and not o.holder and spec.get("seat",false):U.button(buttons,L10n.text("Sit here"),_use.bind(id),U.FOG,U.INK,"right")
    if travel_label and not spec.get("room",false):U.button(buttons,travel_label,visit.bind(id),U.FOG,U.INK,"location").name="GoThere"
    var foot=Layout.flow(shell)
    _item_action(id,foot,L10n.text("Rename") if o.kind!="link" else L10n.text("Edit link"),app.open.bind("rename",{"id":id}),U.FOG,U.INK,"edit", U.LARGE)
    if db.file_or_link(o) and not o.group:
        _item_action(id,foot,L10n.text("Archive"),app.modules.archive.single.bind(id),U.FOG,U.INK,"folder", U.LARGE).name="Shelve"
    elif not db.file_or_link(o) and not o.holder and db.objects.get(o.on,o).area==db.area:
        var despawn:=U.button(foot,L10n.text("Despawn"),app.builder.despawn.bind(id),U.DANGER_FILL,U.ACTIVE_INK,"trash",U.LARGE)
        despawn.name="Despawn"
        if spec.get("room",false):
            despawn.tooltip_text=L10n.text("Move room contents to Pockets → Locker. Ctrl + Z to undo.")
        elif db.inside(id) or db.mounted(id):
            despawn.tooltip_text=L10n.text("Leave the contents on the floor. Ctrl + Z to undo.")
        else:
            despawn.tooltip_text=L10n.text("Remove from the world. Ctrl + Z to undo.")
    if not spec.get("yard",false) or db.outdoors(db.area):
        U.stretch(_item_action(id,foot,L10n.text("Place") if o.holder else L10n.text("Move"),app.open.bind("build",{"id":id,"only":true}),U.ACTIVE,U.ACTIVE_INK,"move",U.LARGE))
    _focus_popup(shell)

func rename_item(params:Dictionary):
    var id:String=params.id
    if not db.item_available(id):app.back.call_deferred();return
    var o:Dictionary=db.objects[id]
    var link:bool=o.kind=="link"
    var shell=_menu(L10n.text("Edit link") if link else L10n.text("Rename item"),L10n.text("Use a label you’ll recognize in the world."),true)
    U.txt(shell,L10n.text("Name"),U.BODY,U.INK,U.HEAVY)
    var edit=U.input(shell,L10n.text("Name"),db.title(id))
    edit.max_length=96
    var address:LineEdit
    if link:
        U.txt(shell,L10n.text("Address"),U.BODY,U.INK,U.HEAVY)
        address=U.input(shell,"https://…",o.get("url",""))
    var submit=func():
        var changed=o.duplicate(true)
        changed.name=edit.text.strip_edges()
        if not changed.name:
            app.toast(L10n.text("Enter a name."),"help")
            return
        if link:
            var url=address.text.strip_edges()
            if not "://" in url:url="https://"+url
            if not (url.begins_with("https://") or url.begins_with("http://")):
                app.toast(L10n.text("Use a web link starting with http or https."),"help")
                return
            changed.url=url
        var err:String=db.change({"put":[changed]})
        if err:app.toast(err,"help")
        else:app.back()
    var actions=Layout.flow(shell)
    U.button(actions,L10n.text("Cancel"),app.back,U.CANCEL_FILL,U.ACTIVE_INK)
    U.button(actions,L10n.text("Save"),submit,U.ACTIVE,U.ACTIVE_INK,"check")
    edit.text_submitted.connect(func(_s):submit.call())
    edit.select_all()
    _focus_if_open.call_deferred(edit)

func customize(params:Dictionary):
    var id:String=params.id
    if not db.item_available(id):app.back.call_deferred();return
    var o:Dictionary=db.objects[id]
    var room:bool=db.spec(id).get("room",false)
    var keys:bool=o.kind=="keyboard"
    var frame=_menu(L10n.text("Mix keycaps") if keys else L10n.text("Customize"),db.title(id)+L10n.text(" · Select a finish to apply it immediately."),true)
    if keys:
        var preview=U.sheet(frame,U.WHITE,U.R_GROUP,U.SM,U.XS)
        _keyboard_preview(preview,o)
    else:U.texture(frame,U.Art.icon(o.kind,int(o.style)),U.TILE_LG)
    _swatches(frame,L10n.text("Cabinet") if keys else ("Exterior" if room else "Finish"),o,"style")
    if keys:
        for i in 3:_swatches(frame,["Letter keys","Modifiers","Accent keys"][i],o,["letters","modifiers","accent"][i],i)
    if room:
        _swatches(frame,L10n.text("Wall panels"),o,"wall_style")
        _swatches(frame,L10n.text("Flooring"),o,"floor_style")
        U.txt(frame,L10n.text("Room size"),U.BODY,U.SOFT)
        var row=U.row(frame,U.SNUG)
        for i in 3:
            var active:bool=int(o.get("size",1))==i
            var size_btn=U.button(row,["8 × 8 m","12 × 10 m","16 × 12 m"][i],_style.bind(o,"size",i),U.FACE,U.INK,"",U.TOOL,U.SM)
            U.stretch(size_btn)
            U.set_choice(size_btn,active,false)
    if keys:
        var extra=Layout.flow(frame)
        var corner=preload("res://features/keypad/layout.gd").corner_for(db,o)
        var audio=U.button(extra,L10n.text("Key sounds"),app.open.bind("sound_detail",{"corner":corner}),U.FOG,U.PINE,"volume",U.TOOL)
        audio.name="MixKeyboard"
        audio.tooltip_text=L10n.text("Try desk keypad sounds for ")+db.projects[corner].name
        if app.pages.has("keypad"):U.stretch(U.button(extra,L10n.text("Desk keys"),app.open.bind("keypad",{"id":id}),U.MINT,U.PINE,"edit"))
    U.gap(frame)
    U.button(frame,L10n.text("Done"),app.back,U.ACTIVE,U.ACTIVE_INK,"check")

func _swatches(frame:Control,title:String,o:Dictionary,field:String,group:=-1):
    var line=Layout.flow(frame,U.SNUG)
    var label=U.txt(line,title)
    U.min_width(label, U.NORMAL)
    var index:int=int(o.get(field,o.style))
    for i in 6:
        var paint: Variant = app.build_ui.COLOURS[i] if o.kind in Props.OUTDOOR else app.build_ui.SWATCHES[i]
        var col := U.color(paint)
        if group>=0:col=Props.Kit.keycap_color(group,i)
        var chosen:bool=index==i
        var check=U.round_btn(line,"check" if chosen else "",Props.Kit.STYLES[i],_style.bind(o,field,i),U.ACTION,paint,U.WHITE if col.get_luminance()<.43 else U.INK)
        check.add_theme_stylebox_override("normal",U.plate(paint,U.R_GROUP,0,0,1,U.PINE if chosen else &"pockets.swatches_panel",U.RULE))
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
    var obj:=Props.make_item(db,o)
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


