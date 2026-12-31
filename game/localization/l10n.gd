class_name L10n
extends RefCounted
## The Nooken translation domain contains game-authored interface text.

const SECTION := "preferences.language"
const KEY := "language"
const MODES := ["auto", "en", "pt_BR", "zh_CN"]
const DAYS := ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
const SHORT_DAYS := ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
const MONTHS := ["January", "February", "March", "April", "May", "June",
    "July", "August", "September", "October", "November", "December"]
const SHORT_MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
const CATALOGS := [
    preload("res://localization/en.po"),
    preload("res://localization/pt_BR.po"),
    preload("res://localization/zh_CN.po"),
]
const CJK_FONT := preload("res://assets/art/fonts/NotoSansSC.woff2")
const Platform := preload("res://desktop/platform.gd")
const StartupChoices := preload("res://plugins/host/startup_choices.gd")
const _DOMAIN := &"nooken"

static var _translations: TranslationDomain
static var _cjk_fonts: Dictionary[int, FontVariation] = {}


static func cjk_font(weight: int) -> FontVariation:
    # The stock 700/800/900 UI weights map to regular, medium, and semibold.
    var axis_weight := clampi(weight - 300, 400, 900)
    if not _cjk_fonts.has(axis_weight):
        var face := FontVariation.new()
        face.base_font = CJK_FONT
        face.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): axis_weight}
        _cjk_fonts[axis_weight] = face
    return _cjk_fonts[axis_weight]


static func preference(settings: Dictionary) -> String:
    var selected: Variant = GameConfig.preferred(settings, SECTION, KEY, "auto", MODES)
    return selected if selected in MODES else "auto"


static func resolve(selected: String, system_locales: PackedStringArray) -> String:
    if selected in MODES and selected != "auto":
        return selected
    for locale in system_locales:
        var language := locale.to_lower().replace("-", "_").get_slice("_", 0).get_slice(".", 0)
        match language:
            "en": return "en"
            "pt": return "pt_BR"
            "zh": return "zh_CN"
    return "en"


static func start(profile: String, onboarding_profile := "") -> void:
    var settings := _saved_settings(profile)
    if not settings.has(KEY) and onboarding_profile:
        settings = _saved_settings(onboarding_profile)
    if not settings.has(KEY) and profile:
        var onboarding := StartupChoices.read(onboarding_profile if onboarding_profile else profile)
        if onboarding.has(KEY):
            settings[KEY] = onboarding[KEY]
    apply(settings)


static func _saved_settings(profile: String) -> Dictionary:
    # Read the same atomic snapshot as IslandBridge before the loading UI exists.
    if profile.is_empty():
        return {}
    var path := Platform.host_path(profile).path_join("settings.json")
    if not FileAccess.file_exists(path):
        return {}
    var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
    return saved if saved is Dictionary else {}


static func apply(settings: Dictionary) -> void:
    var system := OS.get_preferred_locales()
    if system.is_empty():
        system.append(OS.get_locale())
    var locale := resolve(preference(settings), system)
    if locale != TranslationServer.get_locale():
        TranslationServer.set_locale(locale)


static func text(source: String, context: StringName = &"") -> String:
    if source.is_empty():
        return source
    return _domain().translate(source, context)


static func plural(singular: String, multiple: String, count: int, context: StringName = &"") -> String:
    return _domain().translate_plural(singular, multiple, count, context)


static func weather(source: String) -> String:
    return L10n.text("Clear", &"weather") if source == "Clear" else text(source)


static func date_label(date: Dictionary, abbreviated := false) -> String:
    var pattern := L10n.text("{weekday}  ·  {month} {day}") if abbreviated \
        else L10n.text("{weekday}, {day} {month} {year}")
    var days := SHORT_DAYS if abbreviated else DAYS
    var months := SHORT_MONTHS if abbreviated else MONTHS
    return pattern.format({"weekday": text(days[date.weekday]), "month": text(months[date.month - 1]),
        "day": date.day, "year": date.get("year", 0)})


## Native extensions render their own controls and Builder names through this domain.
static func add_messages(messages: Dictionary) -> Array[Translation]:
    var catalogs: Array[Translation] = []
    for locale: String in messages:
        var catalog := Translation.new()
        catalog.locale = locale
        for source: String in messages[locale]:
            catalog.add_message(source, messages[locale][source])
        _domain().add_translation(catalog)
        catalogs.append(catalog)
    return catalogs


static func remove_messages(catalogs: Array) -> void:
    for catalog: Translation in catalogs: _domain().remove_translation(catalog)


static func _domain() -> TranslationDomain:
    if not _translations:
        _translations = TranslationServer.get_or_add_domain(_DOMAIN)
        for catalog: Translation in CATALOGS:
            _translations.add_translation(catalog)
    return _translations
