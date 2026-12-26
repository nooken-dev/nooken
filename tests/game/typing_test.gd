extends "res://qa/app_pacing.gd"
## Native browser, private local input. Count the glyphs in each new app
## buffer, including direct presentation. No JavaScript or host input.
const TRIALS := 24
const DEADLINE_US := 750000
var _browser := "chrome"
var _token := ""


func _ours(slot: int) -> bool:
    var info: Dictionary = feeds.info(slot)
    return feeds.active == slot and desk.selected == slot and info.get("state") == "live" \
        and info.get("kind") == _browser and info.get("token") == _token


func _letters(slot: int) -> int:
    return int(feeds._call("qa_letters",slot).get("letters",-1))


func _tab_text(slot: int) -> void:
    # A single readback before timing. Stay inside Chrome's first tab label,
    # away from the favicon, tab outline, close button and fade at the end.
    var image: Image = feeds.texture(slot).get_image()
    if not image or image.get_width()<220 or image.get_height()<32:
        check(false,"Read the disposable Chrome tab")
        return
    var shades := {}
    for y in range(10,30):
        for x in range(80,198):
            shades[image.get_pixel(x,y).g8] = true
    var view = space.views[slot]
    var screen: Image = root.get_texture().get_image()
    var origin := Vector2i(view.display_rect.position) - Vector2i(view.source.position)
    var changed := 0
    for y in range(10,30):
        for x in range(80,198):
            var color := screen.get_pixelv(origin+Vector2i(x,y))
            if absi(color.g8-image.get_pixel(x,y).g8)>2: changed += 1
    check(view.display_rect.size==Vector2(view.source.size) and changed<24,
        "The native tab reaches the canvas at 1:1 (%d changed pixels)" % changed)
    print("TYPING_TAB_SHADES ",shades.size())
    check(shades.size()>=16,"Chrome tab text has intermediate coverage at native resolution")
    check(image.get_region(Rect2i(0,0,480,100)).save_png(output.path_join("tab.png"))==OK,
        "Save the test browser's tab strip for inspection")


# Read the GPU texture after the timed sample. Count separate green glyphs
# to catch a missed upload, incorrect origin or damage outside the rectangle.
func _check_texture(slot:int, label:String, expected:int) -> void:
    if _presenting(slot): return
    var texture: Texture2D = feeds.texture(slot)
    var image := texture.get_image()
    if not image:
        check(false,"Read back the "+label+" texture")
        return
    var center := image.get_size()/2
    var count := 0
    var last := false
    for x in range(maxi(0,center.x-400),mini(image.get_width(),center.x+400)):
        var ink := false
        for y in range(center.y-12,mini(center.y+104,image.get_height())):
            var color := image.get_pixel(x,y)
            if color.g8>140 and color.r8<80 and color.b8<80:
                ink = true
                break
        if ink and not last: count += 1
        last = ink
    check(count==expected,"Game texture has %d letters after %s (found %d)" % [expected,label,count])


func _wake_canvas(slot:int) -> void:
    # An RD texture can be correct while the low-power canvas stays asleep.
    # Test the rendered screen itself with all measurement overlays stopped.
    feeds.stats.stop()
    await pause(.34)
    _press_x()
    await pause(.09)
    var screen: Image = root.get_texture().get_image()
    var center := Vector2i(space.views[slot].display_rect.get_center())
    var green := 0
    for y in range(center.y-12,center.y+104):
        for x in range(center.x-24,center.x+24):
            var color := screen.get_pixel(x,y)
            if color.g8>140 and color.r8<80 and color.b8<80: green += 1
    check(green>6 and _letters(slot)==1,"A new keystroke wakes the idle Focus canvas")
    await keyboard(KEY_BACKSPACE)
    await pause(.15)
    feeds.stats.start(feeds.clients)
    feeds.stats.hide()


func _press_x() -> void:
    _event(KEY_X,true,0,120)
    _event(KEY_X,false,0)


