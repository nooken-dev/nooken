"""Puffin Bay's game UI, application library and private desktop sessions."""


def tools(tool):
    def choice(*values):
        return {"type": "string", "enum": list(values)}

    def external(name, description, fields, required, destructive=False):
        item = tool(name, description, fields, required)
        item["annotations"].update(openWorldHint=True, destructiveHint=destructive)
        return item

    flag = {"type": "boolean"}
    workspace = {"type": "integer", "minimum": 1, "maximum": 10}
    desk = {"type": "string", "minLength": 1, "maxLength": 24,
            "description": "current (default), personal or a desk ID from puffin_workspace."}
    handle = {"type": "string", "minLength": 24, "maxLength": 24}
    page = {"offset": {"type": "integer", "minimum": 0, "maximum": 1000000},
            "limit": {"type": "integer", "minimum": 1, "maximum": 50}}
    app = {"type": "string", "minLength": 1, "maxLength": 160}
    return [
        tool("puffin_workspace", "Inspect the game desktop, current desk, open, minimized and "
             "detached windows and numbered screens. Use session-local IDs to select a desk or "
             "window. Follow next_offset for additional desks. No document paths or window titles.",
             page, [], True),
        tool("puffin_list_apps", "Search installed Linux GUI apps and game launchers by keyword. "
             "Use refresh=true after installing an app, then poll without refresh while pending. "
             "Open by id using puffin_open_app. Follow next_offset for more results.",
             {**page, "query": app, "refresh": flag}, [], True),
        external("puffin_open_app", "Open or resume a real app inside a game computer. Use an id "
                 "or exact name from puffin_list_apps. new_window=true requests a separate "
                 "window. Portable desktops share one profile per app. For a specific public "
                 "web address use Chrome or Firefox with url. "
                 "For your own browsing set new_window and background true on your agent's desk "
                 "to keep the island visible and show the page on your worker’s hologram. "
                 "A starting window becomes live asynchronously. Check puffin_workspace.",
                 {"app": app, "desk": desk, "new_window": flag, "background": flag,
                  "url": {"type": "string", "minLength": 8, "maxLength": 1000}}, ["app"]),
        tool("puffin_set_workspace", "Switch the game computer or work corner, choose its default "
             "browser or layout, jump to a numbered workspace on that desk, or toggle focus_mode "
             "to pause the island and game audio while apps run. Niri lays out scrollable columns. "
             "A divider ratio applies to the outer split. "
             "Omit unchanged settings. Does not change Linux defaults.",
             {"desk": desk, "browser": choice("chrome", "firefox"),
              "layout": choice("dwindle", "tiled", "floating", "niri"),
              "workspace": workspace, "focus_mode": flag,
              "ratio": {"type": "number", "minimum": 0.2, "maximum": 0.8}}, []),
        external("puffin_app_set", "Save or open the app set shared by the current work corner. "
                 "Choose a desk other than personal using puffin_set_workspace. See the existing "
                 "app_set in puffin_workspace. Save replaces the list using unique IDs from "
                 "puffin_list_apps and optional layout, without launching. Open takes only "
                 "action and reuses existing instances without closing other apps.",
                 {"action": choice("save", "open"), "layout": choice("dwindle", "tiled", "floating", "niri"),
                  "apps": {"type": "array", "minItems": 1, "maxItems": 10, "uniqueItems": True,
                           "items": {"type": "string", "minLength": 1, "maxLength": 36}}}, ["action"], True),
        tool("puffin_position_window", "Move a live app into floating mode and place its top-left "
             "corner at x,y in game window pixels. Read work_area from puffin_workspace. "
             "Optionally request both width and height of the app contents in pixels. "
             "Check puffin_workspace after resize. The game clamps positions and an application "
             "may have its own size limits.",
             {"window": handle, "x": {"type": "integer", "minimum": 0, "maximum": 32768},
              "y": {"type": "integer", "minimum": 0, "maximum": 32768},
              "width": {"type": "integer", "minimum": 160, "maximum": 8192},
              "height": {"type": "integer", "minimum": 90, "maximum": 4320}}, ["window", "x", "y"]),
        tool("puffin_window", "Use a window ID from puffin_workspace. Focus reattaches and "
             "restores it. Detach releases the screen and keeps its app alive. Maximize "
             "enlarges its flat view. Fullscreen also hides the dock. Use move_workspace with "
             "workspace 1–10 and optional follow (default true). Directional move swaps tiles or "
             "nudges floating windows. Toggle_split flips the nearest split or stacks windows in Niri. Snap left/right or to a corner "
             "in floating mode. Spatial mode places it in the world with the visor on. "
             "Use puffin_move_screen to adjust a visible spatial screen.",
             {"window": handle, "workspace": workspace, "follow": flag,
              "action": choice("focus", "minimize", "maximize", "restore", "spatial", "detach",
                               "fullscreen", "toggle_float", "toggle_split", "move_workspace",
                               "focus_left", "focus_right", "focus_up", "focus_down",
                               "move_left", "move_right", "move_up", "move_down",
                               "left", "right", "top_left", "top_right", "bottom_left",
                               "bottom_right")}, ["window", "action"]),
        external("puffin_close_window", "Request normal close for this specific game window only "
                 "when the user wants it closed. An app may ask the player about unsaved work. "
                 "Never forces a process exit. Check puffin_workspace afterwards.",
                 {"window": handle}, ["window"], True),
        tool("puffin_open_panel", "Open a Puffin Bay game panel, go back, or return to the island. "
             "Use puffin_settings or puffin_set_weather for settings changes without moving focus.",
             {"panel": choice("island", "back", "phone", "apps", "windows", "quick_find", "launcher", "shortcuts",
                              "projects", "settings", "style", "tuner", "sound_detail", "bag",
                              "build", "camera", "album", "islands", "devices", "media", "meetings",
                              "keypad", "chats", "codex_tasks", "help", "patterns", "board",
                              "agent_access")}, ["panel"]),
        tool("puffin_ui", "Discover available in-game panel controls. The player can enable "
             "access for this play session under Settings > Agent access. Only game widgets "
             "are available. No native app input, screenshots or private field values. "
             "Follow next_offset for more results.", page, [], True),
        external("puffin_control", "Operate one visible game widget from puffin_ui when panel "
                 "access is enabled. Activate a button, set a slider or change a search. "
                 "Inspect the current panel again after navigation. Never transmits OS keys.",
                 {"id": handle, "value": {"type": "number", "minimum": -10000, "maximum": 10000},
                  "search": {"type": "string", "maxLength": 100}}, ["id"], True),
    ]
