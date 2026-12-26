extends "res://qa/ui_test.gd"
## Every Menu page under the bar HUD draws the same window: open each page from the
## Menu sidebar and sample the window edge, the sidebar and the content panel at fixed
## points, in light and dark. Each must match Home exactly.
## Needs the Clearline skin: SKIN_ZIP=<zip>. SHOT_OUT=<folder> for screenshots.
const PAGES := ["home", "places", "characters", "apps", "pockets"]
const TOLERANCE := 2


func _skin() -> void:
    var zip := OS.get_environment("SKIN_ZIP")
    if zip: game.plugins.install_package(zip)
    var skins: Array = game.plugins.list_plugins().filter(func(entry: Dictionary): return entry.name == "Clearline")
    check(skins.size() == 1 and game.plugins.set_enabled(skins[0].id, true).is_empty(), "Clearline installs and turns on")
    await create_timer(1.5).timeout
    check(game.ui.bars.enabled, "The bars HUD is on with the Clearline skin")


func _appearance(mode: String) -> void:
    var options = game.modules.get("options")
    options.set_theme_index(options.APP_MODES.find(mode))
    await create_timer(1.2).timeout


func _open(page: String) -> void:
    game.close_all()
    await create_timer(.4).timeout
    game.ui.bars.open_menu(page)
    await create_timer(.4).timeout
    if page != "home":
        # Through the sidebar, as a player would.
        var item: Button = game.ui.overlay.find_child("Menu_" + page, true, false)
        check(item != null, "The Menu sidebar has " + page)
        if item: item.pressed.emit()
    await create_timer(1.2).timeout


func _visible(name: String) -> Control:
    for node: Node in game.ui.overlay.find_children(name, "Control", true, false):
        if (node as Control).is_visible_in_tree(): return node
    return null


## The screen pixel at `frac` of the control's box, moved `px` screen pixels.
func _pixel(image: Image, control: Control, frac: Vector2, px := Vector2.ZERO) -> Color:
    var box := control.get_global_rect()
    var at := root.get_final_transform() * (box.position + box.size * frac) + px
    var x := clampi(roundi(at.x), 0, image.get_width() - 1)
    var y := clampi(roundi(at.y), 0, image.get_height() - 1)
    return image.get_pixel(x, y)


func _shade() -> Color:
    var shade: Color = Color(0, 0, 0, 0)
    for node: Node in game.ui.overlay.get_children():
        if node is ColorRect and (node as ColorRect).is_visible_in_tree() and (node as ColorRect).color.a > shade.a:
            shade = (node as ColorRect).color
    return shade


func _same(a: Color, b: Color) -> bool:
    if absf(a.a - b.a) > .01: return false
    return absi(a.r8 - b.r8) <= TOLERANCE and absi(a.g8 - b.g8) <= TOLERANCE and absi(a.b8 - b.b8) <= TOLERANCE


func _describe(control: Control) -> String:
    var words := []
    var node: Node = control
    while node and node is CanvasItem:
        var item := node as CanvasItem
        if item.modulate != Color.WHITE or item.self_modulate != Color.WHITE:
            words.append("%s modulate %s self %s" % [node.name, item.modulate.to_html(), item.self_modulate.to_html()])
        node = node.get_parent()
    if control is PanelContainer:
        var box := control.get_theme_stylebox("panel")
        if box is StyleBoxFlat: words.append("%s fill #%s" % [control.name, (box as StyleBoxFlat).bg_color.to_html()])
    return "; ".join(words)


## Window edge, sidebar and content colours at fixed points, in screen pixels.
func _sample(page: String) -> Dictionary:
    await process_frame
    await process_frame
    var image := root.get_texture().get_image()
    var frame := _visible("BarsWindow")
    var side := _visible("BarsSidebar")
    if not frame or not side:
        check(false, "%s shows the Menu window and its sidebar" % page)
        return {}
    var out := {
        # Top edge of the header strip, between the title and Close: the window's own fill.
        "window": _pixel(image, frame, Vector2(.45, 0.), Vector2(0., 6.)),
        # The content panel's bottom margin, below any scrolling list or scrollbar.
        "content": _pixel(image, frame, Vector2(.6, 1.), Vector2(0., -8.)),
        # The sidebar's left padding, two thirds down, clear of its items.
        "sidebar": _pixel(image, side, Vector2(0., .66), Vector2(5., 0.)),
        # The backdrop shade behind the window: its colour and opacity.
        "backdrop": _shade(),
    }
    print("SAMPLE %s window #%s content #%s sidebar #%s backdrop #%s | %s | %s" % [page, out.window.to_html(false),
        out.content.to_html(false), out.sidebar.to_html(false), out.backdrop.to_html(), _describe(frame), _describe(side)])
    return out


## Text that reaches past the row or tile that holds it, as on a small window where type stops shrinking.
func _spills() -> Array[String]:
    var found: Array[String] = []
    for node: Node in game.ui.overlay.find_children("*", "Button", true, false):
        var row := node as Button
        if not row.is_visible_in_tree(): continue
        for child: Node in row.find_children("*", "Label", true, false):
            var label := child as Label
            # A line's blank padding may overhang a small button; its letters may not.
            var blank := label.size.y * .15
            if label.is_visible_in_tree() and not row.get_global_rect().grow(blank).encloses(label.get_global_rect()):
                found.append(label.text)
    return found


func exercise():
    OUT = OS.get_environment("SHOT_OUT").path_join("") if OS.get_environment("SHOT_OUT") else OUT
    await boot(OUT.path_join("island"))
    await _skin()
    for mode in ["light", "dark"]:
        await _appearance(mode)
        var home := {}
        for page: String in PAGES:
            await _open(page)
            var got := await _sample(page)
            await capture("menu-%s-%s" % [mode, page])
            if mode == "light":
                var spills := _spills()
                check(spills.is_empty(), "%s: text stays inside its rows %s" % [page, spills])
            if got.is_empty(): continue
            if page == "home":
                home = got
                continue
            for part: String in ["window", "sidebar", "content", "backdrop"]:
                check(_same(got[part], home[part]), "%s: %s %s matches Home (#%s vs #%s)" %
                    [mode, page, part, (got[part] as Color).to_html(), (home[part] as Color).to_html()])
    game.close_all()
    print("QA checks ", checks, " issues ", failures)
    await create_timer(.2).timeout
    OS.kill(OS.get_process_id())
