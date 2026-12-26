extends RefCounted
const Streams=preload("res://world/streams/streams.gd")
const U=preload("res://ui/paint.gd")
const Layout=preload("res://ui/menu_layout.gd")
const AppKeys=preload("res://desktop/app_key_shortcuts.gd")
const HOME_PREVIEWS=preload("res://assets/art/build_homes.png")
const HOME_CELL=Vector2(176,128)
const HOME_HELP={
    "project_home":"A furnished house with a computer linked to your project.",
    "room":"Build walls and floors here. Choose the width and depth.",
    "house":"An empty cottage you can enter and furnish."
}
const INSTRUCTIONS={
    "select":"Drag open ground to select   ·   Hold Shift to extend the selection",
    "place":"Click to place   ·   R to rotate   ·   Shift for fine placement",
    "move":"Click to set it down   ·   R to rotate   ·   Esc to cancel",
    "room":"Point at clear ground to preview your room   ·   R to rotate",
    "erase":"Click to remove empty furniture or scenery",
    "paint":"Choose a swatch, then click an object to repaint it",
    "lift":"Click a prop to put it in your pockets",
    "brush":"Drag to paint   ·   Hold Shift for a rectangle",
    "scrub":"Drag across tiles to remove them"
}
const CATEGORIES=["Homes","Garden","Studio","Media","Storage","Homeware","Sets"]
const NAMES={"project_home":"Project home","station":"Workstation","atelier":"Print shop","screening":"Movie night","select":"Select","room":"Quick room","erase":"Remove","paint":"Repaint","lift":"Pocket","scrub":"Lift tiles"}
const SWATCHES=[&"catalog.furniture_finish_1", &"catalog.furniture_finish_2", &"catalog.furniture_finish_3", &"catalog.furniture_finish_4", &"catalog.furniture_finish_5", &"catalog.furniture_finish_6"]
const COLOURS=[&"catalog.outdoor_finish_1", &"catalog.outdoor_finish_2", &"catalog.outdoor_finish_3", &"catalog.outdoor_finish_4", &"catalog.outdoor_finish_5", &"catalog.outdoor_finish_6"]
var app
var b
var db
var root
var hint:Label
var hint_shell:PanelContainer
var rotation_readout:Label
var dock:Control
var buttons:={}
var scroll_position:=0
var category:=""
var pending:=false
var minimized:=false
var counter:=0
var query:=""
var find_box:LineEdit
var return_section:="Homes"
var wants_focus:=false
var list_row:HBoxContainer
var visible_choices:=[]
var pinned:Array=[]
var _catalog_grid:GridContainer
var _catalog_tabs:Dictionary={}
var _catalog_parts:VBoxContainer
var _catalog_search:LineEdit
var _catalog_empty:Label
var _catalog_terms:PackedStringArray
const SUGGEST={
    "project_home":"furnished cottage study room workspace office workshop home cinema theater project",
    "station":"computer project corner office laptop desk code",
    "atelier":"print photo workflow sorter",
    "screening":"cinema tv movie sofa",
    "room":"house home walls roof",
    "house":"home building cottage",
    "shop":"studio house building",
    "water":"brook pool stream river bridge timber crossing stepping stones estuary lagoon",
    "meadow":"pasture flowers wildflowers moss clover daisies lavender buttercups grass poppy",
    "debug_console":"terminal diagnostics logs reset fresh save",
    "studio_sign":"logo pixel design pattern brand project plaque",
    "crest_rug":"carpet paint pixel threads design pattern",
    "garden_flag":"flag banner sign logo pixel design pattern",
    "board":"notes pins research references cork board website bookmark",
    "computer":"laptop desktop pc browser codex",
    "printer":"3d machine",
    "usb":"storage flash stick drive",
    "frame":"photo picture image portrait",
    "wall_frame":"photo picture image portrait",
    "tv":"television vhs video movie",
    "wall_cinema":"television tv vhs video movie animated portrait frame photo screen gallery",
    "radio":"music audio stereo cd",
    "tuner":"music radio headphones fm station mix songs audio soundtrack playlist",
    "link":"web browser website",
    "case":"storage chest trunk",
    "shelf":"storage books",
    "display_rack":"gallery shelf shelves storage open stand display bookcase media records photo files",
    "lamp_desk":"lighting",
    "speaker":"sound audio",
    "fir":"tree",
    "rose_arch":"flowers",
    "tulips":"flowers",
    "nas":"shared network drive",
    "cabinet":"archive filing drawers restore store put away files",
    "hub":"smart light automation",
    "workbench":"computer desk table",
    "floor":"flooring tile brush"
}
func setup(controller):
    app=controller;db=app.db;b=app.builder
    pinned=db.settings.get("build_pins",[])
    app.pages["build_catalog"]=_catalog
    b.refresh.connect(queue)
    b.feedback.connect(_feedback)
    app.stage.area_changed.connect(_area_changed)

func _area_changed(previous:String,current:String):
    if db.location_of(previous)==db.location_of(current):return
    b.section=_groups().front()
    return_section=b.section
    query=""
    wants_focus=false
    minimized=false

# A location's own collection leads the catalog. Shared collections follow
# in their usual order. Empty sections disappear from both sets of tabs.
func _groups()->Array:
    var present:={"Sets":true}
    for id in _kinds():
        if db.build_kind_enabled(id):present[db.catalog[id].section]=true
    # A place with its own pack shows only that pack, and the pack shows only there.
    var own:=_own_pack()
    if own:return [own]
    var groups:=CATEGORIES.filter(func(key):return present.has(key))
    var shared_groups: Array[String] = []
    for key in db.build_collections:
        var collection:Dictionary=db.build_collections[key]
        if not present.has(key) and not collection.layouts.any(b.layouts.available):continue
        var places:Array=collection.get("locations",[])
        if key.begins_with(db.SharedObjects.PREFIX):shared_groups.append(key)
        elif not places:groups.append(key)
        elif db.catalog_location(db.area) in places:groups.push_front(key)
        elif db.location_accepts(db.area, places):groups.append(key)
    groups.append_array(shared_groups)
    return groups

