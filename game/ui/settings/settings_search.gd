extends Node
## A search changes only the contents of the current Settings sheet. Keep the
## category mounted, including its live preferences and scroll position.
const U := preload("res://ui/paint.gd")
const Book := preload("res://ui/menu_book.gd")
const MenuLayout := preload("res://ui/menu_layout.gd")
const Index := preload("res://runtime/find_index.gd")
const Motion := preload("res://ui/hud_motion.gd")

var _app
var _book: Book
var _select: Callable
var _field: LineEdit
var _button: Button
var _back: Button
var _summary: Label
var _compact := false
var _expanded := false
var _results: VBoxContainer
var _matches: Array[Button] = []
var _index := Index.new()
var _enabled := true
var _saved_scroll := 0


func setup(app, book: Book, select: Callable, args: Dictionary) -> void:
    _app = app
    _book = book
    _select = select
    var title := L10n.text("Search settings")
    var hint := title + ("    ⌘F" if OS.get_name() == "macOS" else "    Ctrl + F")
    _back = U.round_btn(book.header,"back",L10n.text("Back"),_return_to_category,U.ACTION,U.FACE)
    _back.name = "SearchBack"
    _back.hide()
    _summary = U.trim(U.txt(book.header,"",U.HEADING,U.HEADING_INK,U.HEAVY))
    _summary.name = "SettingsSearchSummary"
    _summary.hide()
    _button = U.round_btn(book.header,"find",hint,_start,U.ACTION,U.FACE)
    _button.name = "FindSettings"
    _button.set_meta(&"agent_private",true)
    _field = U.input(book.header,title,"",U.ACTION)
    _field.name = "SettingsSearch"
    _field.accessibility_name = title
    _field.accessibility_description = hint
    _field.keep_editing_on_text_submit = true
    _field.size_flags_horizontal = Control.SIZE_SHRINK_END
    U.bind_appearance(_field,^"custom_minimum_size:x",_query_width)
    book.header.move_child(book.close_button,-1)
    _results = U.col(book.body.get_parent(),U.SM)
    _results.name = "SettingsResults"
    _results.hide()
    _field.text_changed.connect(_find)
    _field.text_submitted.connect(func(_query: String):
        if _matches: _matches[0].pressed.emit())
    _field.focus_entered.connect(_fit)
    _field.focus_exited.connect(_fit,CONNECT_DEFERRED)
    book.header.resized.connect(_fit)
    U.watch_palette(_field,_fit)
    _fit()
    # Consume the Launcher request once. Returning from a subpage must stop
    # at its parent, even when the page opened from a search result.
    if not args.has("destination"): return
    var destination: String = args.destination
    args.erase("destination")
    if not _enabled: return
    if not destination:
        book.picker.grab_focus()
        return
    Index.Destinations.add_to(_index,app)
    for row in _index.rows:
        if row.category == args.category and row.destination == destination:
            _open(row)
            return


func set_enabled(enabled: bool) -> void:
    _enabled = enabled
    if _field: _fit()


func _query_width() -> int:
    return U.px(U.ACTION if _compact else U.PICKER)


func _fit() -> void:
    if not is_inside_tree(): return
    var wide := _book.header.size.x >= U.px(U.LIMIT) + U.px(U.PICKER) + U.px(U.ACTION) + 3 * U.px(U.SM)
    _compact = _enabled and not wide and (_expanded or _field.has_focus() or _results.visible)
    # Results come from all categories. Replace the old title in its own
    # space and keep the search field and Close at the same right edge.
    _back.visible = _compact or _results.visible
    _summary.visible = wide and _results.visible
    _book.picker.visible = not _back.visible
    _book.header_space.visible = not _back.visible
    _field.size_flags_horizontal = Control.SIZE_EXPAND_FILL if _compact else Control.SIZE_SHRINK_END
    _field.custom_minimum_size.x = _query_width()
    _field.visible = _enabled and (wide or _compact)
    # A stationary pointer would otherwise raise the shortcut hint over a
    # result while the player types or moves through matches with the keys.
    _field.tooltip_text = "" if _field.has_focus() or _results.visible else _field.accessibility_description
    _button.visible = _enabled and not _field.visible
    _book.size_title()


func _start() -> void:
    var opening := not _field.visible
    _expanded = true
    _fit()
    if opening: Motion.reveal(_field,_app.db.settings.get("hud_animation"))
    _field.grab_focus()
    _field.edit()
    _field.select_all()


func _return_to_category() -> void:
    var returning := _back.visible
    clear()
    _book.picker.grab_focus()
    if returning: Motion.reveal(_book.picker,_app.db.settings.get("hud_animation"))


