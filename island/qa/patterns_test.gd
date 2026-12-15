extends "res://qa/ui_test.gd"
## Real Godot input, native save data and actual asset import on an isolated
## test profile. No system screenshot, clipboard or file picker is used.
const Kit := preload("res://patterns/kit.gd")
const Design := Kit.Design
const Photo := preload("res://patterns/photo.gd")
var studio
var stage
var b
var keep := {}
var photo_pattern := {}
var exported_id := ""
var named := "Postcard #21"
var restore := false
var prefix := ""


func exercise() -> void:
    var parent := ProjectSettings.globalize_path("res://../").simplify_path().trim_suffix("/")
    if parent.ends_with("/target/patterns"):
        OUT = parent + "/"
    else:
        OUT = OUT.path_join("patterns/")
    DirAccess.make_dir_recursive_absolute(OUT)
    var args := OS.get_cmdline_user_args()
    restore = args.has("restore")
    prefix = "compact_" if args.has("compact") else ""
    var folder := "profile-" + str(Time.get_ticks_usec()) + str(randi())
    var pointer := OUT.path_join("last-" + prefix + "profile.txt")
    if restore:
        folder = FileAccess.get_file_as_string(pointer).strip_edges()
        if not folder.is_valid_filename() or not folder.begins_with("profile-"):
            printerr("Run patterns_test before restoring.")
            quit(1)
            return
    else:
        var file := FileAccess.open(pointer,FileAccess.WRITE)
        file.store_string(folder)
        file.close()
    await boot(profile_root().path_join(folder))
    studio = game.modules.get("patterns")
    stage = game.stage
    b = game.builder
    check(studio != null,"Pattern Studio registered")
    if studio:
        if restore:
            await _reopen()
        else:
            await _drawing()
            await _colour()
            await _library()
            await _photo()
            await _build()
    await done()


func _pause() -> void:
    await create_timer(.245).timeout


func _view(label: String) -> void:
    await capture(prefix + label)
    var rect: Rect2 = studio._popup.shell.get_global_rect() if studio._popup else studio.controls.shell.get_global_rect()
    var bounds := root.get_visible_rect()
    check(bounds.encloses(rect) and absf(bounds.get_center().x-rect.get_center().x)<2. or
         (label=="mix" and bounds.encloses(rect)), "No clipping in " + label)


func _pos(x: int, y: int) -> Vector2:
    var rect: Rect2 = studio.grid.get_global_rect()
    return rect.position + (Vector2(x,y)+Vector2.ONE*.5)*rect.size/24.


func _cell(x: int, y: int) -> int:
    return studio.doc.pixels[y*24+x]


func _drag(start: Vector2, end: Vector2, steps: int = 3) -> void:
    var mouse := InputEventMouseMotion.new()
    mouse.position = start
    mouse.global_position = start
    root.push_input(mouse, true)
    await process_frame
    var down := InputEventMouseButton.new()
    down.button_index = MOUSE_BUTTON_LEFT
    down.pressed = true
    down.position = start
    down.global_position = start
    root.push_input(down,true)
    await process_frame
    var previous := start
    for i in steps:
        var motion := InputEventMouseMotion.new()
        motion.position = start.lerp(end,float(i+1)/steps)
        motion.global_position = motion.position
        motion.button_mask = MOUSE_BUTTON_MASK_LEFT
        motion.relative = motion.position-previous
        previous = motion.position
        root.push_input(motion,true)
        await process_frame
    var up := InputEventMouseButton.new()
    up.button_index = MOUSE_BUTTON_LEFT
    up.position = end
    up.global_position = end
    root.push_input(up,true)
    await process_frame


func _type(field: LineEdit, text: String) -> void:
    await click(field)
    field.select_all()
    for ch in text:
        for down in [true,false]:
            var key := InputEventKey.new()
            key.keycode = ch.to_upper().unicode_at(0) as Key
            key.unicode = ch.unicode_at(0)
            key.pressed = down
            root.push_input(key,true)
        await process_frame


func _action(text: String) -> bool:
    await _pause()
    var buttons := game.ui.overlay.find_children("*","Button",true,false) as Array
    buttons.append_array(game.ui.action.find_children("*","Button",true,false))
    for button in buttons:
        if button.is_visible_in_tree() and button.text == text:
            await click(button)
            return true
    return false


