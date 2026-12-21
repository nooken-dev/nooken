extends SceneTree
## Asset compiler. It never opens a player profile or starts the game.
const Props = preload("res://world/props.gd")
const Actor = preload("res://world/people/actor.gd")
const Deck = preload("res://plugins/external/phone/deck.gd")
const Region = preload("res://world/regions/region.gd")
const Bay = preload("res://world/scenery/bay.gd")
const Art = preload("res://ui/art.gd")
const Ink = preload("res://ui/ink.gd")
const BADGES := "res://assets/badges/"

class SeedIds:
    var next := 0
    func uid() -> String:
        next += 1
        return "seed_%04d" % next

var out: String
var binary: FileAccess
var streams := {}
var meshes := {}
var models := {}
var clips := {}

func _initialize():
    compile.call_deferred()

# Keep the original app illustrations and line glyphs in one padded UI atlas.
# Glyphs are white so Unreal can tint them without loading another texture.
func interface_atlas() -> Dictionary:
    var tiles := {}
    var keys: Array = Ink.STROKES.keys()
    keys.sort()
    for key in keys:
        var glyph = Ink.line(key).get_image()
        glyph.clear_mipmaps()
        tiles["line/" + key] = glyph
    for file in DirAccess.get_files_at(BADGES):
        if not file.ends_with(".svg"): continue
        var badge := Image.new()
        if badge.load_svg_from_string(FileAccess.get_file_as_string(BADGES + file), 2.) != OK:
            return {}
        tiles[file.get_basename()] = badge
    for key in Deck.TRACKS:
        var cover := Deck.art(key)
        if not cover: continue
        var sleeve := cover.get_image()
        if sleeve.is_compressed() and sleeve.decompress() != OK: continue
        sleeve.clear_mipmaps()
        tiles["art/" + key] = sleeve
    var atlas := Image.create(1024, ceili(tiles.size()/8.)*128, false, Image.FORMAT_RGBA8)
    var table := {}
    for key in tiles:
        var image: Image = tiles[key]
        image.convert(Image.FORMAT_RGBA8)
        image.fix_alpha_edges()
        var size := 72 if key.begins_with("line/") else 120
        if image.get_size() != Vector2i(size, size):
            image.resize(size, size, Image.INTERPOLATE_LANCZOS)
        var cell := Vector2i(table.size()%8, floori(table.size()/8.))*128 + Vector2i(4,4)
        atlas.blit_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), cell)
        table[key] = [cell.x, cell.y, size]
    if atlas.save_png(out.path_join("Interface.png")) != OK: return {}
    return table

