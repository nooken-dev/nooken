extends "res://qa/strokes_test.gd"

func wait_layout():
    await create_timer(.31).timeout

func choose(name:String,n:int):
    var ui=game.build_ui
    if b.kind!=name:
        await click(ui.buttons[name])
        await wait_layout()
    await click(ui.buttons["swatch_"+str(n)])
    await wait_layout()
    check(b.kind==name and b.tint==n,"Choose "+name+" swatch "+str(n))

func exercise():
    await boot()
    b=game.builder
    stage=game.stage
    var land="bay_"+db.native.uid()
    check(not db.change({"islands":{land:{"name":"Brook","style":"autumn"}}}),"Buildable headland")
    stage.arrive(land,Vector2(.5,3.5),PI)
    var grass=stage.bay.grass
    var mask: Texture2D=grass.paint.get_shader_parameter("paths")
    var origin=Vector2i(mask.get_size()*.5)
    check(grass.is_visible_in_tree() and grass.multimesh.instance_count>0 and
        mask.get_image().get_pixelv(origin).r==0.,"Unpainted land grows grass")
    stage.ground.rebuild(db,{land+":0:0":{"kind":"water","style":0}})
    check(mask.get_image().get_pixelv(origin).r==1.,"A stream preview clears the blades")
    stage.ground.rebuild(db)
    check(mask.get_image().get_pixelv(origin).r==0.,"Cancelling the preview restores the grass")
    game.open("build")
    stage.plan_center=Vector2.ZERO
    stage.plan_pitch=56.
    # Keep both ends of the stroke on the canvas. A drop on the brush
    # palette intentionally cancels the drag, including in compact windows.
    stage.plan_zoom*=1.22
    stage.snap_view()
    await wait_layout()
    var ui=game.build_ui
    await click(ui.buttons.Garden)
    await wait_layout()
    await choose("water",0)
    b.brush_radius=1
    await drag(screen(-5.5,.5),screen(5.5,.5))
    var stream=stage.ground.streams
    print("Tiles ",db.tiles.size()," cursor ",b.cursor," start ",screen(-5.5,.5)," end ",screen(5.5,.5))
    check(stream.visible and db.tiles.has(land+":0:0"),"Continuous stream from pointer drag")
    if not db.tiles.has(land+":0:0"):
        await capture("paint_bad")
        await done()
        return
    check(stream.step(Vector2(.5,.5))=="water" and stream.is_processing(),"Footfall triggers ripples")
    var after=db.tiles.size()
    b.brush_radius=0
    await choose("water",5)
    await drag(screen(.5,-.5),screen(.5,1.5))
    check(db.tiles.size()==after and db.tiles[land+":0:0"].style==5,"Bridge painted onto water")
    check(stage.altitude(Vector2(.5,.5))>.05 and stream.step(Vector2(.5,.5))=="wood","Plank height and footstep")
    check(mask.get_image().get_pixelv(origin).r==1.,"The footbridge keeps its grass clearance")
    await keyboard(KEY_Z,true)
    check(db.tiles[land+":0:0"].style==0 and stream.step(Vector2(.5,.5))=="water","Undo restores shallow water")
    await keyboard(KEY_Y,true)
    check(stream.step(Vector2(.5,.5))=="wood","Redo restores planks")
    await choose("water",3)
    await drag(screen(-3.5,-.5),screen(-3.5,1.5))
    check(stream.step(Vector2(-3.5,.5))=="stone","Stepping stones")
    await choose("meadow",4)
    await drag(screen(1.5,2.5),screen(4.5,2.5))
    await choose("meadow",5)
    await drag(screen(-3.5,-1.5),screen(-.5,-1.5))
    check(stream.step(Vector2(2.5,2.5))=="grass","Flower beds are walkable")
    await choose("water",4)
    await capture("stream_builder")
    game.close_all()
    var start=db.player
    for i in 96:stage.walk(1./60.,Vector2.UP,false)
    check(db.player.y<-.87 and db.player.distance_to(start)>4.3,"Cross footbridge")
    stage.arrive(land,Vector2(.5,.5),0.)
    stage.pitch=28.
    stage.zoom=6.88
    stage.orbit=.71
    stage.snap_view()
    await capture("stream_walk")
    stage.arrive("cottage",Vector2(0.,3.),0.)
    check(not stream.visible and not stream.is_processing(),"Interior has no stream or ripples")
    check(not grass.is_visible_in_tree(),"No grass indoors")
    check(not db.change({"tiles":{"cottage:0:0":{"kind":"water","style":0}}}).is_empty(),"Reject streams on indoor floors")
    check(not db.change({"tiles":{land+":0:0":{"kind":"meadow","style":6}}}).is_empty(),"Reject invalid variant")
    stage.arrive(land,Vector2(.5,.5),0.)
    check(stream.visible and stream.step(db.player)=="wood","Restore landscape after travel")
    check(grass.is_visible_in_tree() and mask.get_image().get_pixelv(origin).r==1.,"Restore grass and bridge clearance after travel")
    await done()