func _drawing() -> void:
    game.open("style")
    var used := await _action("Patterns")
    check(used and game.mode=="patterns", "Real entry from Outfits")
    if game.mode!="patterns":
        game.open("patterns")
    await _view("studio")
    var c: Dictionary = studio.controls
    check(studio.doc.data()==Design.Motifs.DESIGNS[0],"Open an original starter")
    await click(c.blank)
    await click(c.swatches[5])
    var prior: int = studio.doc.past.size()
    await _drag(_pos(1,2),_pos(13,2),2)
    check(studio.doc.pixels.count(5)==13, "Fast drag makes a continuous line")
    check(studio.doc.past.size()==prior+1,"One undo snapshot per stroke")
    await keyboard(KEY_Z,true)
    check(studio.doc.pixels.count(0)==Design.COUNT,"Undo from the keyboard")
    await keyboard(KEY_Y,true)
    check(_cell(2,2)==5,"Redo from the keyboard")
    await hit(_pos(13,2))
    for down in [true,false]:
        var line := InputEventMouseButton.new()
        line.position = _pos(16,5)
        line.global_position = line.position
        line.shift_pressed = true
        line.button_index = MOUSE_BUTTON_LEFT
        line.pressed = down
        root.push_input(line,true)
        await process_frame
    check(studio.doc.pixels.count(5)==16 and _cell(14,3)==5,"Shift-click joins the previous stroke")
    await click(c.undo)
    await click(c.mx)
    await click(c.my)
    await _drag(_pos(2,5),_pos(5,5),1)
    check(studio.doc.pixels.count(5)==29 and _cell(19,18)==5,"Both mirrored axes")
    await click(c.tools[2])
    await hit(_pos(2,5))
    check(studio.doc.pixels.count(5)==25 and _cell(21,18)==0,"Eraser mirrors too")
    await click(c.swatches[8])
    await hit(_pos(5,5),MOUSE_BUTTON_RIGHT)
    check(studio.doc.color==5 and studio.doc.tool==Design.Tool.BRUSH,"Right-click samples a stitch")
    await keyboard(KEY_X)
    await keyboard(KEY_Y)
    await keyboard(KEY_G)
    await click(c.swatches[7])
    await hit(_pos(0,0))
    check(studio.doc.pixels.count(7)==551,"Flood fill respects other threads")
    await click(c.undo)
    check(_cell(0,0)==0,"Undo button reverses flood fill")
    await click(c.redo)
    check(_cell(0,0)==7,"Redo button restores flood fill")
    await keyboard(KEY_I)
    await hit(_pos(0,0))
    check(studio.doc.color==7 and studio.doc.tool==Design.Tool.BRUSH,"Pick returns to pencil")
    await keyboard(KEY_R)
    check(_cell(21,2)==5,"Rotate clockwise")
    await keyboard(KEY_H)
    check(not studio.grid.show_grid,"Hide grid")
    await click(c.grid)
    check(studio.grid.show_grid,"Restore grid")


func _colour() -> void:
    var c: Dictionary = studio.controls
    var initial: Dictionary = studio.doc.data()
    await click(c.mix)
    await _view("mix")
    await _type(studio._popup.hex,"#2399ad")
    check(studio.doc.palette[studio.doc.color].to_html(false)=="2399ad","Live hexadecimal dye")
    await keyboard(KEY_ESCAPE)
    check(game.mode=="patterns" and studio.doc.data()==initial,"Cancel preview keeps the old thread")
    await click(c.mix)
    await _pause()
    await _type(studio._popup.hex,"#12")
    check(studio._popup.accept.disabled,"Reject malformed hexadecimal input")
    await _type(studio._popup.hex,"e1976c")
    await click(studio._popup.accept)
    check(studio.doc.palette[studio.doc.color].to_html(false)=="e1976c","Confirm dye edit")
    await click(c.undo)
    check(studio.doc.data()==initial,"Dye change is undoable")
    await click(c.palette)
    await _view("palettes")
    for child in studio._popup.shell.find_children("*","Button",true,false):
        if child.text == "Rosehip":
            await click(child)
            break
    check(studio.doc.data().palette==Design.Motifs.PALETTES.Rosehip,"Apply a whole thread box")


