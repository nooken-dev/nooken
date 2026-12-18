extends "res://qa/ui_test.gd"

func exercise():
    await boot()
    prepare_pockets(["gift_snap","gift_letter"])
    var o=game.modules.organize
    var studio=game.modules.studio
    var desk=db.root.path_join("Project by the bay")
    DirAccess.make_dir_recursive_absolute(desk)
    var letter=desk.path_join("Sample.md")
    var doc=FileAccess.open(letter,FileAccess.WRITE)
    doc.store_string("The view over the bay")
    doc.close()
    var n=db.projects.size()
    game.receive_files(PackedStringArray([desk]))
    await capture("dropped")
    check(game.mode=="corner_form" and studio.name_box.text=="Project by the bay" and studio.chosen_path==desk,"Drop a directory onto the island")
    check(db.projects.size()==n,"A drop alone never links a folder")
    await click(studio.save_btn)
    await create_timer(.35).timeout
    var key=db.active
    check(db.project().path==desk and db.projects.size()==n+1,"Link the real folder on confirmation")
    game.close_all()
    game.receive_files(PackedStringArray([desk]))
    check(game.mode=="projects" and game.args.get("view")==key,"Reuse an existing work corner")
    game.close_all()
    game.use("pocket_usb")
    game.receive_files(PackedStringArray([letter]))
    await create_timer(.63).timeout
    check(db.inside("pocket_usb").size()==1 and db.inside("pocket_usb")[0].filename=="Sample.md","Drop a document directly into the open USB")
    check(FileAccess.get_file_as_string(letter)=="The view over the bay","Original bytes unaffected")
    game.close_all()
    game.open("organize",{"from":"bag"})
    await create_timer(.34).timeout
    check(o.cards.has("gift_snap") and o.cards.has("gift_tape") and not o.cards.has("travel"),"Only real files and saved links")
    await click(o.cards.gift_tape[0])
    await click(o.cards.gift_snap[0])
    check(o.selected.size()==2 and o.move_btn.disabled,"Select several files")
    await click(o.places.pocket_usb)
    await capture("organize")
    check(not o.move_btn.disabled and o.target=="pocket_usb","Assign a destination")
    var rev=db.revision
    await click(o.move_btn)
    check(db.revision==rev+1 and db.inside("pocket_usb").size()==3 and db.objects.gift_tape.holder=="pocket_usb","One persistent multi-file transfer")
    await keyboard(KEY_Z,true)
    check(db.inside("pocket_usb").size()==1 and db.objects.gift_snap.holder=="bag" and db.objects.gift_tape.holder=="bag","Undo moves only the chosen files back")
    await keyboard(KEY_A,true)
    check(o.selected.size()==o.filtered.size() and o.selected.size()>=4,"Keyboard selects the filtered results")
    o._clear()
    o._toggle()
    await create_timer(.3).timeout
    check(o.anywhere and o.filtered.has("gift_picture") and o.filtered.has("gift_table"),"Find prints in frames and tables on shelves")
    o._range("gift_code",false)
    o._range("gift_picture",false)
    o._to("bag")
    o._move()
    check(db.objects.gift_picture.holder=="bag" and db.objects.gift_code.holder=="bag","Collect from different physical objects")
    o._undo()
    check(db.objects.gift_picture.holder=="daylight" and db.objects.gift_code.holder=="trunk","Returns each object to the right holder")
    o._range("gift_letter",false)
    o._range("gift_code",false)
    db.transfer("gift_letter","trunk")
    o._to("pocket_usb")
    var before=db.revision
    o._move()
    check(db.revision==before and db.objects.gift_code.holder=="trunk","Reject stale selections without moving any files")
    o._clear()
    o._range(o.filtered[0],false)
    o._range(o.filtered[3],true)
    check(o.selected.size()==4,"Range selection")
    o._clear()
    o.search.text="portrait"
    o.search.text_changed.emit("portrait")
    check(o.filtered.size()<=1,"Text filter")
    o.search.text=""
    o.search.text_changed.emit("")
    for i in 13:game.service.new_note("Test %02d.md"%i,"Harbour")
    for i in 80:
        if not game.service.delivering and not game.service.deliveries:break
        await create_timer(.1).timeout
    await create_timer(.28).timeout
    check(not o.next.disabled and o.cards.size()==12,"Page through a bigger collection")
    await click(o.next)
    check(o.page==1 and o.cards.size()>0,"Next page")
    o._all()
    o._to("wash")
    check(o.move_btn.disabled,"Can't overfill a small basket")
    var issue=db.transfer_files(o.selected,"wash")
    check(issue.has("error") and not db.inside("wash"),"An over-capacity move is atomic")
    game.close_all()
    await done()

