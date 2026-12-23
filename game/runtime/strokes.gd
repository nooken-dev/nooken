extends RefCounted
## A drawing gesture commits one transaction, even for a complete roof.
## The first piece preserves the builder's chosen finish and orientation.
const LINE=["wall","fence"]
const HOUSE=["wall","door","arch","window"]
const GARDEN=["fence","gate"]
var active:=false
var start:=Vector2.ZERO
var swapped:Array=[]
var hidden:={}
var instruction:=""
var db
var stage

func setup(controller):
    db=controller.db
    stage=controller.stage

# An add-on partition can share wall drawing and door swaps without
# becoming a solid mounting surface for pictures and shelves.
func _stroke(kind:String)->String:
    return db.catalog.get(kind,{}).get("stroke",kind)

func accepts(kind:String)->bool:
    return kind=="roof" or _stroke(kind) in LINE

func clear():
    active=false
    instruction=""
    restore()
    swapped.clear()

func restore():
    for id in hidden:
        stage.carried_by_builder.erase(id)
        if stage.nodes.has(id):stage.nodes[id].visible=hidden[id]
    hidden.clear()

func cover():
    restore()
    for id in swapped:
        _hide(id)
        for child in db.mounted(id):_hide(child.id)

func _hide(id:String):
    if stage.nodes.has(id) and not hidden.has(id):
        hidden[id]=stage.nodes[id].visible
        stage.nodes[id].visible=false
        stage.carried_by_builder[id]=true

func _compatible(k:String,prior:String)->bool:
    k=_stroke(k)
    prior=_stroke(prior)
    if k in HOUSE:return prior in HOUSE
    if k in GARDEN:return prior in GARDEN
    return k=="roof" and prior=="roof"

func _code(p:Vector2,heading:float,roof:bool)->Vector3i:
    return Vector3i(roundi(p.x*100.),roundi(p.y*100.),0 if roof else posmod(roundi(heading/(PI*.5)),2))

func candidate(b,p:Vector2,mouse:Variant)->Dictionary:
    swapped.clear()
    var k:String=b.kind
    var roof:bool=k=="roof"
    var heading:float=b.angle
    var at:Vector2=p
    var span:Vector2i=Vector2i.ZERO
    var direct:=false
    var drawing:bool=active and (p-start).length()>.65
    if drawing:
        var delta:=p-start
        at=start
        if roof:
            var snapped:Vector2=b.snap(start,k,heading,false)
            span=Vector2i((b.snap(p,k,heading,false)-snapped)*.5).clamp(Vector2i(-18,-14),Vector2i(18,14))
        else:
            var longitudinal:=absf(delta.y)>absf(delta.x)
            if longitudinal!=(absf(sin(heading))>.5):heading=wrapf(heading+PI*.5,-PI,PI)
            var axis=Vector2.DOWN if longitudinal else Vector2.RIGHT
            var base:Vector2=b.snap(start,k,heading,false)
            var count=clampi(roundi((p-base).dot(axis)*.5),-19,19)
            span=Vector2i(axis)*count
    elif not roof and mouse!=null and not Input.is_key_pressed(KEY_ALT):
        # Pick the face of a standing wall, not the floor behind it. This is
        # what allows swapping a panel for a working doorway in one click.
        var id:String=stage.pick(mouse,"segment")
        if db.objects.has(id):
            var existing:Dictionary=db.objects[id]
            if _compatible(k,existing.kind) and existing.kind!=k:
                direct=true
                at=Vector2(existing.x,existing.z)
                heading=existing.yaw
    if not direct:at=b.snap(at,k,heading,false)
    var prior:={}
    for o in db.objects.values():
        if o.area==db.area and not o.holder and _compatible(k,o.kind):
            prior[_code(Vector2(o.x,o.z),o.yaw,roof)]=o
    var pieces:=[]
    var width=absi(span.x)+1
    var depth=absi(span.y)+1
    if roof and width*depth>100:
        b.reason=L10n.text("Draw up to 100 roof tiles per stroke.")
        return {"put":[]}
    for x in width:
        for z in depth:
            var pos:=at+Vector2(x*signi(span.x),z*signi(span.y))*2.
            var id:String=b.seed if pieces.is_empty() else b.seed+"_"+str(pieces.size())
            var piece:Dictionary=db.create(k,id,pos,heading,b.tint)
            var other:Dictionary=prior.get(_code(pos,heading,roof),{})
            if other:
                # Continue a wall across an existing door without bricking it up.
                if drawing and other.kind!=k:continue
                if other.kind!=k and db.mounted(other.id):
                    b.reason=L10n.text("Move the wall decorations before replacing this panel.")
                piece=other.duplicate(true)
                piece.kind=k
                piece.style=b.tint
                if k!=other.kind:piece.open=false
                swapped.append(other.id)
            pieces.append(piece)
    if not pieces and not b.reason:b.reason=L10n.text("An opening is already here.")
    if drawing and roof:instruction="%d × %d m   ·   Release to roof the area"%[width*2,depth*2]
    elif drawing:instruction="%d m   ·   %d pieces   ·   Release to build"%[maxi(width,depth)*2,pieces.size()]
    elif swapped:
        var old:String=db.objects[swapped[0]].kind
        instruction="Change finish" if old==k else "Replace "+db.catalog[old].name+" with "+db.catalog[k].name
    elif roof:instruction="Drag to fill a roof   ·   H to see roofs"
    elif _stroke(k) in LINE:instruction="Click once or drag a line   ·   R to turn   ·   Alt to ignore existing pieces"
    else:instruction="Place on the ground or click an existing panel   ·   R to turn"
    return {"put":pieces}

