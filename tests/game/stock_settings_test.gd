extends SceneTree
## Real config parsing and reloads, always isolated from personal profiles.
const Config := preload("res://config/game_config.gd")
const App := preload("res://runtime/island.gd")
const Appearance := preload("res://desktop/window_appearance.gd")
const Stock := preload("res://ui/settings/stock_data.gd")
const View := preload("res://ui/settings/stock_settings.gd")
const U := preload("res://ui/paint.gd")
var _failures := 0
var _checks := 0

class Fixture extends Node:
    var db := {"settings":{}}


func _initialize() -> void:
    _exercise.call_deferred()


func _check(ok: bool, why: String) -> void:
    _checks += 1
    if not ok:
        _failures += 1
        printerr("FAIL ",why)


func _exercise() -> void:
    var folder := OS.get_user_data_dir().path_join("stock-qa-%d" % Time.get_ticks_usec())
    DirAccess.make_dir_recursive_absolute(folder)
    var local := folder.path_join("game.local.toml")
    var file := FileAccess.open(local,FileAccess.WRITE)
    file.store_string("[world.ocean]\nwave_height = 1.4\n")
    file.close()
    OS.set_environment("NOOKEN_GAME_CONFIG_SOURCE",Config.MASTER)
    OS.set_environment("NOOKEN_GAME_CONFIG",local)
    var config := Config.new()
    config.use_profile(folder)
    root.add_child(config)
    var stock := Stock.new()
    stock.load_profile()
    print("Stock entries ",stock.fields.size()," variables ",stock.names.size())
    _check(not stock.problem,stock.problem)
    # Compare the editor's line-based index to the parsed TOML keys. The
    # bundled field count changes when palette entries move into shared roles.
    var expected := {}
    for layer: Array in Config.stock_sources():
        var sections: Dictionary = config.patch_sections(layer[1])
        for section: String in sections:
            for key: String in sections[section]:
                expected[section+"."+key] = sections[section][key]
    var indexed := {}
    for key: String in stock.fields: indexed[key] = stock.fields[key].initial
    _check(not expected.is_empty() and indexed==expected,"Every stock field and its initial value are indexed")
    _check(stock.names.size()>=250,"Color variables are indexed")
    var ocean: Dictionary = stock.fields["world.ocean.wave_speed"]
    var palette: Dictionary = stock.fields["ui.palette.shared.desktop.window_border"]
    var rgb: Dictionary = stock.fields["world.ocean.shallow_water"]
    var water: Dictionary = stock.fields["world.ocean.wave_height"]
    var choice: Dictionary = stock.fields["preferences.display.quality"]
    _check(ocean.kind=="number" and not ocean.desc.is_empty(),"Parser keeps types and adjacent help")
    _check(water.initial==1.0 and stock.value(water)==1.4,"Manual TOML wins")
    _check(choice.kind=="enum","Indexed enum type")
    _check(rgb.kind=="rgb","Linear color type")
    _check(stock.verify_number(ocean,"8.0",ocean.initial)!="","Out-of-range value rejected")
    var margin: Dictionary = stock.fields["ui.hud.top_shortcut_margin_right_px"]
    _check(margin.initial == -1 and margin.bounds == [-1.,128.],
        "HUD margins allow automatic spacing, zero and up to 128 UI pixels")
    _check(stock.resolved(palette,"$navigation_mark") is Color,"Variable resolves")
    var nav: Dictionary = stock.fields["ui.colors.navigation_mark"]
    _check(stock.resolved(nav,"$navigation_mark")==null,"Circular variable rejected")
    var ocean_name: Dictionary = stock.fields["ui.colors.navigation_selection"]
    stock.staged(ocean_name,"$navigation_mark")
    _check(stock.resolved(nav,"$navigation_selection")==null,"Indirect color loops are rejected")
    stock.staged(ocean,2.25)
    stock.staged(choice,2)
    stock.staged(rgb,[0.75,0.5,0.51])
    stock.staged(nav,"#ff00807f")
    stock.staged(palette,"$navigation_mark")
    _check(not FileAccess.file_exists(config.profile_patch),"Draft editing does not write a patch")
    var error := stock.apply_fields(stock.fields.keys())
    _check(not error,"Apply changes. "+error)
    config._poll(true)
    _check(Config.number("world.ocean","wave_speed",0.)==2.25,"Applied scalar reload")
    _check(Config.number("world.ocean","wave_height",0.)==1.4,"Manual patch remains in force")
    _check(Config.array("world.ocean","shallow_water",[])==[0.75,0.5,0.51],"Applied color channels")
    _check(Config.color_value(palette.section,palette.key,false,PackedStringArray(["ui.colors"]))==Color.html("#ff00807f"),"Applied RGBA reference reload")
    _check(Config.resolve_color("$navigation_selection",PackedStringArray(["ui.colors"]))==Color.html("#ff00807f"),"Named colors resolve nested references at runtime")
    config.use_profile(folder.path_join("unrelated"))
    _check(Config.number("world.ocean","wave_speed",0.)==1.0,"A separate island gets stock defaults")
    config.use_profile(folder)
    stock = Stock.new()
    stock.load_profile()
    _check(stock.value(ocean)==2.25,"Reopening reads the same saved values")
    stock.staged(ocean,ocean.initial)
    error = stock.apply_fields([ocean.path])
    _check(not error,"Reset a single field. "+error)
    config._poll(true)
    _check(Config.number("world.ocean","wave_speed",0.)==1.0,"Reset restores stock")
    _check(Config.integer(choice.section,choice.key,0)==2,"Reset preserves unrelated values")
    file = FileAccess.open(config.profile_patch,FileAccess.WRITE)
    file.store_string("# Hand-edited outside this session\n")
    file.close()
    stock.staged(ocean,2.)
    _check(not stock.apply_fields([ocean.path]).is_empty(),"External changes block overwriting")
    _check(FileAccess.get_file_as_string(config.profile_patch).begins_with("# Hand-edited"),"External contents preserved")
    file = FileAccess.open(config.profile_patch,FileAccess.WRITE)
    file.store_string(Stock.HEADER+"[world.ocean]\nshallow_water = []\n")
    file.close()
    stock = Stock.new()
    stock.load_profile()
    _check(not stock.problem.is_empty(),"Malformed saved color is never used as a triplet")
    DirAccess.remove_absolute(config.profile_patch)
    DirAccess.remove_absolute(local)
    config._poll(true)
    await _exercise_view(config)
    if FileAccess.file_exists(config.profile_patch): DirAccess.remove_absolute(config.profile_patch)
    config.free()
    DirAccess.remove_absolute(folder)
    if "--island" in OS.get_cmdline_user_args():
        await _exercise_island(folder.path_join("save"))
    print("Stock settings · %d checks, %d failures" % [_checks,_failures])
    quit(1 if _failures else 0)


