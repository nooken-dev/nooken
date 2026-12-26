extends Node
## The same objects appear in pockets, devices, on shelves and out in the
## world. No second copy is made by rearranging them.
const U=preload("res://ui/paint.gd")
const Layout=preload("res://ui/menu_layout.gd")
const AppKeys=preload("res://desktop/app_key_shortcuts.gd")
const Props=preload("res://world/props.gd")
const BarsKit=preload("res://ui/bars/kit.gd")
const STORAGE_KINDS=["usb","shelf","basket","case","tea_table","workbench","book_divider"]
const POCKET_CONTAINERS=["usb","case","basket","shelf"]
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
var clipboard=preload("res://runtime/clipboard_import.gd").new()

func setup(controller):
    app=controller;db=app.db;ui=app.ui
    app.pages.merge({"item":item,"bag":bag,"storage":storage,"search":search,"rename":rename_item,"send_to":send_to,
        "customize":customize,"import_issues":import_issues,"pocket_slots":pocket_slots})
    app.screen_change.connect(func(prev,_to):
        if prev=="storage":panes.clear())
    clipboard.setup(controller)
    app.service.inventory_changed.connect(inventory_updated)

func inventory_updated():
    if app.mode in ["bag","storage","search"] and not _refresh_scheduled:
        _refresh_scheduled=true
        _refresh.call_deferred()

func _refresh():
    _refresh_scheduled=false
    if app.mode in ["bag","storage","search"]:app.redraw()

func _inventory_window(title:String,node_name:String,wide:=false)->VBoxContainer:
    var width:=U.BOOK_WIDE_WIDTH if wide else U.BOOK_WIDTH
    var frame:VBoxContainer=ui.window(title,roundi(U.px(width)),roundi(U.px(U.BOOK_HEIGHT)))
    frame.get_parent().name=node_name
    return frame

# A queued focus request can outlive a popup when another page replaces it.
func _focus_if_open(control,hide_focus:=false):
    if is_instance_valid(control) and control.is_visible_in_tree():control.grab_focus(hide_focus)

func _link_popup_focus(frame:Control):
    var controls:=frame.find_children("*","Control",true,false).filter(func(control):
        return control.focus_mode==Control.FOCUS_ALL and (not control is BaseButton or not control.disabled))
    var first:Control=controls.front()
    var last:Control=controls.back()
    first.focus_previous=first.get_path_to(last)
    last.focus_next=last.get_path_to(first)

func _focus_popup(frame:Control,restore:Control=null):
    _link_popup_focus(frame)
    var close := frame.find_child("WindowClose",true,false)
    _focus_if_open.call_deferred(restore if restore else close,not restore)

func opens_storage(id:String)->bool:
    var item:Dictionary=db.objects[id]
    return not item.get("packed",false) and (item.kind in STORAGE_KINDS or item.kind in ["nas","sorter"] or db.spec(id).has("storage_fixture"))

func storage_import_target(id:String)->String:
    match db.objects.get(id,{}).get("kind",""):
        "","computer","tv","wall_cinema","radio","frame","wall_frame","plotter":
            return ""
    return id

func _new_list(parent:Control,cols:int,minimum:=U.TILE_MD):
    var scroll=U.scroll(parent)
    U.min_height(scroll,U.TILE_LG)
    var inset=U.pad(scroll,U.SNUG,U.SNUG)
    U.stretch(inset)
    list=U.col(inset,U.SM)
    grid=Layout.tiles(list,cols,minimum)
    _limit=cols*14
    item_buttons.clear()

func _slot_badge(tile:Button,number:String):
    var dot=U.badge(tile,number,U.FRAME_RIM,U.KEYCAP,U.MICRO)
    U.anchor(dot,Control.PRESET_TOP_RIGHT,Vector2.ZERO,Vector2(-U.px(U.XS),U.px(U.XS)))

func _open_inventory(page:String,id:String):
    # Details and contents can open one another. Return to the existing
    # window if it's still there after approaching the object.
    if app.trail:
        var previous:Array=app.trail.back()
        if previous[0]==page and previous[1].get("id","")==id:
            app.back()
            return
    app.open(page,{"id":id})

func _pocket_action(o:Dictionary)->Callable:
    if app.opens_in_default_app(o.get("filename","")):return app.open_file.bind(o.id)
    if o.kind in POCKET_CONTAINERS and opens_storage(o.id):return _open_inventory.bind("storage",o.id)
    return _open_inventory.bind("item",o.id)

func inspect_on_context(tile:Button,id:String):
    tile.focus_entered.connect(func():app.args.focus_item=id)
    tile.gui_input.connect(func(event:InputEvent):
        if not AppKeys.context_event(event):return
        tile.accept_event()
        _open_inventory("item",id))

func details_button(parent:Control,id:String)->Button:
    var label:=L10n.text("Details")+" · "+String(db.title(id))
    var button:=U.round_btn(parent,"more",label,_open_inventory.bind("item",id),U.DENSE)
    button.name="ItemDetails_"+id
    button.focus_entered.connect(func():app.args.focus_item=id)
    return button

func _tile(target:Control,o:Dictionary,special:="",height:=U.NORMAL,art_size:=U.EMBLEM):
    var belongs:bool=db.hand==o.id
    var external: bool = app.opens_in_default_app(o.get("filename", ""))
    var container:bool=o.kind in POCKET_CONTAINERS and opens_storage(o.id)
    # The secondary action is a sibling, so clicking it never arms a drag.
    var cell:=target
    if external or container:
        cell=U.stretch(U.attach(target,Control.new()))
        U.min_height(cell,height)
    var tile=U.shortcut_tile(cell,_pocket_action(o),height,belongs)
    tile.name="PocketItem_"+String(o.id).validate_node_name()
    U.stretch(tile)
    tile.tooltip_text=db.title(o.id)+"   ·   "+db.location(o.id)
    if app.mode in ["bag","storage"] and app.carry.portable(o.id):
        tile.set_meta("carry_id",o.id)
        tile.tooltip_text+=L10n.text("\nDrag to place")
    var contents=U.col(tile,U.XXS,BoxContainer.ALIGNMENT_CENTER)
    U.fill(contents,U.SNUG)
    var filename:String=db.title(o.id)
    tile.accessibility_name=filename
    if external or container:
        U.fill(tile)
        var primary:=L10n.text("Open in default app") if external else (L10n.text("Open drive") if o.kind=="usb" else L10n.text("Manage contents"))
        tile.tooltip_text+="\n"+primary+"\n"+L10n.text("Right-click or Shift + F10 for details")
        tile.accessibility_description=primary
        U.anchor(details_button(cell,o.id),Control.PRESET_TOP_LEFT,Vector2.ZERO,Vector2.ONE*U.px(U.SM))
    inspect_on_context(tile,o.id)
    U.texture(contents,U.Art.item(db,o),art_size)
    Layout.caption(tile,contents,filename,belongs).name="FileTitle"
    if special:_slot_badge(tile,special)
    item_buttons[o.id]=tile
    return tile