func _label(group:String)->String:
    if group=="Homes" and not db.kind_available("house"):return L10n.text("Rooms")
    var collection:Dictionary=db.build_collections.get(group,{})
    var place:String=db.place_name(collection.get("place",""))
    var words:String=place if place else collection.get("name",group)
    return words if group.begins_with(db.SharedObjects.PREFIX) else L10n.text(words)

## The current place's own Builder pack, or "" when it has none.
func _own_pack()->String:
    var key:String=db.SharedObjects.PREFIX+db.location_of(db.area)
    if not db.build_collections.has(key):return ""
    for id in db.shared_objects.entries:
        if db.catalog.get(id,{}).get("section")==key and db.build_kind_enabled(id):return key
    return ""

## A place pack's sections, one per collection, in name order.
func _parts(group:String)->Array:
    var parts:=[]
    for id in db.shared_objects.entries:
        var spec:Dictionary=db.catalog.get(id,{})
        if spec.get("section")==group and spec.has("part") and spec.part not in parts and db.build_kind_enabled(id):parts.append(spec.part)
    parts.sort()
    return parts

## "Atrium office" reads as "Office" inside the Atrium tab.
func _part_label(group:String,part:String)->String:
    var head:=_label(group)+" "
    if part.length()>head.length() and part.to_lower().begins_with(head.to_lower()):
        var rest:=part.substr(head.length())
        return rest.left(1).to_upper()+rest.substr(1)
    return part

## Chips for a place pack's sections, under the tabs.
func _part_chips()->void:
    U.clear(_catalog_parts)
    var section:String=app.args.section
    var parts:=_parts(section)
    if app.args.get("part","") not in parts:app.args.part=""
    _catalog_parts.visible=parts.size()>1
    if parts.size()<2:return
    var chips:=Layout.tiles(_catalog_parts,parts.size()+1,U.NORMAL,U.SM)
    for part in [""]+parts:
        var chip:=U.secondary(chips,_part_label(section,part) if part else L10n.text("All"),_catalog_part.bind(part),"",U.TOOL)
        U.stretch(chip)
        U.set_choice(chip,part==app.args.part,false)
        chip.name="CatalogPart"+(part.validate_node_name() if part else "All")

func _catalog_part(part:String)->void:
    app.args.part=part
    _part_chips()
    _filter_catalog(_catalog_search.text)

func _kinds() -> Array:
    return U.Art.IDS + db.shared_objects.entries.keys()

func collections_changed() -> void:
    if app.mode != "build_catalog": return
    var focus: Control = app.get_viewport().gui_get_focus_owner()
    var name := focus.name if focus else &""
    var caret: int = focus.caret_column if focus is LineEdit else -1
    app.redraw()
    if name.is_empty(): return
    var target: Control = app.ui.overlay.find_child(name, true, false)
    if not target: target = app.ui.overlay.find_child("CatalogSearch", true, false)
    if target is LineEdit and caret >= 0: target.caret_column = caret
    if target: target.grab_focus()

# Pockets and Builder open the same catalog. Both building views share
# unlocked pieces, artwork, and pins.
func _catalog(params:Dictionary):
    var page: VBoxContainer = app.ui.window(L10n.text("Build catalog"), U.px(U.BOOK_WIDTH), U.px(U.BOOK_HEIGHT))
    page.get_parent().name = "BuildCatalogWindow"
    var viewport := U.scroll(page)
    viewport.name = "CatalogResults"
    U.min_height(viewport,U.TILE_LG)
    var inset := U.stretch(U.pad(viewport,U.SNUG,U.SNUG))
    var results := U.col(inset,U.MD)
    var groups:=_groups()
    if not params.get("section","") in groups:
        params.section=b.section if b.section in groups else groups.front()
    var tabs:=Layout.tiles(results,4,U.NORMAL,U.SM)
    _catalog_tabs.clear()
    for group in groups:
        var tab:=U.secondary(tabs,_label(group),_catalog_section.bind(group),"",U.TOOL)
        U.stretch(tab)
        U.set_choice(tab,group==params.section,false)
        tab.name="Catalog"+group
        _catalog_tabs[group]=tab
    _catalog_parts=U.col(results,0)
    _part_chips()
    _catalog_search=U.input(results,L10n.text("Find in %s") % _label(params.section),params.get("query",""))
    _catalog_search.name="CatalogSearch"
    _catalog_search.accessibility_name=_catalog_search.placeholder_text
    _catalog_search.text_changed.connect(_filter_catalog)
    _catalog_search.text_submitted.connect(_pick_first)
    _catalog_grid=Layout.tiles(results,5,U.TILE_MD,U.GAP)
    _catalog_empty=U.wrap(U.txt(results,L10n.text("No matching pieces. Try a shorter name."),U.BODY,U.SOFT))
    _filter_catalog(_catalog_search.text)
    var actions:=Layout.flow(page)
    U.secondary(actions,L10n.text("Layouts"),app.modules.plans.library,"grid").name="CatalogLayouts"
    U.primary(actions,L10n.text("Build tools"),app.open.bind("build"),"sliders").name="CatalogTools"

func _catalog_section(group:String):
    # Keep the same window, search field and keyboard focus while browsing.
    if group==app.args.section:return
    U.set_choice(_catalog_tabs[app.args.section],false,false)
    app.args.section=group
    app.args.part=""
    U.set_choice(_catalog_tabs[group],true,false)
    _part_chips()
    _catalog_search.placeholder_text=L10n.text("Find in %s") % _label(group)
    _catalog_search.accessibility_name=_catalog_search.placeholder_text
    _catalog_search.text=""
    _filter_catalog("")

func _pick_first(_query:String):
    if _catalog_grid.get_child_count():
        _catalog_grid.get_child(0).pressed.emit()

func _filter_catalog(words:String):
    if app.mode!="build_catalog":return
    app.args.query=words
    _catalog_terms=words.strip_edges().replace("_"," ").to_lower().split(" ",false)
    U.clear(_catalog_grid)
    visible_choices.clear()
    buttons.clear()
    _populate(_catalog_grid,app.args.section)
    _catalog_empty.visible=visible_choices.is_empty()

