extends RefCounted

const Config := preload("res://config/game_config.gd")
const U := preload("res://ui/paint.gd")
const SECTION := "desktop.windows"
const SHADOW_QUALITIES := ["low", "medium", "high"]


static func settings() -> Dictionary:
    return {
        "show_title_bar": Config.flag(SECTION,"show_title_bar",true),
        "show_border": Config.flag(SECTION,"show_border",true),
        "border_width_px": Config.number(SECTION,"border_width_px",2.,1.,12.),
        "border_color": U.color(U.config_color(SECTION,"border_color",&"desktop.window_border")),
        "corner_radius_px": Config.number(SECTION,"corner_radius_px",0.,0.,64.),
        "show_shadow": Config.flag(SECTION,"show_shadow",true),
        "shadow_quality": Config.text(SECTION,"shadow_quality","medium",SHADOW_QUALITIES),
        "shadow_size_px": Config.number(SECTION,"shadow_size_px",14.,0.,40.),
        "shadow_opacity": Config.number(SECTION,"shadow_opacity",.42,0.,1.),
    }
