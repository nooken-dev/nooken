extends RefCounted
## Use the visible woodwork to pick an opening. The cheap object box is
## still used in Builder so an arch is easy to move by dragging its middle.
## The three sliding slats on each side retain their own live transforms.
var surfaces:Array[MeshInstance3D]=[]

func _init(root:Node3D):
    if root is MeshInstance3D and root.mesh:surfaces.append(root)
    for piece in root.find_children("*","MeshInstance3D",true,false):
        if piece.mesh and piece.name!="Shade":surfaces.append(piece)

func distance(origin:Vector3,end:Vector3)->float:
    var nearest:=INF
    for part in surfaces:
        if not part.visible:continue
        var inv:=part.global_transform.affine_inverse()
        var a:=inv*origin
        var b:=inv*end
        var mesh:=part.mesh
        if mesh.get_aabb().intersects_segment(a,b)==null:continue
        # Godot caches triangle acceleration data on this shared mesh.
        var triangles:TriangleMesh=mesh.generate_triangle_mesh()
        if not triangles:continue
        var hit:=triangles.intersect_segment(a,b)
        if hit:
            var point:=part.to_global(hit.position)
            nearest=minf(nearest,point.distance_to(origin))
    return nearest

