extends "res://qa/ui_test.gd"
## Live appearance switches under the bar HUD: with Settings open, and then with the
## Menu open, switch Dark → Light → Dark and check that every sidebar repaints and its
## labels keep at least 4.5:1 against the sidebar each time.
## Needs the Clearline skin: SKIN_ZIP=<zip>. SHOT_OUT=<folder> for screenshots.
const MIN_CONTRAST := 4.5


func step(words: String) -> void:
    print("STEP ", words)


func _skin() -> void:
    var zip := OS.get_environment("SKIN_ZIP")
    if zip: game.plugins.install_package(zip)
    var skins: Array = game.plugins.list_plugins().filter(func(entry: Dictionary): return entry.name == "Clearline")
    check(skins.size() == 1 and game.plugins.set_enabled(skins[0].id, true).is_empty(), "Clearline installs and turns on")
    await create_timer(1.5).timeout
    check(game.ui.bars.enabled, "The bars HUD is on with the Clearline skin")


static func _luminance(c: Color) -> float:
    var lin := func(v: float) -> float: return v / 12.92 if v <= .04045 else pow((v + .055) / 1.055, 2.4)
    return .2126 * lin.call(c.r) + .7152 * lin.call(c.g) + .0722 * lin.call(c.b)


static func contrast(a: Color, b: Color) -> float:
    var x := _luminance(a)
    var y := _luminance(b)
    return (maxf(x, y) + .05) / (minf(x, y) + .05)


func _fill(node: Control) -> Variant:
    var box: StyleBox = null
    if node is PanelContainer or node is Panel or node is ScrollContainer: box = node.get_theme_stylebox("panel")
    elif node is Button: box = node.get_theme_stylebox("normal")
    return box.bg_color if box is StyleBoxFlat and box.bg_color.a > .5 else null


## The lowest contrast of any visible label or button text in `side` against what it sits on.
func _worst(side: Control) -> Array:
    var base: Variant = _fill(side)
    if base == null:
        for panel: Node in side.find_children("*", "ScrollContainer", true, false) + side.find_children("*", "PanelContainer", true, false):
            if (panel as Control).is_visible_in_tree(): base = _fill(panel)
            if base != null: break
    var worst := [INF, "", base]
    if base == null: return worst
    for node: Node in side.find_children("*", "Control", true, false):
        if not (node is Label or node is Button) or not (node as Control).is_visible_in_tree(): continue
        if node is Button and ((node as Button).disabled or (node as Button).text.is_empty()): continue
        if str(node.name) == "SidebarSearch" or node.get_parent().get_parent() is Button and str(node.get_parent().get_parent().name) == "SidebarSearch": continue
        var text: String = node.text
        if text.strip_edges().is_empty(): continue
        var under: Color = base
        var holder: Node = node
        while holder and holder != side:
            if holder is Control and holder != node:
                var own: Variant = _fill(holder)
                if own != null:
                    under = own
                    break
            holder = holder.get_parent()
        if node is Button:
            var own: Variant = _fill(node)
            if own != null: under = own
        var ink: Color = (node as Control).get_theme_color(&"font_color")
        var ratio := contrast(ink, under)
        if ratio < worst[0]: worst = [ratio, text, base]
    return worst


func _sidebars() -> Array[Control]:
    var found: Array[Control] = []
    for name in ["MenuSidebar", "BarsSidebar"]:
        for node: Node in game.ui.overlay.find_children(name, "Control", true, false):
            if (node as Control).is_visible_in_tree(): found.append(node)
    return found


func _appearance(mode: String) -> void:
    var options = game.modules.get("options")
    options.set_theme_index(options.APP_MODES.find(mode))
    await create_timer(1.2).timeout


## The Color theme row marks `mode`, and only it.
func _chosen(mode: String) -> void:
    var row: Array = game.modules.get("options")._banks.get("app_theme", [])
    var names := ["dark", "light", "system"]
    var marked := []
    for i in row.size():
        if is_instance_valid(row[i]) and str((row[i] as Button).accessibility_name).ends_with(", selected"): marked.append(names[i])
    check(marked == [mode], "The Color theme row marks %s (marks %s)" % [mode, marked])


## The backdrop behind the window, the same as when it opened.
func _shade_alpha() -> float:
    var most := 0.
    for node: Node in game.ui.overlay.get_children():
        if node is ColorRect and (node as ColorRect).is_visible_in_tree(): most = maxf(most, (node as ColorRect).color.a)
    return most


func _expect(where: String, mode: String) -> void:
    check(_shade_alpha() > .2, "%s keeps its backdrop in %s (alpha %.2f)" % [where, mode, _shade_alpha()])
    var sides := _sidebars()
    check(not sides.is_empty(), "%s shows a sidebar in %s" % [where, mode])
    for side: Control in sides:
        var worst := _worst(side)
        var surface: Color = worst[2] if worst[2] != null else Color.MAGENTA
        var light_surface := _luminance(surface) > .5
        check(light_surface == (mode == "light"), "%s %s sidebar repaints for %s (#%s)" % [where, side.name, mode, surface.to_html(false)])
        check(worst[0] >= MIN_CONTRAST, "%s %s labels keep %.1f:1 or more in %s (lowest %.2f:1, \"%s\")" %
            [where, side.name, MIN_CONTRAST, mode, worst[0], worst[1]])


func exercise():
    OUT = OS.get_environment("SHOT_OUT").path_join("") if OS.get_environment("SHOT_OUT") else OUT
    root.size = Vector2i(1920, 1200)
    await boot(OUT.path_join("island"))
    await _skin()
    await _appearance("dark")
    game.close_all()
    step("Settings › Appearance open in dark")
    game.open("settings", {"category": "appearance"})
    await create_timer(1.5).timeout
    _expect("Settings", "dark")
    await capture("settings-dark")
    _chosen("dark")
    step("Click Light in the Color theme row")
    var row: Array = game.modules.get("options")._banks.get("app_theme", [])
    check(row.size() == 3, "Settings shows the Color theme row")
    if row.size() == 3:
        (row[1] as Button).pressed.emit()
        await create_timer(1.2).timeout
    _expect("Settings", "light")
    _chosen("light")
    await capture("settings-light-live")
    step("Switch to dark from outside Settings")
    await _appearance("dark")
    _expect("Settings", "dark")
    _chosen("dark")
    await capture("settings-dark-live")
    step("Switch to System from outside Settings")
    await _appearance("system")
    _chosen("system")
    # System follows the desktop, which is light on some machines: start the Menu from dark.
    await _appearance("dark")
    game.close_all()
    await create_timer(.5).timeout
    step("The Menu open while the appearance changes")
    game.ui.bars.open_menu("home")
    await create_timer(1.2).timeout
    _expect("Menu", "dark")
    for mode in ["light", "dark"]:
        step("Switch to %s with the Menu open" % mode)
        await _appearance(mode)
        _expect("Menu", mode)
        await create_timer(.6).timeout
        await capture("menu-" + mode + "-live")
    game.close_all()
    print("QA checks ", checks, " issues ", failures)
    await create_timer(.2).timeout
    OS.kill(OS.get_process_id())
