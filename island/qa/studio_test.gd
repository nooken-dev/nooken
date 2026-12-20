extends "res://qa/ui_test.gd"
var studio
var codex
func exercise():
    await boot()
    studio=game.work_corners()
    codex=game.modules.prompt
    game.use("shore")
    await capture("computer")
    check(game.mode=="computer" and db.active=="studio","Desk activates its own work corner")
    game.close_all()
    await keyboard(KEY_M)
    await capture("corners")
    check(game.mode=="projects" and studio.project_buttons.size()==2,"Two initial work corners")
    await click(studio.project_buttons.paper)
    await create_timer(.35).timeout
    await click(studio.bind_btn)
    check(db.active=="paper","Select another project via its card")
    game.open("projects")
    await create_timer(.3).timeout
    await click(studio.add_btn)
    await create_timer(.3).timeout
    check(game.mode=="corner_form","Open creation sheet")
    if not is_instance_valid(studio.name_box):
        await done()
        return
    studio.name_box.text="Tide clock"
    studio.note_box.text="Compare the shoreline photos against the tide table."
    await capture("newcorner")
    await click(studio.save_btn)
    await create_timer(.32).timeout
    var key=db.active
    check(db.project().name=="Tide clock" and DirAccess.dir_exists_absolute(db.project().path),"Create a separate project with a working folder")
    check(db.projects.size()==3 and key!="paper","New corner active")
    game.stage.arrive("bay",Vector2(14,9),0.)
    await click(studio.build_btn)
    await create_timer(.66).timeout
    var b=game.builder
    check(game.mode=="build" and b.kind=="station","Build directly from corner")
    var id=b.seed
    var pos=game.stage.camera.unproject_position(Vector3(14.,0.,6.))
    var ev=InputEventMouseMotion.new()
    ev.position=pos;ev.global_position=pos
    root.push_input(ev,true)
    game.set_process(false)
    b.motion(pos)
    await capture("station")
    game.set_process(true)
    check(not b.reason and b.patch.get("put",[]).size()==8,"Preview eight-piece workstation "+b.reason)
    await hit(pos)
    await create_timer(.32).timeout
    check(db.objects.has(id) and db.objects[id].project==key,"Built and associated workstation with project")
    if db.objects.has(id):
        check(db.mounted(id+"_desk").size()==5 and db.objects[id+"_pad"].computer==id and db.group_ids(id+"_rug").size()==3,"Accessories on desk and furniture grouped")
        await keyboard(KEY_Z,true)
        check(not db.objects.has(id),"Undo workstation in one step")
        await keyboard(KEY_Y,true)
        check(db.objects.has(id),"Redo workstation in one step")
        game.close_all()
        game.open_project("paper")
        game.use(id)
        check(db.active==key,"Using the new computer restores the corner")
        game.close_all()
        game.open("projects",{"bind":id})
        await create_timer(.33).timeout
        await click(studio.project_buttons.paper)
        await create_timer(.33).timeout
        await click(studio.bind_btn)
        check(db.objects[id].project=="paper" and db.active=="paper","Reassign the computer")
        game.close_all()
        await studio.visit(key,id)
        await wait_for_walk()
        check(db.player.distance_to(Vector2(14.,6.))<3.,"Visit an existing desk")
    game.close_all()
    await keyboard(KEY_1,true)
    check(db.active=="studio","Keyboard workspace switching")
    game.use("@otter")
    await capture("codex_empty")
    check(game.mode=="codex" and is_instance_valid(codex.field),"Otter opens the Codex panel")
    if is_instance_valid(codex.field):
        codex.field.text="Open a shell?"
        game.close_all()
        game.open_project("paper","codex")
        check(codex.field.text=="","Project drafts kept separate")
        game.close_all()
        game.open_project("studio","codex")
        check(codex.field.text=="Open a shell?","Draft restored")
    await done()

