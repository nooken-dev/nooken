extends Node
## The map is another way into the world. A pin can refer to a spot, a
## building entrance or a computer on top of a desk. It stays with the object.
const U=preload("res://ui/paint.gd")
const Layout=preload("res://ui/menu_layout.gd")
const Chart=preload("res://ui/chart.gd")
const Seed=preload("res://runtime/seed.gd")
const NEAR := 2.0
const FLIGHT_DISTANCE := 8.0
enum Route { HERE, WALK, DOOR, FLIGHT }
const STARTS=[
    ["flowers","Open meadow","Start with clear land"],
    ["desk","Outdoor studio","A desk ready for work"],
    ["house","Garden cottage","A furnished home office"]
]
var app
var db
var ui
var chart
var selected:="bay"
var marked:=""
var spot:=Vector2.ZERO
var name_box:LineEdit
var starter:=2
var setting:="coral"
var editing:=""
var pin_label:Label
var description:Label
var form_error: Label
var form_scroll: ScrollContainer
var save_button:Button
var visit_button:Button
var build_button:Button
var styles:={}
var starts:={}

func setup(controller):
    app=controller
    db=app.db
    ui=app.ui
    app.pages.merge({"island_map":island_map,"region_form":region_form})

# Room coordinates are local. Measure a trip through the two front doors
# before comparing it with a walk on the same island.
func route(target:Dictionary)->Route:
    if not target:return Route.HERE
    if target.get("inside",false) and db.area==target.area:return Route.HERE
    if db.region_of(db.area)!=db.region_of(target.area):return Route.FLIGHT
    var start:Vector2=db.player
    var end:Vector2=target.spot
    if db.area!=target.area:
        var indoors:=0.
        if not db.outdoors(db.area) and not db.location_areas.has(db.area):
            indoors+=start.distance_to(app.stage.entrance(db.area))
            start=app.stage.destination(db.area).spot
        if not db.outdoors(target.area) and not db.location_areas.has(target.area):
            indoors+=end.distance_to(app.stage.entrance(target.area))
            end=app.stage.destination(target.area).spot
        return Route.FLIGHT if indoors+start.distance_to(end)>=FLIGHT_DISTANCE else Route.DOOR
    var distance:=start.distance_to(end)
    if target.has("anchor") and not db.spec(target.anchor).get("room",false):
        # A building's destination is its front door. For regular objects
        # include the footprint of their rotated stand or outer container.
        var o:Dictionary=db.objects[target.anchor]
        var size:Array=db.spec(o.id).size
        var half:=Vector2(size[0],size[1])*.5
        var local:Vector2=(start-Vector2(o.x,o.z)).rotated(o.yaw)
        distance=local.distance_to(local.clamp(-half,half))
        if distance<=NEAR:return Route.HERE
    if distance<.3:return Route.HERE
    return Route.FLIGHT if distance>=FLIGHT_DISTANCE else Route.WALK

func label(id:String)->String:
    if not id:return ""
    var target:Dictionary=app.stage.destination(id,true)
    var way:=route(target)
    if way==Route.HERE:return ""
    if target.get("inside",false):return "Travel inside" if way==Route.FLIGHT else "Step inside"
    return "Walk over" if way==Route.WALK else "Go there"

func distant_entrance(id:String)->bool:
    return id!=db.area and route(app.stage.destination(id))==Route.FLIGHT

func visit(id:String,inside:=true):
    await _depart(app.stage.destination(id,inside),false)

func visit_destination(target: Dictionary) -> void:
    await _depart(target, false, true)

func _ordered():
    var keys:Array=db.islands.keys()
    keys.sort_custom(func(a,b):return db.islands[a].get("created",0.)<db.islands[b].get("created",0.))
    keys.push_front("bay")
    return keys

func _preview(parent:Control,key:String):
    var file="res://world/regions/previews/"+key+".jpg"
    if ResourceLoader.exists(file):
        var preview=U.texture(parent,load(file),0.)
        U.min_height(preview,U.ROW_SM)
        preview.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_COVERED
        preview.size_flags_horizontal=U.H
        return preview
    var map=Chart.new()
    parent.add_child(map)
    U.min_height(map,U.ROW_SM)
    map.setup(app,"",key,true)
    return map

