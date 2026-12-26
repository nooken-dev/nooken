extends SceneTree
## Render the real catalog as transparent miniatures. Rebuild after mesh edits.
const Props=preload("res://world/props.gd")
const Art=preload("res://ui/art.gd")
const Optional=preload("res://plugins/host/optional.gd")
const Furniture=preload("res://features/objects/furniture/kit.gd")
const Actor=preload("res://world/people/actor.gd")
var vp:=SubViewport.new()
var camera:=Camera3D.new()
var table:=Node3D.new()
var catalog:Dictionary
func _initialize():call_deferred("render_all")

func render_all():
    # Keep the six colourways and the offline catalog on the same sample page.
    TranslationServer.set_locale("en")
    seed(40821)
    var backend=ClassDB.instantiate("IslandBridge")
    catalog=JSON.parse_string(backend.catalog())
    vp.size=Vector2i(Art.CELL,Art.CELL)*2
    # The portrait camera teleports between subjects, including small objects.
    vp.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
    vp.own_world_3d=true
    vp.transparent_bg=true
    vp.msaa_3d=Viewport.MSAA_4X
    vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
    root.add_child(vp)
    vp.add_child(table)
    vp.add_child(camera)
    camera.projection=Camera3D.PROJECTION_ORTHOGONAL
    camera.current=true
    var art=preload("res://world/light.gd").new()
    vp.add_child(art)
    art.setup(camera)
    art.env.background_mode=Environment.BG_COLOR
    art.env.background_color=Color.TRANSPARENT
    art.env.glow_enabled=false
    art.env.fog_enabled=false
    art.daylight.shadow_enabled=false
    art.daylight.light_energy=1.23
    art.env.ambient_light_energy=.78
    art.vignette.set_shader_parameter("amount",0.)
    var total:=0
    var furniture_only:="--furniture" in OS.get_cmdline_user_args()
    var christmas_only:="--christmas" in OS.get_cmdline_user_args()
    var office_only:="--office" in OS.get_cmdline_user_args()
    var moon_only:="--moon" in OS.get_cmdline_user_args()
    var single:="printer" if "--printer" in OS.get_cmdline_user_args() else ""
    if "--console" in OS.get_cmdline_user_args(): single="debug_console"
    var ids:=Art.BASE
    var kit:GDScript
    var collection:Image
    var arrangements:Array=[]
    var plugin:="moon" if moon_only else ("office" if office_only else "christmas")
    if office_only or moon_only or christmas_only:
        kit=Optional.script(plugin+"/kit.gd")
        if not kit:
            push_error("Stage the %s plugin before rendering its miniatures."%plugin)
            quit(1)
            return
        ids=kit.PORTRAITS if christmas_only else kit.IDS
        if christmas_only: arrangements=kit.ARRANGEMENTS
        collection=Image.create_empty(kit.COLUMNS*Art.CELL,6*kit.ROWS*Art.CELL,false,Image.FORMAT_RGBA8)
    elif furniture_only: ids=Furniture.PORTRAITS
    elif single: ids=[single]
    var extras:=Image.create_empty(Furniture.PORTRAITS.size()*Art.CELL,6*Art.CELL,false,Image.FORMAT_RGBA8)
    var single_art:=Image.create_empty(6*Art.CELL,Art.CELL,false,Image.FORMAT_RGBA8)
    for style in 6:
        var sheet:=extras if furniture_only else Image.create_empty(8*Art.CELL,ceili(ids.size()/8.)*Art.CELL,false,Image.FORMAT_RGBA8)
        for i in ids.size():
            var kind:String=ids[i]
            var obj:Node3D
            if kind in arrangements:
                obj=arrangement(arrangements.find(kind),style)
            elif office_only or moon_only:
                obj=kit.make(kind,style)
            elif kind in ["otter","puffin"]:
                obj=Actor.new()
                obj.setup(kind,style%4)
                obj.pose(0.,"wave",.08)
            elif kind in ["water","meadow"]:
                obj=preload("res://world/streams/streams.gd").preview(kind,style)
            elif kind in ["path","floor"]:
                obj=paver(kind,style)
            else:
                if not christmas_only and not furniture_only and kind not in ["cabinet","wall_cinema","debug_console"] and kind not in Props.OUTDOOR and kind not in Props.Workshop.IDS and kind not in Props.Interiors.IDS and kind not in Props.Boards.IDS and kind not in Props.Patterns.IDS and kind not in Props.Keypads.IDS and not ResourceLoader.exists(Props.Kit.model_path(kind)):
                    push_error("Missing piece: "+kind)
                    quit(1)
                    return
                obj=Props.make(kind,style)
            if kind in ["wall_clock","calendar"]:
                Props.Interiors._update_clock({"year":2026,"month":12,"day":15,"weekday":2,"hour":10,"minute":9,"second":32})
            table.add_child(obj)
            var contact=obj.get_node_or_null("Contact")
            if contact:contact.visible=false
            var dir=Vector3(.44,.49,1.)
            if kind in ["rug","crest_rug","snowflake_rug","toy_train","cookie_plate","keypad","keyboard","floor","path","water","meadow","usb","roof"]:dir=Vector3(.41,1.26,1.)
            if kind in ["photo","disc","wall_frame","wall_cinema","otter","puffin","frame","tv","link","code","code_pin","paper","tape"]:dir=Vector3(.24,.19,1.)
            if kind in Props.Interiors.WALL_IDS or kind in Props.Holiday.WALL or kind in ["gingerbread","bauble_stand","midnight_clock"]:dir=Vector3(.28,.22,1.)
            if kind in ["chair","desk_chair","office_chair"]:dir=Vector3(-.57,.46,1.)
            if kind in arrangements:dir=Vector3(.12,.56,1.)
            if kind=="handout":dir=Vector3(.41,1.55,1.)
            if kind in ["whiteboard","meeting_tv","meeting_banner","office_whiteboard","office_elevator","office_divider","office_kitchen"]:dir=Vector3(.34,.23,1.)
            camera.position=dir.normalized()*12.
            camera.look_at(Vector3.ZERO)
            var bounds=frame(obj)
            var centre=bounds.get_center()
            camera.position=camera.transform*Vector3(centre.x,centre.y,0.)
            camera.size=maxf(.1,maxf(bounds.size.x,bounds.size.y)*1.116)
            camera.reset_physics_interpolation()
            await process_frame
            await RenderingServer.frame_post_draw
            var image:=vp.get_texture().get_image()
            image.convert(Image.FORMAT_RGBA8)
            image.resize(Art.CELL,Art.CELL,Image.INTERPOLATE_LANCZOS)
            var bounds_px:=image.get_used_rect()
            if bounds_px.size.x<18 or bounds_px.size.y<18 or bounds_px.position.x<1 or bounds_px.position.y<1 or bounds_px.end.x>=Art.CELL or bounds_px.end.y>=Art.CELL:
                push_error("Check preview framing for %s in finish %d, occupied %s"%[kind,style,bounds_px])
                quit(1)
                return
            image.fix_alpha_edges()
            var cell:=Vector2i(i,style) if furniture_only else Vector2i(i%8,floori(i/8.))
            if collection:
                cell=Vector2i(i%kit.COLUMNS,floori(float(i)/kit.COLUMNS)+style*kit.ROWS)
                collection.blit_rect(image,Rect2i(0,0,Art.CELL,Art.CELL),cell*Art.CELL)
            elif kind in ["printer","debug_console"]:
                single_art.blit_rect(image,Rect2i(0,0,Art.CELL,Art.CELL),Vector2i(style*Art.CELL,0))
            else:
                sheet.blit_rect(image,Rect2i(0,0,Art.CELL,Art.CELL),cell*Art.CELL)
            obj.free()
            total+=1
        if not collection and not furniture_only and not single:
            if not save_sheet(sheet,"res://assets/art/miniatures%d.png"%style):return
        print("Palette ",style," rendered")
    if collection:
        if not save_sheet(collection,"res://plugins/external/%s/miniatures.png"%plugin):return
    elif furniture_only:
        if not save_sheet(extras,"res://features/objects/furniture/miniatures.png"):return
    elif single=="debug_console":
        if not save_sheet(single_art,"res://ui/debug_console/miniatures.png"):return
    elif not save_sheet(single_art,"res://features/objects/assets/printer-miniatures.png"):return
    print("Finished ",total," portraits")
    quit()

