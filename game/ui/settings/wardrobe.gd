extends RefCounted
## One separately lit player in a transparent 3D viewport. Edits stay local
## until the player applies them. The island actor keeps its pose and attachments.
const U = preload("res://ui/paint.gd")
const Layout = preload("res://ui/menu_layout.gd")
const Config = preload("res://config/game_config.gd")
const Actor = preload("res://world/people/actor.gd")
const PlayerCharacters := preload("res://plugins/host/player_characters.gd")
const NAMES := {
    "outfit": Actor.STYLE_NAMES, "hat": Actor.HAT_NAMES,
    "hair": Actor.HAIR_NAMES, "skin": Actor.SKIN_NAMES
}
const TAGS := {"outfit": "Outfit", "hat": "Headwear", "hair": "Hair", "skin": "Skin tone"}
const CARD_BG := &"wardrobe.portrait_card"
const SWATCHES := {
    "hair": [
        [U.FOG, &"wardrobe.swatches.hair_chestnut", &"wardrobe.swatches.hair_espresso", &"wardrobe.swatches.hair_strawberry", &"wardrobe.swatches.hair_honey", &"wardrobe.swatches.hair_midnight", &"wardrobe.swatches.hair_ash", &"wardrobe.swatches.hair_lilac"],
        [U.PINE, &"wardrobe.swatches.hair_chestnut_check", &"wardrobe.swatches.hair_espresso_check", &"wardrobe.swatches.hair_strawberry_check", &"wardrobe.swatches.hair_honey_check", &"wardrobe.swatches.hair_midnight_check", &"wardrobe.swatches.hair_ash_check", &"wardrobe.swatches.hair_lilac_check"],
    ],
    "skin": [
        [U.FOG, &"wardrobe.swatches.skin_pearl", &"wardrobe.swatches.skin_peach", &"wardrobe.swatches.skin_warm", &"wardrobe.swatches.skin_caramel", &"wardrobe.swatches.skin_umber", &"wardrobe.swatches.skin_cocoa"],
        [U.PINE, &"wardrobe.swatches.skin_pearl_check", &"wardrobe.swatches.skin_peach_check", &"wardrobe.swatches.skin_warm_check", &"wardrobe.swatches.skin_caramel_check", &"wardrobe.swatches.skin_umber_check", &"wardrobe.swatches.skin_cocoa_check"],
    ],
}

var app
var draft := {}
var model: Actor
var view: Camera3D
var _buttons := {}
var _labels := {}
var _textures := {}
var _turn := 0.
var _pose := 0.
var _zoom := false
var _zoom_button: Button
var _preview_action := ""
var _preview_seconds := 0.
var _character_picker: OptionButton
var _character_row: VBoxContainer
var _portrait_card: Control
var _style_choices: Control
var _match_button: Button
var _wear: Button