func bag(params:Dictionary):
    var here:bool=params.get("deliver",false)
    # The bar HUD draws Pockets in its own window, like the Menu.
    if not here and ui.bars.enabled:
        ui.bars.menu.pockets(params)
        return
    var frame=_inventory_window("Deliveries" if here else "Pockets","PocketsWindow")
    U.wrap(U.txt(frame,L10n.text("Numbered slots match the shortcuts on the island."),U.SMALL,U.SOFT,U.REGULAR))
    var tools=Layout.flow(frame)
    U.primary(tools,L10n.text("Import files"),app.import_files.bind("bag"),"download",U.TOOL).name="ImportFiles"
    var paste=U.secondary(tools,L10n.text("Paste"),clipboard.paste_here.bind({"holder":"bag","spot":{}}),"copy",U.TOOL)
    paste.name="PasteClipping"
    paste.tooltip_text=L10n.text("Paste files, a picture, text or a web link into Pockets.")
    var skipped:int=app.service.skipped_files.size()
    if skipped:
        U.secondary(tools,L10n.text("%d skipped")%skipped,app.open.bind("import_issues"),"help",U.TOOL).name="SkippedFiles"
    if not db.has_debug_console():
        U.secondary(tools,L10n.text("Replace Debug Console"),_replace_console,"terminal",U.TOOL).name="ReplaceDebugConsole"
    var toolbar=U.row(frame,U.GAP)
    search_bar=U.input(toolbar,L10n.text("Find something in your pockets"),params.get("query",""))
    U.secondary(toolbar,L10n.text("Organize"),app.open.bind("organize",{"from":"bag"}),"group",U.LARGE)
    # Keep up to ten numbered pockets in two rows whenever the sheet fits.
    _new_list(frame,maxi(3,ceili(db.pocket_slots/2.0)))
    var actions=Layout.flow(frame)
    U.secondary(actions,L10n.text("Pocket slots"),app.open.bind("pocket_slots"),"sliders",U.TOOL).name="PocketSettings"
    U.secondary(actions,L10n.text("Archive"),app.open.bind("archive"),"folder",U.TOOL).name="IslandArchive"
    U.secondary(actions,L10n.text("Locate"),app.open.bind("search"),"find",U.TOOL)
    U.secondary(actions,L10n.text("Build"),app.open.bind("build_catalog"),"build",U.TOOL)
    if db.hand:U.secondary(actions,L10n.text("Free hands"),app.equip.bind(""),"bag",U.TOOL)
    search_bar.text_changed.connect(_filter)
    search_bar.text_submitted.connect(_first.bind(false))
    _filter(search_bar.text)
    _focus_popup(frame,item_buttons.get(params.get("focus_item","")))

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
    var in_slot:bool=db.parent(id)=="bag"
    if choosing and (db.parent(id) not in ["bag",db.UNNUMBERED_POCKETS] or not db.item_available(id) or db.objects[id].group):
        app.back.call_deferred()
        return
    var help:=L10n.text("Choose how many slots to show. Using an item leaves its slot empty.")
    if choosing:
        help=L10n.text("Choose where to put ")+db.title(id)+(L10n.text(". Occupied slots swap places.") if in_slot else L10n.text(". Choose an empty slot."))
    var frame=_inventory_window(L10n.text("Move to slot") if choosing else L10n.text("Pocket slots"),"PocketSlotsWindow")
    U.wrap(U.txt(frame,help,U.SMALL,U.SOFT,U.REGULAR))
    var column=U.col(U.scroll(frame),U.MD)
    U.stretch(column,true)
    var card=U.col(U.sheet(column,U.WHITE,U.R_CARD,U.LG,U.LG),U.LG)
    if choosing:
        _choose_slot(frame,card,id)
    else:
        _slot_controls(frame,column,card,params.get("count",db.pocket_slots))
    _focus_popup(frame)

