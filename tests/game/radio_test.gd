extends "res://qa/ui_test.gd"
const Deck=preload("res://plugins/external/phone/deck.gd")
var radio
var music
var suffix:=""
var record:=""
var poster:=""

func settle(sec:=.23):
    await create_timer(sec).timeout
    await RenderingServer.frame_post_draw

func data(file:String)->String:
    var item:Dictionary=db.objects[file]
    return db.root.path_join("Objects").path_join(item.asset).path_join("content").path_join(item.filename)

func wait_track(key:String):
    for i in 60:
        if music.ready() and music.current==key:return true
        await create_timer(.04).timeout
    return false

func field(id:String):
    return game.ui.overlay.find_child(id,true,false)

func exercise():
    var restore="--restore" in OS.get_cmdline_user_args()
    var marker=profile_root().path_join("radio-run.txt")
    var path=FileAccess.get_file_as_string(marker).strip_edges() if restore else ""
    if restore and (path.get_base_dir()!=profile_root() or not path.get_file().begins_with("ui-")):
        printerr("FAIL Invalid QA profile")
        quit(1)
        return
    await boot(path)
    suffix="_small" if root.size.x<1200 else ""
    radio=game.plugins.plugin("puffin.phone").radio
    music=game.plugins.plugin("puffin.phone").radio.deck
    record=radio._item_id("low_tide","record")
    poster=radio._item_id("low_tide","art")
    if restore:
        check(await wait_track("low_tide") and music.paused and music.channel=="jazz","Cold start remembers paused station and track")
        check(absf(music.position-52.)<1.2 and is_equal_approx(music.volume,.26),"Cold start remembers playhead and level")
        check(db.objects.has(poster) and db.objects[poster].holder=="daylight","A print survives inside a frame")
        check(db.objects.has(record) and db.objects[record].holder=="bag" and FileAccess.file_exists(data(record)),"Filing the sound in Pockets survives")
        check(radio._allow(),"Remember per-corner music")
        check(radio._separate("studio") and not radio._separate("paper"),"A private station stays with this corner after restart")
        game.open_project("paper")
        check(await wait_track("fog") and music.channel=="quiet" and music.paused,"Return to the shared station after restart without unpausing")
        check(absf(music.position-28.)<1.2,"Shared playhead is independent")
        game.open_project("studio")
        check(await wait_track("low_tide") and absf(music.position-52.)<1.2,"Project song resumes in exactly the saved spot")
        game.use("beach_radio")
        await settle()
        check(game.mode=="tuner" and radio.collect.record.text=="Find record" and radio.collect.art.text=="Find cover","Find the same physical items after relaunch")
        await done()
        return
    FileAccess.open(marker,FileAccess.WRITE).store_string(db.root)
    # Leave room for both pressings even when the new-game gifts fill every pocket.
    prepare_pockets()
    check(await wait_track("sprout") and not music.quiet() and music.position>0.,"Fresh profile starts a station")
    if failures:await done();return
    for key in Deck.TRACKS:
        var tex:Texture2D=Deck.art(key)
        check(tex!=null and tex.get_width()==512 and tex.get_height()==512 and FileAccess.file_exists(Deck.path(key)),"Song and square cover · "+key)
    check(db.change({"put":[db.create("tuner","beach_radio",Vector2(14,6))]}).is_empty(),"Place a tuner on the island")
    await settle(.32)
    var led=game.stage.nodes.beach_radio.get_node("Indicator")
    check(led.material_override==radio._lit,"Working light on the in-world radio")
    await keyboard(KEY_TAB)
    await settle(.35)
    check(game.mode=="phone" and radio.phone_track.text=="First Sprout","Phone shows the actual track")
    var bottom=field("PhoneRadio").get_global_rect().end.y
    check(bottom<root.get_visible_rect().end.y-105 and field("PhoneRadio").size.x>211,"Transport fits the phone")
    await capture("radio_phone"+suffix)
    await click(radio.phone_toggle)
    await settle(.6)
    var held=float(music.position)
    await settle(.32)
    check(music.paused and absf(music.position-held)<.05 and led.material_override==radio._dark,"Phone pause freezes music and extinguishes the light")
    await click(field("PhoneRadio"))
    await settle(.36)
    check(game.mode=="tuner" and radio.rows.size()==13,"Phone opens station and songs")
    if game.mode!="tuner":await done();return
    var panel=field("Radio").get_global_rect()
    check(root.get_visible_rect().encloses(panel) and panel.size.x<1050 and panel.size.y<870,"Radio controls fit the interface")
    await keyboard(KEY_SPACE)
    await settle(.49)
    check(not music.paused and music.position>held+.15,"Space resumes the same recording")
    await click(radio.stations.sun)
    check(await wait_track("postcard") and radio.rows.size()==6,"Select a station with one click")
    await capture("radio_station"+suffix)
    await click(field("Next"))
    check(await wait_track("sprout"),"Next advances")
    await keyboard(KEY_LEFT)
    check(await wait_track("postcard"),"Keyboard returns to previous song")
    radio._choose("sprout")
    radio._choose("postcard")
    radio._choose("low_tide")
    check(await wait_track("low_tide"),"Rapid changes keep only the last choice")
    music.seek(music.duration-1.04)
    check(await wait_track("tidepool"),"Near the end cue the next track")
    await click(radio.stations.jazz)
    check(await wait_track("docklights"),"Choose the jazz station")
    check(radio.stations.jazz.get_node("ChoiceMark").visible and not radio.stations.island.get_node("ChoiceMark").visible,
        "Only the selected station carries the standard choice check")
    await settle(.28)
    await click(radio.rows.low_tide.button)
    check(await wait_track("low_tide"),"Pick Low Tide by its illustrated cover")
    radio.level.value=26
    await click(radio.work)
    await settle()
    check(is_equal_approx(music.volume,.26) and radio._allow(),"Volume and desk preference take effect immediately")
    await capture("radio_jazz"+suffix)
    await click(radio.collect.record)
    await click(radio.collect.art)
    for i in 60:
        if db.objects.has(record) and db.objects.has(poster):break
        await create_timer(.06).timeout
    check(db.objects.has(record) and db.objects.has(poster),"Press the current song and print its jacket")
    if not db.objects.has(record) or not db.objects.has(poster):await done();return
    check(db.objects[record].kind=="disc" and db.objects[record].holder=="bag" and FileAccess.get_sha256(data(record))==FileAccess.get_sha256(Deck.path("low_tide")),"The record is the full Ogg file")
    var img=Image.load_from_file(data(poster))
    check(db.objects[poster].kind=="photo" and img and img.get_width()==512,"The framed print is an actual PNG")
    await click(radio.collect.art)
    check(game.mode=="item" and game.args.id==poster,"Repeated click finds the existing print")
    game.close_all()
    game.equip(poster)
    game.use("daylight")
    check(db.objects[poster].holder=="daylight" and db.objects.gift_picture.holder=="bag","Frame the new art and keep the old picture")
    game.close_all()
    game.equip(record)
    game.use("wireless")
    for i in 60:
        if game.modules.media.player.get("state","")=="ready":break
        await create_timer(.1).timeout
    check(game.modules.media.player.get("state","")=="ready" and game.modules.media.source==record,"Real decoder plays the record on a stereo")
    await settle(.47)
    held=music.position
    await settle(.32)
    check(music.media and absf(held-music.position)<.03 and game.sound.ambience_scale()<.08,"No background score over local playback")
    game.modules.media._eject()
    await settle(1.7)
    check(not music.media and music.position>held+.12,"Eject restores the previous position after a short hold")
    game.open("board")
    await settle(.42)
    check(not music.quiet() and game.sound.working,"Work music is enabled in this project")
    game.close_all()
    game.open_project("paper","board")
    await settle(1.34)
    check(music.desk and music.quiet(),"The second corner keeps its silence")
    game.open("quick_find")
    await settle(.25)
    check(game.mode=="quick_find" and music.desk and music.quiet(),"Quick find keeps the desk quiet")
    game.open("projects")
    await settle(.24)
    check(game.mode=="projects" and music.desk and music.quiet(),"A second sheet remembers the underlying desk mix")
    game.close_all()
    game.open("quick_find")
    await settle(.3)
    check(not music.desk and not music.quiet(),"Quick find from the island keeps music playing")
    game.close_all()
    game.open_project("studio","board")
    await settle(.26)
    check(not music.desk and radio._allow(),"Original corner restores its own mix")
    game.close_all()
    game.use("beach_radio")
    await settle(.22)
    check(game.mode=="tuner","Use a physical radio")
    await click(field("BuildRadio"))
    check(game.mode=="build" and game.builder.kind=="tuner","Radio leads to the right Builder item")
    game.close_all()
    game.open("settings", {"category": "integrations"})
    await settle(.25)
    await click(field("OpenPlugins"))
    await settle()
    await click(field("Plugin_puffin_phone"))
    await settle()
    await click(field("OpenCoveRadio"))
    await settle(.22)
    check(game.mode=="tuner","Phone settings opens Cove Radio")
    if game.mode != "tuner":
        await done()
        return
    await click(radio.play)
    await settle(.39)
    var rect=radio.seek.get_global_rect()
    await hit(rect.position+rect.size*Vector2(.64,.5))
    await settle(.3)
    var scrubbed:float=music.position
    check(music.paused and absf(music.duration*.64-scrubbed)<2. and not radio._drag,"Click the paused playhead to choose a playback position")
    await settle(.18)
    check(absf(music.position-scrubbed)<.04,"Paused scrub stays still")
    await click(radio.play)
    await settle(.87)
    check(not music.paused and music.position>scrubbed+.28 and music.position<scrubbed+1.8,"Scrubbed stream resumes at the chosen time")
    await click(radio.play)
    await settle(.45)
    music.seek(52.)
    await settle(.3)
    check(music.paused and absf(52.-music.position)<.52,"Paused seeking keeps the new position")
    await separate_stations()
    game.close_all()
    var stage=game.stage
    stage.arrive("bay",Vector2(-7.47,-1.03),PI)
    stage.snap_view()
    await settle(.6)
    check(game.sound.near_water>.6 and game.sound.placement.pan.x<-.4,"Hear the pond to the left of the player")
    stage.orbit=PI
    stage.snap_view()
    await settle(.6)
    check(game.sound.placement.pan.x>.4,"The same pond moves right on camera reversal")
    stage.arrive("cottage",Vector2(0.,2.),PI)
    await settle(.64)
    check(game.sound.placement.pan.length()<.025 and game.sound.near_water==0.,"No water or chime bleeds through the door")
    await done()



