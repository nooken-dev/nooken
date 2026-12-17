extends "res://qa/ui_test.gd"
## Runtime occlusion and click-through tests. Keep the player on the near
## side so an intervening wall cannot be hidden by normal character cutaway.
var stage
var land:=""
const ROOM="qa_shell"
const SLOT="qa_passage"

func _make_shell()->bool:
    land="bay_"+db.native.uid()
    var shell=db.create("house",ROOM,Vector2(-5,-7),0.,0,land)
    shell.size=1
    var patch={"islands":{land:{"created":Time.get_unix_time_from_system(),"name":"Lighthouse","style":"coral"}},"put":[shell]}
    var reason=db.change(patch)
    check(not reason,"Build empty test house "+reason)
    return not reason

func _view(at:Vector2,degrees:float,pitch:float,where:String=ROOM,distance:=9.45):
    stage.arrive(where,at,PI)
    stage.orbit=deg_to_rad(degrees)
    stage.pitch=pitch
    stage.zoom=distance
    stage.snap_view()

func _visible_ray(at:Vector3)->bool:
    for part in stage.room_shell.get_children():
        if not part.visible or not part.has_meta("normal"):continue
        var start=part.to_local(stage.camera.position)
        var end=part.to_local(at)
        # Check the inside face and depth of visible perimeter panels.
        if AABB(Vector3(-1,0,-.08),Vector3(2,2.64,.21)).intersects_segment(start,end)!=null:return false
    return true

func _camera():
    var angles:=[[5.58,-2.25,20,36],[5.58,-2.25,24,22],[-5.58,1.9,-23,36],[-3.5,4.57,69,36],[0,4.57,74,31]]
    for row in angles:
        _view(Vector2(row[0],row[1]),row[2],row[3])
        var passed:=0
        for height in [.15,.61,.94,1.32,1.56]:
            if _visible_ray(stage.player.position+Vector3.UP*height):passed+=1
        check(passed==5,"Player visible at shallow orbit %d° · %d/5"%[row[2],passed])
        if row[2]==20:await capture("perimeter_east")
    var bad:=[]
    var count:=0
    for at in [Vector2(5.58,4.48),Vector2(-5.58,-4.44),Vector2(5.57,-4.45),Vector2(-5.56,4.45),Vector2(.65,1)]:
        _view(at,0.,36.)
        for angle in range(-180,180,5):
            stage.orbit=deg_to_rad(angle)
            stage.snap_view()
            if not _visible_ray(stage.player.position+Vector3.UP*.94):bad.append([at,angle])
            count+=1
    check(bad.is_empty(),"Perimeter stays clear at %d positions and angles"%count)
    if bad:print(bad.slice(0,4))

func _check_pick(kind:String,open:bool):
    var label=kind+(" open" if open else " shut")
    var target:Vector3=stage.boxes.qa_stick.center
    var screen:Vector2=stage.camera.unproject_position(target)
    var hit:String=stage.pick(screen)
    check(hit==("qa_stick" if open else SLOT),label+" · Pick visible item at cursor · "+hit)
    var floor_point:Vector2=stage.camera.unproject_position(Vector3(1.,.014,-.95))
    var floor_hit:String=stage.pick(floor_point)
    check(floor_hit==("" if open else SLOT),label+" · Pick through to floor · "+floor_hit)
    if open:
        var blocked:=0
        for x in range(-3,4):
            for depth in range(4,15):
                var sample=stage.camera.unproject_position(Vector3(1.+x*.10,.014,-depth*.1))
                if stage.pick(sample)==SLOT:blocked+=1
        check(blocked==0,label+" · %d of 77 clear ground hits intercepted"%blocked)
        stage.editing=true
        check(stage.pick(screen)==SLOT,label+" · Builder keeps full opening selectable")
        stage.editing=false
    var post=stage.camera.unproject_position(Vector3(.16,.66,0.))
    check(stage.pick(post)==SLOT,label+" · Select the post")

func exercise():
    await boot()
    stage=game.stage
    if not _make_shell():await done();return
    await _camera()
    var add:=[db.create("usb","qa_stick",Vector2(1,-1.45),0.,0,ROOM)]
    for x in range(-5,6,2):
        add.append(db.create("door" if x==1 else "wall",SLOT if x==1 else "side"+str(x+5),Vector2(x,0),0.,1,ROOM))
    var issue:String=db.change({"put":add})
    check(issue.is_empty(),"Add wall with sliding door and a USB drive "+issue)
    if issue:await done();return
    _view(Vector2(2.2,2.98),0.,29.,ROOM,8.7)
    _check_pick("door",false)
    check(stage.toggle(SLOT).is_empty(),"Open sliding door")
    await create_timer(.45).timeout
    _check_pick("door",true)
    await capture("through_door")
    await hit(stage.camera.unproject_position(stage.boxes.qa_stick.center))
    check(stage.footpath.approaching() and not game.mode,"Clicking through the opening starts an approach")
    await wait_for_walk()
    check(game.mode=="storage" and game.args.get("id","")=="qa_stick","Click through the opening to use the drive")
    game.close_all()
    _view(Vector2(2.2,2.98),0.,29.,ROOM,8.7)
    game.force_input=true
    await hit(stage.camera.unproject_position(Vector3(1.,.014,-.95)))
    check(stage.footpath.active and game.mode=="" and db.objects[SLOT].open,"Click the floor and start walking through the opening")
    var end_time=Time.get_ticks_msec()+4000
    var clear:=true
    while stage.footpath.active and Time.get_ticks_msec()<end_time:
        if not db.native.can_stand(ROOM,db.player,stage.RADIUS):clear=false
        await process_frame
    check(clear and db.player.y<-.80 and not stage.footpath.active,"Reach the other side with no collision overlaps")
    _view(Vector2(2.2,2.98),0.,29.,ROOM,8.7)
    for type in ["arch","gate"]:
        var portal=db.create(type,SLOT,Vector2(1,0),0.,2,ROOM)
        portal.open=type=="gate"
        issue=db.change({"remove":[SLOT],"put":[portal]})
        check(not issue,"Switch to "+type+" "+issue)
        if not issue:_check_pick(type,true)
    await done()