func _reuse(entry:Dictionary)->Callable:
    return app.open.bind("build",{"layout":entry}) if app.mode=="build_catalog" else b.reuse.bind(entry)

func _populate(choices:Control,group:String):
    if group in ["Sets","Homes","Studio"] and db.outdoors(db.area):
        _tile(choices,"project_home",L10n.text("Project home"),"shop" if b.home_plan==1 else "house")
    for section in db.build_collections:
        if group not in ["Sets",section]:continue
        for entry in db.build_collections[section].layouts:
            if not b.layouts.available(entry):continue
            _tile(choices,entry.uid,entry.name,entry.icon,_reuse(entry),int(entry.style))
    if group=="Sets":
        for entry in db.journal.layouts:
            if not b.layouts.available(entry):continue
            _tile(choices,entry.uid,entry.name,entry.icon,_reuse(entry),int(entry.style))
        _tile(choices,"station",L10n.text("Workstation"),"computer")
        _tile(choices,"atelier",L10n.text("Print shop"),"plotter")
        _tile(choices,"screening",L10n.text("Movie night"),"tv")
        _tile(choices,"room",L10n.text("Quick room"),"house")
    if group=="Homes":_tile(choices,"room",L10n.text("Quick room"),"house")
    if group=="Garden" and db.outdoors(db.area):
        _tile(choices,"water",L10n.text("Stream"),"water")
        _tile(choices,"meadow",L10n.text("Meadow"),"meadow")
    if group=="Studio":
        _tile(choices,"station",L10n.text("Workstation"),"computer")
        _tile(choices,"atelier",L10n.text("Print shop"),"plotter")
    if group=="Media":_tile(choices,"screening",L10n.text("Movie night"),"tv")
    var sheet:bool=app.mode=="build_catalog"
    var parts:={}
    for kind in _kinds():
        if kind in Streams.KINDS or not db.build_kind_enabled(kind) or db.catalog[kind].section!=group:continue
        var part:String=db.catalog[kind].get("part","")
        if sheet and app.args.get("part","") not in ["",part]:continue
        if not parts.has(part):parts[part]=[]
        parts[part].append(kind)
    var order:=parts.keys()
    order.sort()
    for part in order:
        # The dock labels each section of a place pack; the catalog has section chips.
        if part and not sheet and order.size()>1:
            var caption:=U.txt(choices,_part_label(group,part),U.SMALL,U.SOFT,U.HEAVY)
            caption.name="BuildPart"+part.validate_node_name()
        for kind in parts[part]:_tile(choices,kind,db.catalog_name(kind),kind)

func queue():
    if not pending:
        pending=true
        render.call_deferred()

