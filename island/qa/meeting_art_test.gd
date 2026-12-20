extends "res://qa/meeting_test.gd"
## Exercise the real GPU print, editor, upload job and PowerPoint paths in a spare island.
const POSTER := """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 960 540">
<rect width="960" height="540" fill="#152950"/>
<circle cx="744" cy="250" r="152" fill="#ffb653"/>
<path fill="#9caaf3" d="M0 400L160 330 270 384 472 244 589 306 722 208 960 376V540H0Z"/>
<path fill="#434aa6" d="M0 500L406 323 550 395 735 310 960 409V540H0Z"/>
<path fill="#1d315d" d="M0 494L185 406 437 490 750 386 960 461V540H0Z"/>
<g font-family="sans-serif" fill="#ffefdb"><text x="60" y="90" font-size="22" letter-spacing="5">FIELD NOTES    /    01</text>
<text x="56" y="183" font-size="78" font-weight="bold">Northstar</text>
<text x="60" y="236" font-size="30">A route through the peaks</text></g></svg>"""

const FLAG := """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 300 400">
<rect width="300" height="400" fill="#ffb653"/>
<path fill="#152950" d="M150 40L170 122 238 145 170 165 150 250 130 165 62 145 130 122Z"/>
<text font-family="sans-serif" x="150" y="314" text-anchor="middle" font-size="40"
 font-weight="bold" fill="#152950">Summit</text></svg>"""

func upload(svg: String) -> Dictionary:
    var art := ask("upload_artwork",{"svg":svg})
    for i in 120:
        if not art.get("pending"): break
        await create_timer(.05).timeout
        art = ask("upload_artwork",{"request":art.request})
    return art

func exercise():
    DirAccess.make_dir_recursive_absolute(OUT)
    await boot()
    game.add_child(bridge)
    bridge.game = game
    room = game.plugins.plugin("puffin.meetings")
    var art := await upload(POSTER)
    var flag := await upload(FLAG)
    check(art.has("image") and flag.has("image") and art.image!=flag.image,"Rasterize two distinct designs")
    if not art.has("image") or not flag.has("image"):
        print(art,flag)
        await done()
        return
    var elements := [
        {"type":"rect","x":-500,"y":0,"w":552,"h":420,"fill":"#243755","color":"#417fe3"},
        {"type":"text","x":-450,"y":38,"text":"On the trail","size":42,"color":"#ffffff"},
        {"type":"check","x":-450,"y":152,"text":"Scout the crossing","color":"#ffffff"},
        {"type":"check","x":-450,"y":230,"text":"Review the route","color":"#ffffff"},
        {"type":"check","x":-450,"y":308,"text":"Share field notes","color":"#ffffff"},
        {"type":"arrow","x":92,"y":212,"w":145,"h":0},
        {"type":"sticky","x":270,"y":45,"w":340,"h":292,"text":"Meet at the summit","size":35}]
    var plan := {"topic":"Northstar","infinite":true,"elements":elements,
        "slides":[{"image":art.image,"notes":"Walk through the crossing."},{"title":"Tasks","elements":elements,"infinite":true}],
        "layout":[{"key":"trail","kind":"meeting_banner","x":-3.65,"z":-3.,
            "content":{"title":"Trail map","image":art.image,"width":2.4,"height":1.35}},
            {"key":"screen","kind":"meeting_tv","x":0,"z":-2.6},
            {"key":"summit","kind":"meeting_banner","x":3.65,"z":-3.,
                "content":{"title":"Summit","image":flag.image,"fit":"cover","width":1.5,"height":2.}},
            {"key":"tasks","kind":"whiteboard","x":-1.95,"z":1.3,"yaw":24},
            {"key":"seat","kind":"chair","x":2.6,"z":-.45,"yaw":150}]}
    var result := ask("prepare_meeting",plan)
    check(result.get("saved",false) and result.get("pieces")==6,"Place exactly the requested five props and room")
    if not result.get("saved"):
        print(result)
        await done()
        return
    var ids: Dictionary = result.objects
    var board := World.placed(db,ids.tasks)
    var banner := World.placed(db,ids.trail)
    var tv := World.placed(db,ids.screen)
    var overlap := ask("furnish",{"area":ids.room,"preview":true,"items":[{"kind":"chair","x":-2.5,"z":-3.}]})
    check(overlap.has("error"),"Wide stand blocks its full footprint")
    await game.enter_room(board.area)
    await capture("custom-room")
    check(room.prints.size()==4,"Both banners have independent prints")
    var start: Vector2 = db.player
    await hit(game.stage.camera.unproject_position(game.stage.boxes[board.id].center))
    await create_timer(.32).timeout
    var editor = game.ui.find_child("BoardEditor",true,false)
    check(editor != null and not game.stage.footpath.active and db.player==start,"Open a distant board in place")
    if editor:
        var point := func(at: Vector2): return editor._surface.global_position + editor._canvas.origin() + at * editor._zoom()
        await hit(point.call(Vector2(-435,180)))
        check(db.objects[board.id].meeting.elements[2].get("checked",false),"Save task progress immediately")
        await keyboard(KEY_Z,true)
        check(not db.objects[board.id].meeting.elements[2].get("checked",false),"Undo restores progress on disk")
        await keyboard(KEY_Y,true)
        game.close_all()
        game.use_world(board.id)
        await create_timer(.32).timeout
        editor = game.ui.find_child("BoardEditor",true,false)
        check(editor.infinite and editor.elements()[2].get("checked",false),"Reopen board with progress restored")
        await capture("custom-board")
        await hit(editor._surface.global_position + editor._canvas.origin() + Vector2(338,155)*editor._zoom(),MOUSE_BUTTON_RIGHT)
        await capture("custom-layers")
        await press("Sendtoback")
        await press("SaveBoard")
        check(db.objects[board.id].meeting.elements[0].type=="sticky","Persist the new drawing order")
    game.close_all()
    await hit(game.stage.camera.unproject_position(game.stage.boxes[banner.id].center))
    await create_timer(.3).timeout
    var preview = game.ui.find_child("BannerPreview",true,false)
    check(preview != null and db.player==start and not game.stage.footpath.active,"Inspect a distant banner without walking")
    if preview:
        await capture("custom-banner")
        var temporary: String = db.root.path_join("fixture.svg")
        var file := FileAccess.open(temporary,FileAccess.WRITE)
        file.store_string(POSTER.replace("#ffb653","#ff7668"))
        file.close()
        preview._load_file(temporary)
        for i in 120:
            if not preview._save.disabled: break
            await create_timer(.04).timeout
        check(preview._data.image != banner.meeting.image,"Replace the image from a local SVG")
        preview._width.value = 2.24
        await press("BannerProportions")
        await press("SavePrint")
        var saved: Dictionary = db.objects[banner.id].meeting
        check(is_equal_approx(saved.width,2.24) and is_equal_approx(saved.height,1.26),"Save the new banner dimensions")
    game.close_all()
    await hit(game.stage.camera.unproject_position(game.stage.boxes[tv.id].center))
    await capture("custom-slide")
    check(game.mode=="meeting" and db.player==start,"Present a full-page image from a distance")
    game.close_all()
    var export_request := ask("present",{"id":ids.screen,"action":"export"})
    check(not export_request.has("error"),"Export the image deck")
    for n in 160:
        await create_timer(.05).timeout
        if room.exporter.status(tv.id).get("state") != "pending": break
    check(room.exporter.status(tv.id).get("state")=="ready","Deck ready in Pockets")
    game.use_world(World.placed(db,ids.seat).id)
    check(game.stage.footpath.active,"Sitting still requires a walk to the seat")
    await done()
