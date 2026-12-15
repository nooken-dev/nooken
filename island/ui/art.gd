extends RefCounted
const IDS=[
    "house","shop","wall","window","door","arch","roof","floor",
    "path","fence","gate","pear_tree","fir","bush","flowers","rock",
    "lamp","mailbox","desk","computer","keyboard","printer","usb","lamp_desk",
    "link","tv","frame","wall_frame","radio","case","basket","shelf",
    "plant","sofa","chair","bed","table","rug","photo","tape",
    "disc","paper","code","archive","fan","hub","otter","puffin",
]+preload("res://garden/garden.gd").IDS+preload("res://workshop/kit.gd").IDS+preload("res://interiors/interiors.gd").IDS+preload("res://board/kit.gd").IDS+preload("res://streams/streams.gd").KINDS+preload("res://patterns/kit.gd").IDS+preload("res://keypad/kit.gd").IDS+["cabinet","wall_cinema","code_pin","tuner","display_rack"]
const CELL=224
static var bank:Dictionary={}
static var icons:Dictionary={}
static func icon(kind:String,style:int=0)->Texture2D:
    style=posmod(style,6)
    var key=kind+str(style)
    if icons.has(key):return icons[key]
    if not bank.has(style):
        var name="res://art/miniatures%d.png"%style
        if not ResourceLoader.exists(name):return null
        bank[style]=load(name)
    var slot:=IDS.find(kind)
    if slot<0:return null
    var t:=AtlasTexture.new()
    t.atlas=bank[style]
    t.region=Rect2((slot%8)*CELL,floori(slot/8.)*CELL,CELL,CELL)
    t.filter_clip=true
    icons[key]=t
    return t

static func item(db,o:Dictionary)->Texture2D:
    if o.has("pattern") and o.kind in preload("res://patterns/kit.gd").IDS:
        var custom=preload("res://patterns/kit.gd").pocket(o)
        if custom:return custom
    if o.kind=="photo" and o.has("asset"):
        var picture=preload("res://world/props.gd").image(db.image_path(o))
        if picture:return picture
    return icon(o.kind,int(o.style))

