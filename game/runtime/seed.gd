extends RefCounted
## A clear first lawn, a working desk and furnished rooms to explore.
static func make(db) -> Dictionary:
    var scene:=new()
    scene.db=db
    scene._outdoors()
    scene._cottage()
    scene._studio()
    scene._plant()
    return {"put":scene.items,"tiles":scene.tiles}

# Keep the working desk, a few landmarks and an open lawn. The first agent
# lesson can furnish a house here without clearing the player's own builds.
static func landing(db) -> Dictionary:
    var scene := new()
    scene.db = db
    scene.station("shore",4.16,1.45,-.32,0,"studio")
    scene.add("orchard","cherry_tree",2.8,-5.9,.66,3)
    scene.add("west_pear","pear_tree",-8.28,3.38,1.42,0)
    scene.add("door_tulips","tulips",-2.42,5.43,.01,0)
    scene.add("harbour","lamp",-6.65,3.16)
    for z in range(-1,5):
        scene.tile(-1,z)
        scene.tile(0,z)
    scene._pockets()
    var console: Dictionary = scene.add("debug_console","debug_console",0,0,0.,0,{"holder":"bag","slot":4})
    if db.pocket_slots < 5:
        console.holder = "@locker"
        console.slot = 0
    return {"put":scene.items,"tiles":scene.tiles}

var db
var items: Array=[]
var tiles:={}
var where:="bay"
var footprints: Array[Rect2]=[]

func add(id:String,kind:String,x:float,z:float,yaw:=0.,style:=0,properties:={}) -> Dictionary:
    var o:Dictionary=db.create(kind,id,Vector2(x,z),yaw,style,where)
    o.merge(properties,true)
    items.append(o)
    if where=="bay" and not o.holder and not o.on:
        var s:Array=db.catalog[kind].size
        var extent=Vector2(s[0]*absf(cos(yaw))+s[1]*absf(sin(yaw)),s[1]*absf(cos(yaw))+s[0]*absf(sin(yaw)))
        footprints.append(Rect2(Vector2(x,z)-extent*.5,extent))
        if kind in ["house","shop"]:footprints.append(Rect2(x-1.2,z+1.9,2.4,2.1))
    return o

func top(id:String,kind:String,parent:Dictionary,x:float,z:float,yaw:=0.,style:=0,properties:={}) -> Dictionary:
    properties.merge({"on":parent.id,"y":db.catalog[parent.kind].size[2]})
    return add(id,kind,x,z,yaw,style,properties)

func tile(x:int,z:int,style:=0,brush:="path") -> void:
    tiles["%s:%s:%s"%[where,x,z]]={"kind":brush,"style":style}

func station(id:String,x:float,z:float,yaw:float,theme:int,project:String,luxe:=false) -> void:
    var desk:=add(id+"_desk","workbench" if luxe else "desk",x,z,yaw,theme)
    top(id,"computer",desk,-.2,-.19,0.,theme,{"project":project,"name":db.projects[project].name})
    top(id+"_keys","keyboard",desk,-.26,.267,-.035,theme,{"computer":id})
    top(id+"_pad","keypad",desk,-.956,.267,0.,theme,{"computer":id})
    top(id+"_light","lamp_desk",desk,.85,-.16,-.37,theme)
    top(id+"_stick","usb",desk,.694,.25,.19,theme,{"name":"Driftwood USB" if project=="studio" else "Pocket USB"})
    var center=Vector2(x,z)+Vector2(-.04,.44).rotated(-yaw)
    add(id+"_rug","rug",center.x,center.y,yaw,theme)
    center=Vector2(x,z)+Vector2(-.14,1.184).rotated(-yaw)
    add(id+"_seat","desk_chair" if luxe else "chair",center.x,center.y,yaw+PI+.38,theme,{"computer":id})