func island_map(params: Dictionary) -> void:
    var current: String = db.region_of(db.area)
    var key: String = params.get("view", current)
    if not db.outdoors(key): key = "bay"
    selected = key
    var view: VBoxContainer = ui.window(db.title(key), roundi(U.px(U.BOOK_WIDE_WIDTH)), roundi(U.px(U.BOOK_HEIGHT)),
        L10n.text("Pick a building to go inside, choose a landmark or drop a pin."))
    chart=Chart.new()
    view.add_child(chart)
    U.min_height(chart,U.LIMIT)
    U.stretch(chart,true)
    chart.setup(app,key,db.islands.get(key,{}).get("style","bay"))
    chart.chose.connect(_pick)
    var footer=U.row(view)
    if key!="bay":
        U.round_btn(footer,"edit",L10n.text("Edit name and landscape"),app.open.bind("region_form",{"id":key}),U.TOOL,U.FOG).name = "EditIsland"
    U.glyph(footer,"location",U.ICON,U.HEADING_INK)
    var caption=U.col(footer,U.XXS,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(caption)
    pin_label=U.trim(U.txt(caption,"",U.BODY,U.INK,U.HEAVY))
    description=U.trim(U.txt(caption,"",U.SMALL,U.SOFT,U.REGULAR))
    build_button=U.secondary(footer,L10n.text("Build here"),_travel.bind(true),"build")
    visit_button=U.primary(footer,L10n.text("Visit"),_travel.bind(false),"forward")
    visit_button.name = "VisitIsland"
    var saved:Array=db.settings.get("landings",{}).get(key,[.16,4.95])
    if current==key and db.area!=key:
        var door=db.objects[db.area]
        _pick(Vector2(door.x,door.z),db.area)
    else:_pick(db.player if db.area==key else Vector2(saved[0],saved[1]),"")
    chart.grab_focus(true)

func _pick(pos:Vector2,id:String):
    marked=id
    spot=pos
    chart.mark(spot,id)
    var target:=_map_target(false)
    var way:=route(target)
    var here:=way==Route.HERE
    pin_label.text=db.title(id) if id else (L10n.text("You’re here") if here else L10n.text("Your pin"))
    description.text="%.1f, %.1f   ·   %s"%[spot.x,spot.y,db.title(selected)]
    if here:visit_button.text=L10n.text("Return")
    elif target.get("inside",false):visit_button.text=L10n.text("Go inside")
    elif way==Route.WALK:visit_button.text=L10n.text("Walk here")
    else:visit_button.text=L10n.text("Visit")
    var symbol:="check" if here else ("home" if target.get("inside",false) else "forward")
    if symbol!=visit_button.get_meta(&"button_symbol",""):
        visit_button.set_meta(&"button_symbol",symbol)
        U.glyph_icon(visit_button,symbol,U.ACTIVE_INK)
    visit_button.tooltip_text=L10n.text("Close map") if here else visit_button.text+" · "+pin_label.text
    build_button.text=L10n.text("Build outside") if target.get("inside",false) else L10n.text("Build here")
    build_button.tooltip_text=build_button.text+" · "+pin_label.text

func _remember_landing():
    if not db.outdoors(db.area):return
    if not db.settings.has("landings"):db.settings.landings={}
    db.settings.landings[db.area]=[db.player.x,db.player.y]

func _map_target(build:bool)->Dictionary:
    if marked:return app.stage.destination(marked,not build)
    return {"area":selected,"spot":spot,"yaw":0.}

func _travel(build:bool):
    if not db.outdoors(selected):return
    await _depart(_map_target(build),build,true)

func _depart(target:Dictionary,build:bool,from_map:=false):
    if app.busy or not target:return
    var way:=route(target)
    if way==Route.HERE and not build:
        if from_map:app.close_all()
        return
    var id:String=target.get("id","")
    if app.work_focus.active:app.monitors.workspace.set_focus(false)
    if app.mode:app.close_all()
    if db.area!=target.area:_remember_landing()
    var destination:String=db.location_of(target.area)
    var provider=app.locations.current_entry().get("provider")
    # Moon uses a fade for long moves within the same location. A service
    # with an explicit route, such as the Office spell, only runs between endpoints.
    var local_fade:bool=destination==app.locations.current() and provider \
        and provider.has_method("travel_to_area") and not provider.has_method("can_travel")
    if way==Route.FLIGHT and (app.locations.flight_provider(destination) or local_fade):
        app.busy=true
        await app.locations.transition(destination,app.stage.land.bind(target),target.area)
        app.busy=false
    elif way==Route.FLIGHT:
        app.busy=true
        ui.set_play_visible(false)
        app.stage.flight.start(app,target)
        var landed:bool=await app.stage.flight.finished
        app.busy=false
        ui.set_play_visible(true)
        if app.feeds.nested:app.monitors.workspace.refresh_dock()
        if not landed or db.area!=target.area or (id and not db.objects.has(id)):
            app.toast(L10n.text("That destination has changed."),"help")
            return
    elif way==Route.DOOR:
        if target.get("inside",false) and db.area==db.objects[id].area:
            app.use_world(id)
            return
        await app.enter_room(target.area,target)
    elif build:
        app.stage.land(target)
    elif id:
        app.approach(id,_reached.bind(id))
        return
    else:
        app.stage.footpath.go(app.stage.free_spot(target.area,target.spot),true)
        return
    ui.refresh_bar()
    if build:app.open("build")
    elif way==Route.FLIGHT:_reached(id if id else target.area)

func _reached(id:String):
    app.toast(db.title(id),"location")

func _default_name(style:String)->String:
    var title:String=Chart.STYLES[style][0]
    var used:={}
    for id in _ordered():used[db.title(id).to_lower()]=true
    if not used.has(title.to_lower()):return title
    var n:=2
    while used.has((title+" "+str(n)).to_lower()):n+=1
    return title+" "+str(n)

func region_form(params:Dictionary):
    editing=params.get("id","")
    if editing and not db.islands.has(editing):editing=""
    setting=db.islands.get(editing,{}).get("style","coral")
    starter=2
    var window: VBoxContainer = ui.window(L10n.text("Edit island") if editing else L10n.text("A new island"),
        roundi(U.px(U.BOOK_WIDTH)), roundi(U.px(U.BOOK_HEIGHT)))
    form_scroll = U.scroll(window)
    var root := U.col(U.stretch(U.pad(form_scroll, U.SM, U.SM)), U.MD)
    var field := U.col(root,U.XXS)
    U.txt(field,L10n.text("Island name"),U.SMALL,U.INK,U.HEAVY)
    name_box=U.input(field,L10n.text("Name your island"),db.title(editing) if editing else _default_name(setting))
    name_box.name = "IslandNameField"
    name_box.accessibility_name = L10n.text("Island name")
    name_box.max_length=52
    name_box.text_submitted.connect(func(_s):_save())
    U.txt(root,L10n.text("Landscape"),U.LEAD,U.INK,U.HEAVY)
    styles.clear()
    starts.clear()
    var strip=Layout.tiles(root,Chart.STYLES.size(),U.TILE_MD)
    for k in Chart.STYLES:
        var data=Chart.STYLES[k]
        var btn=U.button(strip,"",_style.bind(k),U.FACE,U.INK,"",U.TILE_LG,0,U.R_CONTROL)
        U.stretch(btn)
        styles[k]=btn
        var layout=U.col(btn,U.SNUG)
        U.fill(layout,U.SM)
        _preview(layout,k)
        var text=U.wrap(U.txt(layout,data[0],U.SMALL,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER))
        text.max_lines_visible=2
        text.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
        U.stretch(text,true)
        btn.tooltip_text=L10n.text(data[0])+" · "+L10n.text(data[4])
    description=U.wrap(U.txt(root,"",U.BODY,U.SOFT,U.REGULAR,HORIZONTAL_ALIGNMENT_CENTER))
    if not editing:
        var header=U.row(root)
        U.txt(header,L10n.text("Start with"),U.LEAD,U.INK,U.HEAVY)
        U.gap(header)
        var project=U.row(header,U.SM)
        U.stretch(project)
        U.trim(U.txt(project,db.project().name,U.BODY,U.PINE,U.STRONG,HORIZONTAL_ALIGNMENT_RIGHT))
        U.glyph(project,"work",U.ICON_MD,U.PINE)
        var options=Layout.tiles(root,STARTS.size(),U.WIDE)
        for i in STARTS.size():
            var card=U.button(options,"",_start.bind(i),U.FACE,U.INK,"",U.TILE_MD,0,U.R_CONTROL)
            U.stretch(card)
            starts[i]=card
            var stack=U.col(card,U.XXS,BoxContainer.ALIGNMENT_CENTER)
            U.fill(stack,U.SM)
            U.texture(stack,U.Art.icon(STARTS[i][0]),U.ICON_FEATURE)
            U.trim(U.txt(stack,STARTS[i][1],U.BODY,U.INK,U.HEAVY,HORIZONTAL_ALIGNMENT_CENTER))
            U.trim(U.txt(stack,STARTS[i][2],U.SMALL,U.SOFT,U.REGULAR,HORIZONTAL_ALIGNMENT_CENTER))
            card.tooltip_text=L10n.text(STARTS[i][1])+" · "+L10n.text(STARTS[i][2])
    var actions := Layout.flow(window)
    actions.alignment = FlowContainer.ALIGNMENT_END
    U.cancel(actions,L10n.text("Cancel"),app.back)
    save_button=U.primary(actions,L10n.text("Save island") if editing else L10n.text("Create and visit"),_save,"check" if editing else "forward")
    save_button.name = "SaveIsland"
    form_error = U.wrap(U.txt(field, "", U.SMALL, U.CORAL, U.REGULAR))
    form_error.name = "IslandError"
    form_error.hide()
    name_box.text_changed.connect(func(_text):form_error.hide())
    _style(setting)
    _start(starter)
    name_box.grab_focus()
    name_box.select_all()

func _highlight(buttons:Dictionary,key):
    for id in buttons:
        var btn=buttons[id]
        var selected_here:bool=id==key
        U.set_choice(btn,selected_here)
        btn.accessibility_name=btn.tooltip_text+(L10n.text(", selected") if selected_here else "")
        for label:Label in btn.find_children("*","Label",true,false):
            U.font_color(label,U.ACTIVE_INK if selected_here else U.INK)

func _style(key:String):
    if not editing and (not name_box.text.strip_edges() or name_box.text==_default_name(setting)):
        name_box.text=_default_name(key)
        form_error.hide()
    setting=key
    description.text=Chart.STYLES[key][4]+"."
    _highlight(styles,key)

func _start(index:int):
    starter=index
    _highlight(starts,index)

func _save():
    if app.mode!="region_form":return
    var title=name_box.text.strip_edges()
    if not title:
        _island_error(L10n.text("Give your island a name."))
        name_box.grab_focus()
        return
    for id in _ordered():
        if id!=editing and db.title(id).to_lower()==title.to_lower():
            _island_error(L10n.text("That island name is already on your map."))
            name_box.grab_focus()
            return
    var key:String=editing if editing else "bay_"+db.native.uid()
    var info:Dictionary=db.islands.get(key,{"created":Time.get_unix_time_from_system()}).duplicate(true)
    info.name=title
    info.style=setting
    var patch={"islands":{key:info}}
    if not editing and starter:
        var seed=Seed.new()
        seed.db=db
        seed.where=key
        _furnish(seed,starter,setting)
        patch.put=seed.items
        patch.tiles=seed.tiles
    var problem:String=db.change(patch)
    if problem:
        _island_error(problem)
        return
    if editing:
        if selected==db.region_of(db.area) and db.area!=selected:app.stage.bay.set_region(setting)
        app.locations.changed.emit()
        app.back()
        app.toast(L10n.text("Island saved"),"location")
    else:
        selected=key
        marked=""
        spot=Vector2(0.,4.56)
        _travel(false)

func _island_error(message: String) -> void:
    form_error.text = message
    form_error.show()
    form_scroll.ensure_control_visible(name_box)

func _furnish(seed,level:int,theme:String):
    var island_key=seed.where
    var tone=Chart.STYLES.keys().find(theme)
    if level==2:
        var cottage=seed.add("","house",0.,-1.,0.,tone,{"size":1,"name":db.project().name+" Cottage","wall_style":tone,"floor_style":tone})
        for z in range(1,14):
            # The path opens onto soil where the rose arch is planted.
            if z == 7: continue
            for x in [-1,0]:seed.tile(x,z,tone%3)
        seed.add("","mailbox",2.23,1.8,-.31,tone)
        seed.add("","lamp",-2.35,1.78,0.,tone)
        var tree="fir" if theme in ["alpine","mist"] else ("pear_tree" if theme=="autumn" else "cherry_tree")
        for pos in [Vector2(-4.51,-1.86),Vector2(5.25,.47),Vector2(6.66,-3.68),Vector2(-7.,2.),Vector2(-7.91,-4.27)]:
            seed.add("",tree,pos.x,pos.y,.35,tone)
        seed.add("","koi_pond",5.25,4.61,.25,tone)
        seed.add("","stone_lantern",2.55,5.30,.25,tone)
        seed.add("","garden_bench",-4.91,2.97,1.02,tone)
        for p in [[-3.93,.73],[-3.11,2.79],[-6.54,3.53],[-2.05,3.72],[3.58,1.62],[2.12,3.17],[2.16,6.72]]:
            seed.add("","tulips" if p[0]<0 else "sunflowers",p[0],p[1],.13,tone)
        seed.add("","rose_arch",0.,7.31,0.,tone)
        seed.where=cottage.id
        seed.add("","shelf",3.58,-4.42,0.,tone)
        seed.add("","case",1.57,-4.35,.08,tone)
        seed.add("","floor_plant",-4.59,-3.97,-.27,tone)
        seed.add("","calendar",.98,-4.949,0.,tone,{"y":1.46})
        seed.add("","sofa",3.,2.08,PI,tone)
        seed.add("","tv",3.,-.33,0.,tone)
        seed.add("","lamp",5.16,-4.04,.23,tone)
    var group=db.native.uid()
    var before=seed.items.size()
    seed.station(db.native.uid(),-2.51 if level==2 else 0.,-3.28 if level==2 else -.15,.0,tone,db.active,level==2)
    for index in range(before,seed.items.size()):
        var o=seed.items[index]
        if not o.on:o.group=group
    seed.where=island_key

