extends RefCounted
const Holiday=preload("res://world/holiday_content.gd")
const Optional=preload("res://plugins/host/optional.gd")
const Pieces=preload("res://world/scenery/pieces.gd")
const Kit=preload("res://features/objects/kit.gd")
const Compass=preload("res://features/objects/compass.gd")
const Garden=preload("res://features/garden/garden.gd")
const Interiors=preload("res://features/interiors/interiors.gd")
const Cinema=preload("res://features/cinema/kit.gd")
const Cabinet=preload("res://features/archive/cabinet.gd")
const Keypads=preload("res://features/keypad/kit.gd")
const Patterns=preload("res://features/patterns/kit.gd")
const Boards=preload("res://features/board/kit.gd")
const Furniture=preload("res://features/objects/furniture/kit.gd")
const PluginItems=preload("res://plugins/host/items.gd")
const Workshop=preload("res://features/workshop/kit.gd")
const LiveModel=preload("res://plugins/host/live_model.gd")
const SURFACE=preload("res://assets/shaders/surface.gdshader")
const CONTACT=preload("res://world/scenery/contact.gdshader")
const OUTDOOR=["house","shop","pear_tree","fir","rock","bush","flowers","lamp","fence","mailbox"]+Garden.IDS

# Shared only while constructing a set of ghosts. Many storage devices
# (e.g. USB drives) never display their contents, so wait for a model to ask.
class PreviewContents:
    var ids := []
    var by_holder := {}

static var _shadow:PlaneMesh
static var _images:Dictionary={}

static func christmas() -> GDScript:
    return Optional.script("christmas/kit.gd")

static func make(kind:String,style:int=0) -> Node3D:
    if kind in Holiday.IDS:
        var collection := christmas()
        return collection.make(kind,style) if collection else Node3D.new()
    if kind=="debug_console":return preload("res://ui/debug_console/model.gd").make(style)
    if kind=="wall_cinema":return Cinema.make(style)
    if kind in Furniture.PORTRAITS:return Furniture.make(kind,style)
    var provided:=PluginItems.make(kind,style)
    if provided:return provided
    if kind=="cabinet":
        var cabinet=Node3D.new()
        Cabinet.build(cabinet,style)
        return cabinet
    if kind in Garden.IDS:return Garden.make(kind,style)
    if kind in Interiors.IDS:return Interiors.make(kind,style)
    if kind in Patterns.IDS:return Patterns.make(kind,style)
    if kind in Keypads.IDS:return Keypads.make(style)
    if kind in Boards.IDS:return Boards.make(kind,style)
    if kind in Workshop.IDS:return Workshop.make(kind,style)
    if kind in OUTDOOR:return Pieces.make(kind,style)
    return Kit.make(kind,style)

static func make_item(db, item: Dictionary, live := false) -> Node3D:
    if db.sized_kind(item.kind):
        var entry: Dictionary = db.addon_objects.get(item.kind, db.shared_objects.entries.get(item.kind, {}))
        var model: Node3D = db.SharedObjects.instantiate_model(entry, item.shared_size)
        if live and model and entry.has("live"):
            LiveModel.attach(model.get_child(0), entry.plugin, entry.contribution, entry.live, entry.bounds)
        return model if model else parcel(item.shared_size)
    var model := make(item.kind, int(item.style))
    if item.kind == "link":
        Compass.mount_glaze(model, db.link_icons, item.get("url", ""))
    return model

static func parcel(dimensions:Array) -> Node3D:
    var root:=Node3D.new()
    var parcel_mesh:=MeshInstance3D.new()
    parcel_mesh.mesh=Kit.shared_mesh(preload("res://world/props/parcel.glb"))
    parcel_mesh.scale=Vector3(dimensions[0],dimensions[2],dimensions[1])
    root.add_child(parcel_mesh)
    return root

static func shade(root:Node3D,width:float,depth:float,height:=.013):
    if not _shadow:
        _shadow=PlaneMesh.new()
        var ground:=ShaderMaterial.new()
        ground.shader=CONTACT
        _shadow.material=ground
    var layer:=MeshInstance3D.new()
    layer.name="Shade"
    layer.mesh=_shadow
    layer.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    layer.scale=Vector3(width*.68,1.,depth*.68)
    layer.position.y=height
    root.add_child(layer)
    return layer