func _outdoors() -> void:
    add("cottage","house",-4.14,.32,0,0,{"size":1,"name":"Shell Cottage","wall_style":0,"floor_style":0})
    add("printshop","shop",7.4,-5.45,0,1,{"size":2,"name":"The Bindery","wall_style":2,"floor_style":1})
    add("harbour","lamp",-6.65,3.16)
    station("shore",4.16,1.45,-.32,0,"studio")
    add("u1","printer",9.65,-1.75,-.26,0,{"name":db.devices.printers[0].name if db.devices.printers.size()>0 else "3D printer","printer":0})
    add("telly","tv",-8.88,5.37,.34,1)
    add("trunk","case",-4.42,5.16,.2,0)
    var deck:=add("deck","table",-6.49,5.36,.25,1)
    top("daylight","frame",deck,0.,0.,0.,1,{"name":"The first day"})
    top("debug_console","debug_console",deck,.22,.43,-.15,0)
    add("wash","basket",-11.6,-8.37,-.23,0)
    add("wireless","radio",-5.02,6.42,-.09,1)
    add("red_pear","pear_tree",7.38,2.45,-.32,1)
    add("west_pear","pear_tree",-8.28,3.38,1.42,0)
    add("lower_pear","pear_tree",-6.4,8.12,-.5,1)
    add("door_tulips","tulips",-2.42,5.43,.01,0)
    add("orchard","cherry_tree",2.8,-5.9,.66,3)
    add("reading","garden_bench",.03,-13.51,.0,2)
    for z in range(-12,5):
        for x in [-1,0]:tile(x,z)
    for x in range(-5,-1):
        tile(x,3)
        tile(x,4)
    for x in range(1,9):
        tile(x,-2)
        tile(x,-1)
    for x in [6,7]:tile(x,-3)
    for x in range(-12,-5):tile(x,-7,2)
    for z in range(-7,-1):tile(-10,z,2)
    add("picnic","table",-10,-8.38,0.,3)
    top("atlas","link",items.back(),0.,0.,-.4,2,{"url":"https://en.wikipedia.org/","name":"Encyclopedia"})
    for x in [-11,-9]:add("","chair",x,-9.69,0.,1)
    add("field","basket",10.97,-2.7,.55,1)
    add("reserve","shelf",10.92,-4.9,-1.57,1)
    _pockets()

func _pockets() -> void:
    # Pockets have room for all kinds of tools. The first photo, tape,
    # record and letters are copied into the save by the delivery service.
    for row in [["pocket_usb","usb",3],["frame","frame",0],["travel","case",1],["globe","link",0]]:
        var o=add(row[0],row[1],0,0,0.,row[2],{"holder":"bag","slot":items.size()+12})
        if row[1]=="link":
            o.url="https://godotengine.org/"
            o.name="Godot"
    var num:=0
    for o in items:
        if o.holder=="bag":
            o.slot=num
            num+=1

# A real photo stand, radio and spare USB drive on different shelves.
func display(id:String,x:float,z:float,yaw:float,paint:int):
    add(id,"display_rack",x,z,yaw,paint)
    var heights:Array=db.catalog.display_rack.shelves.levels
    add(id+"_photo","frame",-.41,0.,0.,paint,{"on":id,"y":heights[2]})
    add(id+"_dial","tuner",.46,0.,0.,(paint+3)%6,{"on":id,"y":heights[1]})
    add(id+"_stick","usb",-.43,0.,0.,(paint+4)%6,{"on":id,"y":heights[0]})

func _cottage() -> void:
    where="cottage"
    station("cove",-3.54,-2.83,.09,3,"studio",true)
    add("cove_calendar","calendar",-1.28,-4.949,0.,2,{"y":1.35})
    add("den_shelf","wall_shelf",1.08,-4.949,0.,1,{"y":1.54})
    add("plant_stand","hanging_vines",4.81,-4.949,0.,0,{"y":1.03})
    add("cove_clock","wall_clock",-5.002,-4.949,0.,2,{"y":1.51})
    add("sconce","wall_light",-5.949,-2.35,PI*.5,2,{"y":1.47})
    add("rest","bed",4.18,-2.5,0.,0)
    add("sleep","lamp",5.45,-3.6)
    add("bookcase","shelf",-.21,-4.36,0.,3)
    add("wall_notes","board",.62,-2.39,-.23,0,{"project":"studio"})
    add("palms","plant",1.32,-4.23,.49,1)
    add("music","table",-4.4,1.42,.18,0)
    top("hifi","radio",items.back(),0.,-.18,0.,4)
    add("living","rug",2.97,1.53,0.,1)
    add("evening","tv",3.,.25,0.,5)
    add("sit","sofa",3.,2.62,PI,1)
    add("blankets","basket",5.2,3.25)
    add("hearth","case",-2.74,1.25,.2,1)
    add("windowsill","plant",-5.24,-3.56)
    add("wall_art","wall",-3.,-4.74,0.,0)
    add("print","wall_frame",0,.131,0,0,{"on":"wall_art","y":1.14})