func render():
    pending=false
    if app.mode!="build":return
    # The tutorial supplies the placement prompt and exit controls for one piece.
    if app.args.get("tutorial_piece",false):return
    if b.only_place and (b.mode!="move" or not b.base or not db.objects.has(b.base[0].id)):
        app.close_all()
        return
    var groups:=_groups()
    if b.section not in groups and b.section not in ["Find","Pins"]:b.section=groups.front()
    if is_instance_valid(dock) and category==b.section:scroll_position=dock.scroll_horizontal
    else:scroll_position=0
    category=b.section
    root=app.ui.action
    var focused: Control = app.get_viewport().gui_get_focus_owner()
    var finish_focus := focused.name if focused and focused.name.begins_with("BuilderFinish") else &""
    U.clear(root)
    buttons.clear()
    var head=U.sheet(root,U.PAPER,U.R_GROUP,U.MD,U.GAP)
    U.anchor(head,Control.PRESET_TOP_LEFT,Vector2(0,U.px(U.ROW_SM)),Vector2.ONE*U.px(U.XXL))
    var line=U.row(head,U.SNUG)
    U.texture(line,app.ui.badge("build"),U.ICON_HERO)
    U.txt(line,L10n.text("Builder"),U.HEADING,U.PINE,U.HEAVY)
    U.gap(line,U.SM)
    if not b.only_place:
        _icon(line,"undo",L10n.text("Undo   Ctrl + Z"),b.history.bind(true)).disabled=db.history_index(true,db.area)<0
        _icon(line,"redo",L10n.text("Redo   Ctrl + Y"),b.history.bind(false)).disabled=db.history_index(false,db.area)<0
        U.gap(line,U.SNUG)
    var step:float=b.snap_spacing()
    var fine:bool=step<b.grid_spacing()
    var grid_text:="Fine · %d cm"%roundi(step*100.) if fine else "%.2f m"%step
    var grid_btn=U.button(line,grid_text,b.cycle_grid,U.FACE,U.INK,"grid",U.TOOL)
    grid_btn.tooltip_text=L10n.text("Change snap size   G\nHold Shift for %s cm furniture placement.") % str(snappedf(b.fine_spacing()*100.,.1))
    if fine:
        grid_btn.tooltip_text=L10n.text("Furniture snaps to %d cm. Grid lines stay %d cm apart.\n")%[roundi(step*100.),roundi(b.grid_spacing()*100.)]+grid_btn.tooltip_text
    buttons.Grid=grid_btn
    if db.kind_available("roof"):
        var roof=U.button(line,L10n.text("Show roofs") if app.stage.hide_roofs else L10n.text("Hide roofs"),b.cycle_roofs,U.FOG,U.INK,"eye", U.TOOL)
        roof.tooltip_text=L10n.text("Toggle roof cutaway   H")
    if not b.only_place:
        buttons.Islands=_icon(line,"location",L10n.text("Open Travel"),app.open.bind("islands"))
    var done:=U.cancel(root,L10n.text("Cancel"),app.close_all,"close",U.HERO) if b.only_place else U.primary(root,L10n.text("Done"),app.close_all,"check",U.HERO)
    done.name="CancelPlacement" if b.only_place else "BuilderDone"
    U.anchor(done,Control.PRESET_TOP_RIGHT,Vector2(U.px(U.TILE_LG),U.px(U.HERO)),Vector2(-1,1)*U.px(U.XXL))
    var tools=U.sheet(root,U.PAPER,U.R_GROUP,U.GAP,U.GAP)
    tools.visible=not b.only_place
    U.anchor(tools,Control.PRESET_CENTER_LEFT,Vector2.ZERO,Vector2(U.px(U.XXL),-U.px(U.HERO)))
    var toolset=U.col(tools,U.SNUG)
    var select_hint := L10n.text("Select")
    var select_all_key: String = app.monitors.workspace.keys.hint("build_select_all","Ctrl + A") if app.feeds.nested else "Ctrl + A"
    if not select_all_key.is_empty():
        select_hint += "\n" + L10n.text("Select all · %s") % select_all_key
    for t in [["pointer",select_hint,"select"],["move",L10n.text("Move a selected piece · M"),"move"],["paint",L10n.text("Paint furniture and buildings"),"paint"],["bag",L10n.text("Put objects in your pockets"),"lift"],["grid",L10n.text("Lift a path or floor"),"scrub"],["trash",L10n.text("Remove scenery and empty furniture"),"erase"]]:
        var active:bool=b.mode==t[2]
        var tool=U.round_btn(toolset,t[0],t[1],b.moving if t[2]=="move" else b.choose.bind(t[2]),U.LARGE,U.ACTIVE if active else U.FACE,U.ACTIVE_INK if active else U.INK)
        U.style_shortcut(tool,active,U.R_FRAME)
        tool.disabled=t[2]=="move" and not b.selected
    if b.mode in ["place","move","brush","scrub","paint","room"]:_placement()
    var tray:PanelContainer
    dock=null
    if not b.only_place:
        tray=U.sheet(root,U.PAPER,U.R_FRAME,U.LG,U.MD)
        tray.name="BuilderTray"
        var main:=U.col(tray,U.SM)
        var tabs:=U.row(main,U.SM)
        if category=="Find":
            _icon(tabs,"back",L10n.text("Back to categories"),close_search)
            U.glyph(tabs,"find",U.ICON_LG,U.PINE)
            find_box=U.input(tabs,L10n.text("Find something to build…"),query,U.ACTION)
            find_box.text_changed.connect(_query)
            find_box.text_submitted.connect(_submit)
            if wants_focus:
                wants_focus=false
                find_box.call_deferred("grab_focus")
                find_box.call_deferred("select_all")
            U.txt(tabs,L10n.text("Enter to place   ·   Shift + F10 to pin"),U.SMALL,U.SOFT)
        else:
            var category_scroll:=U.scroll(tabs,0.,true)
            U.min_height(category_scroll,U.HERO)
            var category_row:=U.row(category_scroll,U.SM)
            category_row.size_flags_vertical=Control.SIZE_EXPAND_FILL
            for group in groups:
                var selected:bool=b.section==group
                var cat=U.button(category_row,_label(group),_pick_category.bind(group),U.FACE,U.INK,"",U.TOOL,U.SM)
                U.set_choice(cat,selected,false)
                buttons[group]=cat
                if selected:category_scroll.ensure_control_visible.call_deferred(cat)
            buttons.Catalog=_icon(tabs,"build",L10n.text("Open build catalog"),app.open.bind("build_catalog",{"section":category}))
            buttons.Find=_icon(tabs,"find",L10n.text("Search everything    Ctrl + F"),start_search)
        buttons.Pins=U.round_btn(tabs,"pin",L10n.text("Pins")+"\n"+L10n.text("Right-click a piece or press Shift + F10 to pin it."),_pick_category.bind("Pins"),U.ACTION,U.ACTIVE if category=="Pins" else U.FACE,U.ACTIVE_INK if category=="Pins" else U.INK)
        _icon(tabs,"folder",L10n.text("My layouts"),app.modules.plans.library)
        _icon(tabs,"up" if minimized else "down",L10n.text("Expand") if minimized else L10n.text("Collapse"),_collapse)
        if not minimized:
            dock=U.scroll(main,0.,true)
            U.min_height(dock,U.NORMAL)
            list_row=U.row(dock,U.SM)
            visible_choices=[]
            if category in ["Find","Pins"]:_results()
            else:_populate(list_row,category)
            dock.set_deferred("scroll_horizontal",scroll_position)
    hint_shell=U.sheet(root,&"catalog.render_panel",U.R_CARD,U.LG,U.SM)
    hint_shell.mouse_filter=Control.MOUSE_FILTER_IGNORE
    hint=U.txt(hint_shell,"",U.SMALL,U.KEYCAP)
    _fit_tray(tray,hint_shell)
    _feedback("",true)
    if b.selected and b.mode=="select":
        _selection(done,hint_shell)
        var finish_button: Button = buttons.get(finish_focus)
        if finish_button: finish_button.grab_focus.call_deferred()
    b.fingerprint=""

func _fit_tray(tray:PanelContainer,instruction:PanelContainer):
    var fit:=func():
        if not instruction.is_inside_tree():return
        var bottom:=U.px(U.XXL)
        if tray:
            # Keep the tools visible. Only the categories and pieces scroll.
            var width:=minf(root.size.x-2*bottom,9*U.px(U.NORMAL)+8*U.px(U.SM)+2*U.px(U.LG))
            U.anchor(tray,Control.PRESET_CENTER_BOTTOM,Vector2(width,0),Vector2(0,-bottom))
            bottom+=tray.size.y+U.px(U.MD)
        U.anchor(instruction,Control.PRESET_CENTER_BOTTOM,Vector2.ZERO,Vector2(0,-bottom))
    root.resized.connect(fit)
    instruction.tree_exiting.connect(func():root.resized.disconnect(fit),CONNECT_ONE_SHOT)
    if tray:tray.minimum_size_changed.connect(fit)
    U.watch_palette(instruction,fit)
    fit.call()