func save_sheet(art:Image,path:String)->bool:
    var result:=art.save_png(ProjectSettings.globalize_path(path))
    if result==OK:return true
    push_error("Could not write %s. %s"%[path,error_string(result)])
    quit(1)
    return false

func arrangement(slot:int,style:int)->Node3D:
    var layout:Dictionary=Optional.script("christmas/plugin.gd").layouts(catalog)[slot]
    var group:=Node3D.new()
    for piece:Dictionary in layout.pieces:
        var prop:=Props.make(piece.kind,style)
        prop.position=Vector3(piece.x,piece.y,piece.z)
        prop.rotation.y=piece.yaw
        if piece.support>=0:group.get_child(piece.support).add_child(prop)
        else:group.add_child(prop)
    return group

func frame(obj:Node3D)->AABB:
    var bounds:=AABB()
    var ready:=false
    var parts:Array=obj.find_children("*","MeshInstance3D",true,false)
    if obj is MeshInstance3D:parts.append(obj)
    for part:MeshInstance3D in parts:
        if not part.is_visible_in_tree() or not part.mesh:continue
        var inv:Transform3D=camera.global_transform.affine_inverse()*part.global_transform
        var box:AABB=inv*part.get_aabb()
        bounds=bounds.merge(box) if ready else box
        ready=true
    return bounds

func paver(kind:String,style:int)->Node3D:
    var obj=Node3D.new()
    var s=MeshInstance3D.new()
    s.mesh=Props.Kit.shared_mesh(preload("res://world/props/foundation.glb"))
    s.scale=Vector3(2,.118,2)
    s.position.y=-.06
    obj.add_child(s)
    var tile=preload("res://world/floor.gd").new()
    var data={"kind":kind,"style":style}
    var db=preload("res://runtime/state.gd").new()
    db.tiles={"bay:-1:0":data,"bay:0:0":data,"bay:0:-1":data,"bay:-1:-1":data}
    tile.rebuild(db)
    obj.add_child(tile)
    return obj

