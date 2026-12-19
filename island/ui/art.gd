extends RefCounted
const MEETING=preload("res://meeting/kit.gd").IDS+["files_drawer"]
const BASE=[
    "house","shop","wall","window","door","arch","roof","floor",
    "path","fence","gate","pear_tree","fir","bush","flowers","rock",
    "lamp","mailbox","desk","computer","keyboard","printer","usb","lamp_desk",
    "link","tv","frame","wall_frame","radio","case","basket","shelf",
    "plant","sofa","chair","bed","table","rug","photo","tape",
    "disc","paper","code","archive","fan","hub","otter","puffin",
]+preload("res://garden/garden.gd").IDS+preload("res://workshop/kit.gd").IDS+preload("res://interiors/interiors.gd").IDS+preload("res://board/kit.gd").IDS+preload("res://streams/streams.gd").KINDS+preload("res://patterns/kit.gd").IDS+preload("res://keypad/kit.gd").IDS+["cabinet","wall_cinema","code_pin","tuner","display_rack"]
const Christmas=preload("res://plugins/christmas/kit.gd")
const IDS=["debug_console"]+BASE+MEETING+Christmas.IDS
const CELL=224
const CONSOLE_ART=preload("res://debug_console/miniatures.png")
const PRINTER_ART=preload("res://plugins/snapmaker/assets/miniatures.png")
static var bank:Dictionary={}
static var icons:Dictionary={}
static func icon(kind:String,style:int=0)->Texture2D:
    style=posmod(style,6)
    var key=kind+str(style)
    if icons.has(key):return icons[key]
    if kind in Christmas.PORTRAITS:
        var slot:=Christmas.PORTRAITS.find(kind)
        var portrait:=AtlasTexture.new()
        portrait.atlas=load("res://plugins/christmas/miniatures.png")
        portrait.region=Rect2(Vector2(slot%Christmas.COLUMNS,floori(float(slot)/Christmas.COLUMNS)+style*Christmas.ROWS)*CELL,Vector2.ONE*CELL)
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
    var meeting:=kind in MEETING
    var atlas:=-1 if meeting else style
    if not bank.has(atlas):
        var name="res://meeting/miniatures.png" if meeting else "res://art/miniatures%d.png"%style
        if not ResourceLoader.exists(name):return null
        bank[atlas]=load(name)
    var slot:=MEETING.find(kind) if meeting else BASE.find(kind)
    if slot<0:return null
    var t:=AtlasTexture.new()
    t.atlas=bank[atlas]
    var cell:=Vector2(slot,style) if meeting else Vector2(slot%8,floori(slot/8.))
    t.region=Rect2(cell*CELL,Vector2.ONE*CELL)
    t.filter_clip=true
    icons[key]=t
    return t

static func item(db,o:Dictionary)->Texture2D:
    if o.kind=="pdf" and o.get("filename","").get_extension().to_lower()=="pptx":
        return icon("slide_deck",int(o.style))
    if o.has("pattern") and o.kind in preload("res://patterns/kit.gd").IDS:
        var custom=preload("res://patterns/kit.gd").pocket(o)
        if custom:return custom
    if o.kind=="photo" and o.has("asset"):
        var picture=preload("res://world/props.gd").image(db.image_path(o))
        if picture:return picture
    return icon(o.kind,int(o.style))