static func image(path:String) -> Texture2D:
    if path.is_empty() or not FileAccess.file_exists(path):return null
    if _images.has(path):return _images[path]
    var im:=Image.load_from_file(path)
    if im==null or im.is_empty():return null
    im.generate_mipmaps()
    var tex=ImageTexture.create_from_image(im)
    if _images.size()>=96:_images.erase(_images.keys().front())
    _images[path]=tex
    return tex

static func screen(node:Node3D,texture:Texture2D,gloss:=false,cover:=false):
    if not is_instance_valid(node):return
    var panel:=node.get_node_or_null("Screen") as MeshInstance3D
    if not panel:return
    if texture==null or texture.get_height()==0:
        panel.material_override=null
        return
    var size:Vector2=panel.mesh.size
    var client_top:=float(texture.get_meta(&"windows_client",0))/texture.get_height()
    var ratio:=size.aspect()*(1.-client_top)/texture.get_size().aspect() if not cover else 1.
    var material:=panel.material_override as ShaderMaterial
    if not material or material.shader!=SURFACE:
        material=ShaderMaterial.new()
        material.shader=SURFACE
    material.set_shader_parameter("artwork",texture)
    material.set_shader_parameter("windows_bgra",texture.has_meta(&"windows_client"))
    material.set_shader_parameter("client_top",client_top)
    material.set_shader_parameter("ratio",ratio)
    material.set_shader_parameter("display",gloss)
    material.set_shader_parameter("mat",Color("142d36") if gloss else Color("faf0d8"))
    panel.material_override=material

static func _contents(db, id: String, preview: PreviewContents) -> Array:
    if not preview or preview.ids.size() < 2: return db.inside(id)
    if preview.by_holder.is_empty(): preview.by_holder = db.contents_by_holder(preview.ids)
    return preview.by_holder[id]

static func update_model(db,node:Node3D,o:Dictionary,preview:PreviewContents=null):
    if Furniture.update_model(node,o):return
    if o.kind in Patterns.IDS:Patterns.update_model(db,node,o);return
    match o.kind:
        "board": Boards.update_model(db,node,o)
        "photo": screen(node,image(db.image_path(o)))
        "lamp_desk": node.get_node("Craft").set_instance_shader_parameter(&"bulb_lit",o.get("lit",true))
        "wall_light":Interiors.set_lit(node,o.get("lit",true))
        "book_divider","workbench","tea_table":Interiors.set_contents(node,_contents(db,o.id,preview).size())
        "plotter":
            var pictures:Array=_contents(db,o.id,preview)
            if pictures:Workshop.set_print(node,image(db.image_path(pictures[0])))
        "keyboard":Kit.keycaps(node,int(o.get("letters",o.style)),int(o.get("modifiers",o.style)),int(o.get("accent",o.style)))
        "frame","wall_frame","wall_cinema":
            var contents:Array=_contents(db,o.id,preview)
            if contents and contents[0].kind=="photo":screen(node,image(db.image_path(contents[0],false)),o.kind=="wall_cinema")
        "door","gate":
            Kit.set_open(node,1. if o.open else 0.)
        "roof": 
            var mask:=15
            for other in db.objects.values():
                if other.kind!="roof" or other.area!=o.area or other.holder:continue
                var local=Vector2(other.x-o.x,other.z-o.z).rotated(o.yaw)
                for i:int in 4:
                    if local.distance_squared_to(Vector2.DOWN.rotated(-i*PI*.5)*2.)<.0025:mask&=~(1<<i)
            Kit.set_roof_edges(node,mask)
        "shelf","case","basket":
            var slots:Array=_contents(db,o.id,preview)
            for i in mini(slots.size(),6 if o.kind=="shelf" else 3):
                var stored:Dictionary=slots[i]
                var prop:=make_item(db,stored)
                prop.set_meta(&"stored_id",stored.id)
                if stored.kind in ["photo","keyboard","pdf"]:update_model(db,prop,stored)
                var dims:Array=db.catalog[stored.kind].size
                var factor:=minf(1.,minf(.37/dims[0],minf(.50/dims[2],.365/dims[1])))
                prop.scale=Vector3.ONE*factor
                var loc:=Vector3((i%3-1)*.424,.48+floori(i/3.)*.665,.043)
                if o.kind=="case":
                    prop.scale*=.59
                    loc=Vector3((i-1)*.268,.164,.012)
                if o.kind=="basket":
                    prop.scale*=.54
                    loc=Vector3((i-1)*.212,.416,.01)
                prop.position=loc
                node.add_child(prop)

static func alpha(root:Node3D,value:float):
    if root is GeometryInstance3D:root.transparency=value
    for child in root.get_children():
        if child is Node3D:alpha(child,value)

