extends SceneTree
## Links from apps open in a browser that is actually installed.

func _initialize():
    var Space = load("res://desktop/workspace.gd")
    var checks := 0
    var failures := 0
    for case: Array in [
        ["firefox", ["chrome", "firefox"], "chrome", "firefox", "Keep the saved browser choice"],
        ["system", ["firefox", "xdg-chromium"], "xdg-chromium", "xdg-chromium", "Use the installed system browser"],
        ["firefox", ["chrome"], "", "chrome", "Use Chrome when Firefox is missing"],
        ["firefox", ["xdg-chromium"], "", "xdg-chromium", "Use another installed browser"],
        ["firefox", [], "firefox", "", "No browser is offered when none is installed"],
    ]:
        checks += 1
        var got: String = Space.browser_for(case[0], case[1], case[2])
        if got == case[3]: print("PASS ", case[4])
        else:
            failures += 1
            printerr("FAIL ", case[4], " (got ", got, ")")
    print("QA checks ", checks, " issues ", failures)
    quit(1 if failures else 0)
