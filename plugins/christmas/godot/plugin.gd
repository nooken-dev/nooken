extends Node
## The manager owns the collection. The island owns every placed object.
const Kit := preload("res://plugins/external/christmas/kit.gd")
const U := preload("res://ui/paint.gd")
const Config := preload("res://config/game_config.gd")
const SEARCH := {
    "christmas_tree":"fir pine evergreen tinsel ornaments lights",
    "gingerbread_house":"gingerbread cookie house home cottage",
    "winter_chalet":"snow house home cabin cottage",
    "stocking_hearth":"fireplace mantel stockings candles",
    "snowman":"snowman snow man",
    "snowflake_rug":"carpet mat woven",
    "reindeer":"deer animal",
    "holiday_gifts":"presents parcels",
    "winter_lantern":"lamp street light",
    "light_garland":"wall string garland bulbs",
    "tabletop_fir":"miniature tree",
    "bauble_stand":"baubles ornament balls",
    "holiday_cocoa":"chocolate mug marshmallows",
    "cookie_plate":"gingerbread biscuits cookies",
    "toy_train":"train railway",
    "new_year_stars":"new year fireworks sparkler fountain",
    "midnight_clock":"new year grandfather clock pendulum",
}
var _app
var _clock := Timer.new()


func activate(controller, _manager) -> void:
    _app = controller
    _app.db.build_collections[Kit.SECTION] = {
        "terms":"holiday xmas winter christmas", "search":SEARCH, "layouts":layouts(_app.db.catalog),
    }
    add_child(_clock)
    _clock.one_shot = true
    _clock.ignore_time_scale = true
    _clock.timeout.connect(_update_clock)
    _app.applied_settings.connect(_update_clock)
    Config.watch(self, ["preferences.display", "profile"], _update_clock)
    _update_clock()
    _app.build_ui.queue()


func deactivate() -> void:
    _clock.stop()
    _app.applied_settings.disconnect(_update_clock)
    _app.db.build_collections.erase(Kit.SECTION)
    Kit.motion(false, Vector2(.63, -.86))
    if _app.builder.section == Kit.SECTION or _app.builder.plan.get("section") == Kit.SECTION:
        _app.builder.section = "Homes"
        _app.builder.reset()
    if _app.build_ui.return_section == Kit.SECTION: _app.build_ui.return_section = "Homes"
    _app.build_ui.queue()


func draw_plugin_settings(page, parent: Control) -> void:
    var card: VBoxContainer = page.section(parent, L10n.text("Build catalog"))
    var preview := U.row(card, U.MD, BoxContainer.ALIGNMENT_CENTER)
    for kind: String in ["snowman", "snow_globe", "holiday_gifts", "toy_train"]:
        U.texture(preview, U.Art.icon(kind), U.EMBLEM)
    U.wrap(U.txt(card, L10n.text("Seasonal furniture and animated decorations are available in Build."), U.SMALL, U.SOFT))
    var open: Callable = _app.open.bind("build_catalog", {"section": Kit.SECTION})
    U.button(card, L10n.text("View collection"), open, U.ACTIVE, U.ACTIVE_INK, "build").name = "ChristmasCollection"


func _update_clock() -> void:
    var now := Time.get_time_dict_from_system()
    var minute := float(now.minute) / 60.
    var hands := -TAU * Vector2(minute, (now.hour % 12 + minute) / 12.)
    Kit.motion(not Config.preferred(_app.db.settings, "preferences.display", "reduced_motion", false), hands)
    _clock.start(60. - now.second)


# Recipes use the same relative coordinates and support indices as My layouts.
static func _recipe(catalog: Dictionary, id: String, title: String, pieces: Array) -> Dictionary:
    var plan := {"uid":id, "name":title, "icon":id, "section":Kit.SECTION,
        "style":0, "roots":0, "yard":false, "pieces":[]}
    for part: Array in pieces:
        var support: int = part[4] if part.size() > 4 else -1
        var y := 0.
        if support < 0:
            plan.roots += 1
        else:
            y = catalog[pieces[support][0]].size[2]
        if catalog[part[0]].get("yard", false): plan.yard = true
        plan.pieces.append({"kind":part[0], "x":part[1], "z":part[2], "y":y, "yaw":part[3],
            "style":0, "support":support})
    return plan


static func layouts(catalog: Dictionary) -> Array:
    return [
        _recipe(catalog, Kit.ARRANGEMENTS[0], L10n.text("Village square"), [
            ["christmas_tree", 0., 0., 0.], ["gingerbread_house", -5.08, -2.18, .17],
            ["winter_chalet", 5.08, -2.18, -.17], ["winter_lantern", -3.08, 1.87, .12],
            ["winter_lantern", 3.08, 1.87, -.12], ["reindeer", -1.69, 1.53, .58],
            ["snowman", 1.76, 1.24, -.37], ["holiday_gifts", .17, 1.51, -.18],
        ]),
        _recipe(catalog, Kit.ARRANGEMENTS[1], L10n.text("Cocoa break"), [
            ["snowflake_rug", 0., 0., 0.], ["sleigh_sofa", 0., -1.12, 0.],
            ["yule_table", 0., .65, 0.], ["holly_chair", -1.84, -.11, 1.09],
            ["tabletop_fir", -.59, -.11, .18, 2], ["cookie_plate", .03, .07, 0., 2],
            ["holiday_cocoa", .672, .186, -.24, 2], ["gingerbread", .563, -.223, -.31, 2],
        ]),
        _recipe(catalog, Kit.ARRANGEMENTS[2], L10n.text("New Year’s Eve"), [
            ["midnight_clock", 0., 0., 0.], ["new_year_stars", -1.28, -.12, 0.],
            ["new_year_stars", 1.28, -.12, 0.], ["holiday_gifts", .22, .92, -.18],
        ]),
    ]
