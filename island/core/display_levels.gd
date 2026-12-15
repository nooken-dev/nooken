extends RefCounted
## x, y, z and yaw are always relative to the real support, in metres.
## The rack's catalogue entry is shared with Rust and the live placement ghost.
const NAMES=["Bottom shelf","Middle shelf","Top shelf"]
const STEP:=.025

static func nearest(shelves:Dictionary,y:float)->int:
    var level:=0
    for i in shelves.levels.size():
        if absf(shelves.levels[i]-y)<absf(shelves.levels[level]-y):level=i
    return level

static func name_of(shelves:Dictionary,y:float)->String:
    return NAMES[nearest(shelves,y)]

static func span(size:Array,angle:float)->Vector2:
    var c=absf(cos(angle))
    var s=absf(sin(angle))
    return .5*Vector2(c*size[0]+s*size[1],s*size[0]+c*size[1])

static func fits(shelves:Dictionary,size:Array,angle:float)->bool:
    var half=span(size,angle)
    return half.x<=shelves.width*.5+.0005 and half.y<=shelves.depth*.5+.0005

static func position(entry:Dictionary,descriptor:Dictionary,shelves:Dictionary,at:Vector3,angle:float):
    var half:=span(descriptor.size,angle)
    var x=maxf(0.,shelves.width*.5-half.x)
    var z=maxf(0.,shelves.depth*.5-half.y)
    entry.merge({"x":clampf(snappedf(at.x,STEP),-x,x),"y":shelves.levels[nearest(shelves,at.y)],
        "z":clampf(snappedf(at.z,STEP),-z,z),"yaw":angle},true)

# Intersect a plane through the middle of the case for direct placement.
# At a steep angle the top surface is a more useful hit than the back edge.
static func aim(eye:Vector3,ray:Vector3,shelves:Dictionary,size:Array)->Variant:
    var top:float=shelves.levels.back()
    var hit=Plane(Vector3.UP,top).intersects_ray(eye,ray)
    if hit!=null and absf(hit.x)<=shelves.width*.5 and absf(hit.z)<=shelves.depth*.5:return hit
    if absf(ray.z)<.12:
        var edge=Plane(Vector3.RIGHT,0.).intersects_ray(eye,ray)
        if edge!=null:return Vector3(edge.x,edge.y-size[2]*.33,edge.z)
        return hit
    var face=Plane(Vector3.BACK,0.).intersects_ray(eye,ray)
    if face==null:return null
    face.y-=minf(.29,size[2]*.36)
    return face

# Pick through the actual openings. Reserve the back of each opening for
# the rack itself so an empty space still opens the furniture, never a
# second filing cabinet behind it. The walk collider remains solid.
static func sections(box:AABB,shelves:Dictionary)->Array[AABB]:
    var solids:Array[AABB]=[]
    var side:float=(box.size.x-shelves.width)*.5
    solids.append(AABB(box.position,Vector3(side,box.size.y,box.size.z)))
    solids.append(AABB(Vector3(box.end.x-side,box.position.y,box.position.z),Vector3(side,box.size.y,box.size.z)))
    for y in shelves.levels:
        solids.append(AABB(Vector3(box.position.x,y-shelves.thickness,box.position.z),
            Vector3(box.size.x,shelves.thickness,box.size.z)))
    return solids

static func depth(eye:Vector3,dir:Vector3,unit:Dictionary)->float:
    var dist:=INF
    for part:AABB in unit.sections:
        var result=part.intersects_ray(eye,dir)
        if result!=null:dist=minf(dist,eye.distance_to(result))
    if not is_inf(dist):return dist
    var box:AABB=unit.box
    var far=eye+dir*(eye.length()+box.size.length()+1.)
    var other=box.intersects_ray(far,-dir)
    return eye.distance_to(other) if other!=null else INF