func draw(controller, parent: Control) -> void:
    app = controller
    _labels.clear()
    _buttons.clear()
    if not app.args.has("look"):
        var initial := {}
        for key in NAMES:
            initial[key] = posmod(int(Config.preferred(app.db.settings,"preferences.appearance",key,0)), NAMES[key].size())
        initial.character = app.args.get("character", app.plugins.player_characters.current)
        app.args.look = initial
    draft = app.args.look
    _character_row = U.col(parent, U.XS)
    U.txt(_character_row, L10n.text("Character"), U.BODY, U.INK, U.HEAVY)
    _character_picker = U.dropdown(_character_row, L10n.text("Character"))
    _character_picker.name = "PlayerCharacter"
    _character_picker.item_selected.connect(_pick_character)
    var body := BoxContainer.new()
    U.attach(parent, body)
    U.separation(body, U.MD)
    U.stretch(body, true)
    var fit := func():
        body.vertical = body.size.x < U.px(U.PICKER) + U.px(U.LIMIT) + U.px(U.XXL)
    body.resized.connect(fit)
    U.watch_palette(body, fit)
    _portrait(body)
    _style_choices = U.sheet(body, U.FACE, U.R_GROUP, U.MD, U.MD)
    U.stretch(_style_choices, true)
    var sections := U.col(_style_choices, U.MD)
    for key in NAMES:
        var group := U.col(sections, U.XS)
        group.size_flags_vertical = U.H
        var title := U.row(group, U.XS)
        U.txt(title, TAGS[key], U.BODY, U.INK, U.HEAVY)
        _labels[key] = U.trim(U.txt(title, "", U.SMALL, U.PINE, U.STRONG, HORIZONTAL_ALIGNMENT_RIGHT))
        var minimum := U.SHORT if key == "outfit" else (U.LARGE if key == "hat" else U.COMPACT)
        var row := Layout.tiles(group, NAMES[key].size(), minimum, U.SNUG)
        _buttons[key] = []
        for index in NAMES[key].size():
            var button := _sample(row, key, index)
            _buttons[key].append(button)
    var wearables := Layout.flow(parent)
    app.plugins.call_hook(&"wardrobe_controls", [self, wearables, draft])
    wearables.visible = wearables.get_child_count() > 0
    var bottom := Layout.flow(parent)
    _match_button = U.button(bottom, L10n.text("Match outfit"), _match, U.FACE, U.INK, "undo")
    _match_button.tooltip_text = L10n.text("Use this outfit’s original hat, hair and skin tone")
    _match_button.name = "Match"
    U.button(bottom, L10n.text("Cancel"), app.back, U.CANCEL_FILL, U.ACTIVE_INK).name = "DiscardLook"
    _wear = U.button(bottom, L10n.text("Wear it"), _apply, U.ACTIVE, U.ACTIVE_INK, "check")
    U.stretch(_wear).name = "Wear"
    refresh_characters(app.args.has("character"))
    refresh_preview()


func refresh_characters(show_error := false) -> void:
    if not is_instance_valid(_character_picker) or not _character_picker.is_inside_tree() or app.mode != "style":
        return
    var roster = app.plugins.player_characters
    var entries: Array[Dictionary] = roster.available()
    _character_row.visible = not entries.is_empty()
    _character_picker.clear()
    _character_picker.add_item(L10n.text("Kitt"))
    _character_picker.set_item_metadata(0, "")
    for entry: Dictionary in entries:
        var index := _character_picker.item_count
        _character_picker.add_item(entry.name if entry.name == entry.package else "%s · %s" % [entry.name, entry.package])
        _character_picker.set_item_metadata(index, entry.id)
        _character_picker.set_item_tooltip(index, entry.id)
    var choice: Dictionary = roster.resolve(draft.character)
    if choice.has("error"):
        if show_error: app.toast(choice.error, "help")
        choice = roster.resolve(roster.current)
    _preview_character(choice)


func _pick_character(index: int) -> void:
    var roster = app.plugins.player_characters
    var choice: Dictionary = roster.resolve(_character_picker.get_item_metadata(index))
    if choice.has("error"):
        app.toast(choice.error, "help")
        choice = roster.resolve(draft.character)
        if choice.has("error"): choice = roster.resolve(roster.current)
    _preview_character(choice)


func _preview_character(choice: Dictionary) -> void:
    draft.character = choice.id
    for index in _character_picker.item_count:
        if _character_picker.get_item_metadata(index) == choice.id:
            _character_picker.select(index)
            break
    model.set_playable_model(choice.model)
    var kitt: bool = choice.id.is_empty()
    _portrait_card.size_flags_horizontal = Control.SIZE_FILL if kitt else U.H
    _portrait_card.size_flags_vertical = _portrait_card.size_flags_horizontal
    _style_choices.visible = kitt
    _match_button.visible = kitt
    _wear.text = L10n.text("Wear it") if kitt else L10n.text("Play as character")
    _wear.accessibility_name = _wear.text if kitt else L10n.text("Play as ") + choice.name


func style_accessory(button: Button) -> void:
    button.toggle_mode = true
    U.font_color(button, U.ACTIVE_INK, &"font_pressed_color")
    U.font_color(button, U.ACTIVE_INK, &"font_hover_pressed_color")
    var normal := button.get_theme_stylebox("normal") as U.Surface
    var selected := U.plate(U.ACTIVE, normal.radius, normal.horizontal, normal.vertical, 0, U.ACTIVE_OUTLINE, U.RULE)
    button.add_theme_stylebox_override("pressed", selected)
    button.add_theme_stylebox_override("hover_pressed", selected)


