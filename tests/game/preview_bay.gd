extends "res://qa/ui_test.gd"
## Capture the furnished and tutorial lawns for the offline reference.
## Use an empty QA profile, a 3840x2160 window and --fixed-fps 60.
## For the practice lawn use 1920x1080 and pass --test-tutorial.
const Seed := preload("res://runtime/seed.gd")
var stage


func _furnish() -> void:
    var scene := Seed.new()
    scene.db = db
    var turn := -.22
    var desk := Vector2(2.52,3.09)
    var rug := desk + Vector2(-.04,.44).rotated(-turn)
    var seat := desk + Vector2(-.14,1.184).rotated(-turn)
    for entry in [
            ["shore_desk",desk,turn], ["shore_rug",rug,turn], ["shore_seat",seat,turn+PI+.38],
            ["u1",Vector2(4.91,3.14),-.26], ["telly",Vector2(-4.35,5.37),.34],
            ["trunk",Vector2(-2.19,5.16),.2], ["wash",Vector2(4.96,5.21),-.23],
            ["wireless",Vector2(1.42,5.93),-.09], ["red_pear",Vector2(6.62,1.85),-.32],
            ["orchard",Vector2(-7.38,-2.66),.66], ["door_tulips",Vector2(-1.53,5.8),.01]]:
        var item: Dictionary = db.objects[entry[0]].duplicate()
        item.x = entry[1].x
        item.z = entry[1].y
        item.yaw = entry[2]
        scene.items.append(item)
    scene.top("shore_pad","keypad",db.objects.shore_desk,-.956,.267,0.,0,{"computer":"shore"})
    scene.add("dusk","lamp",5.05,-2.75,0.,1)
    scene.add("knoll","lamp",5.96,5.65,-.2,0)
    for x in [2,4,6]: scene.add("","fence",x,.4)
    scene.add("","cherry_tree",3.37,-3.21,.73,0)
    for x in [-1,0]: scene.tiles["bay:%d:0" % x] = null
    scene.add("","rose_arch",0.,.50)
    scene.add("","bush",-3.35,7.22,-.25,1)
    scene.add("","fir",5.21,9.72,.06,1)
    scene.add("","tulips",2.65,8.31,.11,1)
    scene.add("","bush",4.3,7.22,.32,2)
    scene.add("","bush",-5.69,3.19)
    scene.add("","bush",5.2,1.22,-.1,1)
    scene.add("","rock",2.75,7.34,0.,1)
    for p in [[-3.05,5.81,1],[-1.49,6.52,2],[-4.52,6.95,0],[-5.94,7.1,3],[1.87,1.07,2],
            [3.41,1.44,0],[3.95,6.13,1],[5.75,3.95,3],[1.62,7.12,0],[-2.66,8.23,2]]:
        scene.add("","flowers",p[0],p[1],0.,p[2])
    for z in range(5,15):
        var column := 1 if z >= 8 and z < 11 else 0
        for x in [column-1,column]: scene.tile(x,z)
    var issue: String = db.change({"put":scene.items, "tiles":scene.tiles})
    check(issue.is_empty(), "Arrange the preview garden " + issue)


func _resident(id: String, at: Vector2, yaw: float) -> void:
    var guest: Dictionary = stage.visitors[id]
    check(db.native.can_stand("bay",at,.315), "Footing for " + id)
    guest.passing.place(stage,guest,at)
    guest.actor.rotation.y = yaw
    guest.timer = 200.


func exercise() -> void:
    seed(40821)
    var tutorial := "--test-tutorial" in OS.get_cmdline_user_args()
    var destination := OUT.path_join("preview-bay")
    check(DirAccess.make_dir_recursive_absolute(destination) == OK, "Prepare bay artwork folder")
    await boot()
    game.force_input = true
    game.close_all()
    stage = game.stage
    db.settings.merge({"lighting":"Day", "quality":3, "focus":true,
            "cinematic":false, "weather":"Clear"}, true)
    game.apply_settings()
    stage.arrive("bay",Vector2(.16,4.95),0.)
    if tutorial:
        check(not db.objects.has("cottage"),"Tutorial lawn")
        _resident("puffin", Vector2(8.32,-1.47),-.68)
    else:
        _furnish()
        _resident("otter",Vector2(-1.58,4.),.35)
        _resident("puffin",Vector2(3.42,5.19),-.47)
    if failures:
        await done()
        return
    stage.pitch = 31. if tutorial else 20.5
    stage.zoom = 10.72 if tutorial else 11.52
    stage.snap_view()
    for layer in game.find_children("*","CanvasLayer",true,false):
        if not stage.is_ancestor_of(layer): layer.hide()
    for i in 80: await process_frame
    game.process_mode = Node.PROCESS_MODE_DISABLED
    for character in [stage.player,stage.visitors.otter.actor,stage.visitors.puffin.actor]:
        character._age = 3.2 if character == stage.player else 7.1
        character._blink = character._age + 4.
        var greeting: String = "wave" if character == stage.visitors.otter.actor else ""
        character.set_interest(Vector3(.16,1.72,10.8) if character != stage.player else stage.camera.global_position)
        for i in 42: character.pose(.0,greeting,1./60.)
    for mode in (["Day"] if tutorial else ["Day","Sunset","Night"]):
        db.settings.lighting = mode
        game.apply_settings()
        stage.snap_view()
        for i in 10: await RenderingServer.frame_post_draw
        var frame := root.get_texture().get_image()
        var label: String = "bay-tutorial" if tutorial else "bay-" + mode.to_lower()
        var size := Vector2i(1920,1080) if tutorial else Vector2i(3840,2160)
        check(frame.get_size() == size, "Render %s at %s" % [label, size])
        var output := destination.path_join(label + ".webp")
        check(frame.save_webp(output, true, .94) == OK, "Capture " + label)
    game.process_mode = Node.PROCESS_MODE_INHERIT
    await done()
