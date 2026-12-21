extends "res://qa/app_pacing.gd"
## Real OpenCode in a private managed terminal. Only unsent lowercase letters
## enter the disposable viewport. No prompts, model requests or host input.
const TARGET := Vector2i(1748,919)
const TRIALS := 20
const ANCHOR := 6
const DEADLINE_US := 750000
var _client := ""


func _ours(slot: int) -> bool:
    var app: Dictionary = feeds.info(slot)
    return feeds.active == slot and desk.selected == slot and app.get("state") == "live" \
        and app.get("kind") == "opencode" and app.get("token") == _client


func _ready_offline(slot: int) -> bool:
    var marker := output.path_join("offline-opencode/ready")
    var until := Time.get_ticks_msec()+10000
    while Time.get_ticks_msec()<until and _ours(slot):
        if FileAccess.file_exists(marker) and FileAccess.get_file_as_string(marker)=="private-net\n":
            await pause(2.5)
            return _ours(slot)
        await pause(.1)
    return false


func _no_messages() -> bool:
    # Verify the pinned OpenCode 2.5.1 database in read-only mode after the
    # timed trials. Only aggregate counts. No draft, credential or log access.
    var probe := """
import os, sqlite3, sys
from pathlib import Path
base = Path(os.environ['PUFFIN_WORKSPACE_QA']).resolve(strict=True)
db = base / 'offline-opencode/data/opencode/opencode.db'
if not db.resolve(strict=True).is_relative_to(base):
    sys.exit(2)
cx = sqlite3.connect(db.as_uri() + '?mode=ro', uri=True, timeout=1)
counts = cx.execute('SELECT (SELECT count(*) FROM session_message), (SELECT count(*) FROM session_v2), (SELECT count(*) FROM credential)').fetchone()
sys.exit(0 if counts == (0, 0, 0) else 1)
"""
    return OS.execute("/usr/bin/python3",["-I","-B","-c",probe],[])==0


func _has_draft(image: Image, expected: int) -> bool:
    # Repeated lowercase x has one bright stroke per character cell along
    # its middle scanline. Infer the cell spacing instead of assuming DPI.
    # The pinned TUI centers an empty session's draft below its logo.
    var half := image.get_height() >> 1
    for y in range(half,mini(image.get_height(),half+180)):
        var last := -100
        var step := 0
        var run := 1
        var lit := false
        for x in image.get_width():
            var ink := image.get_pixel(x,y).r>.65
            if ink and not lit:
                var gap := x-last
                run = (run+1 if gap==step else 2) if gap>=6 and gap<=36 else 1
                if run>=expected: return true
                step = gap
                last = x
            lit = ink
    return false


func _draft(slot: int, label: String, expected: int) -> bool:
    # A direct surface bypasses the Godot texture. F9's overlay returns
    # it to regular composition. Read the private client only, after timing.
    var direct := _presenting(slot)
    if direct: feeds.stats.show()
    for _i in 4: await process_frame
    await pause(.25)
    var image: Image
    if _ours(slot) and not _presenting(slot) and feeds.texture(slot):
        image = feeds.texture(slot).get_image()
    if direct: feeds.stats.hide()
    if not image or image.is_empty():
        check(false,"Terminal still available for inspection")
        return false
    check(image.save_png(output.path_join("opencode-"+label+".png"))==OK,
        "Save the isolated OpenCode draft for inspection after "+label)
    var visible := _has_draft(image,expected)
    check(visible,"Draft shows %d repeated character cells after %s" % [expected,label])
    return visible


