extends "res://qa/ui_test.gd"
## Build from Builder, use its fixtures, leave it and load that save.
var b
var suffix:=""
var previous=OUT+"project-home-dir.txt"

func settle(t:=.22):
    await create_timer(t).timeout
    await RenderingServer.frame_post_draw

func exercise():
    var restore="--restore" in OS.get_cmdline_user_args()
    var remembered=FileAccess.get_file_as_string(previous).split("\n") if restore else []
    await boot(remembered[0] if restore else "")
    b=game.builder
    suffix="_small" if root.size.x<1200 else ""
    if restore:
        var built=remembered[1]
        check(db.objects.has(built) and db.objects.has(built+"_pc") and db.objects.has(built+"_sort"),"Restore the entire furnished house")
        check(db.objects[built+"_pc"].project=="paper" and db.objects[built+"_board"].project=="paper","Restore the corner bindings")
        check(db.objects[built+"_sort"].routes.photo==built+"_press","Restore working machine links")
        check(db.area==built and game.stage.nodes.has(built+"_printer"),"Desk and machines are in the saved room")
        game.stage.go_to(built)
        game.open_project("studio","build",{"kind":"project_home"})
        await settle(.6)
        check(game.mode=="build" and b.kind=="project_home" and db.area=="bay" and db.active=="studio","Choose another project home from inside a house")
        check(b.plot_count>=1 and not b.reason,"Find a new plot around existing homes")
        if failures:
            await done()
            return
        await click(game.build_ui.buttons.PreviousPlan)
        await settle()
        check(b.home_plan==2,"Select the media room")
        var next_id=b.seed
        var plot=b.plot_center
        await capture("plan_media"+suffix)
        await click(game.build_ui.buttons.PlaceHome)
        await settle()
        check(db.objects.has(next_id) and db.objects[next_id].x==plot.x and db.objects[next_id].z==plot.y,"Place the home at the center of the shown plot")
        check(db.objects.has(next_id+"_tv") and db.objects.has(next_id+"_screen") and db.objects.has(next_id+"_stereo") and db.objects[next_id+"_pc"].project=="studio","Media room is linked to its project")
        check(db.objects[built+"_pc"].project=="paper","Existing home keeps its independent project")
        await done()
        return
    game.open_project("paper","build",{"kind":"project_home"})
    await settle(.46)
    check(game.mode=="build" and b.kind=="project_home" and db.active=="paper","Open the furnished house tool in Builder")
    if game.mode!="build" or b.kind!="project_home":
        await done()
        return
    var built=b.seed
    var panel=game.build_ui
    check(b.home_plan==0 and panel.buttons.has("NextPlan"),"New homes begin as a study")
    check(b.plot_count>1 and b.plot_index==0 and not b.reason,"Offer several distinct buildable plots")
    var first_plot=b.plot_center
    await click(panel.buttons.FindPlot)
    await settle(.55)
    check(b.plot_index==1 and b.plot_center.distance_to(first_plot)>5.,"Cycle to another distinct plot")
    check(not db.objects.has(built) and game.stage.plan_center==b.plot_center,"Finding a site only moves the camera")
    await capture("plan_study"+suffix)
    for n in [1,2,0,1]:
        await click(panel.buttons.NextPlan)
        await settle()
        check(b.home_plan==n,"Change furnished layout to "+b.Homes.LABELS[n])
    await click(panel.buttons.swatch_3)
    await settle()
    check(b.tint==3,"Choose a finish for the whole home")
    await keyboard(KEY_R)
    await settle()
    check(absf(b.angle)>0.01,"Turn the entire project home")
    game.stage.plan_center=Vector2(14.,6.)
    game.stage.plan_zoom=17.
    game.stage.plan_pitch=43.
    game.stage.snap_view()
    var pos=game.stage.camera.unproject_position(Vector3(14.,0.,6.))
    var ev=InputEventMouseMotion.new()
    ev.position=pos;ev.global_position=pos
    root.push_input(ev,true)
    game.set_process(false)
    b.motion(pos)
    await capture("plan_workshop"+suffix)
    game.set_process(true)
    check(not b.reason and b.patch.get("put",[]).size()==1 and b.patch.put[0].kind=="shop","Valid exterior preview "+b.reason)
    var count=db.objects.size()
    await hit(pos)
    await settle(.4)
    check(db.objects.has(built) and db.objects.size()>=count+28,"Create the furnished workshop in one click")
    if not db.objects.has(built):
        await done()
        return
    var pc=built+"_pc"
    check(db.objects[built].style==3 and db.objects[built].floor_style==3 and db.objects[pc].style==3,"Finish carries through from facade to desk")
    check(db.objects[pc].project=="paper" and db.objects[built+"_board"].project=="paper","Computer and research board are bound to the project")
    check(db.objects[pc+"_keys"].computer==pc and db.objects[pc+"_seat"].computer==pc and db.objects[pc+"_stick"].on==pc+"_desk","Working accessories installed")
    check(db.objects[built+"_sort"].routes.photo==built+"_press" and db.objects[built+"_sort"].routes.code==built+"_nas","Workshop routes linked")
    await keyboard(KEY_Z,true)
    await settle()
    check(not db.objects.has(built) and not db.objects.has(pc) and db.objects.size()==count,"One undo removes shell and contents")
    await keyboard(KEY_Y,true)
    await settle()
    check(db.objects.has(built) and db.objects.has(pc),"One redo restores shell and contents")
    game.close_all()
    game.stage.go_to(built)
    game.use(built)
    await settle(.91)
    check(db.area==built and game.stage.nodes.has(pc) and game.stage.nodes.has(built+"_printer"),"Enter the house from its front door")
    await capture("inside_workshop"+suffix)
    game.open_project("studio")
    game.use(pc)
    await settle()
    check(game.mode=="computer" and game.args.get("id")==pc,"Use the new physical computer from the island")
    var buttons: Array[Node] = game.ui.overlay.find_children("*","Button",true,false)
    for button: Button in buttons:
        if button.text == "Project files":
            button.pressed.emit()
            break
    check(game.mode=="drawer" and db.active=="paper","The computer opens the linked project files")
    game.close_all()
    game.use(built+"_board")
    await settle()
    check(game.mode=="board" and game.modules.board.project=="paper","Use the workshop's research board")
    game.close_all()
    var file=FileAccess.open(previous,FileAccess.WRITE)
    file.store_string(db.root+"\n"+built)
    file.close()
    await done()
