extends "res://qa/layout_test.gd"

func screen(x:float,z:float,y:=0.)->Vector2:
    return stage.camera.unproject_position(Vector3(x,y,z))
func count(kind:String)->int:
    var n=0
    for o in db.objects.values():
        if o.kind==kind:n+=1
    return n

func exercise():
    await boot()
    b=game.builder
    stage=game.stage
    stage.arrive("bay",Vector2(14.,10.),0.)
    var evergreen=db.create("fir","stroke_tree",Vector2(10.,7.))
    check(not db.change({"put":[evergreen]}),"Set up a tree at the edge of the building plot")
    game.open("build")
    stage.plan_center=Vector2(14.,6.)
    stage.plan_pitch=56.
    stage.snap_view()
    await create_timer(.44).timeout
    var total=db.objects.size()
    var initial=count("wall")
    var fences=count("fence")
    var roofs=count("roof")
    b.choose("wall")
    var first=b.seed
    await process_frame
    b.down(screen(11.,4.))
    b.motion(screen(16.9,4.1))
    check(b.strokes.active and b.patch.put.size()==4 and not b.reason,"Preview 8 m of wall · "+b.reason)
    game.set_process(false)
    await capture("line")
    game.set_process(true)
    b.release(screen(17.,4.),false)
    check(db.objects.size()==total+4 and count("wall")==initial+4,"Build four panels")
    check(not b.strokes.active and b.seed!=first,"New identity for next stroke")
    await keyboard(KEY_Z,true)
    check(db.objects.size()==total and count("wall")==initial,"Undo as a single change")
    await keyboard(KEY_Y,true)
    check(db.objects.size()==total+4 and db.objects.has(first),"Redo the entire wall")
    b.choose("door")
    var id=first+"_1"
    b.motion(screen(13.,4.,1.4))
    check(b.patch.put[0].id==id and not b.reason and not stage.nodes[id].visible,"Aim directly at a panel to install a door")
    b.down(screen(13.,4.,1.4))
    b.reset()
    check(db.objects.size()==total+4 and db.objects.get(id,{}).get("kind")=="door","Install a working door without removing the wall")
    check(stage.nodes[id].visible and not stage.carried_by_builder,"Door is visible after placement")
    b.choose("wall")
    await drag(screen(11.,4.),screen(17.,4.))
    check(db.objects[id].kind=="door" and db.objects.size()==total+4,"Drawing across an opening preserves the door")
    b.reset()
    b.choose("fence")
    var fence=b.seed
    await create_timer(.27).timeout
    b.down(screen(10.,5.))
    b.motion(screen(10.,9.))
    check("Evergreen" in b.reason,"Reject a fence that intersects a tree · "+b.reason)
    b.release(screen(10.,9.),false)
    check(count("fence")==fences,"No partial fence after rejection")
    await drag(screen(12.,5.),screen(12.,8.45))
    check(count("fence")==fences+3 and db.objects.has(fence),"Drag a perpendicular fence through input events")
    if db.objects.has(fence):
        check(absf(cos(db.objects[fence].yaw))<.01,"Drag direction chosen automatically")
        b.choose("gate")
        b.down(screen(12.,7.,.43))
        b.reset()
        check(db.objects[fence+"_1"].kind=="gate","Place a gate on the rotated fence")
    b.choose("roof")
    var tile=b.seed
    b.down(screen(11.,5.));b.motion(screen(15.,7.))
    check("Evergreen" in b.reason,"Reject a roof through foliage")
    b.release(screen(15.,7.),false)
    b.down(screen(13.,5.));b.release(screen(17.,7.),false)
    check(count("roof")==roofs+6 and db.objects.has(tile),"Fill a 6 × 4 m roof in one gesture")
    await keyboard(KEY_Z,true)
    check(count("roof")==roofs,"Undo the entire roof")
    var n=db.objects.size()
    b.choose("wall")
    b.down(screen(17.,6.));b.release(screen(23.,6.),false)
    check(db.objects.size()==n,"Out-of-bounds stroke rejected as a unit")
    b.down(screen(17.,6.));b.release(screen(15.,6.),true)
    check(db.objects.size()==n,"Release on a control cancels drawing")
    b.down(screen(17.,6.))
    await keyboard(KEY_ESCAPE)
    b.release(screen(15.,6.),false)
    check(db.objects.size()==n and not b.strokes.active,"Escape leaves nothing behind")
    b.choose("window")
    b.motion(screen(11.,4.,1.2))
    b.motion(screen(11.,4.,1.2),true)
    check(stage.nodes[first].visible,"Leaving the canvas restores the original panel")
    b.reset()
    game.close_all()
    stage.arrive("bay",Vector2(2.,2.),0.)
    var rail=db.create("fence","fence_2",Vector2(2.,.4))
    check(not db.change({"put":[rail]}),"Set up an off-grid garden fence")
    game.open("build",{"kind":"gate"})
    stage.snap_view()
    b.down(screen(2.,.4,.46))
    check(db.objects.fence_2.kind=="gate" and absf(db.objects.fence_2.z-.4)<.01,"Convert an off-grid garden fence in place")
    game.close_all()
    await done()