func _type_trial(slot: int, label: String, expected: int) -> bool:
    # Allow resize and activation to settle before measuring unrelated redraws.
    await pause(.65)
    if not _ours(slot):
        check(false,"OpenCode retained keyboard focus in "+label)
        return false
    if label=="island":
        for i in ANCHOR:
            _event(KEY_X,true,0,120)
            _event(KEY_X,false,0)
            await pause(.065)
        await pause(.2)
    var initial: Dictionary = feeds._call("qa_draft",slot)
    var ready := int(initial.get("cells",-1))==expected-TRIALS
    check(ready,"Find %d repeated glyphs before %s (saw %d)" % [expected-TRIALS,label,initial.get("cells",-1)])
    if not ready: return false
    var idle_frame := int(feeds.info(slot).frames)
    var idle_begin := Time.get_ticks_usec()
    await pause(.55)
    var idle_seconds := .000001*(Time.get_ticks_usec()-idle_begin)
    var idle_updates := int(feeds.info(slot).frames)-idle_frame
    var ms := []
    var echoed := []
    var sent := 0
    var direct := int(feeds.direct.submitted)
    feeds.stats.begin_measurement(feeds.clients)
    for i in TRIALS:
        if not _ours(slot): break
        # Vary the spacing so this doesn't always hit one refresh phase.
        await pause(.06+.009*(i%5))
        if not _ours(slot): break
        var frame := int(feeds.info(slot).frames)
        var start := Time.get_ticks_usec()
        _event(KEY_X,true,0,120)
        _event(KEY_X,false,0)
        sent += 1
        # Timers run after feeds._process(). Record the time before checking
        # the pixels so a cursor-only repaint cannot count as a typed glyph.
        while Time.get_ticks_usec()-start<DEADLINE_US:
            await create_timer(0.).timeout
            if not _ours(slot): break
            var elapsed := Time.get_ticks_usec()-start
            var now_frame := int(feeds.info(slot).frames)
            if now_frame<=frame or elapsed>=DEADLINE_US: continue
            frame = now_frame
            if ms.size()<sent: ms.append(elapsed*.001)
            var count := int(feeds._call("qa_draft",slot).get("cells",-1))
            if count==expected-TRIALS+sent:
                echoed.append(elapsed*.001)
                break
        if echoed.size()!=sent: break
    var result: Dictionary = feeds.stats.finish_measurement(feeds.clients)
    var info: Dictionary = feeds.info(slot)
    var direct_count := int(feeds.direct.submitted)-direct
    var report := {
        "label": label, "size":[info.get("width",0),info.get("height",0)],
        "target":[root.size.x,root.size.y] if label=="filled" else [TARGET.x,TARGET.y],
        "sent":sent, "updated":ms.size(), "timeouts":sent-ms.size(),
        "key_to_next_update_ms_p50_p95_p99":_timings(ms),
        "terminal":initial.get("terminal",""), "echoed":echoed.size(),
        "key_to_visible_glyph_ms_p50_p95_p99":_timings(echoed),
        "idle_updates":idle_updates, "idle_seconds":idle_seconds,
        "seconds":result.seconds, "presented":result.presented,
        "godot_draw_fps":result.game_fps, "direct_submissions":direct_count,
        "dropped":result.dropped, "upload_ms":result.transfer_ms,
        "game_tick_ms":result.frame_ms,
    }
    print("OPENCODE_PACING ",JSON.stringify(report))
    var success := echoed.size()==TRIALS and _ours(slot)
    check(success,"A new OpenCode glyph follows each unsent key in "+label)
    var draft := await _draft(slot,label,expected)
    return success and draft


func run_desks() -> void:
    if OS.get_environment("HOME")!=output.path_join("home") \
            or OS.get_environment("PUFFIN_PROJECT")!=output.path_join("empty") \
            or not FileAccess.file_exists(output.path_join("bin/opencode")) \
            or not OS.get_environment("PUFFIN_QA_OPENCODE_EXE").is_absolute_path() \
            or DirAccess.dir_exists_absolute(output.path_join("offline-opencode")):
        check(false,"Disposable offline OpenCode launcher")
        return
    db.settings.quality = 0
    game.apply_settings()
    game.set_vsync(false)
    game.windows.fullscreen(true)
    await pause(.65)
    print("OPENCODE_DISPLAY ",root.size," ",DisplayServer.screen_get_refresh_rate()," ",
        RenderingServer.get_video_adapter_name()," quality=",game.stage.light.quality,
        " vsync=",DisplayServer.window_get_vsync_mode())
    check(root.mode==Window.MODE_FULLSCREEN and game.stage.light.quality==0
        and DisplayServer.window_get_vsync_mode() in [DisplayServer.VSYNC_DISABLED,DisplayServer.VSYNC_MAILBOX],
        "Fullscreen Wayland player with quality zero and game VSync off")
    space.set_layout("floating")
    var owner: String = space.computer
    if not space.launch("opencode",owner):
        check(false,"Launch the isolated managed OpenCode terminal")
        return
    var slot := await ready_slot("opencode",owner)
    if slot<0: return
    _client = feeds.info(slot).token
    var safe := await _ready_offline(slot)
    check(safe,"Network isolation confirmed before typing")
    if not safe: return
    if not space.showing: desk.focus_screen(slot)
    var view = space.views[slot]
    check(view.place_floating((Vector2(root.size-TARGET)*.5).floor(),TARGET),
        "Resize OpenCode to the reference size")
    feeds.stats.start(feeds.clients)
    feeds.stats.hide()
    if await _type_trial(slot,"island",ANCHOR+TRIALS):
        space.set_focus(true)
        var hz := OS.get_environment("PUFFIN_PACING_HZ").to_int()
        if hz in range(30,241):
            OS.low_processor_usage_mode_sleep_usec = floori(1000000. / hz)
        check(game.work_focus.active,"Focus keeps the terminal on the same seat")
        if await _type_trial(slot,"focus",ANCHOR+2*TRIALS):
            space.toggle_fullscreen(slot)
            await _type_trial(slot,"filled",ANCHOR+3*TRIALS)
            space.toggle_fullscreen(slot)
            await pause(.4)
        space.set_focus(false)
    feeds.stats.stop()
    game.windows.fullscreen(false)
    check(_no_messages(),"OpenCode created no sessions, messages or credentials")