func _studio()->void:
    where="printshop"
    station("writing",2.61,-4.43,-.04,1,"paper",true)
    add("write_calendar","calendar",1.17,-5.949,0.,0,{"y":1.29})
    add("store_clock","wall_clock",6.36,-5.949,0.,1,{"y":1.60})
    add("store_light","wall_light",7.53,-5.949,0.,0,{"y":1.54})
    add("sea_print","wall_frame",-4.99,-5.949,0.,1,{"y":1.23})
    add("cuttings","hanging_vines",-6.76,-5.949,0.,2,{"y":1.04})
    add("studio_shelf","wall_shelf",-1.15,-5.949,0.,2,{"y":1.51})
    display("press_gallery",1.97,2.91,-.26,4)
    add("read_divider","book_divider",3.14,4.72,0.,3)
    add("reading_fern","floor_plant",4.95,4.73,-.12,1)
    add("reading_seat","desk_chair",6.36,4.68,PI+.35,0)
    add("tea","tea_table",6.15,3.11,0.,1)
    var art_table:=add("art_table","table",5.56,-2.34,.25,1)
    top("table_fan","fan",art_table,.27,-.23,-.45,1)
    var rack:=add("maildesk","desk",3.68,.73,0.,2)
    top("sort_machine","sorter",rack,-.61,0.,0.,2,{"routes":{"code":"dev_nas","photo":"photo_press","paper":"chalk","model":"dev_nas"},"automatic":true})
    top("photo_press","plotter",rack,.58,0.,0.,2)
    var side:=add("store_end","table",6.38,.74,0.,3)
    top("dev_nas","nas",side,0.,0.,0.,3)
    top("caddy","toolbox",art_table,-.29,.33,.08,2)
    add("herb","plant",6.56,-4.47)
    add("chalk","shelf",4.5,-5.28,0.,1)
    add("musicbox","radio",-4.8,-4.4,.5,2)
    add("loft","rug",-4.4,-2.14,0.,3)
    add("studio_tv","tv",-4.4,-3.54,0.,2)
    add("loveseat","sofa",-4.32,-.94,PI,3)
    add("studio_store","case",-6.63,-2.4)
    for z in [-5,-3,-1,1]:
        add("","arch" if z==-1 else ("window" if z==-3 else "wall"),0,z,PI/2.,1)
    for x in [-1,-3,-5,-7]:add("","door" if x==-3 else "wall",x,2,0.,1)
    for x in range(-8,0):
        for z in range(-6,2):tile(x,z,2,"floor")

func _over_path(footprint:Rect2)->bool:
    for x in range(floori(footprint.position.x),ceili(footprint.end.x)):
        for z in range(floori(footprint.position.y),ceili(footprint.end.y)):
            if tiles.has("bay:%d:%d"%[x,z]):return true
    return false

func _plant()->void:
    where="bay"
    var rng=RandomNumberGenerator.new()
    rng.seed=71
    # Leave two more clearings for project houses besides the east lawn.
    # These are seed-only planting exclusions. Players can build or plant freely.
    footprints.append(Rect2(-16.76,6.62,7.52,7.67))
    footprints.append(Rect2(10.28,-13.53,7.48,7.63))
    var kinds:={"pear_tree":9,"fir":10,"rock":5,"bush":8,"flowers":14}
    for kind in kinds:
        var remaining:int=kinds[kind]
        for attempt in range(800):
            var point:=Vector2(rng.randf_range(-17.9,17.9),rng.randf_range(-14.1,14.1))
            if absf(point.x)<7.4 and point.y>-2.6 and point.y<9.5:continue
            if absf(point.x)<2.3 and point.y>-13.:continue
            if point.x>9. and point.y>2. and point.y<11.:continue
            if tiles.has("bay:%d:%d"%[floori(point.x),floori(point.y)]):continue
            var gap:float={"pear_tree":2.52,"fir":2.53,"rock":1.88,"bush":1.45,"flowers":1.13}[kind]
            var rect:=Rect2(point-Vector2.ONE*gap*.5,Vector2.ONE*gap)
            var ok:=true
            for footprint in footprints:
                if footprint.intersects(rect):
                    ok=false
                    break
            if not ok:continue
            add("",kind,point.x,point.y,rng.randf_range(-.31,.31),rng.randi_range(0,4))
            # Keep the seeded spacing and sequence when a plant reaches over a path.
            if kind!="rock" and _over_path(footprints.back()):items.pop_back()
            if kind in ["fir","pear_tree"]:footprints.append(rect)
            remaining-=1
            if remaining==0:break

