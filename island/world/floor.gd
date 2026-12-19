extends MeshInstance3D
const INLAY=preload("res://shaders/inlay.gdshader")
var material:=ShaderMaterial.new()
var streams:=preload("res://streams/streams.gd").new()
var _painted: Dictionary = {}
const OFFSETS=[Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]
const CORNERS=[Vector2i.ZERO,Vector2i.RIGHT,Vector2i.ONE,Vector2i.DOWN]
const TRI=[0,1,2,2,3,0]
func _init():
    add_child(streams)
    material.shader=INLAY
    material_override=material
    cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func rebuild(db, extra:Dictionary={}) -> void:
    var map: Dictionary={}
    var outdoors: bool = db.outdoors(db.area)
    if not outdoors:
        var extents=Vector2i(db.dimensions(db.area))
        var base={"kind":"floor","style":db.objects[db.area].get("floor_style",0)}
        for x in range(-extents.x,extents.x):
            for z in range(-extents.y,extents.y):map[Vector2i(x,z)]=base
    var tiles: Dictionary = db.tiles
    if extra:
        tiles = tiles.duplicate()
        tiles.merge(extra, true)
    var prefix:String=db.area+":"
    for key:String in tiles:
        if not key.begins_with(prefix) or tiles[key]==null:continue
        var loc=Vector2i(key.get_slice(":",1).to_int(),key.get_slice(":",2).to_int())
        map[loc]=tiles[key]
    # Walking uses the committed tile kind even while the builder previews paint.
    if extra.is_empty(): _painted = map if outdoors else {}
    map=streams.rebuild(map,outdoors)
    if map.is_empty():
        mesh=null
        return
    var vertices=PackedVector3Array()
    var normals=PackedVector3Array()
    var uvs=PackedVector2Array()
    var indexes=PackedInt32Array()
    var colors=PackedColorArray()
    for p: Vector2i in map:
        var data:Dictionary=map[p]
        var mask:=0
        for n in 4:
            var there:Vector2i=p+OFFSETS[n]
            if map.has(there) and map[there].kind==data.kind:mask|=1<<n
            elif data.kind=="path" and streams.joins_path(there,OFFSETS[n]):mask|=1<<n
        var c=Color8(1 if data.kind=="path" else 2,int(data.style),mask,255)
        var start:=vertices.size()
        for corner:Vector2i in CORNERS:
            var point=p+corner
            vertices.push_back(Vector3(point.x,.008,point.y))
            normals.push_back(Vector3.UP)
            uvs.push_back(Vector2(corner))
            colors.push_back(c)
        for n in TRI:indexes.push_back(start+n)
    var arrays:=[]
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX]=vertices
    arrays[Mesh.ARRAY_NORMAL]=normals
    arrays[Mesh.ARRAY_TEX_UV]=uvs
    arrays[Mesh.ARRAY_COLOR]=colors
    arrays[Mesh.ARRAY_INDEX]=indexes
    var made=ArrayMesh.new()
    made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
    mesh=made


func painted_height(at: Vector2) -> float:
    var tile: Dictionary = _painted.get(Vector2i(at.floor()), {})
    if not tile: return .002
    if tile.kind in ["water", "meadow"]: return streams.height_at(at)
    return .013