## Run with -- --island to exercise the real System route and hot reload.
func _exercise_island(profile: String) -> void:
    var app := App.new()
    app.qa_path = profile
    root.add_child(app)
    await app.started
    _check(app.game_config.profile_patch==profile.path_join(Config.STOCK_PATCH),"Game uses the isolated stock patch")
    app.open("settings",{"category":"system"},false)
    await create_timer(.3).timeout
    var open := app.find_child("OpenStockSettings",true,false) as Button
    _check(open!=null,"System offers Stock settings")
    if open:
        open.pressed.emit()
        await create_timer(.3).timeout
        var search := app.find_child("StockSearch",true,false) as LineEdit
        _check(search!=null and app.mode=="stock_settings","Actual menu loads the stock editor")
        if search:
            _stage_hud_spacing(search)
            _type(search,"world.movement.walk_speed")
            _type(app.find_child("StockValue",true,false),"3.5")
            _type(search,"desktop.windows.show_shadow")
            app.find_child("StockToggle",true,false).pressed.emit()
            _check(is_equal_approx(app.stage.walking_speed(false),2.94) and not Appearance.settings().show_shadow,
                "The game keeps its current configuration during draft edits")
            app.find_child("StockApply",true,false).pressed.emit()
            await _wait_for_world(app,3.5,true)
            app.back()
            await create_timer(.3).timeout
            _check(app.mode=="settings" and app.args.get("category")=="system","Back returns to System")
            app.open("stock_settings",{"sections":["desktop.windows","desktop.layout"],"title":"Window appearance"})
            await create_timer(.3).timeout
            app.find_child("StockResetAll",true,false).pressed.emit()
            app.find_child("StockApply",true,false).pressed.emit()
            await _wait_for_world(app,3.5,false)
            app.close_all()
            await create_timer(.4).timeout
            _check_hud_spacing(app)
            app.open("stock_settings",{},false)
            await create_timer(.3).timeout
            app.find_child("StockResetAll",true,false).pressed.emit()
            app.find_child("StockApply",true,false).pressed.emit()
            await _wait_for_world(app,2.94,false)
            _check(Config.integer("ui.hud","top_shortcut_margin_right_px",-1)==-1,
                "Restore stock values returns shortcuts to the responsive margin")
    await app.shutdown()


