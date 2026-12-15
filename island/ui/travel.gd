extends Node
## The map is another way into the world. A pin can refer to a spot, a
## building entrance or a computer on top of a desk. It stays with the object.
const U=preload("res://ui/paint.gd")
const Chart=preload("res://ui/chart.gd")
const Seed=preload("res://core/seed.gd")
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
var sidebar
var list
var view

func setup(controller):
    app=controller
    db=app.db
    ui=app.ui
    app.pages.merge({"islands":islands,"region_form":region_form})

func _ordered():
    var keys:Array=db.islands.keys()
    keys.sort_custom(func(a,b):return db.islands[a].get("created",0.)<db.islands[b].get("created",0.))
    keys.push_front("bay")
    return keys

func _preview(parent:Control,key:String,width:int,height:int):
    var file="res://regions/previews/"+key+".jpg"
    if ResourceLoader.exists(file):
        var preview=U.texture(parent,load(file),width,height)
        preview.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_COVERED
        preview.size_flags_horizontal=U.H
        return preview
    var map=Chart.new()
    parent.add_child(map)
    map.custom_minimum_size=Vector2(width,height)
    map.setup(app,"",key,true)
    return map

func islands(params:Dictionary):
    var root=ui.window("Your islands",1190,824,"Pick a landmark or drop a pin anywhere you can walk.")
    var body=U.row(root,20)
    U.stretch(body,true)
    var nav=U.col(body,12)
    nav.custom_minimum_size.x=350.
    sidebar=U.scroll(nav)
    list=U.col(sidebar,10)
    U.stretch(list)
    add_button=U.button(nav,"New island",app.open.bind("region_form"),U.MINT,U.PINE,"plus",55)
    var pane=U.sheet(body,U.WHITE,29,18,15,0)
    U.stretch(pane,true)
    view=U.col(pane,11)
    var key:String=params.get("view",db.region_of(db.area))
    _show(key if db.outdoors(key) else "bay")

func _show(key:String):
    selected=key
    app.args.view=key
    var current:String=db.region_of(db.area)
    var counts:={}
    for k in _ordered():counts[k]=[0,0]
    for o:Dictionary in db.objects.values():
        if o.holder or o.kind not in ["shop","house","computer"]:continue
        var area:String=db.region_of(o.area)
        if counts.has(area):counts[area][1 if o.kind=="computer" else 0]+=1
    U.clear(list)
    U.clear(view)
    choices.clear()
    for k in _ordered():
        var active:bool=k==selected
        var btn=U.button(list,"",_show.bind(k),U.PINE if active else U.WHITE,U.INK,"",96,0,22)
        U.stretch(btn)
        choices[k]=btn
        var row=U.row(btn,12)
        U.fill(row,12)
        var style=db.islands.get(k,{}).get("style","bay")
        var tile=Chart.new()
        row.add_child(tile)
        tile.custom_minimum_size=Vector2(72.,72.)
        tile.setup(app,k,style,true)
        var column=U.col(row,1,BoxContainer.ALIGNMENT_CENTER)
        U.stretch(column)
        U.trim(U.txt(column,db.title(k),21,U.WHITE if active else U.INK,920))
        var qty:int=counts[k][1]
        var label:String="You’re here" if k==current else ("No desks yet" if qty<1 else "%d computer%s"%[qty,"" if qty==1 else "s"])
        U.trim(U.txt(column,label,17,U.MINT if active else U.SOFT,720))
        U.glyph(row,"location" if k==current else "right",19,U.MINT if active else U.SOFT)
        if active:app.modules.studio._reveal.call_deferred(sidebar.get_instance_id(),btn.get_instance_id())
    var region_style:String=db.islands.get(key,{}).get("style","bay")
    var heading=U.row(view,10)
    U.trim(U.txt(heading,db.title(key),27,U.INK,960))
    var n=counts[key][0]
    if n:U.badge(heading,str(n)+(" building" if n==1 else " buildings"),U.MINT)
    var computers=counts[key][1]
    if computers:U.badge(heading,str(computers)+(" computer" if computers==1 else " computers"),U.SEA)
    edit_button=null
    if key!="bay":
        edit_button=U.round_btn(heading,"edit","Edit name and landscape",app.open.bind("region_form",{"id":key}),42,U.FOG)
    chart=Chart.new()
    view.add_child(chart)
    chart.custom_minimum_size=Vector2(550,440)
    U.stretch(chart,true)
    chart.setup(app,key,region_style)
    chart.chose.connect(_pick)
    var footer=U.row(view,12)
    U.glyph(footer,"location",23,U.PINE)
    var caption=U.col(footer,-1,BoxContainer.ALIGNMENT_CENTER)
    U.stretch(caption)
    pin_label=U.trim(U.txt(caption,"",19,U.INK,910))
    description=U.trim(U.txt(caption,"",16,U.SOFT,740))
    build_button=U.button(footer,"Build here",_travel.bind(true),U.MINT,U.PINE,"build",54)
    visit_button=U.button(footer,"Visit",_travel.bind(false),U.PINE,U.WHITE,"right",54,23)
    var saved:Array=db.settings.get("landings",{}).get(key,[.16,4.95])
    if current==key and db.area!=key:
        var door=db.objects[db.area]
        _pick(Vector2(door.x,door.z),db.area)
    else:_pick(db.player if db.area==key else Vector2(saved[0],saved[1]),"")

