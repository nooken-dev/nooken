extends RefCounted
## Saved layouts are furniture recipes. They contain relative poses, materials,
## and references to other pieces in the set, never managed file IDs or paths.
const FINISH=["letters","modifiers","accent","wall_style","floor_style","size","automatic","lit","pattern"]
var db

func setup(data):
    db=data
    if not db.journal.has("layouts"):db.journal.layouts=[]

# A saved set may predate the current location or plugin selection. Its
# icon can be a shared item even when a mounted or grouped piece is not.
func available(plan:Dictionary)->bool:
    if not plan.get("pieces",[]):return false
    for part:Dictionary in plan.pieces:
        # Existing recipes can still recreate the passive prop.
        if part.kind=="keypad":continue
        if not db.build_kind_enabled(part.kind):return false
    return true

func _copyable(o:Dictionary)->bool:
    return o.kind!="keypad" and not o.holder and not db.file_or_link(o)

func from_selection(picks:Array)->Dictionary:
    var roots:Array=[]
    var decorators:Array=[]
    var skipped:=0
    for id in picks:
        if not db.objects.has(id):continue
        var selected:Dictionary=db.objects[id]
        if not _copyable(selected):skipped+=1;continue
        if selected.on and selected.on in picks:continue
        if db.spec(id).get("wall",false):
            return {"error":L10n.text("Select the panel too, or place another wall fitting from Homeware.")}
        roots.append(selected)
        for o in db.mounted(id):
            if _copyable(o):decorators.append(o)
            else:skipped+=1
    if not roots:return {"error":L10n.text("Select furniture or scenery to copy. Files and links keep their own identity.")}
    var list=roots+decorators
    var index:={}
    for i in list.size():index[list[i].id]=i
    var first:Transform3D=db.world_transform(roots.front())
    var anchor=Vector2(first.origin.x,first.origin.z)
    var props:=[]
    var icon:String=roots.front().kind
    var yard:=false
    var rigid:=false
    for entry in list:
        var spec:Dictionary=db.spec(entry.id)
        var mounted:bool=index.has(entry.on)
        var pos=Vector2(entry.x,entry.z)
        var yaw:float=entry.yaw
        var height:float=entry.y
        if not mounted:
            var world:Transform3D=db.world_transform(entry)
            pos=Vector2(world.origin.x,world.origin.z)-anchor
            yaw=world.basis.get_euler().y
            if entry.on:height=0.
        var part={"kind":entry.kind,"x":pos.x,"z":pos.y,"y":height,"yaw":yaw,
            "style":int(entry.style),"support":index.get(entry.on,-1)}
        for opt in FINISH:
            if entry.has(opt):part[opt]=entry[opt]
        if entry.has("computer") and index.has(entry.computer):part.pc=index[entry.computer]
        if entry.kind=="sorter":
            part.routes={}
            for kind in entry.get("routes",{}):
                var to:String=entry.routes[kind]
                if index.has(to):part.routes[kind]=index[to]
        if entry.kind=="computer":icon="computer"
        if spec.get("yard",false):yard=true
        if spec.get("segment",false) or spec.get("roof",false):rigid=true
        skipped+=db.inside(entry.id).size()
        props.append(part)
    var plan:={"name":db.catalog[icon].name+" set","icon":icon,"style":props[0].style,"pieces":props,
        "yard":yard,"structure":rigid,"roots":roots.size(),"omitted":skipped}
    if not available(plan):return {"error":L10n.text("Some of these pieces aren’t available here.")}
    return plan

func create(plan:Dictionary,seed:String,origin:Vector2,turn:float,dye:int=-1)->Dictionary:
    var objects:=[]
    var list:Array=plan.pieces
    for i in list.size():
        var part:Dictionary=list[i]
        var support:int=part.support
        var pos=Vector2(part.x,part.z)
        var yaw:float=part.yaw
        if support<0:
            pos=origin+pos.rotated(-turn)
            yaw+=turn
        var id=seed+"_"+str(i)
        var o:Dictionary=db.create(part.kind,id,pos,yaw,dye if dye>=0 else int(part.style))
        o.y=part.y
        if support>=0:o.on=seed+"_"+str(support)
        elif plan.roots>1:o.group=seed
        if part.kind=="computer":
            o.project=db.active
            o.name=db.project().name
        if part.has("pc"):o.computer=seed+"_"+str(int(part.pc))
        if part.has("routes"):
            o.routes={}
            for type in part.routes:o.routes[type]=seed+"_"+str(int(part.routes[type]))
        for field in FINISH:
            if part.has(field):o[field]=part[field]
        objects.append(o)
    return {"put":objects}

func save(layout:Dictionary,title:String)->String:
    if title.strip_edges().is_empty():return L10n.text("Name your layout.")
    var copy=layout.duplicate(true)
    copy.name=title.strip_edges().left(48)
    copy.uid=db.native.uid()
    db.journal.layouts.push_front(copy)
    if not db.persist("journal",db.journal):
        db.journal.layouts.pop_front()
        return db.warning
    return ""

