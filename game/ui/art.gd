extends RefCounted
const PluginItems=preload("res://plugins/host/items.gd")
const Furniture=preload("res://features/objects/furniture/kit.gd")
const BASE=[
    "house","shop","wall","window","door","arch","roof","floor",
    "path","fence","gate","pear_tree","fir","bush","flowers","rock",
    "lamp","mailbox","desk","computer","keyboard","printer","usb","lamp_desk",
    "link","tv","frame","wall_frame","radio","case","basket","shelf",
    "plant","sofa","chair","bed","table","rug","photo","tape",
    "disc","paper","code","archive","fan","hub","otter","puffin",
]+preload("res://features/garden/garden.gd").IDS+preload("res://features/workshop/kit.gd").IDS+preload("res://features/interiors/interiors.gd").IDS+preload("res://features/board/kit.gd").IDS+preload("res://world/streams/streams.gd").KINDS+preload("res://features/patterns/kit.gd").IDS+preload("res://features/keypad/kit.gd").IDS+["cabinet","wall_cinema","code_pin","tuner","display_rack"]
const Holiday=preload("res://world/holiday_content.gd")
const CORE_IDS=["debug_console"]+BASE+Furniture.PORTRAITS+Holiday.IDS
static var IDS:Array:
    get:return CORE_IDS+PluginItems._kits.keys()
const CELL=224
const CONSOLE_ART=preload("res://ui/debug_console/miniatures.png")
const PRINTER_ART=preload("res://features/objects/assets/printer-miniatures.png")
static var bank:Dictionary={}
static var icons:Dictionary={}
static func icon(kind:String,style:int=0)->Texture2D:
    style=posmod(style,6)
    var key=kind+str(style)
    if icons.has(key):return icons[key]
    if kind in Holiday.PORTRAITS:
        var christmas := preload("res://plugins/host/optional.gd").script("christmas/kit.gd")
        if not christmas:return null
        var slot:=Holiday.PORTRAITS.find(kind)
        var portrait:=AtlasTexture.new()
        portrait.atlas=load("res://plugins/external/christmas/miniatures.png")
        portrait.region=Rect2(Vector2(slot%christmas.COLUMNS,floori(float(slot)/christmas.COLUMNS)+style*christmas.ROWS)*CELL,Vector2.ONE*CELL)
        portrait.filter_clip=true
        icons[key]=portrait
        return portrait
    if kind in ["debug_console","printer"]:
        var cropped:=AtlasTexture.new()
        cropped.atlas=CONSOLE_ART if kind=="debug_console" else PRINTER_ART
        var side:=cropped.atlas.get_height()
        cropped.region=Rect2(style*side,0,side,side)
        cropped.filter_clip=true
        icons[key]=cropped
        return cropped
    var provided:=Furniture.portrait(kind,style,CELL) if kind in Furniture.PORTRAITS else PluginItems.portrait(kind,style)
    if provided:
        icons[key]=provided
        return provided
    if not bank.has(style):
        var name="res://assets/art/miniatures%d.png"%style
        if not ResourceLoader.exists(name):return null
        bank[style]=load(name)
    var slot:=BASE.find(kind)
    if slot<0:return null
    var t:=AtlasTexture.new()
    t.atlas=bank[style]
    var cell:=Vector2(slot%8,floori(slot/8.))
    t.region=Rect2(cell*CELL,Vector2.ONE*CELL)
    t.filter_clip=true
    icons[key]=t
    return t

static func item(db,o:Dictionary)->Texture2D:
    if o.kind.begins_with(db.SharedObjects.PREFIX):
        var shared: Texture2D = db.shared_objects.portrait(o.kind)
        return shared if shared else icon("case")
    if o.has("pattern") and o.kind in preload("res://features/patterns/kit.gd").IDS:
        var custom=preload("res://features/patterns/kit.gd").pocket(o)
        if custom:return custom
    if o.kind=="photo" and o.has("asset"):
        var picture=preload("res://world/props.gd").image(db.image_path(o))
        if picture:return picture
    return icon(Furniture.item_portrait(o),int(o.style))