func _library() -> void:
    var c: Dictionary = studio.controls
    await click(c.library)
    await _view("library")
    check(studio._popup.entries.size()==Design.Motifs.DESIGNS.size(),"All original starter cards")
    await click(studio._popup.entries[6])
    check(studio.doc.data()==Design.Motifs.DESIGNS[6],"Starter selected")
    await click(c.kinds[2])
    await click(c.dyes[4])
    var preview: Control = studio.preview
    var p := preview.get_global_rect().get_center()
    var initial: float = studio.preview.angle
    await _drag(p,p+Vector2(50.,25.))
    check(studio.kind=="studio_sign" and studio.style==4 and absf(studio.preview.angle-initial)>.1,
        "Turn the real 3D sign and recolour the frame")
    await _type(c.title,named)
    check(studio.dirty(),"An active title edit is reported before quitting")
    await keyboard(KEY_ENTER)
    check(studio.doc.title==named,"Name a pattern")
    keep = studio.doc.data()
    await keyboard(KEY_S,true)
    check(studio.shelf.library.size()==1 and db.prefs("patterns").library[0]==keep,
        "Save immutable pattern to native preferences")
    await _view("handmade")
    await click(c.blank)
    await click(c.library)
    await _pause()
    check(studio._popup.entries.size()==1,"Open personal library")
    await click(studio._popup.entries[0])
    check(studio.doc.data()==keep,"Saved copy restored with its threads")
    await click(c.library)
    await _pause()
    await click(studio._popup.removes[0])
    await _pause()
    await keyboard(KEY_ESCAPE)
    check(studio.shelf.library.size()==1,"Cancel deletion preserves saved copy")
    await click(c.library)
    await _pause()
    await click(studio._popup.removes[0])
    await _pause()
    await click(studio._popup.accept)
    await _pause()
    check(studio.shelf.library.is_empty() and studio.doc.data()==keep,"Removing a library entry preserves working art")
    await keyboard(KEY_ESCAPE)
    await click(c.save)
    check(studio.shelf.library.size()==1,"Save again")
    var live := weakref(studio.preview.studio) as WeakRef
    game.close_all()
    await process_frame
    await process_frame
    check(not live.get_ref(),"No hidden preview viewport after close")
    check(not studio.dirty(),"Draft saved before closing")
    game.open("patterns")
    await _pause()
    check(studio.doc.data()==keep and studio.kind=="studio_sign" and studio.style==4,
        "Resume draft and fitting after closing the page")


func _photo() -> void:
    await click(studio.controls.photos)
    await _view("photos")
    check(studio._popup.entries.size()>=2,"Photo props in pockets and the world")
    var id: String = studio._popup.cards[0].id
    var file: String = db.image_path(db.objects[id],false)
    var hash_before := FileAccess.get_sha256(file)
    await click(studio._popup.entries[0])
    await _pause()
    var rect: Rect2 = studio._crop.get_global_rect()
    var crop: Rect2i = studio._crop.window
    await hit(rect.get_center(),MOUSE_BUTTON_WHEEL_UP)
    await _drag(rect.get_center(),rect.get_center()+Vector2(72.,26.))
    var automatic: Dictionary = studio._converted
    await click(studio._popup.photo_modes[2])
    check(studio._converted.palette==studio.doc.data().palette, "Match photo to this thread box")
    await click(studio._popup.photo_modes[1])
    check(studio._converted!=automatic,"Vivid crop emphasises the subject")
    await _view("crop")
    check(crop.size.x>studio._crop.window.size.x and crop.position!=studio._crop.window.position,
        "Pan and zoom a square crop")
    photo_pattern = studio._converted
    await click(studio._popup.accept)
    check(Design.valid(photo_pattern) and studio.doc.data()==photo_pattern,"Choose auto-matched photo colours")
    check(FileAccess.get_sha256(file)==hash_before,"Photo original stays untouched")
    await click(studio.controls.kinds[0])
    await _view("photo_rug")
    await click(studio.controls.png)
    for _i in 120:
        if studio.last_file:
            break
        await create_timer(.025).timeout
    var path: String = studio.last_file
    check(FileAccess.file_exists(path) and path.get_base_dir()==db.root.path_join("Patterns"),
        "Write a real PNG inside this profile")
    if not path:
        return
    var image := Image.load_from_file(path)
    check(image.get_size()==Vector2i.ONE*Design.EXPORT_SIZE,"Crisp 768 × 768 export")
    var converted := Photo.convert(image,"Reimport",Rect2i(Vector2i.ZERO,image.get_size()))
    check(Design.picture(converted).get_data()==Design.picture(photo_pattern).get_data(),
        "Export and reimport preserve the painted colours")
    for _i in 120:
        for o in db.inside("bag"):
            if o.kind=="photo" and o.get("filename","")==path.get_file():
                exported_id=o.id
                break
        if exported_id:
            break
        await create_timer(.04).timeout
    check(not exported_id.is_empty(),"PNG imported as a real photo in Pockets")
    await click(studio.controls.png)
    for _i in 80:
        if studio.last_file!=path:break
        await create_timer(.02).timeout
    check(studio.last_file!=path and FileAccess.file_exists(path),"Export twice without overwriting")
    game.close_all()
    game.open("item",{"id":id})
    var entry := await _action("Make a pattern")
    check(entry and game.mode=="patterns", "Real entry from a photograph")
    if game.mode!="patterns":
        game.open("patterns",{"id":id})
    await _pause()
    check(Design.valid(studio.doc.data()) and studio.doc.title==db.title(id).get_basename(),"Open from a photo prop")
    await click(studio.controls.reframe)
    await _pause()
    check(is_instance_valid(studio._crop),"Reframe the original photo from its open pattern")
    await keyboard(KEY_ESCAPE)
    game.close_all()


func _build_view() -> void:
    stage.plan_center = Vector2.ZERO
    stage.plan_pitch = 56.
    stage.snap_view()
    await _pause()


