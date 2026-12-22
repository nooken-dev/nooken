extends "res://qa/managed_windows.gd"
## Exercise the real Chrome media session and audio stream on disposable desks.
## The local page reports the HTML player's state independently of the shelf.

func fixture() -> bool:
    # A quiet 400 Hz sine, long enough to register as music in Chrome.
    var wav := AudioStreamWAV.new()
    wav.format = AudioStreamWAV.FORMAT_16_BITS
    wav.mix_rate = 8000
    var pcm := PackedByteArray()
    pcm.resize(wav.mix_rate * 16 * 2)
    for i in wav.mix_rate * 16:
        pcm.encode_s16(i * 2,roundi(128. * sin(TAU * i / 20.)))
    wav.data = pcm
    if wav.save_to_wav(output.path_join("tone.wav")) != OK: return false
    var page := FileAccess.open(output.path_join("page.html"),FileAccess.WRITE)
    if not page: return false
    page.store_string("""<!doctype html>
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; media-src file:">
<title>Puffin audio ready</title>
<h1>Puffin audio ready</h1>
<audio src="tone.wav" loop controls></audio>
<script>
const player = document.querySelector('audio');
let desk;
let context, gain;
function show(title) {
  if (document.title !== title) document.title = document.querySelector('h1').textContent = title;
}
function report(state) { show(desk + ' ' + state); }
function webAudio(key) {
  if (!context) {
    context = new AudioContext();
    gain = context.createGain();
    const tone = context.createOscillator();
    tone.connect(gain).connect(context.destination);
    tone.start();
  }
  const now = context.currentTime;
  gain.gain.cancelScheduledValues(now);
  gain.gain.setValueAtTime(key === 'KeyS' ? 0 : .012, now);
  if (key === 'KeyN') gain.gain.setValueAtTime(0, now + .24);
  context.resume().then(() => show({KeyN:'Short chime', KeyL:'Sustained signal', KeyS:'Silent signal'}[key]));
}
document.onkeydown = e => {
  if (desk && e.code === 'KeyT') window.open('page.html', '_blank');
  if (!desk && ['KeyN', 'KeyL', 'KeyS'].includes(e.code)) return webAudio(e.code);
  if (desk || !['KeyA', 'KeyB'].includes(e.code)) return;
  if (context) context.close();
  desk = e.code === 'KeyA' ? 'Shore' : 'Cove';
  player.play().catch(err => report(err.name));
};
player.onpause = () => report('paused');
player.ontimeupdate = () => {
  if (!player.paused && player.currentTime > .1) report('playing');
};
</script>""")
    page.close()
    return true

func _expect(label: String, ready: Callable) -> bool:
    var until := Time.get_ticks_msec() + 8000
    while Time.get_ticks_msec() < until:
        if ready.call():
            check(true,label)
            return true
        await pause(.1)
    check(false,label)
    if DisplayServer.get_name() != "headless": await shot("audio-unexpected-" + str(checks))
    return false

func _launch(id: String, key: Key) -> int:
    var owner := computer_profile(id)
    if not space.launch("chrome",owner):
        check(false,"Launch Chrome on " + id)
        return -1
    var slot := await ready_slot("chrome",owner)
    if slot < 0: return -1
    if not await title_has(slot,"Puffin audio ready"):
        check(false,"Load the local player on " + id)
        return -1
    var token: String = feeds.info(slot).token
    check(not space.dock.audio.sources.has(token),"An idle browser has no playback entry")
    if key == KEY_A and not await _check_signal(slot,token): return -1
    await keyboard(key)
    var playing := await title_has(slot,id.capitalize() + " playing")
    check(playing,"Audio advances on " + owner)
    if not playing: return -1
    if not await _expect("Chrome offers playback and mute controls on " + owner,func():
        var source: Dictionary = space.dock.audio.sources.get(token,{})
        return source.get("playing",false) and source.get("can_pause",false) and source.get("can_mute",false)
    ): return -1
    return slot

func _check_signal(slot: int, token: String) -> bool:
    await keyboard(KEY_N)
    if not await _expect("Chrome plays a short chime",func(): return str(feeds.info(slot).title).contains("Short chime")):
        return false
    var deadline := Time.get_ticks_msec() + 2400
    while Time.get_ticks_msec() < deadline and not _indicator():
        await pause(.05)
    check(not _indicator(),"A chime and its still-open audio stream never show the sound indicator")
    if _indicator(): return false
    await keyboard(KEY_L)
    if not await _expect("Sustained Web Audio appears without media-session controls",func():
        var source: Dictionary = space.dock.audio.sources.get(token,{})
        return source.get("playing",false) and source.get("can_mute",false) and not source.get("can_pause",true) and _indicator()
    ): return false
    await keyboard(KEY_S)
    return await _expect("Silence clears the indicator while the app stays open",func():
        return str(feeds.info(slot).title).contains("Silent signal") and not space.dock.audio.sources.has(token) and not _indicator()
    )

