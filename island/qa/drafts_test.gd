extends "res://qa/editor_test.gd"
## Two separate real app processes, synthetic files in the isolated QA folder.
const FILENAME="harbour.ts"
const BASE="export const pier = 'Port'\r\nexport const count = 2\r\n"
const MINE="export const pier = 'Harbour View 🦦'\r\nexport const count = 2\r\n"
const OTHER="export const pier = 'Port'\r\nexport const count = 3\r\n"
const NOTE="明日のメモ 📷\nLight study, 7 am"
const COMPARE="[...document.querySelectorAll('#notice-options button')].find(b=>b.textContent.includes('Compare'))"
const FRESH="Sail tomorrow"
var suffix:=""

func field(name:String)->Control:
    return game.ui.overlay.find_child(name,true,false)

func stored()->int:
    var folder=db.root.path_join("Workbench/Drafts")
    if not DirAccess.dir_exists_absolute(folder):return 0
    return DirAccess.get_files_at(folder).size()

func disk()->String:
    return FileAccess.get_file_as_string(db.projects.studio.path.path_join(FILENAME))

func exercise():
    var again=OS.get_cmdline_user_args().has("--restore")
    var marker=profile_root().path_join("drafts-run.txt")
    var previous=FileAccess.get_file_as_string(marker).strip_edges() if again else ""
    if again and (previous.get_base_dir()!=profile_root() or not previous.get_file().begins_with("ui-")):
        printerr("FAIL Unknown test profile")
        quit(1)
        return
    await boot(previous)
    desk=game.modules.editor
    suffix="_small" if root.size.x<1200 else ""
    if again:
        await restore_all()
        return
    FileAccess.open(marker,FileAccess.WRITE).store_string(db.root)
    check(stored()==0 and not desk.kept,"A new island has no saved drafts")
    save(FILENAME,BASE)
    game.open("editor",{"relative":FILENAME})
    var ok=await until(READY+" && ed.getValue().includes('Port')",9500)
    check(ok==true,"Open a project source file")
    if not ok:await done();return
    await js("ed.setValue("+JSON.stringify(MINE)+")")
    await js("ed.setPosition({lineNumber:2,column:9})")
    check(await until("!!$s('.tab.active.dirty')")==true,"Edited project buffer")
    game.modules.studio.activate("paper","editor")
    check(await until(READY+" && ed.getValue()===''",9500)==true,"Second editor opens a separate scratch pad")
    await js("ed.setValue("+JSON.stringify(NOTE)+")")
    await js("$s('#new-file').click()")
    check(await until("!!$s('dialog[open] #query')")==true,"New file prompt")
    await js("($s('#query').value='sailing.md',$s('#query').dispatchEvent(new Event('input')),$s('#accept').click())")
    check(await until("$s('.tab.active')?.innerText.includes('sailing.md')")==true,"Named new document in the same corner")
    await js("ed.setValue("+JSON.stringify(FRESH)+")")
    await desk.prepare_quit()
    check(desk.edits.get("paper",false) and desk.edits.get("studio",false),"Changes tracked for both corners")
    check(stored()==0,"No background checkpoint on disk")
    await game.request_quit()
    await capture("keep_drafts"+suffix)
    check(game.mode=="confirm_quit" and is_instance_valid(field("KeepDrafts")) and not field("KeepDrafts").disabled,"Users can choose to keep code")
    if failures:await done();return
    await click(field("CancelQuit"))
    check(game.mode=="editor" and stored()==0 and disk()==BASE,"Staying leaves project and saved drafts untouched")
    await game.request_quit()
    await create_timer(.35).timeout
    if failures:await done();return
    await click(field("KeepDrafts"))
    await closing(2,BASE)

func closing(files:int,expected:String):
    var limit=Time.get_ticks_msec()+15000
    while game.modules.options._keeping and Time.get_ticks_msec()<limit:await process_frame
    check(game.quittable and game.busy,"Confirmed exit went through the production shutdown")
    check(stored()==files and disk()==expected,"Expected number of protected corner files, no original writes")
    print("QA checks ",checks," issues ",failures)
    if failures:
        print(game.modules.options._keep_error)
        if not game.quittable:await done()
        else:quit(1)

func restore_all():
    check(stored()==2 and disk()==BASE,"Keeping drafts survived a real app exit")
    check(desk.kept.size()==2 and desk.kept.has("studio") and desk.kept.has("paper"),"Both corners flagged before any editor launches")
    check(not FileAccess.file_exists(db.projects.paper.path.path_join("sailing.md")),"Named new document has no disk copy")
    game.modules.studio.activate("studio")
    save(FILENAME,OTHER)
    game.open("projects")
    await create_timer(.35).timeout
    var badge=false
    for label in game.ui.overlay.find_children("*","Label",true,false):
        if label.text=="Kept drafts":badge=true
    check(badge,"The player can find drafts from Work corners")
    game.open("editor")
    var ok=await until(READY+" && !!$s('.tab.active.dirty')",9500)
    check(ok==true,"Open project restores the unsaved tab")
    if not ok:print(await js("document.body.innerText.slice(0,400)"));await done();return
    check(await js("ed.getValue()==="+JSON.stringify(MINE))==true,"CRLF and Unicode text survive")
    check(await js("ed.getPosition().lineNumber===2 && ed.getPosition().column===9")==true,"Resume at the editing caret")
    check(await until("!!"+COMPARE)==true and disk()==OTHER,"External edit during shutdown triggers a real conflict")
    await desk.prepare_quit()
    check(desk.dirty() and desk.edits.get("studio",false),"Cold restoration re-arms the close warning")
    await create_timer(.3).timeout
    check(await Native.save(game,desk,"workbench.png",OUT+"restored_code"+suffix+".png"),"Capture the restored editor with a real disk conflict")
    game.modules.studio.activate("paper","editor")
    check(await until(READY+" && ed.getValue()==="+JSON.stringify(FRESH),9500)==true,"New document is active in its own corner")
    check(await js("document.querySelectorAll('.tab.dirty').length===2")==true,"Two distinct dirty documents restored")
    await js("$s('#save').click()")
    check(await until("!$s('.tab.active.dirty')")==true and FileAccess.get_file_as_string(db.project().path.path_join("sailing.md"))==FRESH,"First save creates the fresh file on request")
    await js("[...document.querySelectorAll('.select-tab')].find(x=>x.innerText.includes('Untitled'))?.click()")
    check(await until("ed.getValue().replaceAll('\\r','')==="+JSON.stringify(NOTE))==true,"Untitled work is present after the named tab is saved")
    await js("$s('#save').click()")
    check(await until("!!$s('dialog[open] #query')")==true,"Saving the restored scratch buffer asks for a file")
    await js("($s('#query').value='notes.txt',$s('#query').dispatchEvent(new Event('input')),$s('#accept').click())")
    check(await until("!$s('.tab.active.dirty')")==true and FileAccess.get_file_as_string(db.project().path.path_join("notes.txt")).replace("\r","")==NOTE,"User can name and save scratch text")
    await desk.prepare_quit()
    check(not desk.kept.has("paper") and desk.kept.has("studio") and stored()==1,"Resolving a corner removes only its saved drafts")
    check(desk.dirty() and disk()==OTHER,"A different work corner is still unsaved and untouched")
    await game.request_quit()
    await create_timer(.45).timeout
    check(game.mode=="confirm_quit" and field("ApproveQuit").text=="Discard and quit","Explicit discard is separate from keeping and cancelling")
    if failures:await done();return
    await click(field("ApproveQuit"))
    await closing(0,OTHER)

