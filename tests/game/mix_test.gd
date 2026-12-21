extends "res://qa/apps_test.gd"
## This optional check starts a very quiet local movie on the real WebView2
## output, kept out of ordinary unattended and headless game QA.
func wait_for_audio(expected:bool)->bool:
    for i in 65:
        if browser.command("status").get("audible",false)==expected and game.plugins.plugin("puffin.phone").radio.deck.media==expected:
            return true
        await create_timer(.075).timeout
    return false

func exercise():
    var args=OS.get_cmdline_user_args()
    directory=args[1];url=args[2]
    await boot(directory)
    browser=game.modules.browser
    var radio=game.plugins.plugin("puffin.phone").radio.deck
    db.settings.radio_desks={"studio":true,"paper":true}
    game.open("browser",{"url":url+"/monitor"})
    check(await page("Quiet movie"),"Local decoder ready for user gesture")
    check(not radio.media and not radio.desk,"A silent browser allows requested music")
    browser.command("qa_click")
    check(await page("Playing quietly",4500),"Start the audio track from a user gesture")
    if failures:await done();return
    check(await wait_for_audio(true),"Native WebView2 sound signal reaches Godot")
    var id=int(browser.active_tab().id)
    await create_timer(.52).timeout
    var held=float(radio.position)
    await create_timer(.36).timeout
    check(absf(held-radio.position)<.04,"Radio is fully paused under an audible page")
    browser.popout()
    await create_timer(.35).timeout
    check(browser.has_popout() and browser.state.pip.audible and radio.media,"An audible floating movie has priority on the island")
    game.open_project("paper","browser",{"url":url+"/other"})
    check(await page("Other corner"),"Switch corners under the movie")
    check(radio.media and absf(held-radio.position)<.04 and not radio.desk,"Changing projects never starts music over picture in picture")
    browser.restore_popup()
    await create_timer(.62).timeout
    var other=browser._other_sessions()
    var original:Dictionary=other.get("studio",{}).get("tabs",[{}])[0]
    check(radio.media and original.get("id",0)==id and browser.state.audible==original.audible and not browser.has_popout(),"The mix follows the hidden original corner, including brief quiet passages")
    game.open_project("studio","browser")
    check(await page("Playing quietly"),"Return to the running movie")
    browser.toggle_sound(id)
    await create_timer(1.85).timeout
    check(radio.media and absf(held-radio.position)<.08,"Speech-length gaps cannot restart the score")
    check(await wait_for_audio(false),"Muting the tab permits background music")
    await create_timer(.64).timeout
    check(radio.position>held+.2,"Radio resumes in the active work corner")
    browser.toggle_sound(id)
    check(await wait_for_audio(true),"Unmuting immediately ducks the radio again")
    browser.close_tab(int(browser.state.current))
    check(await wait_for_audio(false),"Closing an audible tab releases the mix")
    await done()

