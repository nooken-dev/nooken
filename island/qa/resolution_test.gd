extends "res://qa/editor_test.gd"
## Simulate another editor saving through the Windows filesystem. All data
## here is generated in a fresh test corner. No Codex prompt is sent.
const NAME="tide-settings.ts"
const ORIGINAL="export const station = 'West Pier'\nexport const interval = 6\n"
const LOCAL="export const station = 'Fern Cove'\nexport const interval = 6\n"
const DISK="export const station = 'West Pier'\nexport const interval = 12\n"
const MERGE="export const station = 'Fern Cove'\nexport const interval = 12\n"
const LATER="export const station = 'West Pier'\nexport const interval = 15\n"
const RESULT="export const station = 'Fern Cove'\nexport const interval = 15\n"
const COMPARE="[...document.querySelectorAll('#notice-options button')].find(b=>b.textContent.includes('Compare'))"
const ACTIVE="!$s('#comparison').hidden && !$s('#diff-save').hidden && !$s('#diff-save').disabled"
const OPEN="!!$s('#confirm')?.open && $s('#positive').textContent.includes('Save')"
const DIFF="window.monaco.editor.getDiffEditors()[0]"
var suffix:=""
func pause(t:=.2):
    await create_timer(t).timeout

func disk():
    return FileAccess.get_file_as_string(db.project().path.path_join(NAME)).replace("\r","")

func draft(value):
    return await js("ed.getValue().replaceAll('\\r','')==="+JSON.stringify(value))==true

func compose(value):
    await js(DIFF+".getModifiedEditor().setValue("+JSON.stringify(value)+")")
    await pause()
    check(await draft(value),"Modified half edits the active Monaco buffer")

func begin()->bool:
    if not await until("!!"+COMPARE):return false
    await js(COMPARE+".click()")
    return await until(ACTIVE)==true

func exercise():
    await boot()
    desk=game.modules.editor
    suffix="_small" if root.size.x<1200 else ""
    save(NAME,ORIGINAL)
    game.open("editor",{"relative":NAME})
    var ok=await until(READY+" && ed?.getValue().includes('West Pier')",9000)
    check(ok==true,"Open a real project tab for conflict resolution")
    if not ok:await done();return
    await js("ed.setValue("+JSON.stringify(LOCAL)+")")
    await pause()
    save(NAME,DISK)
    await js("$s('#save').click()")
    await pause(.38)
    check(await draft(LOCAL) and disk()==DISK,"Ordinary save leaves both revisions intact")
    var showing=await begin()
    check(showing,"Compare opens an editable result")
    if not showing:await done();return
    check(await js(DIFF+".getOriginalEditor().getValue().includes('= 12')")==true,"Left side is the disk revision")
    check(await js(DIFF+".getOriginalEditor().getOption(monaco.editor.EditorOption.readOnly) && !"+DIFF+".getModifiedEditor().getOption(monaco.editor.EditorOption.readOnly)")==true,"Only the local result accepts edits")
    await compose(MERGE)
    check(disk()==DISK and desk.dirty(),"Editing the result does not replace the file")
    await pause(.29)
    check(await Native.save(game,desk,"workbench.png",OUT+"resolve_changes"+suffix+".png"),"Capture an actual side-by-side resolution")
    await js("$s('#diff-save').click()")
    check(await until(OPEN)==true,"Saving a merge requires explicit confirmation")
    await js("$s('#cancel').click()")
    await pause()
    check(await draft(MERGE) and disk()==DISK and await js(ACTIVE)==true,"Cancel retains the unsaved result and comparison")
    await js("$s('#diff-save').click()")
    check(await until(OPEN)==true,"A later save requests fresh confirmation")
    save(NAME,LATER)
    await js("$s('#positive').click()")
    check(await until("$s('#comparison').hidden && !!"+COMPARE)==true,"A second disk edit invalidates the old confirmation")
    check(disk()==LATER and await draft(MERGE) and desk.dirty(),"No data lost when the external editor saves during the prompt")
    showing=await begin()
    check(showing and await js(DIFF+".getOriginalEditor().getValue().includes('= 15')")==true,"Review the most recent disk version again")
    if not showing:await done();return
    await compose(RESULT)
    await js("$s('#diff-save').click()")
    check(await until(OPEN)==true,"Revised merge requires approval")
    await js("$s('#positive').click()")
    check(await until("$s('#comparison').hidden && !$s('#confirm').open")==true,"Successful save returns to the same tab")
    await pause(.37)
    check(disk()==RESULT and await draft(RESULT) and not desk.dirty(),"Both edits in the original file with a clean live buffer")
    check(not game.service.running_id,"No agent task started by comparing or saving")
    await done()
