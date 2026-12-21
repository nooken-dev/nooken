extends Node3D
## Batch one design at a time. A stable cell seed keeps every untouched
## stone, tuft and blossom in place when another brush stroke changes the map.
const SURFACE := preload("res://world/streams/pigment.gdshader")
const IDS := ["moss","clover","daisies","buttercups","poppies","lavender",
    "pebbles","rushes","deck","steps","lotus"]
const CARDINAL := [Vector2i.DOWN,Vector2i.RIGHT,Vector2i.UP,Vector2i.LEFT]
const STONES := 6
const REEDS := 7
const DECK := 8
const STEPS := 9
const LOTUS := 10
static var _meshes := {}
var paint := ShaderMaterial.new()
var batches := {}
var _rng := RandomNumberGenerator.new()
var _groups := []


func _init() -> void:
    name = "Riverbanks"
    paint.shader = SURFACE
    for _k in IDS:
        _groups.append([])


static func _shape(id: String) -> Mesh:
    if not _meshes.has(id):
        var scene := load("res://world/streams/%s.glb"%id) as PackedScene
        var root := scene.instantiate()
        var form := root as MeshInstance3D
        if not form:
            form = root.find_children("*","MeshInstance3D",true,false).front()
        _meshes[id] = form.mesh
        root.free()
    return _meshes[id]


func _insert(kind: int, p: Vector2, a: float, size := 1., tall := 1.) -> void:
    var basis := Basis(Vector3.UP,a).scaled(Vector3(size,size*tall,size))
    _groups[kind].append(Transform3D(basis,Vector3(p.x,.0,p.y)))


func rebuild(tiles: Dictionary, preview: bool) -> void:
    for group: Array in _groups:
        group.clear()
    for tile: Vector2i in tiles:
        var code: int = tiles[tile]
        _rng.seed = hash(tile)+91295
        var p := Vector2(tile)+Vector2.ONE*.5
        if code>=6:
            var jitter := Vector2(_rng.randf()-.5,_rng.randf()-.5)*.112
            _insert(code-6,p+jitter,_rng.randf()*TAU,_rng.randf_range(.826,1.143),_rng.randf_range(.821,1.167))
            continue
        if code>=4:
            _insert(DECK,p,.0 if code==4 else PI*.5)
            continue
        if code==3:
            _insert(STEPS,p,(hash(tile)%4)*PI*.5)
        if code==2 and (preview or _rng.randf()<.373):
            var side := Vector2.from_angle(_rng.randf()*TAU)
            _insert(LOTUS,p+side*.167,_rng.randf()*TAU,_rng.randf_range(.763,1.07))
        for normal: Vector2i in CARDINAL:
            var edge := tile+normal
            if tiles.get(edge,6)<6:
                continue
            var right := Vector2i(normal.y,-normal.x)
            var plus: bool = tiles.get(edge+right,6)<6
            var minus: bool = tiles.get(edge-right,6)<6
            if plus and minus:
                continue
            var diagonal := float(plus)-float(minus)
            var length := _rng.randf_range(.57,.994)
            var bias := _rng.randf_range(-.124,.124)-diagonal*.139
            if code==3:
                length *= .684
                bias = .248 if bias>.0 else -.248
            var place := p+Vector2(normal)*_rng.randf_range(.395,.439)+Vector2(right)*bias
            var turn := atan2(float(normal.x),float(normal.y))
            turn += _rng.randf_range(-.157,.157)-diagonal*.547
            if _rng.randf()>.5:
                turn += PI
            if _rng.randf()<.823 or preview:
                _insert(STONES,place,turn,length,_rng.randf_range(.757,1.087))
            if _rng.randf()<.212 or (preview and normal==Vector2i.UP):
                _insert(REEDS,place+Vector2(normal)*.032,turn,_rng.randf_range(.681,1.082))
    var active := {}
    for i in IDS.size():
        var items: Array = _groups[i]
        if items.is_empty():
            continue
        # A small bed needs just one draw. Large repeated plantings are split
        # into 8 m plots so the frustum also culls off-camera triangles.
        if items.size()<138:
            active[i] = true
            _apply(i,i,items,AABB())
            continue
        var cells := {}
        for mount: Transform3D in items:
            var column := floori((mount.origin.x+20.)*.125)
            var row := floori((mount.origin.z+16.)*.125)
            var cell := Vector2i(column,row)
            if not cells.has(cell):
                cells[cell] = []
            cells[cell].append(mount)
        for cell: Vector2i in cells:
            var key := i+(1+cell.x+5*cell.y)*IDS.size()
            var bounds := AABB(Vector3(cell.x*8.-20.57,-.05,cell.y*8.-16.57),Vector3(9.14,.571,9.14))
            active[key] = true
            _apply(i,key,cells[cell],bounds)
    for key: int in batches:
        if not active.has(key):
            batches[key].hide()


func _apply(i: int, key: int, items: Array, bounds: AABB) -> void:
    var batch := batches.get(key) as MultiMeshInstance3D
    if not batch:
        batch = MultiMeshInstance3D.new()
        batch.name = IDS[i].to_pascal_case()+str(key)
        batch.multimesh = MultiMesh.new()
        batch.multimesh.transform_format = MultiMesh.TRANSFORM_3D
        batch.multimesh.mesh = _shape(IDS[i])
        batch.multimesh.custom_aabb = bounds
        batch.extra_cull_margin = .049
        batch.material_override = paint
        batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        batches[key] = batch
        add_child(batch)
    var group := batch.multimesh
    if items.size()>group.instance_count:
        group.instance_count = maxi(group.instance_count*2,items.size())
    for j in items.size():
        group.set_instance_transform(j,items[j])
    group.visible_instance_count = items.size()
    batch.show()
