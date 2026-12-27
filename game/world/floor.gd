extends MeshInstance3D
const INLAY=preload("res://assets/shaders/inlay.gdshader")
const Grass = preload("res://world/scenery/grass.gd")
var grass_mask: ImageTexture
var material:=ShaderMaterial.new()
var surface
var streams:=preload("res://world/streams/streams.gd").new()
var _painted_heights: Dictionary[Vector2i, float] = {}
const NATURAL_HEIGHT := .002
const PAINT_HEIGHT := .013
const OFFSETS=[Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]
const CORNERS=[Vector2i.ZERO,Vector2i.RIGHT,Vector2i.ONE,Vector2i.DOWN]
const TRI=[0,1,2,2,3,0]
func _init():
    add_child(streams)
    material.shader=INLAY
    material.set_shader_parameter("strokes",preload("res://world/scenery/strokes.res"))
    material_override=material
    cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func rebuild(db, extra:Dictionary={}, area: String="") -> void:
    if area.is_empty(): area = db.area
    var map: Dictionary={}
    var outdoors: bool = db.outdoors(area)
    var room_size := Vector2.ZERO
    if not outdoors and not db.location_areas.has(area):
        var extents=Vector2i(db.dimensions(area))
        room_size = Vector2(extents)
        var base={"kind":"floor","style":db.objects[area].get("floor_style",0)}
        for x in range(-extents.x,extents.x):
            for z in range(-extents.y,extents.y):map[Vector2i(x,z)]=base
    material.set_shader_parameter("room_extent",room_size)
    var tiles: Dictionary = db.tiles
    if extra:
        tiles = tiles.duplicate()
        tiles.merge(extra, true)
    var prefix:String=area+":"
    for key:String in tiles:
        if not key.begins_with(prefix) or tiles[key]==null:continue
        var loc=Vector2i(key.get_slice(":",1).to_int(),key.get_slice(":",2).to_int())
        map[loc]=tiles[key]
    # Walking uses committed heights even while the builder previews paint.
    if extra.is_empty():
        _painted_heights.clear()
        if outdoors:
            for cell: Vector2i in map:
                _painted_heights[cell] = NAN if map[cell].kind in ["water", "meadow"] else PAINT_HEIGHT
    # Use the same texture for edits, brush previews and rollback. Updating
    # it in place lets the island and its grass share the current outline.
    if outdoors:
        var mask := Image.create_empty(Grass.FIELD.x,Grass.FIELD.y,false,Image.FORMAT_R8)
        for cell: Vector2i in map:
            mask.set_pixelv(cell + Grass.FIELD/2, Color.WHITE)
        if grass_mask: grass_mask.update(mask)
        else: grass_mask = ImageTexture.create_from_image(mask)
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
            var pos:=Vector3(point.x,.008,point.y)
            if surface:
                pos.y+=.01
                var frame:Transform3D=surface.frame(pos)
                vertices.push_back(frame*pos)
                normals.push_back(frame.basis.y)
            else:
                vertices.push_back(pos)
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
    var flat: float = _painted_heights.get(Vector2i(at.floor()), NATURAL_HEIGHT)
    return streams.height_at(at) if is_nan(flat) else flat


func shared_height(at: Vector2, side: Vector2, toe: Vector2) -> float:
    var cell := at.floor()
    # The negative edge can contain an exact boundary point on the shore.
    if absf(cell.x) >= 19. or absf(cell.y) >= 15.: return NAN
    if side.floor() != cell or toe.floor() != cell: return NAN
    return _painted_heights.get(Vector2i(cell), NATURAL_HEIGHT)