func _feedback(words:String,valid:bool):
    if not is_instance_valid(hint):return
    if buttons.has("PlaceHome") and is_instance_valid(buttons.PlaceHome):buttons.PlaceHome.disabled=not valid
    if is_instance_valid(rotation_readout):rotation_readout.text=_rotation_text()
    hint.text=words if words else L10n.text(INSTRUCTIONS.get(b.mode,""))
    U.font_color(hint,U.KEYCAP if valid else &"catalog.feedback_text")
    hint_shell.reset_size()
    hint_shell.position.x=roundf((app.ui.screen.size.x-hint_shell.size.x)*.5)

func _rotation_text() -> String:
    return "%d°"%roundi(rad_to_deg(b.placement_angle()))

func _icon(p:Control,key:String,tooltip:String,click:Callable)->Button:
    return U.round_btn(p,key,tooltip,click,U.ACTION,U.FACE,U.INK)
func _catalog_art(id:String,kind:String,style:int)->Texture2D:
    # The first three columns are the furnished plans. The last two
    # distinguish an in-place room from a house with a separate interior.
    if id=="room" and not db.kind_available("house"):return U.Art.icon("door",style)
    if kind.begins_with(db.SharedObjects.PREFIX):
        var shared: Texture2D = db.shared_objects.portrait(kind)
        return shared if shared else U.Art.icon("case")
    if id not in HOME_HELP:return U.Art.icon(kind,style)
    var column:int=b.home_plan if id=="project_home" else (3 if id=="room" else 4)
    var cutout:=AtlasTexture.new()
    cutout.atlas=HOME_PREVIEWS
    cutout.region=Rect2(Vector2(column,posmod(style,6))*HOME_CELL,HOME_CELL)
    cutout.filter_clip=true
    return cutout

func _tile(p:Control,id:String,label:String,k:String,action:Callable=Callable(),style:=-1):
    var sheet:bool=app.mode=="build_catalog"
    if sheet and not _matches(id,label,app.args.section,_catalog_terms):return
    var active:bool=not sheet and (id==b.kind or b.plan.get("uid","")==id) and b.mode!="move"
    if not action.is_valid():
        action=app.open.bind("build",{"kind":id,"style":b.tint,"home_plan":b.home_plan}) if sheet else b.choose.bind(id)
    var tile=U.shortcut_tile(p,action,U.NORMAL if sheet else U.TILE_MD,active)
    tile.accessibility_name=label
    if sheet:U.stretch(tile)
    else:U.min_width(tile,U.NORMAL)
    tile.gui_input.connect(_pin_event.bind(id))
    visible_choices.append(id)
    var items=U.col(tile,U.XXS,BoxContainer.ALIGNMENT_CENTER)
    U.fill(items,U.SNUG)
    U.texture(items,_catalog_art(id,k,style if style>=0 else b.tint),U.EMBLEM)
    if sheet:
        Layout.caption(tile,items,label,active).name="CatalogLabel"
    else:
        U.trim(U.txt(items,label,U.SMALL,U.ACTIVE_INK if active else U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER))
    _update_pin(tile,id)
    buttons[id]=tile

func _update_pin(tile:Button,id:String):
    var pin:Control=tile.get_node_or_null("PinnedMark")
    if id in pinned and not pin:
        pin=U.glyph(tile,"pin",U.ICON_MD,&"catalog.tile_icon",true)
        pin.name="PinnedMark"
        U.anchor(pin,Control.PRESET_TOP_RIGHT,Vector2.ZERO,Vector2(-1,1)*U.px(U.SM))
    if pin:pin.visible=id in pinned
    var action:=L10n.text("Right-click or Shift + F10 to unpin") if id in pinned else L10n.text("Right-click or Shift + F10 to pin")
    tile.accessibility_description=action
    tile.tooltip_text=tile.accessibility_name+"\n"+action
    if id in HOME_HELP:tile.tooltip_text+="\n"+L10n.text(HOME_HELP[id])

func start_search():
    if b.only_place:return
    if b.section=="Find" and is_instance_valid(find_box) and find_box.is_inside_tree():
        find_box.grab_focus()
        find_box.select_all()
        return
    if b.section!="Find":return_section=b.section
    query=""
    wants_focus=true
    _pick_category("Find")

func close_search():
    wants_focus=false
    query=""
    _pick_category(return_section)

func _query(value:String):
    query=value
    _results()
    dock.scroll_horizontal=0

func _submit(_value:String):
    if not visible_choices:return
    find_box.release_focus()
    buttons[visible_choices.front()].pressed.emit()

func _pin_event(event:InputEvent,id:String):
    if not AppKeys.context_event(event):return
    var tile:Button=buttons[id]
    tile.accept_event()
    if id in pinned:pinned.erase(id)
    else:pinned.append(id)
    db.settings.build_pins=pinned
    db.remember()
    if app.mode=="build" and category=="Pins":
        var index:=visible_choices.find(id)
        var focused:=tile.has_focus()
        _results()
        if focused:
            var target:Button=buttons.Pins if not visible_choices else buttons[visible_choices[mini(index,visible_choices.size()-1)]]
            target.grab_focus.call_deferred()
    else:_update_pin(tile,id)

func _matches(id:String,label:String,section:String,terms:PackedStringArray)->bool:
    if app.mode=="build" and category=="Pins":return id in pinned
    var collection:Dictionary=db.build_collections.get(section,{})
    var extra:String=collection.get("terms","")+" "+collection.get("search",{}).get(id,"")+" "+db.catalog.get(id,{}).get("part","")
    var haystack=(extra+" "+label+" "+id.replace("_"," ")+" "+_label(section)+" "+_search_words(id)).to_lower()
    for word in terms:
        if not haystack.contains(word):return false
    return true

func _search_words(id:String)->String:
    if id=="room" and not db.kind_available("house"):return "walls floor windows door"
    return SUGGEST.get(id,db.catalog.get(id,{}).get("search",""))