func _choose_slot(frame:Control,card:Control,id:String):
    var row=Layout.flow(card)
    row.alignment=FlowContainer.ALIGNMENT_CENTER
    var bar:Array=db.pocket_bar()
    for i in bar.size():
        var current:String=bar[i]
        var reserved:bool=current!="" and not db.item_available(current)
        var tile=U.shortcut_tile(row,_move_slot.bind(id,i),U.ROW_MD,id==current)
        U.min_width(tile,U.BADGE)
        tile.name="ChoosePocket%d"%(i+1)
        tile.disabled=reserved or (not current.is_empty() and db.parent(id)!="bag")
        tile.tooltip_text=_slot_description(current,reserved)
        tile.accessibility_name=L10n.text("Slot %d, %s")%[i+1,tile.tooltip_text] + (L10n.text(", selected") if id==current else "")
        var stack:=U.col(tile,U.XXS,BoxContainer.ALIGNMENT_CENTER)
        U.fill(stack)
        if current and not reserved:U.texture(stack,U.Art.item(db,db.objects[current]),U.ICON_XL)
        else:U.glyph(stack,"lock" if reserved else "plus",U.ICON_XL,U.SOFT if reserved else U.PINE)
        U.txt(stack,str(i+1),U.SMALL,U.ACTIVE_INK if id==current else U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
    var actions=Layout.flow(frame)
    actions.alignment=FlowContainer.ALIGNMENT_END
    U.cancel(actions,L10n.text("Cancel"),app.back)
    if db.parent(id)=="bag":
        U.secondary(actions,L10n.text("Remove from slot"),_stash.bind(id,db.UNNUMBERED_POCKETS),"bag").name="ClearPocketSlot"

func _slot_description(current:String,reserved:bool)->String:
    if reserved:return L10n.text("Reserved in another location")
    return db.title(current) if current else L10n.text("Empty slot")

func _slot_count_label(count:int)->String:
    return L10n.plural("%d pocket slot","%d pocket slots",count)%count

# Reserve all ten positions. Only the number row above the preview is interactive.
func _slot_controls(frame:Control,column:Control,card:Control,count:int):
    var choices=Layout.flow(card)
    var preview=U.col(card,U.SM)
    var heading:=U.txt(preview,"",U.SMALL,U.SOFT,U.HEAVY)
    heading.name="PocketPreviewTitle"
    var slots=Layout.flow(preview)
    var state:={"choices":[],"samples":[],"heading":heading,"plan":{},"frame":frame}
    for i in db.MAX_POCKETS:
        var n:int=i+1
        var action=U.button(choices,str(n),_preview_count.bind(state,n),U.FACE,U.INK,"",U.ACTION,U.XS)
        U.min_width(action,U.ACTION)
        action.name="PocketCount%d"%n
        state.choices.append(action)
        U.stretch(action)
        var cell:=U.stretch(U.center(slots))
        U.min_width(cell,U.ACTION)
        U.min_height(cell,U.ROW_MD)
        var sample:=U.col(cell,U.XXS)
        sample.name="PocketPreview%d"%n
        state.samples.append(sample)
    var notice=U.row(column,U.GAP)
    U.glyph(notice,"bag",U.ICON,U.PINE)
    state.note=U.wrap(U.txt(notice,"",U.SMALL,U.INK,U.REGULAR))
    var actions=Layout.flow(frame)
    actions.alignment=FlowContainer.ALIGNMENT_END
    state.cancel=U.cancel(actions,L10n.text("Cancel"),app.back,"",U.LARGE)
    state.cancel.name="CancelPocketCount"
    state.apply=U.primary(actions,L10n.text("Apply"),func(): _resize(state.plan),"check",U.LARGE)
    state.apply.name="ApplyPockets"
    _preview_count(state,count)

func _preview_count(state:Dictionary,count:int):
    var before:int=state.plan.get("pocket_slots",0)
    if before==count:return
    if before:app.args.count=count
    state.plan=db.pocket_resize(count)
    state.heading.text=L10n.text("Preview")+"  ·  "+_slot_count_label(count)
    var bar:Array=db.pocket_bar()
    # A group crossing the boundary moves together, even members below the new limit.
    for o:Dictionary in state.plan.put:bar[int(db.objects[o.id].slot)]=""
    for i in db.MAX_POCKETS:
        var n:int=i+1
        if not before or n==before or n==count:
            var choice:Button=state.choices[i]
            U.set_choice(choice,n==count,false)
            choice.accessibility_name=_slot_count_label(n) + (L10n.text(", selected") if n==count else "")
        _preview_slot(state.samples[i],n,bar[i] if i<bar.size() else "",n<=count,before>0)
    var status:=L10n.text("New slots start empty.") if count>db.pocket_slots else L10n.text("Items keep their slot numbers.")
    if state.plan.put:status=L10n.text("Items from these slots stay in Pockets.")
    if count==10:status+=" "+L10n.text("Press 0 to use slot 10.")
    state.note.text=status
    state.apply.disabled=count==db.pocket_slots
    if before:
        # Enabling Apply changes the last stop in the popup's Tab loop.
        state.cancel.focus_next=NodePath()
        _link_popup_focus(state.frame)

func _preview_slot(sample:VBoxContainer,n:int,current:String,shown:bool,animate:bool):
    var reserved:bool=current!="" and not db.item_available(current)
    var label:=_slot_description(current,reserved)
    if not animate or sample.get_meta(&"item")!=current or sample.tooltip_text!=label:
        sample.set_meta(&"item",current)
        sample.tooltip_text=label
        sample.accessibility_name=L10n.text("Slot %d, %s")%[n,label]
        U.clear(sample)
        var disc:=U.panel(sample,U.FOG,U.R_FRAME)
        U.min_width(disc,U.ACTION)
        U.min_height(disc,U.ACTION)
        if current:
            var art:=U.glyph(disc,"lock",0,U.PINE) if reserved else U.texture(disc,U.Art.item(db,db.objects[current]),0)
            U.fill(art,U.SM if reserved else U.XS)
        U.txt(sample,str(n),U.SMALL,U.SOFT,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
    if not animate:
        sample.visible=shown
        sample.set_meta(&"shown",shown)
        sample.modulate.a=float(shown)
        return
    if sample.get_meta(&"shown")==shown:return
    sample.set_meta(&"shown",shown)
    var old:Tween=sample.get_meta(&"fade") if sample.has_meta(&"fade") else null
    if old and old.is_valid():old.kill()
    sample.show()
    var opacity:=func(value:float):
        sample.modulate.a=value
        sample.visible=value>0.
    var fade:=U.motion(sample,opacity,sample.modulate.a,float(shown),.12)
    if fade:sample.set_meta(&"fade",fade)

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
    U.primary(line,L10n.text("Done"),app.back,"check")
    _focus_popup(frame)

func _first(_text:String,travel:bool):
    if not _filtered:return
    var id:String=_filtered[0].id
    if not travel:_pocket_action(_filtered[0]).call()
    elif not db.stored(id):visit(id)
    elif app.opens_in_default_app(_filtered[0].get("filename", "")):app.open_file(id)
    else:app.open("item",{"id":id})

func search(params:Dictionary):
    var frame: VBoxContainer = ui.window(L10n.text("Find a prop"), U.px(U.BOOK_WIDTH), U.px(U.BOOK_HEIGHT),
        L10n.text("Search names, kinds and places anywhere in your world."))
    frame.get_parent().name = "PropSearchWindow"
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
    var show_slots:=not searching and needle.is_empty()
    if show_slots:_render_slots()
    var first:=_filtered.size()
    var entries:Array=db.objects.values() if searching else db.pocket_items()
    for o:Dictionary in entries:
        if show_slots and o.holder=="bag":continue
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
    if not _filtered and not show_slots:
        U.txt(grid,L10n.text("No matches here."),U.BODY,U.SOFT)
        return
    for i in range(first,mini(_limit,_filtered.size())):
        var o:Dictionary=_filtered[i]
        if searching:_result(o)
        else:
            var badge:=str(int(o.slot)+1) if o.holder=="bag" else ""
            _tile(grid,o,badge)
    if _filtered.size()>_limit:
        U.button(grid,L10n.text("More…"),_more,U.MINT,U.PINE,"down",U.LARGE)

func _render_slots():
    for i in ui.quick.size():
        var id:String=ui.quick[i]
        if id and db.item_available(id):
            _filtered.append(db.objects[id])
            _tile(grid,db.objects[id],str(i+1))
            continue
        var reserved:=not id.is_empty()
        var button:=U.shortcut_tile(grid,Callable() if reserved else app.import_files.bind("bag",false,i),
            U.NORMAL,false,U.R_CONTROL,"lock" if reserved else "plus",U.SOFT if reserved else U.PINE)
        U.stretch(button)
        button.disabled=reserved
        button.tooltip_text=L10n.text("Reserved in another location") if reserved else L10n.text("Import into slot %d")%(i+1)
        button.accessibility_name=L10n.text("Pocket %d   ·   ")%(i+1)+button.tooltip_text if reserved else button.tooltip_text
        if not reserved:button.set_meta("empty_pocket",i)
        _slot_badge(button,str(i+1))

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
    if not db.item_available(holder) or not db.spec(holder).get("capacity",0):app.back.call_deferred();return
    var o:Dictionary=db.objects[holder]
    if o.kind=="case" or o.kind in Props.Interiors.DRAWERS:app.stage.open_case(holder)
    var contents:Array=db.inside(holder)
    var storage_spec:Dictionary=db.spec(holder)
    var cap:int=storage_spec.capacity
    var import_target:=storage_import_target(holder)
    var sub:=""
    match o.kind:
        "wall_cinema":sub="Insert a photo for still art or a videotape for a moving picture."
        "tv":sub="Insert a videotape to watch it on this TV."
        "radio":sub="Place a record in the stereo to listen."
        "frame","wall_frame":sub="Choose a photograph to display in this frame."
        "usb":
            sub=L10n.text("Keep island files together or export them as a ZIP.")
            if contents.any(func(item):return item.kind=="code_pin"):sub="Source pins stay here. ZIP export includes only files and bookmarks."
    if ui.bars.enabled:
        _bars_storage(o,contents,cap,sub,import_target)
        return
    var frame=_inventory_window(db.title(holder),"StorageWindow",true)
    var body:=U.scroll(frame)
    var shell:=U.stretch(U.col(body,U.MD),true)
    if sub:U.wrap(U.txt(shell,sub,U.SMALL,U.SOFT,U.REGULAR))
    if import_target:
        U.wrap(U.txt(shell,L10n.text("Choose Import files to copy from your computer. Files that don’t fit go to Pockets."),U.SMALL,U.SOFT,U.REGULAR))
    var line=Layout.flow(shell)
    U.texture(line,U.Art.icon(o.kind,int(o.style)),U.BADGE)
    U.badge(line,L10n.text("%d of %d slots")%[contents.size(),cap])
    if o.kind=="usb":
        U.secondary(line,L10n.text("Open ZIP"),app.import_files.bind(holder,true),"folder")
    if import_target:
        U.secondary(line,L10n.text("Import files"),app.import_files.bind(import_target),"download").name="ImportFiles"
    if o.kind=="usb":
        var btn=U.secondary(line,L10n.text("Export ZIP"),_export.bind(holder),"upload")
        btn.disabled=contents.all(func(item):return item.kind=="code_pin")
        if btn.disabled:btn.tooltip_text=L10n.text("A ZIP needs files or bookmarks. Source pins stay on the island.")
    var split=BoxContainer.new()
    U.separation(split,U.MD)
    U.attach(shell,split)
    U.stretch(split,true)
    item_buttons.clear()
    var eligible:Array=[]
    for obj in db.pocket_items():
        if db.accepts(holder,obj) and db.item_available(obj.id):eligible.append(obj)
    panes=[StoragePane.new(),StoragePane.new()]
    var searchable:bool=maxi(contents.size(),eligible.size())>StoragePane.PER_PAGE or params.get("Stored",{}).get("query","") or params.get("Portable",{}).get("query","")
    panes[0].render(self,split,contents,true,searchable)
    panes[1].render(self,split,eligible,false,searchable)
    # On a narrow sheet one scroll area holds both lists and their actions.
    # Measure the viewport, since the rows can give the split a wider minimum.
    var fit:=func():
        var narrow:=body.size.x<2*(U.px(U.WIDE)+U.px(U.NORMAL)+U.px(U.SM))+U.px(U.MD)
        if split.vertical==narrow:return
        split.vertical=narrow
        for pane in panes:pane.set_stacked(narrow)
    body.resized.connect(fit)
    U.watch_palette(body,fit)
    var nav=Layout.flow(shell)
    U.secondary(nav,L10n.text("Details"),_open_inventory.bind("item",holder),"more").name="StorageDetails"
    if o.kind=="usb" and app.pages.has("drawer"):U.secondary(nav,L10n.text("Project files"),app.open.bind("drawer",{"id":holder}),"folder")
    if cap>1:U.secondary(nav,L10n.text("Organize"),app.open.bind("organize",{"from":holder}),"group")
    if o.kind in ["sorter","nas","plotter"]:
        U.secondary(nav,L10n.text("Controls"),app.open.bind("machine",{"id":holder}),"settings")
    if cap==1 and contents:
        if o.kind in db.PLAYERS and contents[0].kind!="photo":U.secondary(nav,L10n.text("Play"),_play.bind(holder),"play")
        if o.kind in db.PHOTO_FRAMES and contents[0].kind=="photo":U.secondary(nav,L10n.text("View"),app.open.bind("photo",{"id":contents[0].id,"frame":holder}),"eye")
    if o.holder=="bag":
        var held:bool=db.hand==holder
        U.secondary(nav,L10n.text("Free hands") if held else L10n.text("Hold"),app.equip.bind("" if held else holder),"bag")
    U.gap(nav)
    U.primary(nav,L10n.text("Done"),app.close_all,"check")
    var restore:Control=item_buttons.get(params.get("focus_item",""))
    if params.has("transfer_focus"):
        var move:Dictionary=params.transfer_focus
        params.erase("transfer_focus")
        restore=panes[move.side].next_action(move.index)
        if not restore:restore=item_buttons.get(move.id)
    _focus_popup(frame,restore)

func _after_transfer(id:String,side:int):
    # Tab and Enter can repeat a transfer without walking the entire popup
    # again. If a filter is now empty, go back to its search field.
    var pane=panes[side]
    var focused:Control=app.get_viewport().gui_get_focus_owner()
    if focused and pane.rows.is_ancestor_of(focused):
        app.args.transfer_focus={"side":side,"index":pane.showing.find(id),"id":id}
    app.redraw()

# The same actions as the stock storage page, drawn by the bar HUD's window.
func _bars_storage(o:Dictionary,contents:Array,cap:int,sub:String,import_target:String):
    var caption:=sub
    if import_target:caption=(caption+" "+L10n.text("Choose Import files to copy from your computer. Files that don’t fit go to Pockets.")).strip_edges()
    var actions:=[["more",L10n.text("Details"),_open_inventory.bind("item",holder),"StorageOptions"]]
    var primary:=[]
    if o.kind=="usb":
        if db.objects.has(o.holder) and db.objects[o.holder].kind=="computer":actions.append(["eject",L10n.text("Eject"),_take.bind(holder,true),"EjectDrive"])
        actions.append(["fold",L10n.text("Open ZIP"),app.import_files.bind(holder,true),"OpenZip"])
        actions.append(["ext",L10n.text("Export ZIP"),_export.bind(holder),"ExportZip",contents.all(func(item):return item.kind=="code_pin")])
        if app.pages.has("drawer"):actions.append(["fold",L10n.text("Project files"),app.open.bind("drawer",{"id":holder}),"ProjectFiles"])
    if cap>1:actions.append(["layers",L10n.text("Organize"),app.open.bind("organize",{"from":holder}),"StorageOrganize"])
    if o.kind in ["sorter","nas","plotter"]:actions.append(["sl",L10n.text("Controls"),app.open.bind("machine",{"id":holder}),"MachineControls"])
    if o.holder=="bag":
        var held:bool=db.hand==holder
        actions.append(["bag",L10n.text("Free hands") if held else L10n.text("Hold"),app.equip.bind("" if held else holder),"HoldStorage"])
    if cap==1 and contents:
        if o.kind in db.PLAYERS and contents[0].kind!="photo":primary=["play",L10n.text("Play"),_play.bind(holder),"PlayStored"]
        if o.kind in db.PHOTO_FRAMES and contents[0].kind=="photo":primary=["eye",L10n.text("View"),app.open.bind("photo",{"id":contents[0].id,"frame":holder}),"ViewStored"]
        if o.kind=="computer":primary=["fold",L10n.text("Open drive"),_open_inventory.bind("storage",contents[0].id),"OpenDrive"]
    if import_target:
        if primary:actions.append(primary)
        primary=["dl",L10n.text("Import files"),app.import_files.bind(import_target),"ImportFiles"]
    var eligible:Array=[]
    for obj in db.pocket_items():
        if db.accepts(holder,obj) and db.item_available(obj.id):eligible.append(obj)
    ui.bars.menu.storage(holder,{"contents":contents,"eligible":eligible,"cap":cap,"caption":caption,"actions":actions,"primary":primary})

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
    if kind in db.PHOTO_FRAMES:
        app.close_all()
        app.toast(L10n.text("Framed ")+db.title(id),"check")
        return
    if app.mode=="storage":_after_transfer(id,1)
    else:app.close_all()
    app.toast(L10n.text("Stored in ")+db.title(into),"check")

func _take(id:String,leave:bool):
    if not db.objects.has(id):return
    app.approach(id,_pocket.bind(id,leave),Vector2.INF,-1,not leave and app.mode=="storage")

func _pocket(id:String,leave:bool):
    var msg:String=db.transfer_to_pockets(id)
    if msg:app.toast(msg,"help");return
    app.sound.cue("pickup")
    app.stage.player.gesture("pickup")
    if leave:app.close_all()
    elif app.mode=="storage":_after_transfer(id,0)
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
    if db.parent(id) not in ["bag",db.UNNUMBERED_POCKETS] or db.parent(id)==holder:return
    var problem:String=db.move_stored_group(id,holder) if db.objects[id].group else db.transfer(id,holder)
    if problem:app.toast(problem,"help");return
    db.remember()
    app.back()
    app.toast(db.title(id)+L10n.text(" · Pockets"),"bag")

func send_to(params:Dictionary):
    var id:String=params.id
    if not db.item_available(id):app.back.call_deferred();return
    var o:Dictionary=db.objects[id]
    var frame=_inventory_window(L10n.text("Send to…"),"SendToWindow")
    U.wrap(U.txt(frame,L10n.text("Choose where to move ")+db.title(id)+".",U.SMALL,U.SOFT,U.REGULAR))
    var filter:=U.input(frame,L10n.text("Find a device") if params.get("device","") else L10n.text("Find a drive, case or shelf"),params.get("query",""))
    filter.name="DestinationSearch"
    filter.accessibility_name=filter.placeholder_text
    var scroll=U.scroll(frame)
    var stack:=U.col(U.stretch(U.pad(scroll,U.XS,U.XS)),U.SM)
    var destinations:Array[Dictionary]=[]
    for target in db.objects.values():
        if not db.accepts(target.id,o) or target.id==o.holder:continue
        if not db.item_available(target.id):continue
        if db.stored(target.id) and target.kind in ["tv","wall_cinema","radio","computer","frame","wall_frame"]:continue
        if params.get("device","")=="tv":
            if target.kind not in db.TELEVISIONS:continue
        elif params.get("device","") and target.kind!=params.device:continue
        var rank:=3
        if target.holder=="bag":rank=0
        elif db.stored(target.id):rank=1
        elif db.objects.get(db.outermost(target.id),{}).get("area","")==db.area:rank=2
        destinations.append({"item":target,"rank":rank,"capacity":db.spec(target.id).capacity})
    # Put carried drives and cases before furniture across the island.
    destinations.sort_custom(func(a,b):return a.rank<b.rank if a.rank!=b.rank else a.capacity<b.capacity)
    for entry in destinations:
        var target:Dictionary=entry.item
        var plan:Dictionary=db.transfer_plan(id,target.id,true)
        var problem:String=plan.get("error","")
        var swap:bool=plan.get("put",[]).size()>1
        var panel=U.sheet(stack,U.WHITE,U.R_CARD,U.LG,U.SM)
        var row:=BoxContainer.new()
        U.attach(panel,row)
        U.separation(row,U.MD)
        var line:=U.stretch(U.row(row,U.MD))
        U.texture(line,U.Art.icon(target.kind,int(target.style)),U.BADGE)
        var labels=U.col(line,U.XXS)
        U.stretch(labels)
        U.trim(U.txt(labels,db.title(target.id),U.LEAD,U.INK,U.HEAVY)).name="DestinationTitle"
        var location:String=db.location(target.id)
        var summary:=location+"   ·   "+(L10n.text("%d of %d slots")%[db.inside(target.id).size(),entry.capacity])
        U.trim(U.txt(labels,problem if problem else summary,U.SMALL,U.SOFT,U.REGULAR))
        var label:=L10n.text("Swap") if swap else L10n.text("Store here")
        var move:=U.secondary(row,label,_insert.bind(id,target.id),"repeat" if swap else "send")
        U.min_width(move,U.WIDE)
        move.name="SendTo_"+target.id
        move.disabled=not problem.is_empty()
        move.accessibility_name=label+" · "+db.title(target.id)
        move.tooltip_text=problem if problem else move.accessibility_name+"\n"+summary
        # Under the bar HUD the whole row is the choice, not only its button.
        if ui.bars.enabled and not problem:_clickable_row(panel,_insert.bind(id,target.id))
        entry.panel=panel
        entry.row=row
        entry.terms=(db.title(target.id)+" "+db.spec(target.id).name+" "+location).to_lower()
    var fit:=func():
        var narrow:=stack.size.x<U.px(U.PICKER)+U.px(U.WIDE)+2*U.px(U.LG)+U.px(U.MD)
        for entry in destinations:entry.row.vertical=narrow
    stack.resized.connect(fit)
    U.watch_palette(stack,fit)
    var empty:=U.wrap(U.txt(stack,L10n.text("No matches") if destinations else L10n.text("Add a compatible object in the builder first."),U.BODY,U.SOFT))
    var apply_filter:=func(query:String):
        params.query=query
        var terms:=Array(query.to_lower().split(" ",false))
        var found:=false
        for entry in destinations:
            entry.panel.visible=terms.all(func(word):return word in entry.terms)
            found=found or entry.panel.visible
        empty.visible=not found
        scroll.scroll_vertical=0
    filter.text_changed.connect(apply_filter)
    filter.visible=not destinations.is_empty()
    apply_filter.call(filter.text)
    var actions:=Layout.flow(frame)
    U.cancel(actions,L10n.text("Cancel"),app.back)
    U.secondary(actions,L10n.text("Open builder"),app.open.bind("build"),"build")
    _focus_popup(frame,filter if filter.visible else null)

func _clickable_row(panel:PanelContainer,action:Callable):
    var rest:StyleBox=panel.get_theme_stylebox("panel")
    var lit:StyleBox=rest.duplicate()
    if lit is StyleBoxFlat:lit.bg_color=BarsKit.c("hover")
    panel.mouse_filter=Control.MOUSE_FILTER_STOP
    panel.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    panel.mouse_entered.connect(func():panel.add_theme_stylebox_override("panel",lit))
    panel.mouse_exited.connect(func():panel.add_theme_stylebox_override("panel",rest))
    panel.gui_input.connect(func(event:InputEvent):
        if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
            panel.accept_event()
            action.call())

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
func _on_arrival(id:String,action:Callable)->Callable:
    return app.approach.bind(id,action)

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
    var portrait := U.texture(body,U.Art.item(db,o),U.TILE_SM)
    if o.kind=="link":Props.Compass.portrait(portrait,db.link_icons,o)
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
    elif spec.name!=db.title(id):U.trim(U.txt(details,spec.name,U.SMALL,U.SOFT))
    if o.get("packed",false) and not o.holder:
        U.trim(U.txt(details,db.location(id),U.SMALL,U.SOFT,U.REGULAR))
        var actions:=Layout.flow(shell)
        U.stretch(U.primary(actions,L10n.text("Build"),app.open.bind("build",{"id":id,"only":true}),"build"))
        U.stretch(U.secondary(actions,L10n.text("Pocket"),_take.bind(id,true),"bag"))
        _focus_popup(shell)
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
    var buttons=U.col(inset,U.SM)
    var in_slot:bool=o.holder=="bag"
    var in_pockets:bool=o.holder in ["bag",db.UNNUMBERED_POCKETS]
    var on_island:bool=not db.stored(id)
    var travel_label:String=app.modules.travel.label(id)
    if file and o.get("asset",""):
        U.primary(buttons,L10n.text("Open in default app"),app.open_file.bind(id),"launch",U.LARGE).name="OpenFile"
    var viewer: Dictionary = app.plugins.file_viewers.match_file(o) if file and not app.opens_in_default_app(o.get("filename", "")) else {}
    if viewer:
        U.button(buttons,viewer.label,app.plugins.file_viewers.open_file.bind(id),
            U.FOG,U.INK,viewer.icon)
    elif o.kind in ["tape","disc"]:
        var device:String="tv" if o.kind=="tape" else "radio"
        var label:String=L10n.text("Play on a TV") if o.kind=="tape" else L10n.text("Play on a stereo")
        U.secondary(buttons,label,app.open.bind("send_to",{"id":id,"device":device}),"play")
    elif o.kind=="photo":
        U.secondary(buttons,L10n.text("View photo"),app.open.bind("photo",{"id":id}),"eye")
    elif o.kind=="code_pin":
        U.primary(buttons,L10n.text("Open live file"),app.open_source.bind(o),"terminal",U.LARGE).name="OpenSource"
        U.wrap(U.txt(buttons,L10n.text("Saves go to the project file. Moving or removing this pin leaves that file in place."),U.SMALL,U.SOFT,U.REGULAR))
    elif spec.get("room",false):
        var here:bool=id==db.area
        if here:
            U.primary(buttons,L10n.text("Step outside"),_use.bind("@exit"),"home",U.LARGE).name="UseEntrance"
        elif travel_label:
            U.primary(buttons,travel_label,visit.bind(id),"home",U.LARGE).name="UseEntrance"
            if app.modules.travel.distant_entrance(id):
                U.secondary(buttons,L10n.text("Go to entrance"),app.modules.travel.visit.bind(id,false),"location").name="GoThere"
        U.secondary(buttons,L10n.text("Room finishes and size"),_on_arrival(id,app.open.bind("customize",{"id":id})),"paint")
    elif o.kind=="computer" and on_island:
        U.primary(buttons,L10n.text("Computer menu") if app.modules.screens.default_app(id) else L10n.text("Work here"),app.open.bind("computer",{"id":id}),"laptop",U.LARGE).name="ComputerMenu"
    elif o.kind=="debug_console":
        U.primary(buttons,L10n.text("Use console"),_on_arrival(id,app.use.bind(id)),"terminal",U.LARGE).name="UseDebugConsole"
    elif o.kind=="cabinet":
        U.primary(buttons,L10n.text("Island archive"),_on_arrival(id,app.open.bind("archive")),"folder",U.LARGE)
    elif o.kind in ["sorter","plotter","nas","toolbox"]:
        U.primary(buttons,app.label_for(id),_on_arrival(id,app.open.bind("machine",{"id":id})),"settings",U.LARGE)
        if o.kind!="toolbox":U.secondary(buttons,L10n.text("Manage contents"),_on_arrival(id,app.open.bind("storage",{"id":id})),"folder")
    elif spec.get("capacity",0)>0 and (on_island or o.kind in POCKET_CONTAINERS):
        U.primary(buttons,L10n.text("Manage contents") if o.kind!="usb" else L10n.text("Open drive"),_on_arrival(id,_open_inventory.bind("storage",id)),"folder",U.LARGE).name="OpenStorage"
    elif (app.modules.devices.handles(id) or o.kind in ["link","fan","lamp_desk","wall_light","door","gate"]) and not o.holder:
        U.primary(buttons,app.label_for(id),_use.bind(id),"right",U.LARGE)
    var item_view: Dictionary = app.plugins.item_view(o.kind)
    if item_view:
        _item_action(buttons,buttons,item_view.label,app.open.bind(item_view.page,{"id":id}),item_view.icon)
    if app.pages.has("board"):
        if file or o.kind=="link":U.secondary(buttons,L10n.text("Pin to research board"),_on_arrival(id,app.modules.board.pin_item.bind(id)),"pin")
        elif o.kind=="board" and on_island:U.primary(buttons,L10n.text("Open board"),app.open.bind("board",{"id":id}),"pin",U.LARGE)
    if o.kind=="link" and o.holder:U.primary(buttons,L10n.text("Open in browser"),app.open.bind("browser",{"url":o.url}),"browser",U.LARGE)
    var action: Dictionary = app.plugins.object_action(id)
    if action.get("label",""):
        U.secondary(buttons,action.label,_on_arrival(id,app.open.bind(action.page,{"id":id})),action.icon)
    if app.modules.devices.handles(id):U.secondary(buttons,L10n.text("Device settings"),_on_arrival(id,app.open.bind("device_detail",{"id":id})),"wifi")
    var can_carry=not spec.get("segment",false) and not spec.get("room",false) and not spec.get("roof",false) and not spec.get("wall",false)
    if can_carry and not o.group:
        var pair=Layout.flow(buttons)
        U.stretch(U.secondary(pair,L10n.text("Hold") if db.hand!=id else L10n.text("Free hands"),_hold.bind(id) if db.hand!=id else app.equip.bind(""),"bag"))
        if not in_pockets:U.stretch(U.secondary(pair,L10n.text("Pocket"),_take.bind(id,true),"download"))
        else:
            U.stretch(U.secondary(pair,L10n.text("Move to slot"),app.open.bind("pocket_slots",{"id":id}),"grid")).name="MovePocket"
    elif o.group and in_pockets:
        U.button(buttons,L10n.text("Remove group from slots") if in_slot else L10n.text("Assign group to slots"),
            _stash.bind(id,db.UNNUMBERED_POCKETS if in_slot else "bag"),U.MINT,U.PINE,"bag")
    # Browsing destinations does not start a walk. _insert calls deliver
    # only after a destination is chosen and checks both ends of the trip.
    if spec.get("small",false) and not o.group:
        U.secondary(buttons,L10n.text("Send to a container or device"),app.open.bind("send_to",{"id":id}),"send").name="SendItem"
    if file or o.kind=="usb":
        var export_copy:=U.secondary(buttons,L10n.text("Export a copy") if file else L10n.text("Export as ZIP"),_export.bind(id),"upload")
        if o.kind=="usb" and db.inside(id).all(func(child):return child.kind=="code_pin"):
            export_copy.disabled=true
            export_copy.tooltip_text=L10n.text("A ZIP needs files or bookmarks. Source pins stay on the island.")
    if not file and not spec.get("room",false):U.secondary(buttons,L10n.text("Customize") if o.kind!="keyboard" else L10n.text("Mix keycaps"),_on_arrival(id,app.open.bind("customize",{"id":id})),"paint")
    if on_island and o.area==db.area and not o.holder and spec.get("seat",false):U.secondary(buttons,L10n.text("Sit here"),_use.bind(id),"right")
    if travel_label and not spec.get("room",false):U.secondary(buttons,travel_label,visit.bind(id),"location").name="GoThere"
    if ui.bars.enabled:_bars_menu_list(buttons)
    var foot=Layout.flow(shell)
    U.secondary(foot,L10n.text("Rename") if o.kind!="link" else L10n.text("Edit link"),_on_arrival(id,app.open.bind("rename",{"id":id})),"edit",U.LARGE)
    if db.file_or_link(o) and not o.group:
        U.secondary(foot,L10n.text("Archive"),_on_arrival(id,app.modules.archive.single.bind(id)),"folder",U.LARGE).name="Shelve"
    elif not db.file_or_link(o) and not o.holder and db.objects.get(o.on,o).area==db.area:
        var despawn:=U.danger(foot,L10n.text("Despawn"),app.builder.despawn.bind(id),"trash",U.LARGE)
        despawn.name="Despawn"
        if spec.get("room",false):
            despawn.tooltip_text=L10n.text("Move room contents to Pockets. Ctrl + Z to undo.")
        elif db.inside(id) or db.mounted(id):
            despawn.tooltip_text=L10n.text("Leave the contents on the floor. Ctrl + Z to undo.")
        else:
            despawn.tooltip_text=L10n.text("Remove from the world. Ctrl + Z to undo.")
    if not spec.get("yard",false) or db.outdoors(db.area):
        U.stretch(_item_action(foot,buttons,L10n.text("Place") if o.holder else L10n.text("Move"),
            _on_arrival(id,app.open.bind("build",{"id":id,"only":true})),"move"))
    _focus_popup(shell)

# Opening a drive, file or machine takes priority over moving it. Plain
# furniture has no such action, so its placement button leads instead.
func _item_action(parent:Control, actions:Control, title:String, invoke:Callable, icon:String)->Button:
    for action in actions.get_children():
        if action.get_meta(&"paint_component","")=="button.primary":
            return U.secondary(parent,title,invoke,icon,U.LARGE)
    return U.primary(parent,title,invoke,icon,U.LARGE)

## The item's actions as the bar HUD's menu list: a leading primary keeps its
## button, the rest become flat rows with the icon and a left-aligned label.
func _bars_menu_list(column:Control):
    for child in column.get_children():
        if child is Container and not child is Button:
            var at:=child.get_index()
            for b in child.get_children():
                child.remove_child(b)
                column.add_child(b)
                column.move_child(b,at)
                at+=1
                b.size_flags_horizontal=Control.SIZE_FILL
            child.queue_free()
    var density:=maxf(.01,column.get_viewport().get_final_transform().get_scale().y) if column.is_inside_tree() else 1.
    column.add_theme_constant_override(&"separation",0)
    var first:=true
    for b in column.get_children():
        if not b is Button:
            first=false
            continue
        if first and b.get_meta(&"paint_component","")=="button.primary":
            first=false
            var gap:=Control.new()
            gap.custom_minimum_size.y=BarsKit.of(8)/density
            gap.mouse_filter=Control.MOUSE_FILTER_IGNORE
            column.add_child(gap)
            column.move_child(gap,b.get_index()+1)
            continue
        first=false
        for state in ["normal","disabled"]:b.add_theme_stylebox_override(state,_row_face(Color.TRANSPARENT,density))
        for state in ["hover","focus"]:b.add_theme_stylebox_override(state,_row_face(BarsKit.c("hover"),density))
        for state in ["pressed","hover_pressed"]:b.add_theme_stylebox_override(state,_row_face(BarsKit.c("selected"),density))
        b.alignment=HORIZONTAL_ALIGNMENT_LEFT
        b.custom_minimum_size=Vector2(0,BarsKit.of(40)/density)
        b.add_theme_font_size_override(&"font_size",roundi(BarsKit.type(14)/density))
        for key:StringName in [&"font_color",&"font_hover_color",&"font_pressed_color",&"font_focus_color",&"font_hover_pressed_color"]:
            b.add_theme_color_override(key,BarsKit.c("ink"))

func _row_face(fill:Color,density:float)->StyleBoxFlat:
    var face:=StyleBoxFlat.new()
    face.bg_color=fill
    face.set_corner_radius_all(int(BarsKit.of(8)/density))
    face.content_margin_left=BarsKit.of(12)/density
    face.content_margin_right=face.content_margin_left
    return face

func rename_item(params:Dictionary):
    var id:String=params.id
    if not db.item_available(id):app.back.call_deferred();return
    var o:Dictionary=db.objects[id]
    var link:bool=o.kind=="link"
    var shell: VBoxContainer = ui.window(L10n.text("Edit link") if link else L10n.text("Rename item"),
        U.px(U.BOOK_WIDTH), 0, L10n.text("Use a label you’ll recognize in the world."))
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
    U.cancel(actions,L10n.text("Cancel"),app.back)
    U.primary(actions,L10n.text("Save"),submit,"check")
    edit.text_submitted.connect(func(_s):submit.call())
    edit.select_all()
    _focus_if_open.call_deferred(edit)

func customize(params:Dictionary):
    var id:String=params.id
    if not db.item_available(id):app.back.call_deferred();return
    var o:Dictionary=db.objects[id]
    var room:bool=db.spec(id).get("room",false)
    var keys:bool=o.kind=="keyboard"
    var window := _inventory_window(L10n.text("Mix keycaps") if keys else L10n.text("Customize"),"FinishWindow")
    Layout.hint(window,db.title(id)+L10n.text(" · Select a finish to apply it immediately."))
    var scroll := U.scroll(window)
    scroll.name = "FinishScroll"
    var frame := U.col(U.stretch(U.pad(scroll,U.XS,U.XS),true),U.LG)
    var preview := U.sheet(frame,U.WHITE,U.R_GROUP,U.MD,U.SM)
    preview.name = "FinishPreview"
    U.stretch(preview,true)
    var refresh := _keyboard_preview(preview) if keys else _item_preview(preview)
    var groups := {}
    # The cabinet finish also affects any key banks that still inherit it.
    # Keep the same controls mounted while the preview and selection change.
    var apply := func(field: String, index: int):
        if not db.item_available(id):
            app.back()
            return
        if _style(db.objects[id],field,index) and window.is_inside_tree():
            _update_finishes(db.objects[id],groups,refresh)
    var title := L10n.text("Cabinet") if keys else (L10n.text("Exterior") if room else L10n.text("Finish"))
    groups.style = _swatches(frame,title,o,"style",apply)
    if keys:
        var labels := [L10n.text("Letter keys"),L10n.text("Modifiers"),L10n.text("Accent keys")]
        for i in 3:
            var field: String = ["letters","modifiers","accent"][i]
            groups[field] = _swatches(frame,labels[i],o,field,apply,i)
    if room:
        groups.wall_style = _swatches(frame,L10n.text("Wall panels"),o,"wall_style",apply)
        groups.floor_style = _swatches(frame,L10n.text("Flooring"),o,"floor_style",apply)
        var sizes := Layout.section(frame,L10n.text("Room size"),U.SM)
        var row := Layout.flow(sizes)
        groups["size"] = {"buttons":[]}
        for i in 3:
            var size_btn := U.secondary(row,["8 × 8 m","12 × 10 m","16 × 12 m"][i],apply.bind("size",i),"",U.TOOL)
            size_btn.name = _finish_id("size",i)
            U.stretch(size_btn)
            groups["size"].buttons.append(size_btn)
    _update_finishes(o,groups,refresh)
    U.primary(Layout.decisions(window),L10n.text("Done"),app.back,"check").name = "FinishDone"
    _focus_popup(window)

func _item_preview(parent:Control) -> Callable:
    var portrait := U.texture(parent,null,U.TILE_XL)
    portrait.name = "FinishPortrait"
    U.stretch(portrait,true)
    return func(o: Dictionary):
        portrait.texture = U.Art.icon(o.kind,int(o.style))
        if o.kind=="link":Props.Compass.portrait(portrait,db.link_icons,o)

func _swatches(frame:Control,title:String,o:Dictionary,field:String,apply:Callable,group:=-1) -> Dictionary:
    var line := Layout.flow(frame,U.SM)
    var label := U.col(line,U.XXS)
    U.min_width(label,U.NORMAL)
    U.wrap(U.txt(label,title))
    var current := U.trim(U.txt(label,"",U.SMALL,U.SOFT,U.REGULAR))
    current.name = "FinishName_"+field
    var buttons: Array[Button] = []
    for i in 6:
        var paint: Variant = app.build_ui.COLOURS[i] if o.kind in Props.OUTDOOR else app.build_ui.SWATCHES[i]
        if group>=0:paint=Props.Kit.keycap_color(group,i)
        var button := U.finish_swatch(line,L10n.text(Props.Kit.STYLES[i]),paint,false,apply.bind(field,i))
        button.name = _finish_id(field,i)
        button.accessibility_description = title
        buttons.append(button)
    return {"buttons":buttons,"label":current}

func _update_finishes(o:Dictionary,groups:Dictionary,refresh:Callable) -> void:
    refresh.call(o)
    for field: String in groups:
        var row: Dictionary = groups[field]
        var selected := int(o.get(field,1 if field=="size" else o.style))
        if field != "size":
            selected = posmod(selected,Props.Kit.STYLES.size())
            row.label.text = L10n.text(Props.Kit.STYLES[selected])
        for i in row.buttons.size():
            if field == "size": U.set_choice(row.buttons[i],selected==i,false)
            else: U.set_finish_swatch(row.buttons[i],selected==i)

func _finish_id(field:String,index:int)->String:
    return "Finish_%s_%d" % [field,index]

func _style(o:Dictionary,field:String,index:int) -> bool:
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
    if problem:
        app.toast(problem,"help")
        return false
    app.sound.cue("build")
    return true

func _keyboard_preview(parent:Control) -> Callable:
    # Preserve the shape of the model when labels or screen width change.
    var aspect := AspectRatioContainer.new()
    aspect.ratio = 408. / 196.
    U.min_height(aspect,U.TILE_XL)
    U.attach(parent,aspect)
    var viewport=SubViewportContainer.new()
    viewport.stretch=true
    viewport.mouse_filter=Control.MOUSE_FILTER_IGNORE
    aspect.add_child(viewport)
    var sub=SubViewport.new()
    sub.own_world_3d=true
    sub.msaa_3d=Viewport.MSAA_4X
    sub.transparent_bg=true
    viewport.add_child(sub)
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
    var model := Node3D.new()
    sub.add_child(model)
    var render := func(): sub.render_target_update_mode = SubViewport.UPDATE_ONCE
    viewport.resized.connect(render)
    return func(o: Dictionary):
        U.clear(model)
        var obj := Props.make_item(db,o)
        model.add_child(obj)
        Props.update_model(db,obj,o)
        render.call()
