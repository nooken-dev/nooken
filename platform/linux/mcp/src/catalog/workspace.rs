//! Desktop, application and panel tools.

use super::schema::{Field, Schema};
use super::{Effect, Tool, paginated};

/// Returns the workspace tool definitions in discovery order.
pub(super) fn tools() -> Vec<Tool> {
    let mut tools = Vec::from(desktops());
    tools.extend(windows());
    tools.extend(panels());
    tools
}

/// Describes the current desk, application library and saved app sets.
fn desktops() -> [Tool; 5] {
    let desk = Schema::text(Some(1), 24).described("current (default), personal or a desk ID from puffin_workspace.");
    let layout = Schema::choice(&["dwindle", "tiled", "floating", "niri"]);
    [
        Tool::new(
            "puffin_workspace",
            "Inspect the game desktop, current desk, open, minimized and detached windows and numbered screens. Use \
             session-local IDs to select a desk or window. Follow next_offset for additional desks. No document paths \
             or window titles.",
            paginated([]),
            Effect::ReadOnly,
        ),
        Tool::new(
            "puffin_list_apps",
            "Search installed Linux GUI apps and game launchers by keyword. Use refresh=true after installing an app, \
             then poll without refresh while pending. Open by id using puffin_open_app. Follow next_offset for more \
             results.",
            paginated([
                Field::optional("query", Schema::text(Some(1), 160)),
                Field::optional("refresh", Schema::flag()),
            ]),
            Effect::ReadOnly,
        ),
        Tool::new(
            "puffin_open_app",
            "Open or resume a real app inside a game computer. Use an id or exact name from puffin_list_apps. \
             new_window=true requests a separate window. Portable desktops share one profile per app. For a specific \
             public web address use Chrome or Firefox with url. For your own browsing set new_window and background \
             true on your agent's desk to keep the island visible and show the page on your worker’s hologram. A \
             starting window becomes live asynchronously. Check puffin_workspace.",
            vec![
                Field::required("app", Schema::text(Some(1), 160)),
                Field::optional("desk", desk.clone()),
                Field::optional("new_window", Schema::flag()),
                Field::optional("background", Schema::flag()),
                Field::optional("url", Schema::text(Some(8), 1_000)),
            ],
            Effect::ExternalAction,
        ),
        Tool::new(
            "puffin_set_workspace",
            "Switch the game computer or work corner, choose its default browser or layout, jump to a numbered \
             workspace on that desk, or toggle focus_mode to pause the island and game audio while apps run. Niri \
             lays out scrollable columns. A divider ratio applies to the outer split. Omit unchanged settings. Does \
             not change Linux defaults.",
            vec![
                Field::optional("desk", desk),
                Field::optional("browser", Schema::choice(&["chrome", "firefox"])),
                Field::optional("layout", layout.clone()),
                Field::optional("workspace", Schema::integer(1, 10)),
                Field::optional("focus_mode", Schema::flag()),
                Field::optional("ratio", Schema::number(0.2, 0.8)),
            ],
            Effect::IslandEdit,
        ),
        Tool::new(
            "puffin_app_set",
            "Save or open the app set shared by the current work corner. Choose a desk other than personal using \
             puffin_set_workspace. See the existing app_set in puffin_workspace. Save replaces the list using unique \
             IDs from puffin_list_apps and optional layout, without launching. Open takes only action and reuses \
             existing instances without closing other apps.",
            vec![
                Field::required("action", Schema::choice(&["save", "open"])),
                Field::optional("layout", layout),
                Field::optional("apps", Schema::distinct_strings(1, 36)),
            ],
            Effect::DestructiveExternalAction,
        ),
    ]
}