func _rank(id:String,label:String,text:String)->int:
    # Prefer the object itself ("Maker desk") over its accessories ("Desk
    # keys"). The internal name also finds older names and generic nouns.
    var title:=label.to_lower()
    var key:=id.replace("_"," ").to_lower()
    if title==text:return 0
    if title.ends_with(" "+text):return 1
    if key==text:return 2
    var word:=" "+text+" "
    if (" "+title+" ").contains(word):return 3
    if title.contains(text):return 4
    if (" "+_search_words(id)+" ").contains(word):return 5
    if (" "+key+" ").contains(word):return 6
    return 7

func _results():
    for id in visible_choices:buttons.erase(id)
    visible_choices=[]
    # Search can run before the dock is drawn, or after it closed.
    if not is_instance_valid(list_row):return
    U.clear(list_row)
    var terms:=query.strip_edges().replace("_"," ").to_lower().split(" ",false)
    var options:=[]
    var own:=_own_pack()
    for section in ([] if own else db.build_collections.keys()):
        for entry in db.build_collections[section].layouts:
            if not b.layouts.available(entry):continue
            if _matches(entry.uid,entry.name,section,terms):
                options.append([entry.uid,entry.name,entry.icon,b.reuse.bind(entry),int(entry.style)])
    for entry in ([] if own else db.journal.layouts):
        if not b.layouts.available(entry):continue
        if _matches(entry.uid,entry.name,"Sets",terms):
            options.append([entry.uid,entry.name,entry.icon,b.reuse.bind(entry),int(entry.style)])
    if not own and db.outdoors(db.area) and _matches("project_home",L10n.text("Project home"),"Homes Sets Studio",terms):
        options.append(["project_home","Project home","house",Callable(),-1])
    for id in ([] if own else ["room","station","atelier","screening"]):
        if _matches(id,NAMES[id],"Sets",terms):
            options.append([id,NAMES[id],{"room":"house","station":"computer","atelier":"plotter","screening":"tv"}[id],Callable(),-1])
    for id in _kinds():
        if not db.build_kind_enabled(id):continue
        var spec:Dictionary=db.catalog[id]
        if spec.section not in CATEGORIES and not db.build_collections.has(spec.section):continue
        if own and spec.section!=own:continue
        var words: String = db.catalog_name(id)
        if _matches(id,words,spec.section,terms):options.append([id,words,id,Callable(),-1])
    if category=="Pins":
        options.sort_custom(func(a,c):return pinned.find(a[0])<pinned.find(c[0]))
    elif not terms.is_empty():
        var text:=" ".join(terms)
        var ranks:={}
        for option in options:ranks[option[0]]=_rank(option[0],option[1],text)
        options.sort_custom(func(a,c):
            if ranks[a[0]]!=ranks[c[0]]:return ranks[a[0]]<ranks[c[0]]
            return a[1]<c[1])
    for entry in options:_tile(list_row,entry[0],entry[1],entry[2],entry[3],entry[4])
    if options.is_empty():
        U.gap(list_row,U.XXL)
        U.glyph(list_row,"pin" if category=="Pins" else "find",U.ICON_XL,U.TEAL)
        U.txt(list_row,L10n.text("Right-click a piece or press Shift + F10 to pin it.") if category=="Pins" else L10n.text("No matches here. Try a shorter name."),U.BODY,U.SOFT)

func _pick_category(next:String):
    b.section=next
    minimized=false
    b.reset()
func _collapse():
    minimized=not minimized
    queue()

func _selection(done: Control, instruction: Control) -> void:
    var id: String = b.selected[0]
    var single: bool = b.selected.size() == 1
    var title: String = db.title(id) if single else L10n.text("%d selected") % b.selected.size()
    var wrap := U.sheet(root,U.PAPER,U.R_GROUP,U.MD,U.MD)
    wrap.name = "BuilderSelection"
    var column := U.col(wrap,U.GAP)
    var header := U.row(column,U.SM)
    if single: U.texture(header,U.Art.item(db,db.objects[id]),U.BADGE)
    var label := U.trim(U.txt(header,title,U.LEAD,U.INK,U.HEAVY))
    label.name = "BuilderSelectionTitle"
    label.tooltip_text = title
    U.round_btn(header,"close",L10n.text("Clear selection"),b.reset,U.COMPACT).name = "BuilderClearSelection"

    var scroll := U.scroll(column)
    U.min_height(scroll,U.ACTION)
    var content := U.stretch(U.pad(scroll,U.XS,U.XS))
    var actions := U.col(content,U.GAP)
    _selection_swatches(actions,b.selection_finishes())
    U.button(actions,L10n.text("Move"),b.moving,U.ACTIVE,U.ACTIVE_INK,"move",U.TOOL).tooltip_text = L10n.text("Move a selected piece · M")
    if b.selected.any(func(key): return not db.file_or_link(db.objects[key])):
        var copies := Layout.flow(actions)
        U.stretch(U.button(copies,L10n.text("Copy"),b.copy_selection.bind(false),U.FACE,U.INK,"copy",U.TOOL)).tooltip_text = L10n.text("Duplicate   Ctrl + D")
        U.stretch(U.button(copies,L10n.text("Save set"),b.copy_selection.bind(true),U.FACE,U.INK,"folder",U.TOOL)).tooltip_text = L10n.text("Save a layout   Ctrl + S")
    var organize := Layout.flow(actions)
    if single:
        U.stretch(U.button(organize,L10n.text("Details"),app.open.bind("item",{"id":id}),U.FACE,U.INK,"more",U.TOOL))
    else:
        var group: String = db.objects[id].group
        var grouped: bool = not group.is_empty() and b.selected.all(func(key): return db.objects[key].group == group)
        U.stretch(U.button(organize,L10n.text("Ungroup") if grouped else L10n.text("Group"),b.make_group.bind(not grouped),U.FACE,U.INK,"group",U.TOOL))
    if b.can_pack():
        U.stretch(U.button(organize,L10n.text("Pocket"),b.store_selected,U.FACE,U.INK,"bag",U.TOOL))
    if not b.selected.any(func(key): return db.spec(key).get("file",false)):
        U.button(actions,L10n.text("Remove"),b.erase_selected,U.DANGER_FILL,U.ACTIVE_INK,"trash",U.TOOL)

    var badge: Control = root.get_parent().get_node_or_null("DebugMonitor/DebugBadge")
    var fit := func():
        if not is_instance_valid(wrap) or not wrap.is_inside_tree(): return
        var top := done.get_rect().end.y + U.px(U.MD)
        var frame := wrap.get_combined_minimum_size().y - scroll.get_combined_minimum_size().y
        var height := minf(frame + content.get_combined_minimum_size().y,instruction.position.y - top - U.px(U.MD))
        var width := U.px(U.LIMIT)
        var right := U.px(U.XXL)
        # Keep the panel usable when the minimized log is docked along this edge.
        if is_instance_valid(badge) and badge.is_visible_in_tree():
            var obstacle := badge.get_global_rect().grow(U.px(U.SM))
            if Rect2(root.size.x - right - width,top,width,height).intersects(obstacle):
                right = root.size.x - obstacle.position.x
        U.anchor(wrap,Control.PRESET_TOP_RIGHT,Vector2(width,height),Vector2(-right,top))
    root.resized.connect(fit)
    content.minimum_size_changed.connect(fit,CONNECT_DEFERRED)
    if badge:
        badge.get_parent().item_rect_changed.connect(fit,CONNECT_DEFERRED)
        badge.visibility_changed.connect(fit,CONNECT_DEFERRED)
    wrap.tree_exiting.connect(func():
        root.resized.disconnect(fit)
        if is_instance_valid(badge):
            badge.get_parent().item_rect_changed.disconnect(fit)
            badge.visibility_changed.disconnect(fit),CONNECT_ONE_SHOT)
    fit.call()