func _stage_hud_spacing(search: LineEdit) -> void:
    _type(search,"HUD spacing")
    var page: View = search.get_parent().get_parent()
    var edits := {"top_shortcut_margin_right_px":60,"top_shortcut_margin_top_px":21,"top_shortcut_gap_px":7,
        "widget_margin_left_px":14,"widget_margin_bottom_px":51,"widget_gap_px":8,
        "bottom_shortcut_margin_right_px":41,"bottom_shortcut_margin_bottom_px":13,
        "bottom_shortcut_gap_px":4,"quickbar_margin_bottom_px":27,"quickbar_gap_px":23,
        "quickbar_dense_gap_px":0}
    _check(page._visible_rows.has("desktop.dock.edge_margin_px") and page._next.disabled,
        "One HUD spacing search includes the dock and shortcut rails")
    for key: String in edits:
        var row: Control = page._visible_rows.get("ui.hud."+key)
        if not row:
            _check(false,"Missing HUD spacing field "+key)
            return
        _type(row.find_child("StockValue",true,false),str(edits[key]))
    _check(Config.integer("ui.hud","top_shortcut_margin_right_px",-1)==-1,"Editing spacing leaves the HUD alone until Apply")


func _check_hud_spacing(app: App) -> void:
    var ui = app.ui
    var size: Vector2 = ui.play.size
    var settings: Rect2 = ui.settings_btn.get_global_rect()
    var top: Rect2 = ui.play_top.get_node("HudTop").get_global_rect()
    var bottom: Rect2 = ui.play_bottom.get_node("HudBottom").get_global_rect()
    var column: Rect2 = ui.widgets.get_global_rect()
    var browser: Rect2 = ui.shortcuts.button_for("browser").get_global_rect()
    var visor: Rect2 = ui.shortcuts.button_for("visor").get_global_rect()
    _check(size.x-settings.end.x==60 and settings.position.y==21 and top.position.y==21
        and settings.position.x-top.end.x==7 and visor.position.x-ui.pocket_btn.get_global_rect().end.x==7,
        "Top shortcuts share the Settings inset and gap")
    _check(column.position.x==14 and size.y-column.end.y==51,"Widget column has its own left and bottom padding")
    _check(size-bottom.end==Vector2(41,13) and ui.shortcuts.button_for("t3").global_position.x-browser.end.x==4,
        "Bottom shortcuts use their own margins and gap")
    _check(size.y-ui.quickbar.get_global_rect().end.y==27
        and ui.quick_slot(1).global_position.x-ui.quick_slot(0).get_global_rect().end.x==23,
        "Numbered pockets accept a larger gap and an independent bottom margin")
    app.db.change(app.db.pocket_resize(10))
    _check(ui.quickbar.get_child_count()==10 and ui.quickbar.get_theme_constant("separation")==0,
        "A full row of pockets can use a separate zero gap")


