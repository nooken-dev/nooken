extends "res://qa/ui_test.gd"
var shop

func idle():
    for i in 200:
        if not game.service.delivering and not game.service.deliveries and not shop.jobs:return
        await create_timer(.055).timeout
    check(false,"Transfers completed in time")

func exercise():
    await boot()
    prepare_pockets(["gift_snap"])
    shop=game.modules.workshop
    game.stage.arrive("printshop",Vector2(4.5,2.6),PI)
    await create_timer(.37).timeout
    game.use("sort_machine")
    await capture("sorter")
    check(game.mode=="machine" and db.inside("sort_machine").is_empty(),"Open post sorter on its workbench")
    shop._set_inbox("sort_machine")
    check(game.service.inbox()=="sort_machine" and game.service.inbox("paper")=="bag","Drop inbox is per project")
    shop._choose("sort_machine","photo","route")
    check(game.mode=="route","Accessible list of destinations")
    await capture("wirelist")
    shop._swap("wire",game.args)
    await create_timer(.3).timeout
    var pos=game.stage.camera.unproject_position(game.stage.nodes.photo_press.global_position+Vector3.UP*.35)
    game.set_process(false)
    shop.point(pos,false)
    await capture("wire")
    game.set_process(true)
    await hit(pos)
    check(game.mode=="machine" and db.objects.sort_machine.routes.photo=="photo_press","Clicked the physical plotter to connect it")
    game.close_all()
    var original:String=db.root.path_join("Welcome").path_join("South pier.jpg")
    check(FileAccess.file_exists(original),"Welcome picture on disk")
    var before=FileAccess.get_sha256(original)
    game.receive_files(PackedStringArray([original,original]))
    await idle()
    check(db.inside("photo_press").size()==1,"First real drop went to photo tray")
    check(db.inside("sort_machine").size()==1,"Overflow stays in sorter without replacement")
    if db.inside("photo_press").is_empty():await done();return
    var source:Dictionary=db.inside("photo_press")[0]
    var waiting:Dictionary=db.inside("sort_machine")[0]
    check(source.asset!=waiting.asset and source.filename==waiting.filename,"Identically named files have separate identities")
    check(shop.distribute("sort_machine")==0 and db.inside("photo_press")[0].id==source.id,"Manual sort does not eject an existing photo")
    game.use("photo_press")
    shop._option("finish","honey")
    shop._option("shape","square")
    shop._option("edge",512)
    shop._turn()
    await capture("plotter")
    await click(shop.go)
    await idle()
    var printed:Dictionary=db.objects.get(shop.result.get("photo_press",""),{})
    check(printed.get("kind")=="photo" and printed.holder=="bag","Print becomes a portable photo in pockets")
    if printed:
        var im=Image.load_from_file(db.image_path(printed,false))
        check(im.get_width()==im.get_height() and im.get_width()<=512,"Printed crop and edge applied")
    check(FileAccess.get_sha256(original)==before and db.inside("photo_press")[0].id==source.id,"No original replaced")
    game.close_all()
    game.equip("gift_snap")
    game.use("photo_press")
    check(db.objects.gift_snap.holder=="photo_press" and db.objects[source.id].holder=="bag","An intentional insert swaps out a print")
    game.close_all()
    db.transfer("gift_snap","bag")
    check(shop.distribute("sort_machine")==1 and db.objects[waiting.id].holder=="photo_press","Manual sort drains waiting file into a free slot")
    check(not db.undo() and db.objects[waiting.id].holder=="sort_machine","Undo sorted batch")
    check(not db.undo(false) and db.objects[waiting.id].holder=="photo_press","Redo sorted batch")
    shop._automatic("sort_machine",false)
    db.transfer("gift_code","bag")
    game.equip("gift_code")
    game.use("sort_machine")
    check(db.objects.gift_code.holder=="sort_machine","Manual mode holds inserted files")
    check(shop.distribute("sort_machine")==1 and db.objects.gift_code.holder=="dev_nas","Routed code stays with network storage")
    game.use("dev_nas")
    shop.set_folder(db.root,"dev_nas")
    shop.backup("dev_nas")
    await idle()
    var exported=shop.result.get("dev_nas","")
    check(FileAccess.file_exists(exported),"Backed up real ZIP to chosen folder")
    if exported:
        game.service.queue_import(PackedStringArray([exported]),"dev_nas","unpack")
        await idle()
        check(db.inside("dev_nas").size()==2 and db.inside("dev_nas")[1].filename=="tides.ts","ZIP restored as a separate item in storage")
    await capture("storage_machine")
    game.close_all()
    game.use("caddy")
    await capture("caddy")
    game.close_all()
    for plan in ["atelier","screening"]:
        game.stage.arrive("bay",Vector2(14,10),0.)
        game.open("build",{"kind":plan})
        await create_timer(.6).timeout
        pos=game.stage.camera.unproject_position(Vector3(14.,0.,6.))
        var b=game.builder
        var id=b.seed
        game.set_process(false)
        b.motion(pos)
        await capture("plan_"+plan)
        game.set_process(true)
        check(not b.reason and b.patch.put.size()>=5,plan+" valid set preview · "+b.reason)
        await hit(pos)
        check(db.objects.has(id) and db.group_ids(id).size()>=2,plan+" placed as a movable group")
        if db.objects.has(id):
            if plan=="atelier":check(db.objects[id+"_tray"].routes.photo==id+"_press","New connected plotter and sorter have independent routes")
            await keyboard(KEY_Z,true)
            check(not db.objects.has(id),"Undo "+plan+" in one operation")
        game.close_all()
    await done()