func _selection_swatches(parent: Control, pieces: Array[Dictionary]) -> void:
    if pieces.is_empty(): return
    var body := U.col(U.sheet(parent,U.WHITE,U.R_CARD,U.SM,U.SM),U.SNUG)
    var title := L10n.text("Finish") if pieces.size() == b.selected.size() else L10n.text("Finish · %d pieces") % pieces.size()
    U.txt(body,title,U.SMALL,U.INK,U.STRONG)
    var palette := Layout.flow(body,U.XS)
    var colors := COLOURS if pieces.all(func(piece): return piece.kind in b.Props.OUTDOOR) else SWATCHES
    var style := int(pieces[0].style)
    if not pieces.all(func(piece): return int(piece.style) == style): style = -1
    for i in colors.size():
        var tooltip := L10n.text("Finish %d") % (i + 1)
        var button := U.finish_swatch(palette,tooltip,colors[i],style == i,b.repaint_selection.bind(i),U.COMPACT)
        button.name = "BuilderFinish%d" % (i + 1)
        buttons[button.name] = button
func _placement():
    var wrap=U.sheet(root,U.PAPER,U.R_GROUP,U.LG,U.LG)
    var group_move:bool=b.mode=="move" and b.base.size()>1
    wrap.grow_vertical=Control.GROW_DIRECTION_BOTH
    wrap.grow_horizontal=Control.GROW_DIRECTION_BEGIN
    U.anchor(wrap,Control.PRESET_CENTER_RIGHT,Vector2(U.px(U.PICKER),0),Vector2(-U.px(U.XXL),0 if b.only_place else -U.px(U.HERO)))
    var stack=U.col(wrap,U.SM)
    var name: String = L10n.text(NAMES[b.kind]) if NAMES.has(b.kind) else db.catalog_name(b.kind)
    if not name: name = L10n.text(NAMES.get(b.mode,L10n.text("Place")))
    if b.kind=="layout":name=b.plan.name
    if b.only_place:
        U.texture(stack,U.Art.item(db,b.base[0]),U.EMBLEM)
        name=db.title(b.base[0].id)
    if group_move:name="Move %d pieces"%b.base.size()
    var title:=U.wrap(U.txt(stack,name,U.LEAD,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER))
    title.max_lines_visible=2
    title.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    title.mouse_filter=Control.MOUSE_FILTER_PASS
    title.tooltip_text=name
    if b.mode in ["move","place","room"]:
        var line=U.row(stack,U.XXS,BoxContainer.ALIGNMENT_CENTER)
        _icon(line,"left",L10n.text("Rotate left"),b.rotate.bind(false,-1.))
        rotation_readout=U.txt(line,_rotation_text(),U.BODY,U.INK,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER)
        U.min_width(rotation_readout, U.SHORT)
        _icon(line,"rotate",L10n.text("Rotate   R · Shift + R for 15°"),b.rotate)
        if b.mode=="room":
            for axis in ["width","depth"]:
                var row=U.row(stack,U.XS,BoxContainer.ALIGNMENT_CENTER)
                _icon(row,"minus",L10n.text("Smaller"),_resize.bind(axis,-1))
                var reading=U.txt(row,L10n.text("%s %d m")%["W" if axis=="width" else "D",2*(b.prefab_width if axis=="width" else b.prefab_depth)],U.SMALL,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
                U.min_width(reading, U.SHORT)
                _icon(row,"plus",L10n.text("Larger"),_resize.bind(axis,1))
            if db.outdoors(db.area):
                U.button(stack,L10n.text("Roof included") if b.prefab_roof else L10n.text("Open top"),_toggle_top,U.MINT,U.PINE,"home",U.TOOL,U.SNUG)
        elif b.kind=="layout":
            U.txt(stack,L10n.text("%d pieces")%b.plan.pieces.size(),U.SMALL,U.SOFT,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER)
            U.button(stack,L10n.text("Original finishes"),_reset_finishes,U.MINT,U.PINE,"paint",U.TOOL,U.SM)
        elif b.kind=="project_home":
            _project_plan(stack,wrap)
        elif b.kind in b.SETS:
            U.trim(U.txt(stack,db.project().name,U.CAPTION,U.PINE,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER))
        elif group_move:
            if b.tabletop_set():U.txt(stack,L10n.text("Alt · Use the ground"),U.SMALL,U.SOFT,U.STRONG,HORIZONTAL_ALIGNMENT_CENTER)
        elif db.catalog[b.kind].get("small",false):
            var z=U.row(stack,U.XS,BoxContainer.ALIGNMENT_CENTER)
            _icon(z,"down",L10n.text("Lower   ["),_lift.bind(-.05))
            var height=U.txt(z,L10n.text("%.2f m")%b.lift,U.SMALL,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
            U.min_width(height, U.SHORT)
            _icon(z,"up",L10n.text("Raise   ]"),_lift.bind(.05))
    if b.mode in ["brush","scrub"]:
        U.button(stack,[L10n.text("1 × 1 brush"),L10n.text("3 × 3 brush"),L10n.text("5 × 5 brush")][b.brush_radius],_radius,U.MINT,U.PINE,"paint")
    var sample:String=b.plan.get("icon","") if b.kind=="layout" else b.kind
    if sample in b.Props.Holiday.PORTRAITS and not group_move:
        var palette=U.grid(stack,3,U.SNUG)
        palette.size_flags_horizontal=U.MID
        for i in 6:
            var current:int=b.plan_dye if b.kind=="layout" else b.tint
            var button=U.button(palette,"",b.tint_to.bind(i),U.MINT if i==current else U.WHITE,U.PINE,U.Art.icon(sample,i),U.HERO,0)
            U.min_width(button, U.HERO)
            button.tooltip_text=L10n.text("Finish %d")%(i+1)
            U.icon_width(button, U.ICON_HERO)
            if current==i:button.add_theme_stylebox_override("normal",U.plate(U.MINT,U.R_SMALL,0,0,0,U.TEAL,U.FOCUS))
            buttons["swatch_"+str(i)]=button
    elif b.kind in Streams.KINDS:
        var finishes=Streams.WATER if b.kind=="water" else Streams.MEADOW
        U.txt(stack,finishes[b.tint],U.BODY,U.PINE,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER)
        var palette=U.grid(stack,3,U.SNUG)
        palette.size_flags_horizontal=U.MID
        for i in finishes.size():
            var btn=U.button(palette,"",b.tint_to.bind(i),U.MINT if b.tint==i else U.WHITE,U.PINE,U.Art.icon(b.kind,i),U.HERO,0)
            btn.tooltip_text=finishes[i]
            U.min_width(btn, U.HERO)
            U.icon_width(btn, U.BADGE)
            if b.tint==i:btn.add_theme_stylebox_override("normal",U.plate(U.MINT,U.R_SMALL,0,0,0,U.TEAL,U.FOCUS))
            buttons["swatch_"+str(i)]=btn
    elif b.mode!="scrub" and not group_move and not b.kind.begins_with(db.SharedObjects.PREFIX):
        var grid=U.grid(stack,6 if b.kind=="project_home" else 3,U.SNUG if b.kind=="project_home" else U.SM)
        grid.size_flags_horizontal=U.MID
        var colors=COLOURS if b.kind in b.Props.OUTDOOR or b.kind=="project_home" else SWATCHES
        for i in 6:
            var current:int=b.plan_dye if b.kind=="layout" else b.tint
            var button=U.finish_swatch(grid,L10n.text("Finish %d")%(i+1),colors[i],current==i,b.tint_to.bind(i),
                U.TOOL if b.kind=="project_home" else U.ACTION)
            buttons["swatch_"+str(i)]=button
    if b.kind=="project_home":
        var options=U.row(stack,U.SNUG)
        buttons.FindPlot=U.button(options,L10n.text("Next plot") if b.plot_count>1 else L10n.text("Find plot"),b.find_plot,U.MINT,U.PINE,"location",U.ACTION,U.SM,U.R_CONTROL,U.SMALL)
        buttons.FindPlot.tooltip_text=L10n.text("Find clear ground and leave room for the front door")
        U.stretch(buttons.FindPlot)
        buttons.PlaceHome=U.button(options,L10n.text("Build here"),b.place_center,U.PINE,U.WHITE,"check",U.ACTION,U.SM,U.R_CONTROL,U.SMALL)
        buttons.PlaceHome.tooltip_text=L10n.text("Build at the center of the view. Click on the ground to place elsewhere.")
        U.stretch(buttons.PlaceHome)
    if not b.only_place:U.cancel(stack,L10n.text("Cancel"),b.reset,"close",U.TOOL)

func _project_plan(stack:Control,card:Control):
    U.anchor(card,Control.PRESET_CENTER_RIGHT,Vector2(298,562),Vector2(-27,-79))
    var choice=U.row(stack,U.SNUG)
    buttons.PreviousPlan=_icon(choice,"left",L10n.text("Previous layout"),b.cycle_home.bind(-1))
    U.trim(U.txt(choice,b.Homes.LABELS[b.home_plan],U.BODY,U.DARK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER))
    buttons.NextPlan=_icon(choice,"right",L10n.text("Next layout"),b.cycle_home.bind(1))
    var cut=AtlasTexture.new()
    cut.atlas=load("res://assets/art/plans/%d.jpg"%b.home_plan)
    cut.region=Rect2((b.tint%3)*480,(b.tint/3)*302,480,302)
    cut.filter_clip=true
    var preview=U.texture(stack,cut,266,167)
    preview.tooltip_text=b.Homes.BLURBS[b.home_plan]
    preview.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    U.trim(U.txt(stack,db.project().name,U.BODY,U.PINE,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER))
    U.wrap(U.txt(stack,b.Homes.BLURBS[b.home_plan],U.SMALL,U.SOFT,U.REGULAR,HORIZONTAL_ALIGNMENT_CENTER))

func _reset_finishes():
    b.plan_dye=-1
    b.fingerprint=""
    queue()

func _resize(axis:String,n:int):
    if axis=="width":b.prefab_width=clampi(b.prefab_width+n,1,5)
    else:b.prefab_depth=clampi(b.prefab_depth+n,1,5)
    queue()
func _toggle_top():
    b.prefab_roof=not b.prefab_roof
    queue()
func _lift(v:float):
    b.raise_by(v)
    queue()
func _radius():
    b.brush_radius=(b.brush_radius+1)%3
    queue()