func _portrait(parent: Control) -> void:
    var card := U.sheet(parent, CARD_BG, U.R_GROUP, 0, 0)
    _portrait_card = card
    U.min_width(card, U.PICKER)
    var stack := U.col(card, 0)
    var window := U.layer(stack)
    window.name = "Portrait"
    window.mouse_filter = Control.MOUSE_FILTER_STOP
    window.mouse_default_cursor_shape = Control.CURSOR_DRAG
    window.gui_input.connect(_gesture)
    window.clip_contents = true
    U.min_height(window, U.TILE_XL)
    U.stretch(window, true)
    var sky := U.texture(window,null,0)
    U.bind_appearance(sky,^"texture",_art.bind("backdrop",0))
    U.fill(sky)
    var viewport := SubViewport.new()
    viewport.own_world_3d = true
    viewport.transparent_bg = true
    viewport.size = Vector2i(728, 820)
    viewport.msaa_3d = Viewport.MSAA_4X
    viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
    viewport.handle_input_locally = false
    window.add_child(viewport)
    view = Camera3D.new()
    viewport.add_child(view)
    view.projection = Camera3D.PROJECTION_ORTHOGONAL
    view.current = true
    view.size = 2.09
    view.position = Vector3(0., 1.94, 5.6)
    view.look_at(Vector3(0., .873, 0.))
    var world := WorldEnvironment.new()
    var env := Environment.new()
    env.background_mode = Environment.BG_COLOR
    env.background_color = Color.TRANSPARENT
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    U.bind_color(env,^"ambient_light_color",&"wardrobe.ambient_light")
    env.ambient_light_energy = .71
    env.tonemap_mode = Environment.TONE_MAPPER_ACES
    env.tonemap_exposure = .827
    env.tonemap_white = 5.
    world.environment = env
    viewport.add_child(world)
    for source in [[Vector3(-44.,-31.,0.),&"wardrobe.key_light",1.28],[Vector3(-24.,147.,0.),&"wardrobe.fill_light",.47]]:
        var sun := DirectionalLight3D.new()
        viewport.add_child(sun)
        sun.rotation_degrees = source[0]
        U.bind_color(sun,^"light_color",source[1])
        sun.light_energy = source[2]
    model = Actor.new()
    viewport.add_child(model)
    model.setup("player", draft.outfit)
    _turn = -.19
    model.rotation.y = _turn
    app.Props.shade(model, 1.11, .85, .006)
    var drawing := U.texture(window, viewport.get_texture(), 0)
    U.fill(drawing)
    _zoom = false
    _zoom_button = U.round_btn(window, "find", L10n.text("Look closer"), _zoom_in, U.TOOL, U.FACE, U.PINE)
    _zoom_button.name = "PortraitZoom"
    U.anchor(_zoom_button, Control.PRESET_TOP_RIGHT, Vector2.ZERO, Vector2(-U.px(U.MD), U.px(U.MD)))
    var bar := U.row(U.pad(stack, U.SM, U.SM), U.SNUG, BoxContainer.ALIGNMENT_CENTER)
    U.round_btn(bar, "left", L10n.text("Turn left"), _spin.bind(-1.), U.COMPACT, U.FACE, U.PINE).name = "TurnLeft"
    U.trim(U.txt(bar, L10n.text("Drag to turn"), U.CAPTION, U.INK, U.STRONG, HORIZONTAL_ALIGNMENT_CENTER))
    U.round_btn(bar, "right", L10n.text("Turn right"), _spin.bind(1.), U.COMPACT, U.FACE, U.PINE).name = "TurnRight"
    _pose = 1.06
    _preview_seconds = 0.


func _spin(direction: float) -> void:
    _turn += direction * PI * .5


func _zoom_in() -> void:
    _zoom = not _zoom
    U.glyph_icon(_zoom_button,"minus" if _zoom else "find",U.PINE)
    _zoom_button.tooltip_text = L10n.text("View outfit") if _zoom else L10n.text("Look closer")
    _zoom_button.accessibility_name = _zoom_button.tooltip_text


func _gesture(event: InputEvent) -> void:
    if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
        _turn += event.relative.x * .018
    elif event is InputEventMouseButton and event.pressed:
        if event.button_index == MOUSE_BUTTON_WHEEL_UP and not _zoom:
            _zoom_in()
        elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and _zoom:
            _zoom_in()