func _pick(pos:Vector2,id:String):
    marked=id
    spot=pos
    chart.mark(spot,id)
    var here:bool=db.area==selected and pos.distance_to(db.player)<.15
    pin_label.text=db.title(id) if id else ("You’re here" if here else "Your pin")
    description.text="%.1f, %.1f   ·   %s"%[spot.x,spot.y,db.title(selected)]
    visit_button.text="Return" if here else "Visit"
    visit_button.tooltip_text="Go to "+db.title(id) if id else "Travel to this spot"

func _remember_landing():
    if not db.outdoors(db.area):return
    if not db.settings.has("landings"):db.settings.landings={}
    db.settings.landings[db.area]=[db.player.x,db.player.y]

func _travel(build:bool):
    if not db.outdoors(selected):return
    _remember_landing()
    app.close_all()
    if marked and db.objects.has(marked):app.stage.go_to(marked)
    elif db.area!=selected or spot.distance_to(db.player)>=.15:app.stage.arrive(selected,spot,0.)
    ui.refresh_bar()
    if build:app.open("build")
    else:app.toast(db.title(marked) if marked else db.title(selected),"location")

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
    var root=ui.window("Edit island" if editing else "A new island",1146,552 if editing else 736,
        "Changing the scenery keeps every building and object in place." if editing else
        "Carry your pockets, work corners and apps with you. Each island keeps its own buildings and furniture.")
    var row=U.row(root,18)
    U.txt(row,"Island name",19,U.INK,900)
    name_box=U.input(row,"Name your island",db.title(editing) if editing else _default_name(setting),53)
    name_box.max_length=52
    name_box.text_submitted.connect(func(_s):_save())
    U.txt(root,"Landscape",21,U.INK,960)
    styles.clear()
    starts.clear()
    var strip=U.row(root,10)
    for k in Chart.STYLES:
        var data=Chart.STYLES[k]
        var btn=U.button(strip,"",_style.bind(k),U.WHITE,U.INK,"",193,0,21)
        U.stretch(btn)
        styles[k]=btn
        var layout=U.col(btn,6,BoxContainer.ALIGNMENT_CENTER)
        U.fill(layout,9)
        _preview(layout,k,170,118)
        var text=U.txt(layout,data[0],18,U.INK,910,HORIZONTAL_ALIGNMENT_CENTER)
        text.clip_text=true
        btn.tooltip_text=data[5]
    description=U.txt(root,"",18,U.SOFT,760,HORIZONTAL_ALIGNMENT_CENTER)
    if not editing:
        var header=U.row(root,12)
        U.txt(header,"Start with",21,U.INK,960)
        U.gap(header)
        var project=U.row(header,8)
        project.custom_minimum_size.x=330
        U.trim(U.txt(project,db.project().name,18,U.PINE,840,HORIZONTAL_ALIGNMENT_RIGHT))
        U.glyph(project,"work",22,U.PINE)
        var options=U.row(root,12)
        for i in STARTS.size():
            var card=U.button(options,"",_start.bind(i),U.WHITE,U.INK,"",107,0,20)
            U.stretch(card)
            starts[i]=card
            var holder=U.row(card,9)
            U.fill(holder,14)
            U.texture(holder,U.Art.icon(STARTS[i][0]),74)
            var stack=U.col(holder,2,BoxContainer.ALIGNMENT_CENTER)
            U.stretch(stack)
            U.trim(U.txt(stack,STARTS[i][1],20,U.INK,930))
            U.trim(U.txt(stack,STARTS[i][2],16,U.SOFT,720))
    U.gap(root,0.,0.)
    var actions=U.row(root,13,BoxContainer.ALIGNMENT_END)
    U.button(actions,"Cancel",app.back,U.FOG,U.INK,"",55,24)
    save_button=U.button(actions,"Save island" if editing else "Create and visit",_save,U.PINE,U.WHITE,"check" if editing else "right",55,27)
    _style(setting)
    _start(starter)

func _highlight(buttons:Dictionary,key):
    for id in buttons:
        var btn=buttons[id]
        var selected_here:bool=id==key
        var tint=U.MINT if selected_here else U.WHITE
        for s in ["normal","hover","pressed"]:
            btn.add_theme_stylebox_override(s,U.plate(tint if s=="normal" else tint.lerp(U.SUN,.18),21,0,0,0,U.TEAL if selected_here else U.FOG,3 if selected_here else 1))

func _style(key:String):
    if not editing and (not name_box.text.strip_edges() or name_box.text==_default_name(setting)):
        name_box.text=_default_name(key)
    setting=key
    description.text=Chart.STYLES[key][5]+"."
    _highlight(styles,key)

func _start(index:int):
    starter=index
    _highlight(starts,index)

func _save():
    if app.mode!="region_form":return
    var title=name_box.text.strip_edges()
    if not title:
        app.toast("Give your island a name.","help")
        name_box.grab_focus()
        return
    for id in _ordered():
        if id!=editing and db.title(id).to_lower()==title.to_lower():
            app.toast("That island name is already on your map.","help")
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
        app.toast("Island saved","location")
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

