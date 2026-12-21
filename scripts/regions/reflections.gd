extends SceneTree
## Project the actual shoreline meshes into eight small colour / depth tiles.
## This is an offline bake. No additional scene rendering happens in the game.

const Region := preload("res://world/regions/region.gd")
const Pieces := preload("res://world/scenery/pieces.gd")
const Bay := preload("res://world/scenery/bay.gd")
const W := 256
const H := 128
const SUN := Vector3(-.419,.732,.536)
var output := ProjectSettings.globalize_path("res://../").simplify_path().trim_suffix("/")
var atlas := Image.create_empty(W*2,H*8,false,Image.FORMAT_RGBA8)
var depth := PackedFloat32Array()


func _initialize() -> void:
    bake.call_deferred()


func bake() -> void:
    if not output.ends_with("/target/regions"):
        printerr("Use an isolated copy under target/regions/island only.")
        quit(1)
        return
    var island := Bay.new()
    root.add_child(island)
    island.setup()
    atlas.fill(Color(.0,.0,.0,.0))
    depth.resize(W*H)
    for i in Region.IDS.size():
        var icon := Region.landmark(Region.IDS[i])
        depth.fill(-INF)
        paint(icon.mesh,i,Vector3(22.,10.5,-1.))
        if i == 0:
            paint(island._seascape.get_node("Spring").mesh,i,Vector3(22.,10.5,-1.),false,true)
        icon.free()
    island.free()
    for i in 3:
        depth.fill(-INF)
        var label: String = ["sloop","dinghy","pier"][i]
        var extent: Vector3 = [Vector3(4.6,4.6,-.5),Vector3(4.6,2.5,-.5),Vector3(10.4,3.6,-1.)][i]
        paint(Pieces.mesh_for(label),5+i,extent,i>0)
    atlas.generate_mipmaps()
    var texture := ImageTexture.create_from_image(atlas)
    var err := ResourceSaver.save(texture,output.path_join("reflection_atlas.res"),ResourceSaver.FLAG_COMPRESS)
    print("Baked ",atlas.get_size()," code ",err)
    quit(1 if err else 0)


func paint(mesh: Mesh, tile: int, bounds: Vector3, rotate: bool = false, spring: bool = false) -> void:
    var data := mesh.surface_get_arrays(0)
    var verts: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
    var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
    var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
    var index: PackedInt32Array = data[Mesh.ARRAY_INDEX]
    var colors := PackedColorArray()
    if not spring:
        colors = data[Mesh.ARRAY_COLOR]
    var screen := PackedVector2Array()
    var shade := PackedColorArray()
    var xy := Vector2i(W*(tile%2),H*floori(tile*.5))
    var power := 0.
    for i in verts.size():
        var p := verts[i]
        var n := normals[i]
        if tile==7:
            p.z -= 24.38
        if rotate:
            p = Vector3(p.z,p.y,-p.x)
            n = Vector3(n.z,n.y,-n.x)
        screen.append(Vector2(W*(.5+p.x/bounds.x),H*(1.-(p.y-bounds.z)/bounds.y)))
        verts[i] = p
        var tag := roundi(uv[i].x*32.) if not spring else 0
        var base := colors[i] if not spring else Color(.57,.872,.97)
        var value := base*(.416+.707*maxf(.0,n.dot(SUN)))
        value.a = .0
        if tag in [8,9,19]:
            value.a = .921 if tag==8 else 1.
            power += 1.
        shade.append(value)
    for j in range(0,index.size(),3):
        var i0 := index[j]
        var i1 := index[j+1]
        var i2 := index[j+2]
        var a := screen[i0]
        var b := screen[i1]
        var c := screen[i2]
        var v := b-a
        var u := c-a
        var det := v.cross(u)
        if absf(det)<.000001:
            continue
        var low := Vector2i(a.min(b).min(c).floor()).maxi(0)
        var high := Vector2i(a.max(b).max(c).ceil()).min(Vector2i(W,H))
        for y in range(low.y,high.y):
            for x in range(low.x,high.x):
                var pt := Vector2(x+.5,y+.5)-a
                var wb := pt.cross(u)/det
                var wc := v.cross(pt)/det
                var wa := 1.-wb-wc
                if minf(wa,minf(wb,wc))<-.00001:
                    continue
                var z := verts[i0].z*wa+verts[i1].z*wb+verts[i2].z*wc
                var k := x+W*y
                if z<=depth[k]:
                    continue
                depth[k] = z
                var color := shade[i0]*wa+shade[i1]*wb+shade[i2]*wc
                # The second page keeps depth and lamp intensity independent
                # of coverage. Filter all three together to avoid false glints.
                var attributes := Color(clampf(.445+z*.063,.069,.755),color.a,.0,1.)
                color.a = 1.
                atlas.set_pixel(x+xy.x,y+xy.y,color)
                atlas.set_pixel(x+xy.x,y+xy.y+4*H,attributes)
    print("Tile ",tile," triangles ",floori(index.size()/3.)," light vertices ",power)