func compile():
    var args := OS.get_cmdline_user_args()
    if args.is_empty() or args.size() > 2:
        push_error("Pass the asset output directory and an optional shared catalog path.")
        quit(2)
        return
    var catalog_path := ProjectSettings.globalize_path("res://../platform/bridge/catalog.json")
    if args.size() == 2:
        catalog_path = args[1]
    var catalog: Variant = JSON.parse_string(FileAccess.get_file_as_string(catalog_path))
    if not catalog is Dictionary or catalog.is_empty():
        push_error("Cannot read the Puffin Bay catalog at " + catalog_path)
        quit(1)
        return
    out = args[0]
    DirAccess.make_dir_recursive_absolute(out)
    var interface_tiles := interface_atlas()
    if interface_tiles.is_empty():
        push_error("Cannot export the Puffin Bay interface.")
        quit(1)
        return
    var db = preload("res://runtime/state.gd").new()
    db.root = out
    db.native = SeedIds.new()
    db.catalog = catalog
    Art.PluginItems.merge_catalog(db.catalog)
    var catalog_file := FileAccess.open(out.path_join("catalog.json"), FileAccess.WRITE)
    if not catalog_file or not catalog_file.store_string(JSON.stringify(db.catalog, "", false)):
        push_error("Cannot export the Puffin Bay catalog.")
        quit(1)
        return
    catalog_file.close()
    db.projects = {"studio":{"name":"Seaside Studio"},"paper":{"name":"Field Notes"}}
    db.devices = {"printers":[]}
    var seed_data = preload("res://runtime/seed.gd").make(db)
    var gifts = preload("res://runtime/services.gd").new()
    gifts.db = db
    gifts._souvenirs()
    for delivery in gifts.deliveries:
        if delivery.params.has("path"):
            delivery.params.path = delivery.params.path.get_file()
    var welcome = gifts.deliveries
    gifts.free()
    binary = FileAccess.open(out.path_join("Meshes.bin"), FileAccess.WRITE)
    binary.store_buffer("BAY2".to_ascii_buffer())
    for kind in db.catalog:
        if db.catalog[kind].get("paint",false): continue
        var piece := Props.make(kind)
        root.add_child(piece)
        collect(kind,piece)
        if kind in ["door","gate"]:
            Props.Kit.set_open(piece,1.)
            collect(kind+"_open",piece)
        piece.free()
    var bay := Bay.new()
    root.add_child(bay)
    bay.setup()
    var outline := []
    for point in preload("res://world/footpath.gd")._outline(bay):
        outline.append([point.x,point.y])
    var heights := PackedFloat32Array()
    for z in range(-210,301):
        for x in range(-260,261):
            heights.append(bay.ground_height(Vector2(x,z)*.1))
    var terrain := FileAccess.open(out.path_join("Coast.bin"),FileAccess.WRITE)
    terrain.store_buffer(heights.to_byte_array())
    terrain.close()
    for region in Region.IDS:
        bay.set_region(region)
        collect("coast_"+region,bay)
    bay.free()
    for actor in ["player","otter","puffin"]:
        rig(actor)
    binary.close()
    var kit := []
    for line in Props.Kit.DYES:
        kit.append(Array(line.split(" ")))
    var meta := {
        "format":2, "models":models, "meshes":meshes, "clips":clips, "ui":interface_tiles,
        "seed":seed_data, "welcome":welcome, "icons":Art.IDS, "outline":outline,
        "outfits":Actor._SWATCHES, "hair":Actor._HAIR, "skin":Actor._SKIN,
        "hats":Actor.HAT_NAMES, "styles":Actor.STYLE_NAMES,
        "hairNames":Actor.HAIR_NAMES, "skinNames":Actor.SKIN_NAMES,
        "garden":palettes(Props.Garden.PALETTES), "scenery":palettes(Props.Pieces.PALETTES),
        "kit":kit, "tracks":Deck.TRACKS, "stations":Deck.LISTS, "stationNames":Deck.NAMES,
        "regions":Region.IDS, "regionNames":Region.STYLE_NAMES
    }
    var f := FileAccess.open(out.path_join("Island.json"),FileAccess.WRITE)
    f.store_string(JSON.stringify(meta))
    f.close()
    print("BAY assets: ", models.size(), " models, ", meshes.size(), " unique surfaces, ",seed_data.put.size()," objects")
    quit()

func palettes(rows: Array) -> Array:
    var values := []
    for row in rows:
        var colors: Array = row.slice(0,-1)
        colors.append_array([row.back().x,row.back().y,row.back().z])
        values.append(colors)
    return values