func animate(dt: float) -> void:
    if not is_instance_valid(model) or not model.is_inside_tree():
        return
    var rate := 1. - exp(-14.7 * dt)
    _pose = maxf(0., _pose - dt)
    model.rotation.y = lerp_angle(model.rotation.y, _turn, rate)
    _preview_seconds = maxf(0., _preview_seconds - dt)
    model.pose(0., _preview_action if _preview_seconds > 0. else ("wave" if _pose > 0. else ""), dt)
    view.size = lerpf(view.size, 1.297 if _zoom else 2.09, rate)
    view.position.y = lerpf(view.position.y, 2.234 if _zoom else 1.94, rate)


func _sample(parent: Control, key: String, index: int) -> Button:
    var compact := key in ["hair", "skin"]
    var height := U.COMPACT if compact else (U.ROW_LG if key == "outfit" else U.HERO)
    var c := U.button(parent, "", _pick.bind(key, index), U.FACE, U.INK, "", height, 0)
    c.tooltip_text = NAMES[key][index] if index or key == "outfit" else L10n.text("Match the outfit")
    c.name = key + str(index)
    U.stretch(c)
    if not compact:
        var col := U.col(c, 0, BoxContainer.ALIGNMENT_CENTER)
        U.fill(col, U.XXS)
        var icon := U.texture(col,null,U.ICON_HERO if key == "outfit" else U.ICON_FEATURE)
        U.bind_appearance(icon,^"texture",_art.bind(key,index))
        icon.size_flags_horizontal = U.MID
        if key == "outfit":
            U.trim(U.txt(col, NAMES[key][index], U.CAPTION, U.INK, U.HEAVY, HORIZONTAL_ALIGNMENT_CENTER)).name = "OutfitName"
    return c


func _paint(c: Button, key: String, index: int) -> void:
    var selected: bool = draft[key] == index
    c.accessibility_name = TAGS[key] + ", " + c.tooltip_text + (L10n.text(", selected") if selected else "")
    if SWATCHES.has(key):
        var paints: Array = SWATCHES[key]
        var fill: StringName = paints[0][index]
        if not index: U.glyph_icon(c,"spark",U.PINE,true)
        elif selected: U.glyph_icon(c,"check",paints[1][index])
        else: c.icon = null
        U.icon_width(c, U.ICON_MD)
        var edge := &"wardrobe.hair_and_skin_selected_border" if selected else U.CONTROL_OUTLINE
        c.add_theme_stylebox_override("normal",U.plate(fill,U.R_CARD,0,0,0,edge,U.RULE))
        c.add_theme_stylebox_override("hover",U.plate(fill,U.R_CARD,0,0,0,&"wardrobe.hair_and_skin_hover_border",U.RULE))
        c.add_theme_stylebox_override("pressed",U.plate(fill,U.R_CARD,0,0,0,&"wardrobe.hair_and_skin_pressed_border",U.RULE))
        return

    U.style_shortcut(c, selected, U.R_CONTROL)
    if key == "outfit":
        U.font_color(c.find_child("OutfitName", true, false), U.ACTIVE_INK if selected else U.INK)


func _pick(key: String, index: int) -> void:
    draft[key] = index
    refresh_preview()


func _match() -> void:
    for key in ["skin", "hat", "hair"]:
        draft[key] = 0
    refresh_preview()


func preview_pose(action: String, seconds: float) -> void:
    _preview_action = action
    _preview_seconds = seconds


func refresh_preview() -> void:
    for key in NAMES:
        _labels[key].text = NAMES[key][draft[key]]
        for index in _buttons[key].size():
            _paint(_buttons[key][index], key, index)
    if draft.outfit != model.style:
        model.set_style(draft.outfit)
    model.set_features(draft.hair, draft.skin, draft.hat)
    app.plugins.call_hook(&"wardrobe_preview",[model,draft])