func _wait_for_world(app: App, speed: float, shadow: bool) -> void:
    var deadline := Time.get_ticks_msec()+5000
    # The config signal can arrive before a slow layout frame finishes.
    while not is_equal_approx(app.stage.walking_speed(false),speed) or Appearance.settings().show_shadow!=shadow:
        if Time.get_ticks_msec()>=deadline:
            _check(false,"The game should have walk speed %s and show shadow %s" % [speed,shadow])
            return
        await process_frame
    _check(true,"Applied settings reach the game")


func _exercise_view(config: Config) -> void:
    root.theme = U.theme()
    var backdrop := U.fill(U.panel(root,U.PAPER,0))
    var game := Fixture.new()
    root.add_child(game)
    var page := View.new()
    root.add_child(page)
    page.size = Vector2(630,600)
    page.position = Vector2.ONE*U.px(U.XL)
    var args := {}
    page.setup(game,args)
    await process_frame
    await process_frame
    var search := page.find_child("StockSearch",true,false) as LineEdit
    _check(search != null and page._filtered.size()==page._paths.size(),"Editor starts with all fields")
    _check(page._visible_rows.size()==View.PAGE,"Only one page built at a time")
    await _capture(page,"first")
    page._next.pressed.emit()
    _check(page._page==1,"Page navigation")
    _type(search,"world.ocean.")
    await process_frame
    await _capture(page,"ocean")
    _check(page._filtered.size()>=6,"Live ocean search")
    var speed := page._visible_rows["world.ocean.wave_speed"].find_child("StockValue",true,false) as LineEdit
    _type(speed,"5")
    _check(page._apply.disabled and not page._errors.is_empty(),"Range validation")
    _type(speed,"2.6")
    _check(not page._apply.disabled,"Numeric edit ready")
    var toggle := page.find_child("StockToggle",true,false) as Button
    toggle.pressed.emit()
    _check(page._data.draft.get("world.ocean.harbour_reflections")==false,"Toggling edits the draft")
    var swatch := page.find_child("ColorSwatch",true,false) as Button
    page._scroll.ensure_control_visible(swatch)
    await process_frame
    var list_height := page._rows.size.y
    var offset := page._scroll.scroll_vertical
    var trigger := swatch.get_global_rect()
    swatch.pressed.emit()
    for i in 4: await process_frame
    _check(not page._rows.is_ancestor_of(page._palette) and page._rows.size.y==list_height
        and page._scroll.scroll_vertical==offset and trigger==swatch.get_global_rect(),
        "Opening the picker preserves row geometry and scroll position")
    _check(root.get_visible_rect().encloses(page._palette.get_global_rect()),"Color controls stay inside the viewport")
    var hex := page.find_child("ColorHex",true,false) as LineEdit
    _check(hex != null and page.find_child("Alpha",true,false)==null,"RGB uses three components")
    _type(hex,"#80eeff")
    page.find_child("ColorApply",true,false).pressed.emit()
    await process_frame
    _check(is_equal_approx(float(page.find_child("ChannelR",true,false).text),.21586),"Picker converts display color to linear RGB")
    _type(search,"preferences.display.quality")
    var picker := page.find_child("StockChoice_preferences_display_quality",true,false) as OptionButton
    picker.item_selected.emit(3)
    _check(page._data.draft.get("preferences.display.quality")==2,"Numeric enum keeps its stored index")
    _type(search,"ui.colors.navigation_selection")
    page.find_child("ColorSwatch",true,false).pressed.emit()
    await process_frame
    var alpha := page.find_child("Alpha",true,false) as HSlider
    alpha.value = 127
    await _capture(page,"alpha")
    var picked := page.find_child("ColorHex",true,false) as LineEdit
    _check(picked.text.ends_with("7f"),"Transparency bytes stay in the literal")
    page.find_child("ColorApply",true,false).pressed.emit()
    _type(search,"desktop.windows.border_color")
    var color := page.find_child("StockValue",true,false) as LineEdit
    var before_variable := color.text
    color.grab_focus()
    color.edit()
    await process_frame
    var body_height := page._rows.size.y
    _press(KEY_4,36)
    await process_frame
    _check(color.text=="$" and page._suggestions!=null,"Typing $ opens variable suggestions, saw "+color.text)
    _check(not page._rows.is_ancestor_of(page._suggestions) and page._rows.size.y==body_height,
        "Variable suggestions float above the list")
    var suggestion := page._suggestions.get_child(0) as Button
    var chip := suggestion.icon.get_image()
    _check(chip.get_pixel(0,0).a==0 and chip.get_pixel(chip.get_width()/2,chip.get_height()/2).a>0,
        "Color variable previews are circular")
    _press(KEY_DOWN)
    _check(page._highlight==1,"Keyboard can move through suggestions")
    _press(KEY_ESCAPE)
    _check(page._suggestions==null and color.text==before_variable,"Escape backs out of a partial variable")
    _type(color,"$navigation_")
    _check(page._suggestions and page._suggestions.get_child_count()>0,"Variable autocomplete")
    await _capture(page,"autocomplete")
    _press(KEY_ENTER)
    _check(color.text.begins_with("$navigation_") and page._suggestions==null and not page._apply.disabled,"Pick a suggested variable")
    await process_frame
    var undo := page.find_child("ResetField",true,false)
    var label := undo.get_parent().get_child(0) as Label
    var label_end := label.global_position.x + label.get_theme_font("font").get_string_size(
        label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,label.get_theme_font_size("font")).x
    _check(absf(undo.global_position.x-label_end)<=U.px(U.MD),"Restore sits next to the field name")
    _type(search,"preferences.hud_shortcuts.top")
    page.find_child("StockAdd",true,false).pressed.emit()
    _check(page._data.draft["preferences.hud_shortcuts.top"].size()==4,"List items can be added")
    _type(search,"preferences.agents.agent_characters")
    page.find_child("EditAgentRules",true,false).pressed.emit()
    page.free()
    page = View.new()
    root.add_child(page)
    page.size = Vector2(630,600)
    page.position = Vector2.ONE*U.px(U.XL)
    page.setup(game,args)
    await process_frame
    await process_frame
    search = page.find_child("StockSearch",true,false)
    _check(search.text=="preferences.agents.agent_characters" and page.find_child("EditAgentRules",true,false).has_focus(),"Back restores search, draft and rule button")
    _type(search,"world.ocean.")
    _check(not FileAccess.file_exists(config.profile_patch),"Navigation and editing do not auto-save")
    page._apply.pressed.emit()
    _check(FileAccess.file_exists(config.profile_patch),"Apply writes the local profile")
    _check(not page._data.applied.has("preferences.hud_shortcuts.top"),"An empty Add item editor does not save an empty shortcut")
    config._poll(true)
    _check(Config.number("world.ocean","wave_speed",0.)==2.6,"Applied controls update actual config")
    _type(search,"world.ocean.wave_speed")
    var restore := page.find_child("ResetField",true,false) as Button
    _check(restore.visible,"A saved non-default value can be restored")
    restore.pressed.emit()
    _check(not page.find_child("ResetField",true,false).visible and not page._apply.disabled,
        "Restoring a saved value hides the icon immediately and leaves Apply enabled")
    _type(search,"world.ocean.harbour_reflections")
    page.find_child("StockToggle",true,false).pressed.emit()
    _check(not page.find_child("ResetField",true,false).visible and not page._apply.disabled,
        "Returning a saved toggle to its default hides the icon before Apply")
    page._reset.pressed.emit()
    _check(page._reset.disabled and not page._apply.disabled,"Restored defaults can still be applied")
    page._apply.pressed.emit()
    config._poll(true)
    _check(Config.number("world.ocean","wave_speed",0.)==1.,"Reset all restores defaults after Apply")
    var legacy := FileAccess.open(config.profile_patch,FileAccess.WRITE)
    legacy.store_string(Stock.HEADER+"[world.ocean]\nwave_speed = 1.0\n")
    legacy.close()
    page._load(true)
    _type(search,"world.ocean.wave_speed")
    _check(not page.find_child("ResetField",true,false).visible and page._reset.disabled,
        "A saved override equal to the factory value does not offer a restore action")
    _type(page.find_child("StockValue",true,false),"3.0")
    var external := FileAccess.open(config.paths[-1],FileAccess.WRITE)
    external.store_string("[world.ocean]\nwave_speed = 2.75\n")
    external.close()
    page._apply.pressed.emit()
    _check(page._reload.visible and "Reload" in page._status.text,"External manual edits block stale Apply")
    page._reload.pressed.emit()
    _check(not page._reload.visible and page._apply.disabled and not page.find_child("StockValue",true,false),
        "Reload keeps manually managed values read only")
    DirAccess.remove_absolute(config.paths[-1])
    page._load(true)
    for theme in ["dark","light"]:
        U.apply_theme(theme)
        for width in [380,630]:
            for q in ["world.ocean.","ui.colors.navigation_selection","preferences.display.","desktop.layout.","media.playback.rates","preferences.hud_shortcuts.","preferences.hud_widgets.","HUD spacing"]:
                page.size = Vector2(width,360)
                _type(search,q)
                await process_frame
                await process_frame
                var required := page.get_combined_minimum_size()
                _check(required.x<=width and required.y<=360,
                    "Layout fits %s %s %s (required %s, actual %s)" % [theme,width,q,required,page.size])
                _check(page._rows.size.x<=page._scroll.size.x,"No scrolling overflow for %s %s (%s in %s)" % [width,q,page._rows.size.x,page._scroll.size.x])
                if q=="world.ocean." and width==380: await _capture(page,"small-"+theme)
                if q=="ui.colors.navigation_selection":
                    page.find_child("ColorSwatch",true,false).pressed.emit()
                    await process_frame
                    await process_frame
                    _check(page.get_combined_minimum_size().x<=width,"Open color picker fits %s" % width)
                    if width==380: await _capture(page,"picker-"+theme)
                    _press(KEY_ESCAPE)
                    _check(page._palette==null,"Escape dismisses the color picker")
    if "--all-fields" in OS.get_cmdline_user_args():
        for width in [380,630]:
            _type(search,"")
            page.size = Vector2(width,360)
            var rendered := 0
            while true:
                await process_frame
                await process_frame
                rendered += page._visible_rows.size()
                _check(page.get_combined_minimum_size().x<=width,"Page %d fits %d px" % [page._page,width])
                if page._next.disabled: break
                page._next.pressed.emit()
            _check(rendered==page._paths.size(),"Every setting renders at %d px" % width)
    page.free()
    backdrop.free()
    game.free()
    await process_frame


func _type(field: LineEdit, value: String) -> void:
    field.text = value
    field.text_changed.emit(value)


func _press(code: Key, unicode := 0) -> void:
    var event := InputEventKey.new()
    event.keycode = code
    event.unicode = unicode
    event.pressed = true
    root.push_input(event,true)
    event.pressed = false
    root.push_input(event,true)


func _capture(page: Control, id: String) -> void:
    if DisplayServer.get_name()=="headless" or not "--capture-reference" in OS.get_cmdline_user_args(): return
    await create_timer(.35).timeout
    await RenderingServer.frame_post_draw
    var rect := Rect2i(root.get_final_transform()*page.get_global_rect()).grow(U.px(U.XS))
    var shot := root.get_texture().get_image().get_region(rect)
    var out := ProjectSettings.globalize_path("res://../target/qa-stock").simplify_path()
    DirAccess.make_dir_recursive_absolute(out)
    shot.save_png(out.path_join(id+".png"))
