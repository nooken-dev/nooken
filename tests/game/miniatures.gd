extends SceneTree
## Render the real catalog as transparent miniatures. Rebuild after mesh edits.
const Props=preload("res://world/props.gd")
const Art=preload("res://ui/art.gd")
const Christmas=preload("res://plugins/external/christmas/kit.gd")
const Meetings=preload("res://plugins/bundled/meetings/kit.gd")
const Actor=preload("res://world/people/actor.gd")
var vp:=SubViewport.new()
var camera:=Camera3D.new()
var table:=Node3D.new()
var catalog:Dictionary
func _initialize():call_deferred("render_all")

func render_all():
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
    var meeting_only:="--meeting" in OS.get_cmdline_user_args()
    var christmas_only:="--christmas" in OS.get_cmdline_user_args()
    var printer_only:="--printer" in OS.get_cmdline_user_args()
    var ids:=Art.BASE
    if christmas_only: ids=Christmas.PORTRAITS
    elif meeting_only: ids=Meetings.PORTRAITS
    elif printer_only: ids=["printer"]
    var extras:=Image.create_empty(Meetings.PORTRAITS.size()*Art.CELL,6*Art.CELL,false,Image.FORMAT_RGBA8)
    var printer_art:=Image.create_empty(6*Art.CELL,Art.CELL,false,Image.FORMAT_RGBA8)
    var christmas:=Image.create_empty(Christmas.COLUMNS*Art.CELL,6*Christmas.ROWS*Art.CELL,false,Image.FORMAT_RGBA8) if christmas_only else null
    for style in 6:
        var sheet:=extras if meeting_only else Image.create_empty(8*Art.CELL,ceili(ids.size()/8.)*Art.CELL,false,Image.FORMAT_RGBA8)
        for i in ids.size():
            var kind:String=ids[i]
            var obj:Node3D
            if kind in Christmas.ARRANGEMENTS:
                obj=arrangement(kind,style)
            elif kind in ["otter","puffin"]:
                obj=Actor.new()
                obj.setup(kind,style%4)
                obj.pose(0.,"wave",.08)
            elif kind in ["water","meadow"]:
                obj=preload("res://world/streams/streams.gd").preview(kind,style)
            elif kind in ["path","floor"]:
                obj=paver(kind,style)
            else:
                if not christmas_only and not meeting_only and kind not in ["cabinet","wall_cinema"] and kind not in Props.OUTDOOR and kind not in Props.Workshop.IDS and kind not in Props.Interiors.IDS and kind not in Props.Boards.IDS and kind not in Props.Patterns.IDS and kind not in Props.Keypads.IDS and not ResourceLoader.exists(Props.Kit.model_path(kind)):
                    print("Missing piece: ",kind)
                    continue
                obj=Props.make(kind,style)
            table.add_child(obj)
            var contact=obj.get_node_or_null("Contact")
            if contact:contact.visible=false
            var dir=Vector3(.44,.49,1.)
            if kind in ["rug","crest_rug","snowflake_rug","toy_train","cookie_plate","keypad","keyboard","floor","path","water","meadow","usb","roof"]:dir=Vector3(.41,1.26,1.)
            if kind in ["photo","disc","wall_frame","wall_cinema","otter","puffin","frame","tv","link","code","code_pin","paper","tape"]:dir=Vector3(.24,.19,1.)
            if kind in Props.Interiors.WALL_IDS or kind in Props.Holiday.WALL or kind in ["gingerbread","bauble_stand","midnight_clock"]:dir=Vector3(.28,.22,1.)
            if kind in ["chair","desk_chair"]:dir=Vector3(-.57,.46,1.)
            if kind in Christmas.ARRANGEMENTS:dir=Vector3(.12,.56,1.)
            if kind=="handout":dir=Vector3(.41,1.55,1.)
            if kind in ["whiteboard","meeting_tv","meeting_banner"]:dir=Vector3(.34,.23,1.)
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
            var cell:=Vector2i(i,style) if meeting_only else Vector2i(i%8,floori(i/8.))
            if christmas_only:
                cell=Vector2i(i%Christmas.COLUMNS,floori(float(i)/Christmas.COLUMNS)+style*Christmas.ROWS)
                christmas.blit_rect(image,Rect2i(0,0,Art.CELL,Art.CELL),cell*Art.CELL)
            elif kind=="printer":
                printer_art.blit_rect(image,Rect2i(0,0,Art.CELL,Art.CELL),Vector2i(style*Art.CELL,0))
            else:
                sheet.blit_rect(image,Rect2i(0,0,Art.CELL,Art.CELL),cell*Art.CELL)
            obj.free()
            total+=1
        if not christmas_only and not meeting_only and not printer_only:
            sheet.save_png(ProjectSettings.globalize_path("res://assets/art/miniatures%d.png"%style))
        print("Palette ",style," rendered")
    if christmas_only:christmas.save_png(ProjectSettings.globalize_path("res://plugins/external/christmas/miniatures.png"))
    elif meeting_only:extras.save_png(ProjectSettings.globalize_path("res://plugins/bundled/meetings/miniatures.png"))
    else:printer_art.save_png(ProjectSettings.globalize_path("res://features/objects/assets/printer-miniatures.png"))
    print("Finished ",total," portraits")
    quit()

func arrangement(kind:String,style:int)->Node3D:
    var layout:Dictionary=preload("res://plugins/external/christmas/plugin.gd").layouts(catalog)[Christmas.ARRANGEMENTS.find(kind)]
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
    var mesh=BoxMesh.new()
    mesh.size=Vector3(2,.118,2)
    var mat=StandardMaterial3D.new()
    mat.albedo_color=Color("aa6d4c")
    mesh.material=mat
    s.mesh=mesh
    s.position.y=-.06
    obj.add_child(s)
    var tile=preload("res://world/floor.gd").new()
    var data={"kind":kind,"style":style}
    var db=preload("res://runtime/state.gd").new()
    db.tiles={"bay:-1:0":data,"bay:0:0":data,"bay:0:-1":data,"bay:-1:-1":data}
    tile.rebuild(db)
    obj.add_child(tile)
    return obj