func _apply() -> void:
    var roster = app.plugins.player_characters
    var choice: Dictionary = roster.resolve(draft.character)
    if choice.has("error"):
        app.toast(choice.error, "help")
        refresh_characters()
        return
    var previous: Dictionary = app.db.settings.duplicate()
    if choice.id.is_empty():
        for key in NAMES:
            app.db.settings[key] = draft[key]
    if roster.current != choice.id:
        if choice.id.is_empty(): app.db.settings.erase(PlayerCharacters.PREFERENCE)
        else: app.db.settings[PlayerCharacters.PREFERENCE] = choice.id
        if not app.db.remember():
            app.db.settings = previous
            app.toast(L10n.text("Couldn’t save the character choice."), "help")
            return
        roster.sync()
    app.stage.features(true)
    app.plugins.call_hook(&"wardrobe_apply",[draft])
    app.db.remember()
    app.close_all()
    app.sound.cue("success")
    var message: String = L10n.text("Wearing ") + NAMES.outfit[app.stage.player.style] if choice.id.is_empty() else L10n.text("Playing as ") + choice.name
    app.toast(message, "check")


# Each sticker remembers the last painted SVG so palette edits can rebuild its texture.
const BACKDROP_PAINT := [
    &"wardrobe.stickers.backdrop_sky",
    &"wardrobe.stickers.backdrop_ground",
    &"wardrobe.stickers.backdrop_clouds",
    &"wardrobe.stickers.backdrop_big_sparkles",
    &"wardrobe.stickers.backdrop_little_sparkles",
]
const OUTFIT_PAINT := [
    [&"wardrobe.stickers.shirt_citrus_post_shadow", &"wardrobe.stickers.shirt_citrus_post_fabric", &"wardrobe.stickers.shirt_citrus_post_seams", &"wardrobe.stickers.shirt_citrus_post_collar", &"wardrobe.stickers.shirt_citrus_post_badge"],
    [&"wardrobe.stickers.shirt_blueberry_shadow", &"wardrobe.stickers.shirt_blueberry_fabric", &"wardrobe.stickers.shirt_blueberry_seams", &"wardrobe.stickers.shirt_blueberry_collar", &"wardrobe.stickers.shirt_blueberry_badge"],
    [&"wardrobe.stickers.shirt_lemon_soda_shadow", &"wardrobe.stickers.shirt_lemon_soda_fabric", &"wardrobe.stickers.shirt_lemon_soda_seams", &"wardrobe.stickers.shirt_lemon_soda_collar", &"wardrobe.stickers.shirt_lemon_soda_badge"],
    [&"wardrobe.stickers.shirt_tidepool_shadow", &"wardrobe.stickers.shirt_tidepool_fabric", &"wardrobe.stickers.shirt_tidepool_seams", &"wardrobe.stickers.shirt_tidepool_collar", &"wardrobe.stickers.shirt_tidepool_badge"],
]
const HAT_PAINT := [
    [&"wardrobe.stickers.hat_auto_star", &"wardrobe.stickers.hat_auto_spark"],
    [&"wardrobe.stickers.hat_post_cap_cloth", &"wardrobe.stickers.hat_post_cap_brim", &"wardrobe.stickers.hat_post_cap_patch", &"wardrobe.stickers.hat_post_cap_stitch"],
    [&"wardrobe.stickers.hat_buns_hair", &"wardrobe.stickers.hat_buns_ties"],
    [&"wardrobe.stickers.hat_sprout_leaf", &"wardrobe.stickers.hat_sprout_leaf_light"],
    [&"wardrobe.stickers.hat_sun_hat_brim", &"wardrobe.stickers.hat_sun_hat_crown", &"wardrobe.stickers.hat_sun_hat_ribbon"],
    [&"wardrobe.stickers.hat_natural_hair", &"wardrobe.stickers.hat_natural_highlight"],
]
const BACKDROP := """
    <circle cx="175" cy="174" r="153" fill="%s"/>
    <path d="M24 198 Q80 168 183 189 T326 182 Q310 312 175 328 Q43 316 24 198" fill="%s"/>
    <path d="M19 184h38m218 3h51M60 160h23m181-7h21" stroke="%s" stroke-linecap="round" stroke-width="5"/>
    <path d="M55 68q3 17 16 17q-13 2-16 17q-2-15-15-17q14 0 15-17M295 218q2 17 15 17q-13 1-15 17q-2-15-16-17q14-1 16-17" fill="%s"/>
    <path d="M41 115q1 8 8 8q-7 1-8 8q-1-7-8-8q7-1 8-8M284 67q2 13 13 14q-11 1-13 14q-2-12-13-14q10-2 13-14" fill="%s"/>
"""
const SHIRT := """
    <path d="M22 7Q36 1 50 7L67 19Q69 22 66 26L58 36Q55 38 52 35L49 32V52Q49 57 45 57H26Q22 57 22 52V32L19 35Q16 38 13 35L5 25Q3 21 6 18Z" fill="%s"/>
    <path d="M22 7Q36 1 50 7L66 18Q68 20 65 24L58 32Q55 34 52 32L49 28V49Q49 52 45 52H26Q22 52 22 49V28L19 32Q16 34 13 31L6 22Q4 19 7 17Z" fill="%s"/>
    <path d="M25 6Q35 1 47 6C48 20 24 20 25 6Z" fill="%s"/>
    <path d="M28 5Q36 2 44 5C43 13 29 13 28 5Z" fill="%s"/>
    <path d="M8 25l8-7m47 7l-8-7M35 18v32" stroke="%s" stroke-width="3" stroke-linecap="round"/>
    <rect x="38" y="22" rx="2" width="9" height="7" fill="%s"/>
    """