func _trial(slot: int, label: String, size: Vector2i) -> bool:
    await pause(.65)
    var client: Dictionary = feeds.info(slot)
    var ready := _ours(slot) and Vector2i(client.width,client.height)==size and _letters(slot)==0
    check(ready,"Empty, focused input at %s in %s" % [size,label])
    if not ready: return false
    var cap := Engine.max_fps
    var sleep := OS.low_processor_usage_mode_sleep_usec
    var updates := []
    var letters := []
    var sent := 0
    var next := Time.get_ticks_usec()
    var direct := int(feeds.direct.submitted)
    feeds.stats.begin_measurement(feeds.clients)
    for i in TRIALS:
        # Vary the inter-key interval and avoid synchronizing to one phase.
        var gap := next-Time.get_ticks_usec()
        if gap>0: await pause(gap*.000001)
        if not _ours(slot): break
        var frame := int(feeds.info(slot).frames)
        var start := Time.get_ticks_usec()
        _press_x()
        sent += 1
        next = start+60000+9000*(i%5)
        # Timers run after the feed update. Record time before inspecting the
        # ink. A repaint of the blinking caret cannot count as a typed letter.
        while Time.get_ticks_usec()-start < DEADLINE_US:
            await create_timer(0.).timeout
            var elapsed := Time.get_ticks_usec()-start
            if not _ours(slot) or elapsed>=DEADLINE_US: break
            var current := int(feeds.info(slot).frames)
            if current<=frame: continue
            frame = current
            if updates.size()<sent: updates.append(elapsed*.001)
            if _letters(slot)==sent:
                letters.append(elapsed*.001)
                break
        if letters.size()!=sent: break
    var result: Dictionary = feeds.stats.finish_measurement(feeds.clients)
    print("TYPING_PACING ",JSON.stringify({
        "browser":_browser,"label":label,"size":[size.x,size.y],"focus":game.work_focus.active,
        "sent":sent,"echoed":letters.size(),"direct_submissions":int(feeds.direct.submitted)-direct,
        "key_to_next_update_ms_p50_p95_p99":_timings(updates),
        "key_to_visible_glyph_ms_p50_p95_p99":_timings(letters),
        "seconds":result.seconds,"presented":result.presented,"dropped":result.dropped,
        "godot_draw_fps":result.game_fps,"game_tick_ms":result.frame_ms,"upload_ms":result.transfer_ms,
    }))
    var success := _ours(slot) and letters.size()==TRIALS
    check(success,"Each typed key paints one new letter in "+label)
    if not success: return false
    _check_texture(slot,label,TRIALS)
    if _browser=="chrome" and label=="island" and OS.get_environment("NOOKEN_REQUIRE_PATCH")=="1":
        check(feeds.texture(slot) is Texture2DRD and feeds.texture(slot).get("patch_count")>0,
            "Chrome sends small updates to the existing island texture")
    await keyboard(KEY_BACKSPACE)
    await pause(.2)
    check(_letters(slot)==TRIALS-1,"Backspace removes one letter in "+label)
    for i in 6: _press_x()
    # A new key should not arrive at the end of the normal idle delay
    # when the previous letter is still being processed.
    await pause(.06)
    if game.work_focus.active:
        check(OS.low_processor_usage_mode_sleep_usec < sleep,"Focus stays responsive between letters")
    elif _presenting(slot) and cap > 0 and feeds.direct._saved_limit == 0:
        check(Engine.max_fps > cap, "Direct display polls input between refreshes while typing")
    await pause(.2)
    check(OS.low_processor_usage_mode_sleep_usec==sleep and Engine.max_fps==cap,
        "Idle polling returns to normal in "+label)
    check(_letters(slot)==TRIALS+5,"A six-key burst loses no letters in "+label)
    await chord(KEY_A,CTRL)
    await keyboard(KEY_BACKSPACE)
    await pause(.2)
    check(_letters(slot)==0,"Select and clear the field in "+label)
    _check_texture(slot,label,0)
    if label=="focus": await _wake_canvas(slot)
    return true


func run_desks() -> void:
    if OS.get_environment("NOOKEN_TYPING_BROWSER")=="firefox": _browser = "firefox"
    db.settings.quality = 0
    game.apply_settings()
    game.set_vsync(OS.get_environment("NOOKEN_PACING_VSYNC")=="1")
    game.windows.fullscreen(true)
    await pause(.65)
    print("TYPING_DISPLAY ",root.size," ",DisplayServer.screen_get_refresh_rate()," ",
        RenderingServer.get_video_adapter_name()," vsync=",DisplayServer.window_get_vsync_mode())
    check(root.mode==Window.MODE_FULLSCREEN,"Fullscreen Wayland player")
    space.set_layout("floating")
    var owner: String = space.computer
    check(space.launch(_browser,owner),"Launch isolated "+_browser)
    var slot := await ready_slot(_browser,owner)
    if slot<0 or not await title_has(slot,"Puffin Browser Typing",5.):
        check(false,"Load the local typing fixture")
        return
    _token = feeds.info(slot).token
    if not space.showing: desk.focus_screen(slot)
    var view = space.views[slot]
    var size := Vector2i(1748,919).min(Vector2i(space.room().size)-Vector2i(0,36))
    check(view.place_floating((Vector2(root.size-size)*.5).floor(),size),"Resize browser")
    await pause(.65)
    if _browser=="chrome": _tab_text(slot)
    await hit(view.point_for(Vector2(size)*.5))
    await pause(.15)
    feeds.stats.start(feeds.clients)
    feeds.stats.hide()
    if await _trial(slot,"island",size):
        space.set_focus(true)
        if await _trial(slot,"focus",size):
            space.toggle_fullscreen(slot)
            var filled := await _trial(slot,"filled",root.size)
            space.set_focus(false)
            if filled: await _trial(slot,"filled-live",root.size)
            space.toggle_fullscreen(slot)
            await pause(.35)
            _check_texture(slot,"leaving fullscreen",0)
        space.set_focus(false)
    feeds.stats.stop()
    game.windows.fullscreen(false)
