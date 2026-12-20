extends RefCounted
## Accept variable names used by earlier local configuration files.
const LEGACY := {
    "apricot_cream": "studio_action_surface",
    "assistant_blush": "assistant_accent",
    "assistant_mint": "assistant_prompt_surface",
    "assistant_panel_slate": "assistant_prompt_surface_dark",
    "badge_gold": "badge_accent",
    "black": "shadow_tint",
    "blue_slate": "secondary_dark",
    "blueberry_strap": "watch_strap_3_surface",
    "board_cream": "board_selection_highlight",
    "board_teal": "board_selection_border",
    "bright_mint": "focus_accent_text_on_dark",
    "bright_teal": "focus_accent",
    "bronze": "catalog_icon_accent",
    "browser_slate": "browser_surface_dark",
    "camera_teal": "primary_dark",
    "capture_ivory": "crop_handle",
    "caramel_skin_shadow": "wardrobe_skin_shadow",
    "case_brown": "watch_case_surface",
    "catalog_muted_coral": "catalog_selection_outline",
    "chalk": "text_primary_on_dark",
    "charcoal": "dialog_surface_dark",
    "charcoal_raised": "raised_surface_dark",
    "contents_dark_slate": "file_contents_dark",
    "coral": "danger_accent",
    "cream": "dialog_surface",
    "dark_amber": "selection_accent_dark",
    "dark_slate": "shortcut_hover_dark",
    "dark_teal": "heading_dark",
    "deep_teal": "heading",
    "desk_pale_mint": "desk_status_surface",
    "desktop_title_slate": "window_title_surface",
    "device_mint": "device_active_surface",
    "device_muted_coral": "device_description_outline",
    "devices_panel_slate": "device_active_surface_dark",
    "disabled_device_mint": "device_disabled_surface",
    "document_cream": "document_preview_surface",
    "drawer_cream": "drawer_detail_surface",
    "drawer_dark_slate": "input_outline_dark",
    "drawer_linen": "drawer_local_surface",
    "drawer_sage": "drawer_shared_surface",
    "editor_dark_sage": "text_secondary_dark",
    "files_cream": "file_contents_surface",
    "graphite_strap": "watch_strap_4_surface",
    "guide_blue_slate": "guide_media_surface",
    "guide_workbench_surface": "guide_media_surface",
    "honey_cream": "shortcut_hover",
    "hover_gold": "action_hover_accent",
    "ink": "text_primary",
    "ivory": "raised_surface",
    "keypad_linen": "keypad_compose_surface",
    "lagoon_strap": "watch_strap_1_surface",
    "lagoon_teal": "primary",
    "light_gray": "widget_secondary_icon",
    "linen": "muted_surface",
    "mandarin_strap": "watch_strap_2_surface",
    "measurement_mist": "measurements_surface",
    "medium_gray": "widget_inactive_icon",
    "midnight": "world_shadow_dark",
    "model_panel_slate": "measurements_surface_dark",
    "muted_coral": "danger_text_on_dark",
    "neutral_charcoal": "activity_surface_dark",
    "night_outline": "world_outline_dark",
    "olive_charcoal": "tray_notice_surface_dark",
    "olive_panel": "studio_action_surface_dark",
    "pale_aqua": "heading_on_dark",
    "pale_jade": "primary_text_on_dark",
    "pale_mint": "selected_surface",
    "pale_sage_outline": "input_outline",
    "pale_sage_text": "text_secondary_on_dark",
    "peach_shadow": "wardrobe_highlight_shadow",
    "pocket_ivory": "empty_pocket_outline",
    "pockets_blush": "pockets_action_surface",
    "pockets_muted_coral": "pockets_action_outline",
    "porcelain": "slider_handle",
    "pressed_rust": "danger_fill",
    "radio_gold": "radio_handle",
    "reply_aqua_tint": "reply_label_tint",
    "reply_mint": "reply_message_surface",
    "reply_mist": "reply_card_surface",
    "reply_sage": "reply_code_surface",
    "ribbon_cream": "table_ribbon_surface",
    "rust_text": "danger_text",
    "sage_outline": "outline_dark",
    "sea_glass": "secondary",
    "shaded_mint": "selected_surface_dark",
    "shaded_teal": "focus_accent_dark",
    "soft_sage": "text_secondary",
    "strap_dark_teal": "watch_strap_1_surface_dark",
    "studio_ivory": "studio_detail_surface",
    "sun_gold": "selection_accent",
    "sync_honey": "sync_hover",
    "table_header_sage": "table_header_text",
    "table_mist": "reply_table_surface",
    "table_pale_mist": "reply_table_alternate_surface",
    "table_sage": "table_separator_surface",
    "tangerine": "warning_accent",
    "task_blush": "task_action_surface",
    "task_muted_coral": "task_action_outline",
    "toast_teal": "toast_surface",
    "toolbar_teal": "toolbar_surface",
    "transparent": "clear_fill",
    "tray_dark_slate": "tray_item_surface_dark",
    "tray_honey": "tray_notice_surface",
    "warm_charcoal": "studio_detail_surface_dark",
    "warm_olive": "action_hover_accent_dark",
    "warm_strap_shadow": "watch_strap_2_surface_dark",
    "white": "default_tint",
    "white_glint": "tile_glint",
    "white_reflection": "overlay_reflection",
    "whiteboard_mint": "whiteboard_control_highlight",
    "workshop_linen": "workshop_plotter_surface",
    "workshop_panel_slate": "workshop_surface_dark",
}


static func current(name: String) -> String:
    return LEGACY.get(name, name)


static func migrate(values: Dictionary) -> void:
    var ui: Variant = values.get("ui")
    if not ui is Dictionary: return
    var colors: Variant = ui.get("colors")
    if not colors is Dictionary: return
    _rename_entries(colors)
    for mode in ["light", "dark"]:
        var entries: Variant = colors.get(mode)
        if entries is Dictionary: _rename_entries(entries)


static func _rename_entries(colors: Dictionary) -> void:
    for old: String in colors.keys():
        var name := current(old)
        if name == old: continue
        if not colors.has(name): colors[name] = colors[old]
        colors.erase(old)
