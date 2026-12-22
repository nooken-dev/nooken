//! Core scene, monitor and agent activity tools.

use super::schema::{Field, Schema};
use super::{Effect, Tool};

/// Returns the island tool definitions in discovery order.
pub(super) fn tools() -> Vec<Tool> {
    vec![
        Tool::new(
            "puffin_scene",
            "Read island weather, lighting, area bounds, player location, visible screen poses and up to 128 floor \
             decorations. Coordinates are world metres, Y points up. Angles are degrees. No filenames, window titles \
             or pixels.",
            vec![],
            Effect::ReadOnly,
        ),
        Tool::new(
            "puffin_activity",
            "Show what your live agent is doing on the island. Use one status per meaningful change. Report \
             needs_input to approach the player, ready on completion, idle to leave. Omit screen from a game-launched \
             agent. Otherwise choose the game screen hosting T3 Code, Codex or OpenCode. With web, pass browser to \
             project your own live same-desk browser window ID from puffin_workspace. Omit browser for text searches. \
             The managed T3 preview follows agent control automatically. With read or search, source can identify a \
             file shared through an enabled plugin. Never include paths, commands or message text.",
            vec![
                Field::required(
                    "status",
                    Schema::choice(&[
                        "think",
                        "plan",
                        "search",
                        "read",
                        "carry",
                        "edit",
                        "command",
                        "web",
                        "tool",
                        "reply",
                        "needs_input",
                        "ready",
                        "failed",
                        "idle",
                    ]),
                ),
                Field::optional("screen", Schema::integer_at_least(1)),
                Field::optional("browser", Schema::handle(24)),
                Field::optional("source", Schema::handle(24)),
            ],
            Effect::IslandEdit,
        ),
        Tool::new(
            "puffin_confirm",
            "Ask the player one ordinary yes/no question with an in-world button. Send prompt once. Poll every few \
             seconds with the returned request ID instead of prompt. Use the same agent screen or omit it in a \
             managed app. Only accepted means yes. Pending expires after 90 seconds. A declined, expired or missing \
             request is not consent. Never use this for credentials, permissions or sandbox approval.",
            vec![
                Field::optional("screen", Schema::integer_at_least(1)),
                Field::optional("prompt", Schema::text(Some(1), 140)),
                Field::optional("request", Schema::handle(32)),
            ],
            Effect::IslandEdit,
        ),
        Tool::new(
            "puffin_notify",
            "Show a short in-game status when an agent task finishes or needs input. This does not focus an app. \
             Optionally identify an existing screen.",
            vec![
                Field::required("status", Schema::choice(&["ready", "needs_input", "failed"])),
                Field::optional("screen", Schema::integer_at_least(1)),
            ],
            Effect::IslandEdit,
        ),
        Tool::new(
            "puffin_move_screen",
            "Move one visible, unfocused monitor in this session. Read puffin_scene first. Keep its center in view \
             and face the camera. Tilt up or down by at most 20 degrees. Positive pitch faces down. Omitted angles \
             and scale are preserved.",
            vec![
                Field::required("screen", Schema::integer_at_least(1)),
                Field::required("x", Schema::number(-19, 19)),
                Field::required("y", Schema::number(0, 15)),
                Field::required("z", Schema::number(-15, 15)),
                Field::optional("yaw", Schema::number(-180, 180)),
                Field::optional("pitch", Schema::number(-20, 20)),
                Field::optional("roll", Schema::number(0, 0)),
                Field::optional("scale", Schema::number(0.18, 4)),
            ],
            Effect::IslandEdit,
        ),
        Tool::new(
            "puffin_place_decor",
            "Add one saved decoration in the current area. Requires a free spot. Use Ctrl+Z in the world to undo.",
            vec![
                Field::required(
                    "kind",
                    Schema::choice(&["flowers", "tulips", "bush", "rock", "lamp", "rug", "chair", "table"]),
                ),
                Field::required("x", Schema::number(-19, 19)),
                Field::required("z", Schema::number(-15, 15)),
            ],
            Effect::IslandEdit,
        ),
    ]
}