# A shared source mesh is written once, even for hundreds of island instances.
func surface(mesh: Mesh, index: int, fabric: bool) -> String:
    var key := str(mesh.get_instance_id())+"_"+str(index)
    if streams.has(key): return streams[key]
    var a := mesh.surface_get_arrays(index)
    var points: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
    var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL] if a[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
    var colors: PackedColorArray = a[Mesh.ARRAY_COLOR] if a[Mesh.ARRAY_COLOR] != null else PackedColorArray()
    var channel := Mesh.ARRAY_TEX_UV2 if fabric else Mesh.ARRAY_TEX_UV
    var uv: PackedVector2Array = a[channel] if a[channel] != null else PackedVector2Array()
    var indices: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
    if indices.is_empty():
        for i in points.size(): indices.append(i)
    var id := str(meshes.size())
    meshes[id] = [binary.get_position(),points.size(),indices.size(),normals.size(),colors.size(),uv.size()]
    for data in [points,normals,colors,uv,indices]: binary.store_buffer(data.to_byte_array())
    streams[key] = id
    return id

func transform_data(x: Transform3D) -> Array:
    var q := x.basis.orthonormalized().get_rotation_quaternion()
    var s := x.basis.get_scale()
    return [x.origin.x,x.origin.y,x.origin.z,q.x,q.y,q.z,q.w,s.x,s.y,s.z]

func collect(label: String, parent: Node3D, actor := false) -> Array:
    var parts := []
    var bones := []
    var nodes := parent.find_children("*","MeshInstance3D",true,false)
    if parent is MeshInstance3D: nodes.push_front(parent)
    for item: MeshInstance3D in nodes:
        if not item.mesh or (not actor and not item.is_visible_in_tree()): continue
        for index in item.mesh.get_surface_count():
            var mat := item.get_active_material(index)
            var name := "solid"
            if mat is ShaderMaterial and mat.shader:
                name = mat.shader.resource_path.get_file().get_basename()
            if name in ["contact","cloud","foam","shorewash","drift","spray","flight","fireflies","chimney"]: continue
            if mat is StandardMaterial3D and mat.transparency!=BaseMaterial3D.TRANSPARENCY_DISABLED: continue
            var id := surface(item.mesh,index,name in ["fabric","visor","wristwatch"])
            parts.append({"name":str(item.name),"mesh":id,"shader":name,"pose":transform_data(item.global_transform),"visible":item.is_visible_in_tree()})
            bones.append(item)
    models[label] = parts
    return bones

func rig(kind: String):
    var actor := Actor.new()
    root.add_child(actor)
    actor.setup(kind)
    actor._rng.seed = 19
    actor._age = 0.
    actor._blink = 1.65
    # Create the field kit before collecting the otter's parts. Its folder,
    # magnifier and laptop have their own motion and visibility tracks.
    if kind=="otter":
        actor.set_assignment("search")
        actor.set_assignment("")
    if kind=="player":
        actor.attach_accessory(&"puffin.watch", &"ForearmL", preload("res://plugins/bundled/watch/wristwatch.gd").new())
        actor.attach_accessory(&"puffin.visor", &"Head", preload("res://plugins/bundled/visor/visor.gd").new())
    var parts := collect(kind,actor,true)
    parts.append(actor.hand_socket)
    var tracks := {}
    var actions := ["idle","walk","run","wave"]
    var assignments := ["search","read","carry","command","web","tool","edit","reply","plan","think","question","done"]
    if kind=="otter":
        actions.append_array(assignments)
        actions.append("carry_walk")
    if kind=="player":
        actions.append_array(["carry","carry_walk","sit","work","phone","watch","joy","thinking","sleepy","pickup","place","build","greet","tap"])
    for action in actions:
        var speed := 0.
        if action in ["walk","carry_walk"]: speed = 2.94 if kind=="player" else 1.15
        if action=="run": speed = 5.45
        var state: String = {"carry_walk":"carry","walk":"","run":"","idle":""}.get(action,action)
        if kind=="otter":
            actor.set_assignment("carry" if action=="carry_walk" else (action if action in assignments else ""))
            if actor.assignment: state=""
        var seated: bool = action in ["sit","work"]
        var duration := 2.22
        if speed>0.:
            var pace := speed / actor._model.scale.x
            duration = 1./(.80+.515*sqrt(pace)+.088*pace)
        var beat: bool = Actor._LENGTH.has(action) or Actor._DAILY.LENGTH.has(action)
        if kind=="otter" and actor.assignment: beat=false
        if beat:
            duration = Actor._LENGTH.get(action,Actor._DAILY.LENGTH.get(action,1.))
            state = ""
        var frames := maxi(24,ceili(duration*30.))
        var dt := duration/frames
        for i in ceili(.8/dt):
            actor.position.z += speed * dt
            actor.pose(speed,state,dt,seated)
        if beat: actor.gesture(action)
        tracks[action] = [binary.get_position(),frames,duration]
        for i in frames:
            actor.position.z += speed * dt
            actor.pose(speed,state,dt,seated)
            var row := PackedFloat32Array()
            for part in parts:
                var tr: Transform3D = actor.global_transform.affine_inverse() * part.global_transform
                row.append_array(PackedFloat32Array(transform_data(tr)))
                row.append(1. if part.is_visible_in_tree() else 0.)
            binary.store_buffer(row.to_byte_array())
    clips[kind] = tracks
    actor.free()
