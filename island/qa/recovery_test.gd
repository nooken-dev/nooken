extends "res://qa/drafts_test.gd"
## Simulate loss of the editor process without a Keep command. All files and
## opt-ins are scoped to the isolated profile managed by tools/verify.mjs.
const RECENT="export const berth = 'Austen 🚲'\r\nexport const count = 8\r\n"

func protected_hash()->String:
    var folder=db.root.path_join("Workbench/Drafts")
    if DirAccess.dir_exists_absolute(folder):
        for file in DirAccess.get_files_at(folder):
            if file.ends_with(".dpapi"):return FileAccess.get_sha256(folder.path_join(file))
    return ""

func toggle(enabled:bool)->bool:
    if not await js("$s('#settings').open"):await js("$s('#preferences').click()")
    await js("$s('#recovery').click()")
    return await until("!$s('#recovery').disabled && $s('#recovery').checked==="+JSON.stringify(enabled))==true

func exercise():
    var again=OS.get_cmdline_user_args().has("--restore")
    var marker=profile_root().path_join("recovery-run.txt")
    var previous=FileAccess.get_file_as_string(marker).strip_edges() if again else ""
    if again and (previous.get_base_dir()!=profile_root() or not previous.get_file().begins_with("ui-")):
        printerr("FAIL Missing test profile")
        quit(1)
        return
    await boot(previous)
    desk=game.modules.editor
    suffix="_small" if root.size.x<1200 else ""
    if again:
        await check_recovery()
        return
    FileAccess.open(marker,FileAccess.WRITE).store_string(db.root)
    save(FILENAME,BASE)
    game.open("editor",{"relative":FILENAME})
    var ok=await until(READY+" && ed.getValue().includes('Port')",10000)
    check(ok==true,"Open actual Workbench project")
    if not ok:await done();return
    check(not await js("$s('#recovery').checked") and not stored(),"Recovery starts disabled without a marker")
    await js("ed.setValue("+JSON.stringify(MINE)+")")
    check(await until("!!$s('.tab.active.dirty')")==true,"Real edited tab")
    await create_timer(4.7).timeout
    check(not protected_hash() and not desk.kept,"No background draft without permission")
    check(await toggle(true),"Choose to recover drafts in this corner")
    check(await until("$s('#recovery-state').textContent.startsWith('Last local copy')",9500)==true,"Checkbox confirms only after a protected write")
    var first=protected_hash()
    check(first!="" and desk.kept.has("studio") and disk()==BASE,"Copy exists without updating the original")
    check(await Native.save(game,desk,"workbench.png",OUT+"recovery"+suffix+".png"),"Capture recovery settings")
    await js("$s('#pref-close').click()")
    await js("ed.setValue("+JSON.stringify(RECENT)+")")
    game.modules.studio.activate("paper","editor")
    check(await until(READY,10000)==true and not await js("$s('#recovery').checked"),"A second corner has an independent opt-in")
    var limit=Time.get_ticks_msec()+13500
    while protected_hash()==first and Time.get_ticks_msec()<limit:await create_timer(.16).timeout
    check(protected_hash()!="" and protected_hash()!=first and disk()==BASE,"A hidden project still updates its copy")
    game.modules.studio.activate("studio","editor")
    check(await until("ed.getValue()==="+JSON.stringify(RECENT))==true,"Latest draft remains in memory")
    check(desk.dirty() and stored()==2,"Opt-in and encrypted copy are separate from the quit warning")
    # QA shutdown unloads the WebView without requesting a final draft.
    await done()

func check_recovery():
    check(desk.kept.has("studio") and desk.kept.size()==1 and disk()==BASE,"A restart can locate the last completed recovery copy")
    save(FILENAME,OTHER)
    game.open("editor")
    var ok=await until(READY+" && ed.getValue()==="+JSON.stringify(RECENT),10000)
    check(ok==true,"Restore the hidden edit with exact line endings and Unicode")
    if not ok:await done();return
    check(await js("$s('#recovery').checked")==true,"Local preference follows the same corner and folder")
    check(await until("!!"+COMPARE)==true and disk()==OTHER,"External changes are available for review and never overwritten")
    check(await toggle(false),"Stop keeping automatic recovery copies")
    check(protected_hash()!="" and stored()==1,"Turning it off preserves the existing draft")
    await js("$s('#pref-close').click()")
    var copy=protected_hash()
    await js("ed.setValue("+JSON.stringify(MINE)+")")
    await create_timer(4.8).timeout
    check(protected_hash()==copy and disk()==OTHER,"No renewed writes when disabled")
    await game.request_quit()
    await create_timer(.32).timeout
    check(game.mode=="confirm_quit" and field("ApproveQuit").text=="Discard and quit","Explicit discard still available")
    if failures:await done();return
    await click(field("ApproveQuit"))
    await closing(0,OTHER)