func _indicator() -> bool:
    if not is_instance_valid(space.dock.bar): return false
    var button: Button = space.dock.bar.find_child("SoundSources",true,false)
    return button != null and button.is_visible_in_tree()

func _row(token: String) -> Control:
    var menu: Control = game.ui.overlay if game.mode == "phone" else space.dock.menu
    if not is_instance_valid(menu) or (game.mode != "phone" and menu.name != "SoundMenu"): return null
    for row: Control in menu.find_children("*","Control",true,false):
        if row.get_meta("token","") == token: return row
    return null

func _press(token: String, button: String) -> bool:
    var row := _row(token)
    if not row:
        check(false,"Playback menu stays open for " + button)
        return false
    return await tap_named(row,button)

func _jump(token: String, label: String) -> bool:
    if not await _press(token,"SoundJump"): return false
    return await _expect("Jump restores the exact " + label + " Chrome window",func():
        var slot: int = space.slot_for(token)
        return slot >= 0 and feeds.active == slot and desk.selected == slot and space.showing \
            and space.computer == computer_profile("shore") and not space.hidden(slot) and feeds.texture(slot) \
            and feeds.windows().size() == 2 and not is_instance_valid(space.dock.menu)
    )

func run_desks():
    game.force_input = true
    game.plugins.plugin("puffin.phone").radio.deck.paused = true
    if not fixture():
        check(false,"Write the private audio fixture")
        return
    var shore := await _launch("shore",KEY_A)
    if shore < 0: return
    var token: String = feeds.info(shore).token
    space.minimize(shore)
    var cove := await _launch("cove",KEY_B)
    if cove < 0: return
    var other: String = feeds.info(cove).token
    check(other != token and space.hidden(shore) and feeds.active == cove,
        "One Chrome player is minimized while the other is focused on a different desk")
    if not await tap_named(space.dock.bar,"SoundSources"): return
    check(_row(token) != null and _row(other) != null,"Both Chrome players have individual rows")
    if DisplayServer.get_name() != "headless": await shot("audio-sources")
    for muted in [true,false]:
        if not await _press(token,"SoundMute"): return
        if not await _expect("Only the minimized player changes mute to " + str(muted),func():
            var sources: Dictionary = space.dock.audio.sources
            return sources.get(token,{}).get("muted") == muted and sources.get(other,{}).get("muted") == false
        ): return
    for state in ["paused","playing"]:
        if not await _press(token,"SoundPause"): return
        if not await _expect("Chrome reports " + state + " without interrupting the focused player",func():
            var source: Dictionary = space.dock.audio.sources.get(token,{})
            return source.get("playing") == (state == "playing") and _row(token) != null \
                and feeds.active == cove and space.hidden(shore) and str(feeds.info(cove).title).contains("Cove playing") \
                and str(feeds.info(shore).title).contains("Shore " + state)
        ): return
    if not await _jump(token,"minimized"): return
    # Leave a silent tab in front. Merely restoring the right window will
    # not bring the media player back into view.
    await keyboard(KEY_T)
    if not await _expect("Chrome keeps playing behind a silent foreground tab",func():
        var source: Dictionary = space.dock.audio.sources.get(token,{})
        return str(feeds.info(shore).title).contains("Puffin audio ready") and source.get("playing",false) \
            and source.get("title") == "Shore playing"
    ): return
    await leave_hosted_app()
    feeds.release(shore)
    desk.screens[shore].present({},null)
    if not await _expect("The island keeps the sound indicator for a detached player",func():
        return space.slot_for(token) < 0 and not desk.is_focused() and _indicator() \
            and space.dock.audio.sources.get(token,{}).get("page") == 0
    ): return
    game.open("phone")
    if not await _expect("Now playing lists a detached Chrome player", func(): return _row(token) != null): return
    if not await _press(token,"SoundPause"): return
    if not await _expect("Pause the detached player from the phone", func():
        var source: Dictionary = space.dock.audio.sources.get(token,{})
        return not source.get("playing",true) and _row(token) != null
    ): return
    if not await _press(token,"SoundPause"): return
    if not await _expect("Resume the same player from the phone", func():
        return space.dock.audio.sources.get(token,{}).get("playing",false)
    ): return
    if DisplayServer.get_name() != "headless": await shot("audio-island")
    if not await _jump(token,"detached"): return
    check(game.mode.is_empty(),"Jump from Now playing closes the phone")
    check(await title_has(space.slot_for(token),"Shore playing",5.),"Jump selects the playing Chrome tab")
    feeds.close_app(space.slot_for(token))
    if not await _expect("Closing the source removes it without disrupting the other player",func():
        var sources: Dictionary = space.dock.audio.sources
        return not sources.has(token) and sources.get(other,{}).get("playing",false)
    ): return
    var stale: Dictionary = feeds._call("audio_action",-1,JSON.stringify({"token":token,"action":"pause"}))
    check(stale.has("error"),"An obsolete control cannot pause another Chrome window")
    feeds.close_app(cove)
    await _expect("The sound indicator clears when the last player closes",func():
        return space.dock.audio.sources.is_empty() and not _indicator()
    )