func _land(x: float, z: float) -> Vector2:
    return stage.camera.unproject_position(Vector3(x,0,z))


func _build() -> void:
    var island: String = "bay_"+db.native.uid()
    check(not db.change({"islands":{island:{"name":"Cotton Beach","style":"bay"}}}),"Prepare an empty island")
    stage.arrive(island,Vector2(0.,3.),.0)
    var options := {"kind":"garden_flag","style":3,"pattern":keep}
    game.open("build",options)
    var real_entry := await _action("Design pattern")
    check(real_entry and game.mode=="patterns", "Real entry from Build")
    if game.mode!="patterns":
        game.open("patterns",options)
    await _pause()
    check(studio.doc.data()==keep and studio.style==3 and studio.kind=="garden_flag",
        "Builder opens with the selected pattern and trim")
    await click(studio.controls.place)
    await _build_view()
    check(game.mode=="build" and b.kind=="garden_flag" and b.tint==3 and b.base[0].pattern==keep,
        "Hand off the pattern to placement")
    var id: String = b.seed
    await hit(_land(-2.,-.5))
    check(db.objects.get(id,{}).get("pattern")==keep,"Place personal flag in the world")
    if not db.objects.has(id):
        print("Placement blocked ",b.reason)
        return
    check(b.base[0].get("pattern")==keep and b.seed!=id,"Repeated placement retains the design")
    var painted: Node3D = stage.nodes[id]
    check(painted.has_meta("ink"),"A physical independent print on the placed model")
    b.reset()
    b.selected=[id]
    b.copy_selection()
    var other: String = b.base[0].id
    await _pause()
    check(b.base[0].get("pattern")==keep,"Duplicate keeps the pattern")
    await hit(_land(2.,-.5))
    check(db.objects.get(other,{}).get("pattern")==keep,"Place a second copy")
    game.close_all()
    game.use(id)
    await _pause()
    check(studio.target==id and studio.doc.data()==keep and studio.controls.another.visible,
        "Interact directly with a placed flag")
    await click(studio.controls.swatches[3])
    await hit(_pos(2,2))
    await click(studio.controls.dyes[0])
    var changed: Dictionary = studio.doc.data()
    await click(studio.controls.place)
    check(not game.mode and changed!=keep and db.objects[id].pattern==changed and int(db.objects[id].style)==0,
        "Apply to one flag, including its trim")
    check(db.objects.get(other,{}).get("pattern")==keep and studio.shelf.library[0]==keep,
        "Other copies and the library are immutable")
    check(not db.undo(true,island) and db.objects[id].pattern==keep,"Undo an applied print")
    check(not db.undo(false,island) and db.objects[id].pattern==changed,"Redo the print")
    for model in ["crest_rug","studio_sign"]:
        game.open("patterns",{"kind":model,"pattern":photo_pattern,"style":2})
        await _pause()
        await click(studio.controls.place)
        await _build_view()
        var prop: String = b.seed
        await hit(_land(.0,.5 if model=="crest_rug" else -1.5))
        check(db.objects.get(prop,{}).get("pattern")==photo_pattern and stage.nodes.has(prop),"Place " + model)
        game.close_all()
    await capture(prefix+"placed")
    check(not studio.dirty(),"No unfinished writes at shutdown")


func _reopen() -> void:
    game.open("patterns")
    await _pause()
    check(studio.shelf.library.size()==1 and studio.shelf.library[0].name==named,"Library restored from disk")
    check(studio.kind=="studio_sign" and Design.valid(studio.doc.data()),"Active draft restored from disk")
    var copies := 0
    var pngs := 0
    for item in db.objects.values():
        if item.kind in Kit.IDS and Design.valid(item.get("pattern")):
            copies += 1
        if item.kind=="photo" and item.get("filename","").begins_with("Pattern - "):
            pngs += 1
    check(copies==4,"Four custom objects survive a restart")
    check(pngs==2,"Both real photo imports survive a restart")
    game.close_all()
    await _pockets()


func _pockets() -> void:
    var items := []
    for item in db.objects.values():
        if item.kind in Kit.IDS and item.has("pattern"):
            items.append(item.duplicate(true))
    for item in items:
        check(not db.transfer(item.id,"bag"),"Pack " + item.kind)
    game.open("bag")
    await _pause()
    await capture(prefix+"pattern_pockets")
    var tiles: Dictionary = game.modules.pockets.item_buttons
    for item in items:
        var texture := Kit.pocket(item)
        var found := false
        if texture and tiles.has(item.id):
            for picture in tiles[item.id].find_children("*","TextureRect",true,false):
                if picture.texture == texture:
                    found = true
        check(found, "Pockets shows the framed print for " + item.kind)
    game.close_all()
    check(not db.change({"put":items}),"Unpack the four personalised pieces")
