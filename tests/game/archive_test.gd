extends "res://qa/ui_test.gd"

var archive
var marker:=OUT+"archived-save.txt"

func settle():
    await create_timer(.27).timeout

func button(id:String)->Control:
    return game.ui.overlay.find_child(id,true,false)

func shot(tag:String):
    await capture(tag+("_small" if root.size.x<=1100 else ""))
    var content:Control=game.ui.overlay.get_child(game.ui.overlay.get_child_count()-1)
    check(Rect2(Vector2.ZERO,game.ui.screen.size).grow(2.).encloses(content.get_global_rect()),tag+" fits the viewport")

func exercise():
    var again:bool="--restore" in OS.get_cmdline_user_args()
    if again:
        var folder=FileAccess.get_file_as_string(marker).strip_edges()
        if not folder.begins_with("ui-") or not folder.is_valid_filename():quit(1);return
        await boot(profile_root().path_join(folder))
    else:await boot()
    if not again:prepare_pockets(["gift_letter","gift_snap"])
    archive=game.modules.archive
    if again:
        await restore_saved()
        await done()
        return
    var saved=FileAccess.open(marker,FileAccess.WRITE)
    saved.store_string(db.root.get_file())
    saved.close()
    check(db.archive.is_empty() and is_instance_valid(archive),"Open a fresh, empty archive")
    await keyboard(KEY_I)
    await settle()
    await click(button("IslandArchive"))
    await settle()
    check(game.mode=="archive" and archive.visible_ids.is_empty(),"Open Archive from Pockets")
    game.close_all()
    var stage=game.stage
    stage.arrive("bay",Vector2(14.,10.),0.)
    game.open("build")
    stage.plan_center=Vector2(14.,6.)
    stage.plan_pitch=55.
    stage.snap_view()
    await settle()
    await keyboard(KEY_F,true)
    await settle()
    var catalog=game.build_ui
    catalog.find_box.text="archive"
    catalog.find_box.text_changed.emit("archive")
    await settle()
    check(catalog.visible_choices.has("cabinet"),"Builder finds the cabinet")
    await click(catalog.buttons.cabinet)
    await settle()
    var cupboard:String=game.builder.seed
    var at=stage.camera.unproject_position(Vector3(14.,0.,7.))
    await hit(at)
    await settle()
    check(db.objects.has(cupboard) and db.objects[cupboard].kind=="cabinet","Place the cabinet by clicking the game world")
    game.close_all()
    await settle()
    if db.objects.has(cupboard):
        var model=stage.nodes[cupboard].get_node("IndexCabinet")
        game.use(cupboard)
        await settle()
        check(game.mode=="archive" and model.has_meta("gliding"),"Use an empty drawer and see it slide out")
        game.close_all()
        await create_timer(1.53).timeout
        check(not model.has_meta("gliding"),"Drawer returns to rest")
        game.equip("gift_letter")
        game.use(cupboard)
        await settle()
        check(game.mode=="shelve" and db.objects.has("gift_letter"),"Offer to file the held letter")
        await click(button("CancelArchive"))
        await settle()
        check(game.mode=="" and db.hand=="gift_letter","Cancel cabinet filing without changing the island")
    var board=game.modules.board
    check(board.pin_item("gift_letter"),"Pin a letter before filing it")
    game.close_all()
    var original:Dictionary=db.objects.gift_letter.duplicate()
    game.equip("gift_letter")
    game.open("item",{"id":"gift_letter"})
    await settle()
    await click(button("Shelve"))
    await shot("archive_check")
    check(game.mode=="shelve" and db.objects.has("gift_letter"),"Review and see a real file before filing")
    await click(button("CancelArchive"))
    await settle()
    check(game.mode=="item" and db.hand=="gift_letter","Cancel preserves the file in hand")
    await click(button("Shelve"))
    await settle()
    await click(archive.confirm_btn)
    await settle()
    check(db.hand=="" and db.archive.has("gift_letter") and not db.objects.has("gift_letter"),"Pocket and hand release the same file")
    check(db.title("gift_letter")==original.name and db.location("gift_letter")=="Island archive","Pinned references follow the file")
    check(game.mode=="archive" and archive.selected.has("gift_letter") and archive.pockets_btn!=null,"Archived item arrives selected")
    game.close_all()
    game.open("board")
    await settle()
    var found:bool=false
    for card in board.current.cards:
        if card.get("item","")=="gift_letter":
            board._open_card(card.uid)
            found=true
            break
    await settle()
    check(found and game.mode=="archive" and archive.selected.has("gift_letter"),"Open archived file from the research board")
    await click(archive.pockets_btn)
    await settle()
    check(db.objects.gift_letter.asset==original.asset and db.objects.gift_letter.holder=="bag" and not db.archive,"Restore the same asset to a free pocket")
    game.close_all()
    check(not db.shelve({"gift_snap":"bookcase"}).is_empty(),"Reject a stale source")
    check(db.transfer("gift_snap","pocket_usb").is_empty(),"File a photo on the USB")
    var photo:Dictionary=db.objects.gift_snap.duplicate()
    var organize=game.modules.organize
    game.open("organize",{"from":"bag","anywhere":true})
    await settle()
    for id in ["gift_snap","gift_record","gift_letter","gift_table","gift_code","gift_picture","gift_tape"]:
        organize._range(id,false)
    check(organize.selected.size()==7 and not organize.archive_btn.disabled,"Multi-select seven files from different locations")
    await click(organize.archive_btn)
    await settle()
    await click(archive.confirm_btn)
    await shot("archive_many")
    check(game.mode=="archive" and db.archive.size()==7 and archive.selected.size()==7,"File all seven items in one revision")
    check(db.inside("daylight").is_empty() and db.inside("pocket_usb").is_empty(),"Release the picture frame and drive")
    check(archive.original_btn!=null and archive.pockets_btn!=null,"Offer both restore destinations")
    await click(archive.original_btn)
    await settle()
    check(db.archive.is_empty() and db.objects.gift_snap.asset==photo.asset and db.objects.gift_snap.holder=="pocket_usb","Bulk return to the original slots")
    check(db.objects.gift_picture.holder=="daylight","Restore framed print")
    game.close_all()
    check(db.shelve({"gift_snap":"pocket_usb","gift_code":db.parent("gift_code")}).is_empty(),"Store printed photo and code")
    check(db.transfer("gift_letter","pocket_usb").is_empty(),"Take the former slot before restoring")
    game.open("archive",{"ids":["gift_snap","gift_code"]})
    await settle()
    var before:int=db.revision
    await click(archive.original_btn)
    await settle()
    check(archive.error_label.visible and db.revision==before and db.archive.size()==2,"Refuse to overwrite a new occupant without partially restoring")
    check(db.objects.gift_letter.holder=="pocket_usb","Leave new occupant alone")
    await click(archive.pockets_btn)
    await settle()
    check(not db.archive and db.objects.gift_snap.holder=="bag" and db.objects.gift_code.holder=="bag","Choose pocket fallback")
    var stamp:Dictionary={}
    for id in ["gift_picture","gift_snap","gift_letter","gift_code","gift_record","gift_tape","gift_table"]:stamp[id]=db.parent(id)
    check(db.shelve(stamp).is_empty(),"Refile all test assets")
    game.close_all()
    game.modules.browser.downloads._open({"id":"gift_snap"})
    await shot("archive_photo")
    check(game.mode=="archive" and archive.selected.has("gift_snap"),"Download points to existing archived item")
    await keyboard(KEY_F,true)
    await process_frame
    check(archive.search.has_focus(),"Focus archive search")
    archive.search.text="South pier"
    archive.search.text_changed.emit(archive.search.text)
    check(archive.visible_ids==["gift_snap"],"Search by original filename")
    archive.search.text="drive"
    archive.search.text_changed.emit(archive.search.text)
    check("gift_letter" in archive.visible_ids,"Search by former container")
    game.close_all()
    var links:=[]
    var file_ids:={}
    for i in 48:
        var obj=db.create("link","sample_"+str(i))
        obj.name="Island bookmark "+str(i)
        obj.url="https://example.org/"+str(i)
        links.append(db.at_slot(obj,db.UNNUMBERED_POCKETS,i+100))
        file_ids[obj.id]=db.UNNUMBERED_POCKETS
    check(db.change({"put":links}).is_empty() and db.shelve(file_ids).is_empty(),"Archive forty-eight web compasses")
    game.open("archive")
    await settle()
    await click(archive.next_btn)
    await settle()
    check(archive.page==1 and archive.cards.size()==archive.PAGE,"Page through a large archive")
    archive.search.text="Island bookmark"
    archive.search.text_changed.emit(archive.search.text)
    await click(archive.all_btn)
    check(archive.selected.size()==48,"Select all filtered items across pages")
    await settle()
    await click(archive.pockets_btn)
    await settle()
    check(archive.error_label.visible and db.archive.size()==55 and not db.objects.has("sample_18"),"An oversized restore leaves every file archived")
    await click(archive.original_btn)
    check(db.archive.size()==7 and db.objects.sample_18.holder==db.UNNUMBERED_POCKETS
        and db.objects.sample_18.slot==118 and db.objects.sample_18.url=="https://example.org/18",
        "Restore matching files to their original unnumbered positions and preserve URLs")
    await done()

func restore_saved():
    check(db.archive.size()==7,"Persist the archive across restart")
    var seen:={}
    for item in db.objects.values():
        if item.has("asset"):seen[item.asset]=true
    check(seen.is_empty(),"Startup recovery never duplicates archived imports")
    var photo:Dictionary=db.archive.gift_picture.item
    check(FileAccess.file_exists(db.image_path(photo)),"Managed photo survives on disk")
    game.open("archive",{"ids":["gift_picture"]})
    await settle()
    await click(archive.original_btn)
    await settle()
    check(db.objects.gift_picture.holder=="daylight" and db.objects.gift_picture.asset==photo.asset,"Original frame survives restart")
    await click(archive.all_btn)
    await settle()
    await click(archive.pockets_btn)
    await settle()
    check(db.archive.is_empty() and db.objects.gift_letter.holder=="bag","Restore remaining items into free slots after restart")
    game.close_all()

