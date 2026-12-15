extends "res://qa/editor_test.gd"

# The debug bridge delivers one fixed key directly to this private Workbench
# renderer. No desktop input or access to a user's project is required.
func press_fixture() -> bool:
    var start:int=game.sound._cursor
    var result:Dictionary=desk.command("qa-key")
    check(not result.has("error"),"Workbench renderer received fixture input")
    await create_timer(.2).timeout
    var voices:Array=game.sound._voices
    for i in posmod(int(game.sound._cursor)-start,voices.size()):
        var voice=voices[(start+i)%voices.size()]
        if voice.stream and voice.stream.resource_path.begins_with("res://audio/touch/maple"):
            return true
    return false

func exercise():
    await boot()
    desk=game.modules.editor
    var corner:String=db.active
    save("touch.ts","// Island sound fixture\n")
    game.open("editor",{"relative":"touch.ts"})
    var ready=await until(READY,9000)
    check(ready==true,"Monaco ready in the private test corner")
    if not ready:
        await done()
        return
    check(await until("ed?.getValue().includes('Island sound fixture')")==true,"Synthetic file loaded")
    await js("ed.focus()")
    check(await until("ed.hasTextFocus()")==true,"Editable text area focused")
    check(not game.sound.typing_enabled(corner),"Keyboard sound defaults off")
    check(not await press_fixture(),"Default stays silent")
    check(await until("ed.getValue().includes('x')")==true,"Fixture typed directly into Monaco")

    game.sound.switches[corner]="maple"
    desk.refresh_typing()
    var start:int=game.sound._cursor
    await js("document.activeElement.dispatchEvent(new KeyboardEvent('keydown',{key:'a',bubbles:true,cancelable:true}))")
    await js("ed.trigger('keyboard','type',{text:'// synthetic draft'})")
    await create_timer(.14).timeout
    check(start==game.sound._cursor,"Scripted edits and untrusted keyboard events stay silent")
    check(await press_fixture(),"A genuine editor key plays the selected switch")
    check(not desk.state.has("typingPulse") and not db.project().has("typing"),"Sound pulse never enters editor state or project data")
    await js("$s('#new-file').click()")
    check(await until("!!$s('dialog[open] #query')")==true,"Workbench prompt opened")
    await js("$s('#query').focus()")
    check(not await press_fixture(),"Typing in a prompt stays silent")
    check(await js("$s('#query').value.includes('x')")==true,"Fixture reached the prompt")
    await js("$s('#picker').close()")
    check(await until("!$s('dialog[open]')")==true,"Back in the code editor")
    await js("$s('#split').click()")
    check(await until("!!$s('#other-editor .monaco-editor')")==true,"Second editable view opens")
    await js("window.monaco.editor.getEditors().find(e=>$s('#other-editor').contains(e.getDomNode()))?.focus()")
    check(await until("$s('#other-editor').contains(document.activeElement)")==true,"Second view focused")
    check(await press_fixture(),"Switch follows focus to the split editor")
    await desk.prepare_quit()
    check(desk.dirty(),"Draft guard remains active")

    game.modules.studio.activate("paper","editor")
    check(await until(READY,8000)==true,"Another editor corner opens")
    await js("ed.focus()")
    check(not game.sound.typing_enabled("paper") and not await press_fixture(),"Other corner has its own silent default")
    game.modules.studio.activate(corner,"editor")
    check(await until("ed.getValue().includes('synthetic draft')")==true,"Draft survives the corner switch")
    await js("ed.focus()")
    check(await press_fixture(),"Switch selection resumes with the original corner")
    game.sound.switches.erase(corner)
    desk.refresh_typing()
    check(not await press_fixture(),"Disabling the switch is immediate")
    await done()