const HATS := [
        '<path d="M36 5Q38 27 60 31Q39 34 36 57Q33 34 12 31Q32 28 36 5" fill="%s"/><circle cx="58" cy="11" r="5" fill="%s"/>',
        '<path d="M12 41Q9 8 36 8Q63 8 60 42" fill="%s"/><path d="M17 37Q36 31 55 37Q76 54 36 54Q-4 54 17 37" fill="%s"/><circle cx="36" cy="24" r="9" fill="%s"/><path d="M31 20q9 0 10 8q-9 1-10-8" fill="%s"/>',
        '<g fill="%s"><circle cx="16" cy="20" r="14"/><circle cx="56" cy="20" r="14"/><path d="M11 53Q9 16 36 16Q63 16 61 53Q37 46 11 53"/></g><g fill="%s"><circle cx="23" cy="27" r="5"/><circle cx="49" cy="27" r="5"/></g>',
        '<path d="M36 49Q16 21 6 15Q34 12 36 36Q44 7 67 13Q57 36 39 36L38 50Z" fill="%s"/><path d="M36 40Q13 33 6 15Q29 15 36 40" fill="%s"/>',
        '<ellipse cx="36" cy="42" rx="35" ry="13" fill="%s"/><path d="M13 40Q17 8 36 8Q55 8 59 40Q37 49 13 40" fill="%s"/><path d="M14 33Q36 41 58 33L59 41Q36 49 13 41" fill="%s"/>',
        '<path d="M11 51Q6 10 36 10Q66 10 61 51L53 39L50 45L43 33L37 41L29 32Q24 42 11 51" fill="%s"/><path d="M21 26Q25 19 32 18" fill="none" stroke="%s" stroke-width="5" stroke-linecap="round"/>'
]


func _art(key: String, index: int) -> Texture2D:
    var tag := key + str(index)
    var colors := []
    var paints: Array = BACKDROP_PAINT
    if key == "outfit": paints = OUTFIT_PAINT[index]
    elif key == "hat": paints = HAT_PAINT[index]
    for paint: StringName in paints:
        colors.append(U.svg_color(paint))
    var previous: Array = _textures.get(tag,[])
    if not previous.is_empty() and previous[0] == colors: return previous[1]

    var parts := ""
    var width := 192
    var bounds := "0 0 72 62"
    match key:
        "outfit": parts = SHIRT % [colors[0],colors[1],colors[3],colors[0],colors[2],colors[4]]
        "hat": parts = HATS[index] % colors
        _:
            bounds = "0 0 350 350"
            width = 700
            parts = BACKDROP % colors
    var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="%s">%s</svg>' % [width,width,bounds,parts]
    var img := Image.new()
    if img.load_svg_from_string(svg) != OK: return U.glyph_texture("spark",U.PINE)
    img.fix_alpha_edges()
    img.generate_mipmaps()
    var texture := ImageTexture.create_from_image(img)
    _textures[tag] = [colors,texture]
    return texture
