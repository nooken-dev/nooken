extends "res://qa/ui_test.gd"
## Export the offline inventory and the two rack views from the imported game.
## Run after rebuilding the catalog and reimporting with Christmas staged.
const Art := preload("res://ui/art.gd")
const Rack := preload("res://ui/display_view.gd")
const CELL := 160
const COLUMNS := 12
const RACK_PIXELS := Vector2i(800,634)
var destination := ""


func exercise() -> void:
    destination = OUT.path_join("preview-items")
    DirAccess.make_dir_recursive_absolute(destination)
    await boot()
    _tiles()
    await _rack()
    await done()


func _save(image: Image, id: String, lossy := false) -> void:
    image.fix_alpha_edges()
    var target := destination.path_join(id+".webp")
    check(image.save_webp(target,lossy,.95)==OK,"Write "+target)


func _tiles() -> void:
    var ids := Art.BASE + Art.Furniture.PORTRAITS + Art.Holiday.IDS + ["debug_console"]
    var sheet := Image.create_empty(COLUMNS*CELL,ceili(float(ids.size())/COLUMNS)*CELL,false,Image.FORMAT_RGBA8)
    var sources := {}
    for slot in ids.size():
        var id: String = ids[slot]
        var icon := Art.icon(id)
        if not icon:
            check(false,"Missing miniature for "+id)
            return
        var image: Image
        if icon is AtlasTexture:
            if not sources.has(icon.atlas): sources[icon.atlas] = icon.atlas.get_image()
            image = sources[icon.atlas].get_region(Rect2i(icon.region))
        else: image = icon.get_image()
        image.convert(Image.FORMAT_RGBA8)
        if image.get_used_rect().size.x<18 or image.get_size()!=Vector2i.ONE*Art.CELL:
            check(false,"Empty or missized miniature for "+id)
            return
        if id=="printer": _save(image,"printer-portrait")
        image.resize(CELL,CELL,Image.INTERPOLATE_LANCZOS)
        var cell := Vector2i(slot%COLUMNS,floori(float(slot)/COLUMNS))
        sheet.blit_rect(image,Rect2i(Vector2i.ZERO,image.get_size()),cell*CELL)
    _save(sheet,"items",true)
    var file := FileAccess.open(destination.path_join("tiles.json"),FileAccess.WRITE)
    check(file!=null,"Write item order for %d icons"%ids.size())
    if file: file.store_line(JSON.stringify(ids))


func _rack() -> void:
    # Frame the furnished shelf so overlay targets line up with every board.
    # The guide adds the three movable items itself.
    var id := "press_gallery"
    if not db.objects.has(id):
        check(false,"The studio display rack fixture is missing")
        return
    for side in ["front","back"]:
        var view := Rack.new()
        root.add_child(view)
        view.setup(db,id,side=="back")
        for prop: Node3D in view.pieces.values(): prop.hide()
        view.size = Vector2(RACK_PIXELS)
        view.backdrop.hide()
        view.scene.world_3d.environment.background_mode = Environment.BG_COLOR
        view.scene.world_3d.environment.background_color = Color.TRANSPARENT
        view.scene.transparent_bg = true
        for i in 3:
            view.render()
            await RenderingServer.frame_post_draw
        var image := view.scene.get_texture().get_image()
        image.convert(Image.FORMAT_RGBA8)
        image.resize(RACK_PIXELS.x,RACK_PIXELS.y,Image.INTERPOLATE_LANCZOS)
        var bounds := image.get_used_rect()
        var frame := Rect2i(Vector2i(2,2),RACK_PIXELS-Vector2i(4,4))
        check(bounds.size.y>RACK_PIXELS.y/2 and frame.encloses(bounds),"Frame "+side+" of rack "+str(bounds))
        _save(image,"rack-"+side)
        view.free()
