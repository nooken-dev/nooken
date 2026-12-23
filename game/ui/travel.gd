extends Node
## The map is another way into the world. A pin can refer to a spot, a
## building entrance or a computer on top of a desk. It stays with the object.
const U=preload("res://ui/paint.gd")
const Book=preload("res://ui/menu_book.gd")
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
var save_button:Button
var add_button:Button
var visit_button:Button
var build_button:Button
var edit_button:Button
var styles:={}
var starts:={}
var choices:={}
var browse:Button
var finder:VBoxContainer
var search:LineEdit
var empty:Label
var sidebar:ScrollContainer
var counts:={}
var view

func setup(controller):
    app=controller
    db=app.db
    ui=app.ui
    app.pages.merge({"islands":islands,"region_form":region_form})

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

func islands(params:Dictionary):
    var entry:Dictionary=app.locations.current_entry()
    var directory:bool=entry.has("provider")
    var title:String=entry.name+" directory" if directory else L10n.text("Your islands")
    var root=ui.window(title,1190,824,"" if directory else "Pick a building to go inside, choose a landmark or drop a pin.")
    var nav=U.row(root,U.MD)
    var locations:Array=app.locations.options()
    if locations.size()>1:
        for place:Dictionary in locations:
            var choice:=U.button(nav,place.name,app.locations.choose.bind(place.id),U.FACE,U.INK,place.icon)
            choice.name="Travel"+place.id.capitalize()
            U.set_choice(choice,place.id==app.locations.current(),false)
    if directory:
        finder=null
        entry.provider.draw_directory(root)
        return
    if locations.size()>2:nav=U.row(root,U.MD)
    browse=U.button(nav,L10n.text("Find island"),_browse,U.FACE,U.INK,"find",U.ACTION)
    browse.name="BrowseIslands"
    U.stretch(browse)
    add_button=U.button(nav,L10n.text("New island"),app.open.bind("region_form"),U.FACE,U.INK,"plus",U.ACTION)
    view=U.col(root,U.MD)
    U.stretch(view,true)
    finder=U.col(root,U.SM)
    U.stretch(finder,true)
    finder.hide()
    search=U.input(finder,L10n.text("Search islands"))
    search.name="FindIsland"
    search.clear_button_enabled=true
    search.text_changed.connect(_filter_islands)
    search.text_submitted.connect(_first_island)
    empty=U.wrap(U.txt(finder,L10n.text("No matching islands. Try another name."),U.BODY,U.SOFT))
    sidebar=U.scroll(finder)
    U.min_height(sidebar,U.LIMIT)
    var list:=U.col(U.stretch(U.pad(sidebar,U.SM,U.SM)),U.MD)
    var current:String=db.region_of(db.area)
    var keys:Array=_ordered()
    keys.sort_custom(func(a,b):return db.title(a).naturalnocasecmp_to(db.title(b))<0)
    if current in keys:
        keys.erase(current)
        keys.push_front(current)
    counts.clear()
    for k in keys:counts[k]=[0,0]
    for o:Dictionary in db.objects.values():
        if o.holder or (o.kind!="computer" and not db.spec(o.id).get("room",false)):continue
        var area:String=db.region_of(o.area)
        if counts.has(area):counts[area][1 if o.kind=="computer" else 0]+=1
    choices.clear()
    for k in keys:
        var btn:=U.button(list,"",_show.bind(k),U.FACE,U.INK,"",U.ROW_SM,0)
        choices[k]=btn
        var line:=U.row(btn,U.MD)
        U.fill(line,U.MD)
        var style:String=db.islands.get(k,{}).get("style","bay")
        var file:="res://world/regions/previews/"+style+".jpg"
        if ResourceLoader.exists(file):
            U.thumbnail(line,load(file),U.ACTION)
        else:U.glyph(line,"island",U.ICON_LG,U.PINE)
        U.trim(U.txt(line,db.title(k),U.BODY,U.INK,U.HEAVY)).name="IslandName"
        if k==current:U.badge(line,L10n.text("You’re here"),U.MINT)
        var qty:int=counts[k][1]
        if qty:
            U.glyph(line,"desktop",U.ICON,U.INK).name="ComputerIcon"
            U.txt(line,str(qty),U.SMALL,U.INK).name="ComputerCount"
        btn.tooltip_text=db.title(k)+(L10n.text(" · You’re here") if k==current else "")
    var key:String=params.get("view",db.region_of(db.area))
    _show(key if db.outdoors(key) else "bay")

