extends "res://qa/ui_test.gd"
## Hotel, café and office Wi-Fi that needs a sign-in page. Fake the system's
## internet check and the browser. Never read or change host networks.
const PROBE := "http://neverssl.com"
const WIFI := {"available":true, "powered":true, "networks":[
    {"id":"hotel", "name":"Harbor Hotel Guest", "connected":true, "signal":88},
    {"id":"home", "name":"Puffin Bay", "saved":true, "secure":true, "security":"WPA2", "signal":71},
]}
var signin
var answer_to := Callable()
var radio := Callable()
var opened: Array = []
var bad_requests := 0


func internet_check(kind: String, args: Dictionary, reply: Callable) -> void:
    if kind != "wifi" or args != {"action":"connectivity"}: bad_requests += 1
    answer_to = reply


func radios(kind: String, _args: Dictionary, reply: Callable) -> void:
    if kind == "wifi": radio = reply


## Answers the outstanding internet check with one NetworkManager state.
func report(state: String, profile := "hotel") -> void:
    if not answer_to.is_valid(): signin.check()
    await process_frame
    var reply := answer_to
    answer_to = Callable()
    if reply.is_valid(): reply.call({"connectivity":state, "profile":profile})
    else: check(false, "Pending internet check for " + state)
    await RenderingServer.frame_post_draw


func notice() -> Control:
    return game.ui.find_child("WifiSignInNotice", true, false)


func control(id: String) -> Control:
    return game.ui.overlay.find_child(id, true, false)


func exercise() -> void:
    await boot()
    signin = game.ui.wifi_signin
    check(not signin.request.is_valid(), "QA islands never read the host network")
    signin.request = internet_check
    signin.opener = func(url: String): opened.append(url)

    await report("full")
    check(not signin.needed and not notice().visible, "A working network shows no notice")
    await report("portal")
    check(signin.needed and notice().visible, "A sign-in page shows the notice")
    var title: Label = game.ui.find_child("WifiSignInTitle", true, false)
    check(title and title.text == "This Wi-Fi needs you to sign in", "Say plainly what the network needs")
    await capture("wifi-signin-notice")
    await click(game.ui.find_child("WifiSignIn", true, false))
    check(opened == [PROBE], "Open a plain-http page so the network can redirect to its sign-in page")
    check(not notice().get_global_rect().intersects(game.ui._dock_bounds), "The notice sits clear of the top dock")
    await report("unknown")
    check(notice().visible, "A failed check keeps the notice")
    await report("limited")
    check(not signin.needed and not notice().visible, "Any other known state clears the notice")
    await report("portal")
    await click(game.ui.find_child("WifiSignInHide", true, false))
    check(signin.needed and not notice().visible, "The player can hide the notice")
    await report("portal", "cafe")
    check(notice().visible, "A different captive Wi-Fi profile shows its own notice")
    await report("portal")

    # Settings › Connectivity marks the network and offers the same button.
    var page = game.modules.options.connections
    page.request = radios
    game.open("connections", {"radio":"wifi"})
    await process_frame
    radio.call(WIFI)
    await RenderingServer.frame_post_draw
    var details := control("NetworkDetails") as Label
    check(details and details.text.begins_with("Sign-in needed"), "Mark the connected network")
    check(control("NetworkSignIn") != null, "Offer sign-in from the network row")
    await capture("wifi-signin-connections")
    await click(control("NetworkSignIn"))
    check(opened == [PROBE, PROBE], "The row opens the same sign-in page")
    await report("full")
    check(control("NetworkSignIn") == null and not control("NetworkDetails").text.contains("Sign-in"),
        "The row clears once the internet works")
    game.close_all()
    await report("portal")
    check(notice().visible, "A later sign-in page shows the notice again")
    await report("full")
    check(not notice().visible, "Signing in clears the notice")

    check(bad_requests == 0, "Only ever read the internet check")
    var saved := str([game.trail, game.args, db.settings])
    check(not "neverssl" in saved and not "connectivity" in saved, "Nothing about the sign-in is saved")
    await done()
