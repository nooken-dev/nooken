extends RefCounted

const Config := preload("res://config/game_config.gd")
const U := preload("res://ui/paint.gd")
const SECTION := "desktop.windows"
const SHADOW_QUALITIES := ["low", "medium", "high"]


static func settings() -> Dictionary:
    return {
        "title_height_px": Config.number(SECTION,"title_height_px",28.,20.,56.),
        "max_title_height_px": Config.number(SECTION,"max_title_height_px",32.,20.,72.),
        "resize_grip_px": Config.number(SECTION,"resize_grip_px",8.,4.,24.),
        "button_width_px": Config.number(SECTION,"button_width_px",30.,22.,48.),
        "button_inset_px": Config.number(SECTION,"button_inset_px",4.,2.,16.),
        "corner_radius_fraction": Config.number(SECTION,"corner_radius_fraction",.8,0.,1.),
        "title_text_px": Config.integer(SECTION,"title_text_px",13,10,22),
        "button_icon_px": Config.integer(SECTION,"button_icon_px",18,10,28),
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
