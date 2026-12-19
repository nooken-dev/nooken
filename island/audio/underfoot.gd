extends RefCounted
## A heel lands directly on the painted material. Height alone cannot tell
## a cobblestone from a boardwalk, a rug, or the bank of a crossing.
var _rugs:Array[Dictionary]=[]

func rebuild(stage):
    _rugs.clear()
    for data:Dictionary in stage.boxes.values():
        if data.kind in ["rug","crest_rug","snowflake_rug"]:_rugs.append(data)

func sample(stage,at:Vector2)->String:
    var db=stage.db
    var outdoors:bool=db.outdoors(db.area)
    if outdoors:
        # The stream owns the ripples as well as narrow stepping stones.
        var stream:String=stage.ground.streams.step(at)
        if stream=="water":return stream
        if _woven(at):return "rug"
        var material:=stream if stream else _dry(stage,at)
        var sky:String=stage.weather.mode
        if sky!="Clear" and not stage.weather.is_sheltered(at):
            if sky=="Snow":return "snow"
            if sky=="Rain" and material in ["stone","wood","dirt"]:return "wet"
        return material
    if _woven(at):return "rug"
    var room:Dictionary=db.objects.get(db.area,{})
    var cell:Dictionary=db.tiles.get("%s:%d:%d"%[db.area,floori(at.x),floori(at.y)],{})
    return _paint(cell.get("kind","floor"),int(cell.get("style",room.get("floor_style",0))))

func _woven(at:Vector2)->bool:
    var p:=Vector3(at.x,0.,at.y)
    for rug in _rugs:
        var local:Vector3=rug.inv*p
        var extents:Vector3=rug.box.size*.5
        if absf(local.x)<extents.x and absf(local.z)<extents.z:return true
    return false

static func _dry(stage,at:Vector2)->String:
    if at.y>19.8 and absf(at.x)<2.26:return "wood"
    if stage.altitude(at)<-.15:return "sand"
    var db=stage.db
    var coords:=Vector2i(at.floor())
    var cell:Dictionary=db.tiles.get("%s:%d:%d"%[db.area,coords.x,coords.y],{})
    if not cell:return "grass"
    # Follow the bevel and adjoining edges of the inlay shader. The dirt
    # brush has a few millimetres of decorative grain along the margin.
    if cell.kind=="path":
        var q:=at-Vector2(coords)-Vector2.ONE*.5
        if maxf(absf(q.x),absf(q.y))>.349:
            var ax:=_edge(db,coords+(Vector2i.LEFT if q.x<0. else Vector2i.RIGHT))
            var az:=_edge(db,coords+(Vector2i.UP if q.y<0. else Vector2i.DOWN))
            var side:=q.abs()-Vector2(ax,az)+Vector2.ONE*.277
            if side.max(Vector2.ZERO).length_squared()>.277*.277:return "grass"
    return _paint(cell.kind,int(cell.get("style",0)))

static func _edge(db,loc:Vector2i)->float:
    var n:Dictionary=db.tiles.get("%s:%d:%d"%[db.area,loc.x,loc.y],{})
    var join:bool=n.get("kind")=="path" or (n.get("kind")=="water" and int(n.get("style",0))>=3)
    return .84 if join else .427

static func _paint(kind:String,style:int)->String:
    if kind=="path":
        if style==0:return "dirt"
        return "wood" if style==4 else "stone"
    if kind=="floor":return "stone" if style in [2,3] else "wood"
    return "grass"

