extends SceneTree
## Links from apps open in a browser that is actually installed.

func _initialize():
    var Space = load("res://desktop/workspace.gd")
    var checks := 0
    var failures := 0
    for case: Array in [
        ["firefox", true, true, "firefox", "Firefox stays the choice when both browsers are installed"],
        ["chrome", true, true, "chrome", "Chrome stays the choice when both browsers are installed"],
        ["firefox", true, false, "chrome", "Links go to Chrome when Firefox isn't installed"],
        ["chrome", false, true, "firefox", "Links go to Firefox when Chrome isn't installed"],
        ["firefox", false, false, "firefox", "With no browser, the request still names Firefox so its install hint shows"],
    ]:
        checks += 1
        var got: String = Space.browser_for(case[0], case[1], case[2])
        if got == case[3]: print("PASS ", case[4])
        else:
            failures += 1
            printerr("FAIL ", case[4], " (got ", got, ")")
    print("QA checks ", checks, " issues ", failures)
    quit(1 if failures else 0)
