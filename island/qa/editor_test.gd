extends "res://qa/ui_test.gd"
const Native=preload("res://qa/native_shot.gd")
const READY="window.monaco && !document.querySelector('.tools').inert && !!$s('#editor .monaco-editor')"
var desk
func js(source:String):
    desk.test_events.clear()
    var script="(()=>{const $s=s=>document.querySelector(s), ed=window.monaco?.editor?.getEditors()[0];return ("+source+")})()"
    var result=desk.command("qa",script)
    if result.has("error"):
        printerr(result.error)
        return null
    var deadline=Time.get_ticks_msec()+2500
    while Time.get_ticks_msec()<deadline:
        await process_frame
        if desk.test_events:return JSON.parse_string(desk.test_events.pop_front())
    printerr("No response to ",source)
    return null
func until(source:String,timeout:=4800):
    var limit=Time.get_ticks_msec()+timeout
    while Time.get_ticks_msec()<limit:
        var result=await js(source)
        if result:return result
        await create_timer(.08).timeout
    return false

func save(name:String,content:String):
    var f=FileAccess.open(db.project().path.path_join(name),FileAccess.WRITE)
    f.store_string(content)
    f.close()

func exercise():
    await boot()
    desk=game.modules.editor
    save("tide.ts","// Minutes after local high tide\nexport const tide = (minutes: number) => {\n  const angle = minutes * 2 * Math.PI / (12.42 * 60)\n  return Math.round(100 * Math.cos(angle))\n}\n")
    save("visit.md","Island example")
    game.open("editor",{"relative":"tide.ts"})
    var ready=await until(READY,9000)
    check(ready==true,"Embedded editor and Monaco ready")
    if not ready:
        print(await js("[document.location.href,document.title,document.body?.innerText.slice(0,220),!!window.monaco,!!window.ipc]"))
        await Native.save(game,desk,"workbench.png",OUT+"editor_problem.png")
        await done()
        return
    check(await until("ed?.getValue().includes('const tide')")==true,"File from selected project opened")
    check((await js("ed.getModel().getLanguageId()"))=="typescript","TypeScript language loaded")
    await js("$s('#new-file').click()")
    await until("!!$s('dialog[open] #query')")
    await js("($s('#query').value='bay-notes.md',$s('#query').dispatchEvent(new Event('input')),$s('#accept').click())")
    await until("$s('.tab.active')?.innerText.includes('bay-notes.md')")
    await js("ed.trigger('keyboard','type',{text:'Testing Puffin Bay 日本語 📷'})")
    check(await until("!!$s('.tab.active.dirty')")==true,"Editor text and dirty marker")
    await desk.prepare_quit()
    check(desk.dirty(),"An unsaved document prevents unguarded quit")
    await js("window.dispatchEvent(new KeyboardEvent('keydown',{key:'@',code:'Digit2',ctrlKey:true,shiftKey:true,cancelable:true}))")
    await create_timer(.25).timeout
    check(db.active=="paper" and game.mode=="editor","Ctrl Shift 2 switches to a second editor")
    if db.active!="paper" or game.mode!="editor":game.modules.studio.activate("paper","editor")
    check(await until(READY,8000)==true,"Second project editor opens")
    check((await js("!ed.getValue().includes('Testing Puffin Bay')"))==true,"Projects do not share open buffers")
    await js("window.dispatchEvent(new KeyboardEvent('keydown',{key:'!',code:'Digit1',ctrlKey:true,shiftKey:true,cancelable:true}))")
    await create_timer(.25).timeout
    check(db.active=="studio" and game.mode=="editor","Ctrl Shift 1 resumes the studio editor")
    if db.active!="studio" or game.mode!="editor":game.modules.studio.activate("studio","editor")
    check(await until("ed.getValue().includes('Testing Puffin Bay')")==true,"Draft retained across corner switch")
    await js("$s('#save').click()")
    await until("!$s('.tab.active.dirty')")
    var path=db.project().path.path_join("bay-notes.md")
    check(FileAccess.file_exists(path) and FileAccess.get_file_as_string(path)=="Testing Puffin Bay 日本語 📷","UTF-8 saved to the project folder")
    await desk.prepare_quit()
    check(not desk.dirty() and db.project().files.size()>=2,"Saved editor session")
    await js("$s('#collect').click()")
    var gift:Dictionary={}
    for i in 36:
        await create_timer(.07).timeout
        for o in db.inside("bag"):
            if o.get("filename","")=="bay-notes.md":gift=o
        if gift:break
    check(gift.get("text",false) and gift.get("kind")=="paper","Collect puts a saved file into pockets")
    if gift:
        var copy=db.root.path_join("Objects").path_join(gift.asset).path_join("content").path_join("bay-notes.md")
        check(FileAccess.get_file_as_bytes(copy)==FileAccess.get_file_as_bytes(path),"Collected copy is byte identical")
    await js("$s('#browser').click()")
    await create_timer(.26).timeout
    check(game.mode=="browser" and game.modules.browser.empty,"Open browser directly from project toolbar")
    game.back()
    await create_timer(.26).timeout
    check(game.mode=="editor","Back returns from browser to editor")
    if game.mode!="editor":game.open("editor")
    await js("ed.setSelection({startLineNumber:1,startColumn:1,endLineNumber:1,endColumn:8})")
    await js("$s('#codex').click()")
    await create_timer(.25).timeout
    check(game.mode=="codex" and game.modules.studio.prompt.files.tray("studio")[0].text=="Testing","Selection sent to Codex composer for review")
    check(game.service.running_id==0,"Editor selection did not submit a task")
    game.back()
    await create_timer(.2).timeout
    if game.mode!="editor":game.open("editor")
    await js("$s('#find-file').click()")
    await until("!!$s('dialog[open] #query')")
    await js("($s('#query').value='visit',$s('#query').dispatchEvent(new Event('input')))")
    var found=await until("!!$s('#choices .choice[title=\"visit.md\"]')")
    check(found==true,"Quick file picker returns matching project files")
    if found:
        await js("$s('#choices .choice[title=\"visit.md\"]').click()")
        check(await until("ed.getValue().includes('Island example')")==true,"Open project search result")
    else:
        print(await js("document.body.innerText.substring(0,350)"))
        await js("$s('dialog[open]')?.close()")
    save("map-places.md","Puffin Bay\n日本語 🦦 High tide at noon\nHigh tide at noon again")
    await js("window.dispatchEvent(new KeyboardEvent('keydown',{key:'F',ctrlKey:true,shiftKey:true,cancelable:true}))")
    check(await until("!$s('#project-drawer').hidden")==true,"Project search shortcut opens the drawer")
    await js("($s('#project-query').value='High tide at noon',$s('#project-query').dispatchEvent(new Event('input')))")
    var match_selector="#project-results .result[data-relative=\"map-places.md\"]"
    var matched=await until("document.querySelectorAll('"+match_selector+"').length===2")
    check(matched==true,"Project search includes unopened files")
    if matched:
        await js("$s('"+match_selector+"').click()")
        check(await until("ed.getSelection()?.startLineNumber===2 && ed.getSelection()?.startColumn===8 && ed.getModel().getValueInRange(ed.getSelection())==='High tide at noon'")==true,"Search opens the exact Unicode range")
        await js("window.dispatchEvent(new KeyboardEvent('keydown',{key:'F4',cancelable:true}))")
        check(await until("ed.getSelection()?.startLineNumber===3")==true,"F4 selects the next project result")
        await js("window.dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowLeft',altKey:true,cancelable:true}))")
        check(await until("ed.getPosition()?.lineNumber===2")==true,"Jump history returns to the previous match")
    await js("$s('#drawer-close').click()")
    await js("$s('#terminal-toggle').click()")
    await create_timer(1.1).timeout
    var term_ok=await until("!!$s('#terminal .xterm-rows')")
    check(term_ok==true and desk.has_shell(),"Explicitly start a project terminal")
    if term_ok:
        var sample="Write-Output 'Puffin Bay'\r\nWrite-Output 'Field notes'\r\n"
        var payload="(()=>{const data=new DataTransfer();data.setData('text/plain',"+JSON.stringify(sample)+");return $s('#terminal .xterm-helper-textarea').dispatchEvent(new ClipboardEvent('paste',{clipboardData:data,bubbles:true,cancelable:true}))})()"
        check(await js(payload)==false and await until("$s('#term-paste-review').open")==true,"Review multiline paste before anything reaches the shell")
        check(await js("$s('#term-paste-trim').checked && $s('#term-paste-preview').textContent==="+JSON.stringify(sample.strip_edges().replace("\r","")))==true,"Terminal omits the final Enter by default")
        await js("$s('#term-paste-trim').click()")
        check(await js("$s('#term-paste-preview').textContent.endsWith('\\n') && $s('#term-paste-submit').textContent.includes('Enter')")==true,"Trailing Enter is explicit and reflected in the preview")
        check(await Native.save(game,desk,"workbench.png",OUT+"safe_paste.png"),"Capture paste review with native terminal")
        await js("$s('#term-paste-cancel').click()")
        await create_timer(.2).timeout
        check(await js("!$s('#term-paste-review').open && !$s('#term-paste-preview').textContent && !$s('#terminal .xterm-rows').innerText.includes('Write-Output')")==true,"Cancel clears the preview and discards all pasted input")
        await js("window.ipc.postMessage(JSON.stringify({id:54321,cmd:'input',text:'echo LIGHTHOUSE_3141 > terminal-check.txt\\r'}))")
        var terminal_file=db.project().path.path_join("terminal-check.txt")
        var deadline=Time.get_ticks_msec()+6000
        while Time.get_ticks_msec()<deadline and not FileAccess.file_exists(terminal_file):await create_timer(.09).timeout
        check(FileAccess.file_exists(terminal_file),"Real terminal executes in the correct directory")
        await create_timer(.24).timeout
        check((await js("$s('#terminal .xterm-rows').innerText.includes('LIGHTHOUSE')"))==true,"PTY output reached xterm")
        await js("($s('#term-find').click(),$s('#term-query').value='LIGHTHOUSE',$s('#term-query').dispatchEvent(new Event('input')))")
        check(await until("$s('#term-count')?.textContent.includes('/')")==true,"Terminal scrollback search finds output")
        await js("$s('#term-end-find').click()")
        await js("$s('#terminate').click()")
        await create_timer(.48).timeout
        check(not desk.has_shell(),"Terminal stopped")
        await js("$s('#terminal-toggle').click()")
    else:print(await js("$s('#term-state')?.textContent"))
    game.close_all()
    game.use("gift_code")
    check(await until("ed.getValue().includes('function tideAt')")==true,"Open an island document in a retained editor")
    await js("($s('#preferences').click(),$s('#dark').click(),$s('#larger').click(),$s('#wrap').click(),$s('#pref-close').click())")
    await desk.prepare_quit()
    check(db.project().theme=="dark" and int(db.project().fontSize)==16 and db.project().get("wrap",false),"Theme, font and wrapping saved to corner")
    await create_timer(.6).timeout
    check(await Native.save(game,desk,"workbench.png",OUT+"editor.png"),"Native editor bounds match Godot client pixels")
    print("Editor in ",root.size," at ",desk.last_bounds)
    game.open("editor",{"relative":"visit.md"})
    await until("ed.getValue().includes('Island example')")
    await js("ed.trigger('keyboard','type',{text:'new local change'})")
    save("visit.md","Changed by another app")
    await js("$s('#save').click()")
    await create_timer(.36).timeout
    check(FileAccess.get_file_as_string(db.project().path.path_join("visit.md"))=="Changed by another app" and (await js("ed.getValue().includes('new local change')"))==true,"Save conflict preserves both versions")
    await done()
