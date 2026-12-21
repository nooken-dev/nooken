extends RefCounted
## These recipes contain furniture and real project bindings only. The shell
## and everything inside become one reversible transaction at placement.
const Seed=preload("res://runtime/seed.gd")
const LABELS=["Study","Workshop","Media room"]
const GLYPHS=["computer","printer","tv"]
const BLURBS=[
    "Coding desk, research board, reading nook and archive.",
    "Coding desk, 3D printer, file sorter, storage and photo press.",
    "Coding desk, TV, wall cinema, stereo and lounge seating."
]
var inside
var id:=""
var tint:=0
var project:=""

static func outside(db,key:String,at:Vector2,angle:float,paint:int,plan:int)->Dictionary:
    var kind:="shop" if plan==1 else "house"
    var shell:Dictionary=db.create(kind,key,at,angle,paint)
    shell.name=db.project().name.left(60)+" · "+LABELS[plan]
    shell.size=1
    shell.wall_style=paint
    shell.floor_style=paint
    return shell

func furnish(db,shell:Dictionary,plan:int)->Dictionary:
    inside=Seed.new()
    inside.where=shell.id
    inside.db=db
    tint=int(shell.style)
    id=shell.id
    project=db.active
    inside.station(id+"_pc",-3.12,-2.98,.08,tint,project,true)
    _add("wall_clock","clock",-5.,-4.949,0.,0,{"y":1.49})
    _add("calendar","calendar",-1.13,-4.949,0.,2,{"y":1.27})
    _add("wall_shelf","mail",1.13,-4.949,0.,1,{"y":1.47})
    _add("hanging_vines","vine",4.94,-4.949,0.,3,{"y":1.02})
    _add("wall_light","sconce",-5.949,-2.39,PI*.5,1,{"y":1.43})
    _add("floor_plant","green",-5.14,-4.07,.28,3)
    _add("board","board",.12,-3.32,-.15,1,{"project":project})
    match plan:
        0:_study()
        1:_workshop(db)
        2:_cinema()
    return {"put":[shell]+inside.items}

func _add(kind:String,key:String,x:float,z:float,angle:=0.,shift:=0,extra:={})->Dictionary:
    return inside.add(id+"_"+key,kind,x,z,angle,posmod(tint+shift,6),extra)

func _study():
    _add("shelf","books",5.48,3.32,-PI*.5,1)
    _add("plant","leaves",2.73,-4.32,-.07,3)
    _add("cabinet","cabinet",5.25,-2.59,-PI*.5,0)
    _add("rug","lounge",3.38,.37,-.16,3)
    _add("sofa","seat",3.3,-.54,-.16,1)
    _add("lamp","floorlight",5.26,-.28,.26,1)
    var coffee=_add("tea_table","tea",3.14,1.07,-.14,0)
    inside.top(id+"_radio","radio",coffee,-.3,-.04,.10,tint)
    _add("plant","fern",5.17,1.69,-.19,1)
    _add("book_divider","library",-3.32,.57,0.,2)
    var table=_add("table","album",-4.44,3.16,.1,1)
    inside.top(id+"_frame","frame",table,0.,-.09,.17,tint)
    _add("case","chest",-2.34,3.17,.14,4)
    _add("basket","basket",3.89,3.56,.04,0)

func _workshop(db):
    _add("shelf","supplies",5.41,3.34,-PI*.5,1)
    _add("plant","greenery",3.82,-4.23,.21,4)
    var device_name:String=db.devices.printers[0].name if db.devices.printers else "3D printer"
    _add("printer","printer",2.68,-2.57,-.17,0,{"name":device_name,"printer":0})
    var parts=_add("table","supplies_table",4.91,-2.35,-.16,2)
    inside.top(id+"_box","toolbox",parts,.02,.05,.03,tint)
    var table=_add("desk","rack",2.32,.33,0.,1)
    inside.top(id+"_sort","sorter",table,-.61,0.,0.,tint,{"automatic":true,"routes":{"photo":id+"_press","code":id+"_nas","paper":id+"_nas","model":id+"_nas"}})
    inside.top(id+"_press","plotter",table,.58,0.,0.,tint)
    var data=_add("table","data",4.78,.46,.02,2)
    inside.top(id+"_nas","nas",data,0.,0.,0.,tint)
    _add("cabinet","filing",-5.15,.05,PI*.5,2)
    _add("lamp","lamp",-5.14,1.73,.14,4)
    _add("rug","benchmat",-3.29,2.66,.0,2)
    _add("sofa","seat",-3.12,3.42,PI,4)
    _add("basket","basket",4.15,3.4,.19,2)
    _add("case","goods",2.98,3.56,-.16,3)

func _cinema():
    _add("wall_cinema","screen",5.949,2.52,-PI*.5,2,{"y":1.04})
    _add("rug","movie_mat",3.46,-.88,.0,5)
    _add("tv","tv",3.52,-2.99,.0,0)
    _add("sofa","audience",3.52,-.06,PI,3)
    _add("lamp","light",5.1,-3.57,-.04,5)
    _add("case","tapes",5.27,-1.64,-PI*.5,2)
    _add("plant","palm",1.92,-2.64,.08,4)
    inside.display(id+"_display",-5.37,1.97,PI*.5,(tint+1)%6)
    _add("tea_table","vinyl",-3.03,1.6,.14,1)
    _add("rug","salon",-3.28,2.21,.14,0)
    _add("desk_chair","director",-3.05,3.27,PI+.34,2)
    var rack=_add("table","music",3.64,2.95,-.12,0)
    inside.top(id+"_stereo","radio",rack,0.,-.12,.2,tint)
    _add("basket","records",5.18,3.08,-.15,3)
    _add("cabinet","archive",-5.22,-.27,PI*.5,4)

