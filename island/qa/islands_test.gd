extends "res://qa/ui_test.gd"
var travel
var stage
func pause(dt:=.28):
    await create_timer(dt).timeout

func travel_to(button:Button):
    await click(button)
    check(stage.flight.active and game.busy,"Cross-island travel opens the portal")
    if stage.flight.active:await stage.flight.finished
    await process_frame

func exercise():
    var restored:bool="--restore" in OS.get_cmdline_user_args()
    var previous:=OUT+"islands-dir.txt"
    await boot(FileAccess.get_file_as_string(previous) if restored else "")
    travel=game.modules.travel
    stage=game.stage
    if restored:
        check(db.islands.size()==3,"Three additional islands on disk")
        check(db.outdoors(db.area) and db.region_style()=="mist" and db.title(db.area)=="Jetty","Restored custom place with a changed landscape")
        check(db.hand=="pocket_usb" and db.inside(db.hand).size()==1,"USB and real files in hand after a restart")
        check(stage.nodes.has("second_wardrobe"),"Restored furniture in the right place")
        await keyboard(KEY_T)
        await pause()
        check(travel.choices.size()==4 and travel.selected==db.area,"Map has all islands after restart")
        await click(travel.browse)
        await pause()
        await click(travel.choices["bay"])
        await pause()
        await travel_to(travel.visit_button)
        check(db.area=="bay" and stage.nodes.has("cottage") and not stage.nodes.has("second_wardrobe"),"Travel to original island after restart")
        await done()
        return
    var saved=FileAccess.open(previous,FileAccess.WRITE)
    saved.store_string(db.root)
    saved.close()
    check(db.transfer("gift_snap","pocket_usb").is_empty(),"Place a photo on a USB stick")
    game.equip("pocket_usb")
    await keyboard(KEY_T)
    await capture("map")
    var destination := travel.browse as Button
    check(absf(destination.get_global_rect().get_center().y-travel.add_button.get_global_rect().get_center().y)<=1.,
        "Island choices and New island are centered on the same line")
    check(game.mode=="islands" and travel.chart.points.has("shore") and travel.chart.points.has("cottage"),"Travel shortcut opens live map with objects")
    await hit(travel.chart.global_position+travel.chart.points.cottage)
    check(travel.marked=="cottage" and travel.pin_label.text=="Shell Cottage","Click actual cottage on the map")
    await click(travel.add_button)
    await pause()
    check(game.mode=="region_form","Open landscape chooser")
    var book=game.ui.overlay.find_child("MenuBook",true,false)
    check(book and book.get_global_rect().encloses(travel.save_button.get_global_rect())
        and not book.scroll.is_ancestor_of(travel.save_button),"Island actions stay visible outside the scrolling form")
    for tile:Button in travel.styles.values():
        var caption=tile.find_children("*","Label",true,false)[0]
        check(tile.get_global_rect().encloses(caption.get_global_rect()),"Keep landscape text inside its tile: "+caption.text)
    await click(travel.styles.alpine)
    check(travel.name_box.text=="Alpine Lake" and travel.starter==2,"Name follows selected landscape")
    travel.name_box.text="Jetty"
    await capture("region_form")
    travel.name_box.text="Puffin Bay"
    await click(travel.save_button)
    check(game.mode=="region_form" and not db.islands,"Cannot duplicate home name")
    travel.name_box.text="Jetty"
    for style in travel.styles:
        for preset in [1,2]:
            var seed=travel.Seed.new()
            seed.db=db
            seed.where="bay_"+db.native.uid()
            travel._furnish(seed,preset,style)
            var issue=db.change({"islands":{seed.where:{"name":"Test","style":style}},"put":seed.items,"tiles":seed.tiles},false,true)
            check(not issue,"Preview %s %s   %s"%[style,preset,issue])
    await travel_to(travel.save_button)
    var key:String=db.area
    check(key!="bay" and db.title(key)=="Jetty" and db.region_style()=="alpine" and not game.mode,"Make and travel to new island")
    if key=="bay":
        await done()
        return
    check(not stage.nodes.has("cottage") and db.hand=="pocket_usb" and db.inside("pocket_usb")[0].id=="gift_snap","Keep inventory and hide original landscape")
    await capture("jetty")
    var house:String=""
    for o in db.objects.values():
        if o.kind=="house" and o.area==key:house=o.id
    check(house!="","Custom house")
    stage.go_to(house)
    game.use(house)
    await pause(.94)
    check(db.area==house and db.region_of(house)==key,"Walk into the new house")
    var desk:String=""
    for id in stage.nodes:
        if db.objects[id].kind=="computer":desk=id
    check(desk!="" and db.objects[desk].project==db.active,"Linked to current corner")
    await capture("jetty_desk")
    game.use("@exit")
    await pause(.94)
    check(db.area==key and stage.nodes.has(house),"Exit onto correct island")
    var chair=db.create("chair","second_wardrobe",Vector2(11.,8.))
    var placed=db.change({"put":[chair]},true)
    check(not placed and stage.nodes.has(chair.id),"Independent build area   "+placed)
    await keyboard(KEY_T)
    await pause()
    await click(travel.edit_button)
    await pause()
    await click(travel.styles.mist)
    await click(travel.save_button)
    await pause()
    check(game.mode=="islands" and db.region_style()=="mist" and stage.nodes.has(chair.id),"Restyle without losing the furniture")
    for preset in [0,1]:
        await click(travel.add_button)
        await pause()
        await click(travel.starts[preset])
        await click(travel.styles["coral" if preset==0 else "autumn"])
        await travel_to(travel.save_button)
        await pause()
        check(db.area!=key and bool(db.islands.has(db.area)) and stage.nodes.size()==preset*8,"Load starter "+str(preset))
        var copy=db.create("chair","another"+str(preset),Vector2(11.,8.))
        check(not db.change({"put":[copy]},true),"Build at same coordinates on another island")
        await keyboard(KEY_T)
        await pause()
        if preset==0:
            var nearby:=Vector2(3.,5.)
            await hit(travel.chart.global_position+travel.chart.locate(nearby))
            check(travel.visit_button.text=="Walk here","A nearby map pin offers walking")
            await click(travel.visit_button)
            check(stage.footpath.active and not stage.flight.active,"No portal for a short map walk")
            await wait_for_walk()
            check(db.player.distance_to(nearby)<.4 and db.hand=="pocket_usb","Reach the pin with the USB still in hand")
            await keyboard(KEY_T)
            await pause()
    await capture("islands")
    await click(travel.browse)
    await pause()
    check(travel.search.has_focus() and not travel.view.visible,"Find island focuses search without covering the map")
    travel.search.text="no match"
    travel.search.text_changed.emit(travel.search.text)
    check(travel.empty.visible and not travel.sidebar.visible,"No matches hides the island list")
    travel.search.text="JeTT"
    travel.search.text_changed.emit(travel.search.text)
    await pause()
    check(travel.choices[key].visible and not travel.choices.bay.visible,"Filter island names regardless of case")
    await click(travel.choices[key])
    await pause()
    var point=Vector2(11.,5.)
    await hit(travel.chart.global_position+travel.chart.locate(point))
    check(travel.spot.distance_to(point)<.17 and not travel.marked,"Click free terrain")
    await travel_to(travel.build_button)
    await pause()
    check(db.area==key and game.mode=="build" and db.player.distance_to(point)<.17,"Build at selected pin")
    await keyboard(KEY_Z,true)
    await pause()
    check(not db.objects.has(chair.id) and db.objects.has("another1"),"Undo affects only this island")
    await keyboard(KEY_Y,true)
    await pause()
    check(db.objects.has(chair.id),"Redo targets the original island")
    await click(game.build_ui.buttons.Islands)
    await pause()
    check(game.mode=="islands" and travel.selected==key,"Open map from builder toolbar")
    game.close_all()
    await done()