func separate_stations():
    check(not radio._separate("studio") and not radio._separate("paper"),"All projects share one radio by default")
    await click(field("OwnStation"))
    await settle(.3)
    check(radio._separate("studio") and music.paused and absf(52.-music.position)<.62,"Turn on Own station without waking a paused song")
    var sheet=field("Radio").get_global_rect()
    check(sheet.encloses(radio.personal.get_global_rect()) and sheet.encloses(field("BuildRadio").get_global_rect()),"Both project controls fit")
    game.open_project("paper","tuner")
    await settle(.36)
    check(not radio._separate("paper") and not radio._allow() and music.paused,"No inheritance of independent controls")
    await click(radio.stations.quiet)
    check(await wait_track("dew"),"Change the shared station")
    radio._choose("fog")
    check(await wait_track("fog"),"Choose a different shared song")
    if not music.paused:radio._toggle()
    await settle(.48)
    music.seek(28.)
    await settle(.32)
    game.open_project("studio","tuner")
    check(await wait_track("low_tide") and music.channel=="jazz","The first corner remembers its station and song")
    await settle(.43)
    check(music.paused and absf(music.position-52.)<.62,"The previous listening position survives with pause intact")
    await capture("radio_individual"+suffix)
    game.open_project("paper")
    game.open_project("studio")
    game.open_project("paper")
    check(await wait_track("fog") and absf(music.position-28.)<.7 and music.paused,"A rapid corner change never races the loader")
    game.open("tuner")
    await settle(.25)
    await click(field("OwnStation"))
    radio._station("sun")
    check(await wait_track("postcard"),"A second corner can have its own station")
    radio._toggle()
    await settle(.48)
    await click(field("OwnStation"))
    check(await wait_track("fog") and absf(music.position-28.)<.7,"Turning Own station off restores the shared island playhead")
    check(not radio._separate("paper") and radio._separate("studio") and music.paused,"A toggle affects only the active corner")
    game.open("computer",{"id":"shore"})
    check(await wait_track("low_tide") and db.active=="studio" and music.paused and absf(music.position-52.)<1.,"Using the actual project computer also restores its music")

