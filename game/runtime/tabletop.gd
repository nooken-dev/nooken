extends RefCounted
## Shared tabletop projection for Builder and direct dragging. Make the
## object's position and angle local to its support, including rotated desks.
static func locate(stage,mouse:Vector2,descriptor:Dictionary,support:Transform3D,size:Array,yaw:float,angle:float,entry:Dictionary)->String:
    var view:Camera3D=stage.camera
    return locate_ray(view.project_ray_origin(mouse),view.project_ray_normal(mouse),descriptor,
        support,size,yaw,angle,entry,stage.db.spec(entry.on).get("shelves",{}))

# A Windows drop can finish decoding long after the camera has moved.
# Keep its original world ray while sharing the exact in-game snap rules.
static func locate_ray(eye:Vector3,ray:Vector3,descriptor:Dictionary,support:Transform3D,
        size:Array,yaw:float,angle:float,entry:Dictionary,shelves:Dictionary)->String:
    if shelves:
        const Levels=preload("res://runtime/display_levels.gd")
        var inverse:=support.affine_inverse()
        var aim=Levels.aim(inverse*eye,inverse.basis*ray,shelves,descriptor.size)
        if aim==null:return L10n.text("Point at a shelf.")
        var turn:=wrapf(angle-yaw,-PI,PI)
        # A file brought from Pockets faces the aisle, not diagonally across
        # adjacent prints. R and Shift+R can still change its orientation.
        if absf(turn-snappedf(turn,PI*.5))<.245:turn=snappedf(turn,PI*.5)
        Levels.position(entry,descriptor,shelves,aim,turn)
        return ""
    var inverse:=support.affine_inverse()
    var point=Plane(Vector3.UP,size[2]).intersects_ray(inverse*eye,inverse.basis*ray)
    if point==null:return L10n.text("Aim at the table.")
    var local:Vector3=point
    var difference:float=angle-yaw
    var aligned:=snappedf(difference,PI*.5)
    var rotation:=aligned if absf(difference-aligned)<.26 else difference
    var half:=Vector2(descriptor.size[0],descriptor.size[1])*.5
    var dx:=maxf(0.,size[0]*.5-half.x*absf(cos(rotation))-half.y*absf(sin(rotation)))
    var dz:=maxf(0.,size[1]*.5-half.x*absf(sin(rotation))-half.y*absf(cos(rotation)))
    entry.merge({"x":clampf(snappedf(local.x,.025),-dx,dx),"z":clampf(snappedf(local.z,.025),-dz,dz),
        "y":size[2],"yaw":rotation},true)
    return ""