/// Describes placement and control of hosted app windows.
fn windows() -> [Tool; 3] {
    [
        Tool::new(
            "puffin_position_window",
            "Move a live app into floating mode and place its top-left corner at x,y in game window pixels. Read \
             work_area from puffin_workspace. Optionally request both width and height of the app contents in pixels. \
             Check puffin_workspace after resize. The game clamps positions and an application may have its own size \
             limits.",
            vec![
                Field::required("window", Schema::handle(24)),
                Field::required("x", Schema::integer(0, 32_768)),
                Field::required("y", Schema::integer(0, 32_768)),
                Field::optional("width", Schema::integer(160, 8_192)),
                Field::optional("height", Schema::integer(90, 4_320)),
            ],
            Effect::IslandEdit,
        ),
        Tool::new(
            "puffin_window",
            "Use a window ID from puffin_workspace. Focus reattaches and restores it. Detach releases the screen and \
             keeps its app alive. Maximize enlarges its flat view. Fullscreen also hides the dock. Use move_workspace \
             with workspace 1–10 and optional follow (default true). Directional move swaps tiles or nudges floating \
             windows. Toggle_split flips the nearest split or stacks windows in Niri. Snap left/right or to a corner \
             in floating mode. Spatial mode places it in the world with the visor on. Use puffin_move_screen to \
             adjust a visible spatial screen.",
            vec![
                Field::required("window", Schema::handle(24)),
                Field::required(
                    "action",
                    Schema::choice(&[
                        "focus",
                        "minimize",
                        "maximize",
                        "restore",
                        "spatial",
                        "detach",
                        "fullscreen",
                        "toggle_float",
                        "toggle_split",
                        "move_workspace",
                        "focus_left",
                        "focus_right",
                        "focus_up",
                        "focus_down",
                        "move_left",
                        "move_right",
                        "move_up",
                        "move_down",
                        "left",
                        "right",
                        "top_left",
                        "top_right",
                        "bottom_left",
                        "bottom_right",
                    ]),
                ),
                Field::optional("workspace", Schema::integer(1, 10)),
                Field::optional("follow", Schema::flag()),
            ],
            Effect::IslandEdit,
        ),
        Tool::new(
            "puffin_close_window",
            "Request normal close for this specific game window only when the user wants it closed. An app may ask \
             the player about unsaved work. Never forces a process exit. Check puffin_workspace afterwards.",
            vec![Field::required("window", Schema::handle(24))],
            Effect::DestructiveExternalAction,
        ),
    ]
}

/// Describes in-game panel navigation and controls.
fn panels() -> [Tool; 3] {
    [
        Tool::new(
            "puffin_open_panel",
            "Open a Puffin Bay game panel, go back, or return to the island. Use puffin_settings or \
             puffin_set_weather for settings changes without moving focus.",
            vec![Field::required(
                "panel",
                Schema::panels(&[
                    "island",
                    "back",
                    "phone",
                    "apps",
                    "windows",
                    "quick_find",
                    "launcher",
                    "shortcuts",
                    "projects",
                    "settings",
                    "style",
                    "tuner",
                    "sound_detail",
                    "bag",
                    "build",
                    "camera",
                    "album",
                    "islands",
                    "devices",
                    "media",
                    "keypad",
                    "chats",
                    "codex_tasks",
                    "help",
                    "board",
                    "agent_access",
                ]),
            )],
            Effect::IslandEdit,
        ),
        Tool::new(
            "puffin_ui",
            "Discover available in-game panel controls. The player can enable access for this play session under \
             Settings > Integrations > Agent access. Only game widgets are available. No native app input, \
             screenshots or private field values. Follow next_offset for more results.",
            paginated([]),
            Effect::ReadOnly,
        ),
        Tool::new(
            "puffin_control",
            "Operate one visible game widget from puffin_ui when panel access is enabled. Activate a button, set a \
             slider or change a search. Inspect the current panel again after navigation. Never transmits OS keys.",
            vec![
                Field::required("id", Schema::handle(24)),
                Field::optional("value", Schema::number(-10_000, 10_000)),
                Field::optional("search", Schema::text(None, 100)),
            ],
            Effect::DestructiveExternalAction,
        ),
    ]
}