func _show(key:String):
    var previous:=selected
    selected=key
    app.args.view=key
    var current:String=db.region_of(db.area)
    close_finder()
    U.clear(view)
    for k in choices:
        var btn:Button=choices[k]
        if k!=previous and k!=key and btn.has_meta("painted"):continue
        btn.set_meta("painted",true)
        U.set_choice(btn,k==key)
        var ink:=U.ACTIVE_INK if k==key else U.INK
        U.font_color(btn.find_child("IslandName",true,false),ink)
        var number:=btn.find_child("ComputerCount",true,false) as Label
        if number:
            U.font_color(number,ink)
            U.glyph_icon(btn.find_child("ComputerIcon",true,false),"desktop",ink)
        btn.accessibility_name=btn.tooltip_text+(L10n.text(", selected") if k==key else "")
    var region_style:String=db.islands.get(key,{}).get("style","bay")
    var heading=U.row(view,U.GAP)
    U.trim(U.txt(heading,db.title(key),U.TITLE,U.INK,U.HEAVY))
    var n=counts[key][0]
    if n:U.badge(heading,str(n)+(" building" if n==1 else " buildings"),U.MINT)
    var computers=counts[key][1]
    if computers:U.badge(heading,str(computers)+(" computer" if computers==1 else " computers"),U.SEA)
    edit_button=null
    if key!="bay":
        edit_button=U.round_btn(heading,"edit",L10n.text("Edit name and landscape"),app.open.bind("region_form",{"id":key}),U.TOOL,U.FOG)
    chart=Chart.new()
    view.add_child(chart)
    U.min_height(chart,U.LIMIT)
    U.stretch(chart,true)
    chart.setup(app,key,region_style)
    chart.chose.connect(_pick)
    var footer=U.row(view)
    U.glyph(footer,"location",U.ICON,U.HEADING_INK)
    var caption=U.col(footer,U.TIGHT,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(caption)
    pin_label=U.trim(U.txt(caption,"",U.BODY,U.INK,U.HEAVY))
    description=U.trim(U.txt(caption,"",U.SMALL,U.SOFT,U.REGULAR))
    build_button=U.button(footer,L10n.text("Build here"),_travel.bind(true),U.FACE,U.INK,"build",U.ACTION)
    visit_button=U.button(footer,L10n.text("Visit"),_travel.bind(false),U.ACTIVE,U.ACTIVE_INK,"right",U.ACTION)
    var saved:Array=db.settings.get("landings",{}).get(key,[.16,4.95])
    if current==key and db.area!=key:
        var door=db.objects[db.area]
        _pick(Vector2(door.x,door.z),db.area)
    else:_pick(db.player if db.area==key else Vector2(saved[0],saved[1]),"")

func _browse():
    if finder.visible:
        close_finder()
        return
    finder.show()
    view.hide()
    browse.text=L10n.text("Show map")
    U.glyph_icon(browse,"back",U.INK)
    search.clear()
    _filter_islands("")
    search.grab_focus()

func close_finder()->bool:
    if not is_instance_valid(finder):return false
    var open:=finder.visible
    finder.hide()
    view.show()
    browse.text=L10n.text("Find island (%d)")%choices.size()
    U.glyph_icon(browse,"find",U.INK)
    if open:browse.grab_focus()
    return open

func _filter_islands(query:String):
    var matches:=0
    var term:=query.strip_edges()
    for key in choices:
        var match_name:bool=term.is_empty() or db.title(key).findn(term)>=0
        choices[key].visible=match_name
        if match_name:matches+=1
    empty.visible=matches==0
    sidebar.visible=matches>0
    sidebar.scroll_vertical=0

func _first_island(_query:String):
    for key in choices:
        if choices[key].visible:
            _show(key)
            return

func _pick(pos:Vector2,id:String):
    marked=id
    spot=pos
    chart.mark(spot,id)
    var target:=_map_target(false)
    var way:=route(target)
    var here:=way==Route.HERE
    pin_label.text=db.title(id) if id else ("You’re here" if here else "Your pin")
    description.text="%.1f, %.1f   ·   %s"%[spot.x,spot.y,db.title(selected)]
    if here:visit_button.text=L10n.text("Return")
    elif target.get("inside",false):visit_button.text=L10n.text("Go inside")
    elif way==Route.WALK:visit_button.text=L10n.text("Walk here")
    else:visit_button.text=L10n.text("Visit")
    visit_button.tooltip_text=L10n.text("Close map") if here else visit_button.text+" · "+pin_label.text
    build_button.tooltip_text=L10n.text("Build outside") if target.get("inside",false) else L10n.text("Build at this pin")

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
        and provider.has_method("travel") and not provider.has_method("can_travel")
    if way==Route.FLIGHT and (app.locations.flight_provider(destination) or local_fade):
        app.busy=true
        await app.locations.transition(destination,app.stage.land.bind(target))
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
    var book=Book.new()
    var root=book.setup(app,L10n.text("Edit island") if editing else L10n.text("A new island"),
        "Changing the scenery keeps every building and object in place." if editing else
        "Carry your pockets, work corners and apps with you. Each island keeps its own buildings and furniture.")
    var row=U.row(root,U.LG)
    U.txt(row,L10n.text("Island name"),U.BODY,U.INK,U.HEAVY)
    name_box=U.input(row,L10n.text("Name your island"),db.title(editing) if editing else _default_name(setting),U.HERO)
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
        btn.tooltip_text=data[0]+" ? "+data[4]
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
            card.tooltip_text=STARTS[i][1]+" ? "+STARTS[i][2]
    var actions=book.footer()
    U.button(actions,L10n.text("Cancel"),app.back,U.CANCEL_FILL,U.ACTIVE_INK)
    save_button=U.button(actions,L10n.text("Save island") if editing else L10n.text("Create and visit"),_save,U.ACTIVE,U.ACTIVE_INK,"check" if editing else "right")
    _style(setting)
    _start(starter)

func _highlight(buttons:Dictionary,key):
    for id in buttons:
        var btn=buttons[id]
        var selected_here:bool=id==key
        U.set_choice(btn,selected_here)
        btn.accessibility_name=btn.tooltip_text+(L10n.text(", selected") if selected_here else "")
        for label:Label in btn.find_children("*","Label",true,false):
            U.font_color(label,U.ACTIVE_INK if selected_here else U.INK)
        var role:=&"travel.option_selected_hover" if selected_here else &"travel.option_hover"
        U.bind_color(btn.get_theme_stylebox("hover"),^"bg_color",role)

func _style(key:String):
    if not editing and (not name_box.text.strip_edges() or name_box.text==_default_name(setting)):
        name_box.text=_default_name(key)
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
        app.toast(L10n.text("Give your island a name."),"help")
        name_box.grab_focus()
        return
    for id in _ordered():
        if id!=editing and db.title(id).to_lower()==title.to_lower():
            app.toast(L10n.text("That island name is already on your map."),"help")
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
        app.toast(problem,"help")
        return
    if editing:
        if selected==db.region_of(db.area) and db.area!=selected:app.stage.bay.set_region(setting)
        app.back()
        app.toast(L10n.text("Island saved"),"location")
    else:
        selected=key
        marked=""
        spot=Vector2(0.,4.56)
        _travel(false)

func _furnish(seed,level:int,theme:String):
    var island_key=seed.where
    var tone=Chart.STYLES.keys().find(theme)
    if level==2:
        var cottage=seed.add("","house",0.,-1.,0.,tone,{"size":1,"name":db.project().name+" Cottage","wall_style":tone,"floor_style":tone})
        for z in range(1,14):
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

