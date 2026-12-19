extends RefCounted

const PAPER := Color("fff9e9")
const WHITE := Color("fffffa")
const INK := Color("2c4545")
const SOFT := Color("637875")
const PINE := Color("166e66")
const DARK := Color("154b4a")
const TEAL := Color("12a58d")
const MINT := Color("d8f1dd")
const SEA := Color("cdece9")
const SUN := Color("ffd46d")
const GOLD := Color("ffd374")
const GOLD_INK := Color("35281d")
const TANGERINE := Color("ff8650")
const CORAL := Color("ee6457")
const FOG := Color("efeada")
const NIGHT := Color("1c363b")
const SHORTCUT_HOVER := Color("ffedb5")

const DARK_SURFACES := {
    PAPER: Color("192427"), WHITE: Color("243235"), FOG: Color("314144"),
    MINT: Color("274a42"), SEA: Color("2a4a50"), SUN: Color("6b5129"),
    GOLD: Color("edb45b"),
    TANGERINE: Color("794631"), CORAL: Color("88403e"),
    PINE: Color("166459"), TEAL: Color("237c6e"), DARK: Color("163536"),
    INK: Color("1b2b2e"), NIGHT: Color("142226"),
    SHORTCUT_HOVER: Color("2c474b"),
    Color("ffedba"): Color("2c474b"), Color("fae4b2"): Color("2c474b"),
}
const DARK_TEXT := {
    INK: Color("e6efec"), SOFT: Color("adbfbb"), DARK: Color("c5e3dc"),
    PINE: Color("8cdac5"), TEAL: Color("77dfc7"), NIGHT: Color("c5d9dc"),
    GOLD_INK: GOLD_INK,
}

const MODES := ["dark", "light", "system"]

static var dark := false


static func surface(light: Color) -> Color:
    var opaque := Color(light, 1.)
    if DARK_SURFACES.has(opaque): return Color(DARK_SURFACES[opaque], light.a)
    if light.a < .45 or light.get_luminance() < .42: return light
    # Carry a hint of the original hue into tinted cards and button fills.
    var tint := Color.from_hsv(light.h, .48, .32)
    return Color(Color("293638").lerp(tint, minf(.84, light.s * 2.)), light.a)


static func text(light: Color) -> Color:
    var opaque := Color(light, 1.)
    if DARK_TEXT.has(opaque): return Color(DARK_TEXT[opaque], light.a)
    if light.get_luminance() < .36: return light.lightened(.48)
    return light


static func border(light: Color) -> Color:
    if light.a == 0.: return light
    if light.get_luminance() > .7: return Color("516764", light.a)
    return text(light) if light.a >= .45 else light


static func dark_hover(color: Color) -> Color:
    return Color.from_hsv(color.h, color.s, minf(1., color.v + .10), color.a)


static func apply(mode: String) -> bool:
    var enabled := mode == "dark" or (mode == "system" and DisplayServer.is_dark_mode())
    if dark == enabled: return false
    dark = enabled
    return true