func _input(event: InputEvent) -> void:
    if not _field or _app.mode != "settings" or _app.busy: return
    if not event is InputEventKey or not event.pressed or event.alt_pressed or event.shift_pressed: return
    if _field.has_ime_text() or _app._choosing_file(): return
    var focused := get_viewport().gui_get_focus_owner()
    if focused and not _book.is_ancestor_of(focused): return
    var shortcut: bool = event.keycode == KEY_F and event.is_command_or_control_pressed()
    if not _enabled or (focused is OptionButton and focused.get_popup().visible):
        # Otherwise the island-wide Find shortcut replaces an unfinished rule.
        if shortcut: _app.consume()
        return
    if shortcut:
        if not event.echo: _start()
    elif event.keycode == KEY_ESCAPE and (_results.visible or _field.has_focus() or _back.visible):
        _return_to_category()
    elif event.keycode == KEY_DOWN and _field.has_focus() and _matches:
        _matches[0].grab_focus()
    elif focused is Button and focused in _matches and event.keycode in [KEY_UP,KEY_DOWN,KEY_HOME,KEY_END]:
        var last := _matches.size() - 1
        var index := _matches.find(focused)
        match event.keycode:
            KEY_UP: index -= 1
            KEY_DOWN: index = mini(index + 1,last)
            KEY_HOME: index = 0
            KEY_END: index = last
        if index < 0: _start()
        else: _matches[index].grab_focus()
    else:
        return
    _app.consume()


func clear() -> void:
    if not _field: return
    _expanded = false
    if _field.has_focus(): _field.release_focus()
    _field.text = ""
    if _results.visible: _find("")
    set_enabled(true)


func _find(query: String) -> void:
    _field.focus_next = NodePath()
    _matches.clear()
    U.clear(_results)
    var searching := not query.strip_edges().is_empty()
    if searching != _results.visible:
        if searching:
            _saved_scroll = _book.scroll.scroll_vertical
            _index.rows.clear()
            Index.Destinations.add_to(_index,_app)
        _book.body.visible = not searching
        _results.visible = searching
        _book.set_searching(searching)
        _fit()
        if _app.args.category == "system": _book.show_footer(not searching)
        _book.turn_page()
        if not searching: _restore_scroll(_app.args.category)
    if not searching: return
    _book.scroll.scroll_vertical = 0
    var hits := _index.find(query,"All")
    _summary.text = L10n.text("Search results · %d") % hits.size()
    _book.scroll.accessibility_name = _summary.text
    for row: Dictionary in hits:
        var id: String = row.destination if row.destination else row.category.capitalize()
        var result := MenuLayout.link(_results,"SettingsResult"+id,row.title,row.detail,row.symbol,_open.bind(row),
            row.destination == "EditKeybindings" and _app.feeds.nested)
        # A search must not expose a second way to operate private controls.
        result.set_meta(&"agent_private",true)
        _matches.append(result)
        if _matches.size() == 1:
            _field.focus_next = _field.get_path_to(result)
            result.focus_previous = result.get_path_to(_field)
    if not _matches: MenuLayout.hint(_results,L10n.text("No matching settings. Try another name."))


func _restore_scroll(category: String) -> void:
    # A short result list can still be setting the scrollbar's maximum.
    await get_tree().process_frame
    if is_inside_tree() and not _results.visible and _app.args.category == category:
        _book.scroll.scroll_vertical = _saved_scroll


func _open(row: Dictionary) -> void:
    _select.call(row.category)
    var target := _book.find_child(row.control,true,false) as Control if row.destination else null
    if not target or not target.is_visible_in_tree():
        _book.picker.grab_focus()
        return
    # For a bank of choices, land on the current choice instead of changing it.
    if target is Button and row.destination.ends_with("0"):
        for option in target.get_parent().get_children():
            var mark := option.get_node_or_null("ChoiceMark") as Control
            if mark and mark.visible: target = option
    if target.focus_mode == Control.FOCUS_ALL and not (target is Button and target.disabled):
        target.grab_focus()
        if row.has("effect"):
            _app.open("visual_effects",{"effect":row.effect})
            return
        if row.destination == "HudTab_widgets":
            _app.open("hud_shortcuts",{"corner":"widgets"})
            if _app.mode == "hud_shortcuts": _app.modules.options.shortcut_editor.focus_corner()
            return
        if row.link:
            target.pressed.emit()
            return
    else:
        _book.picker.grab_focus()
    # Wait until the destination has its final size before revealing it.
    await get_tree().process_frame
    if is_instance_valid(target) and target.is_visible_in_tree() and _book.scroll.is_ancestor_of(target):
        _book.reveal_control(target)
