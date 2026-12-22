//! Live model collections and ZIP plugin tools.

use super::schema::{Field, Schema};
use super::{Effect, Tool};

/// Returns the authoring tool definitions in discovery order.
pub(super) fn tools() -> Vec<Tool> {
    let collection = Schema::text(Some(1), 20).described("Collection ID, the folder name from collection.json.");
    let plugin = Schema::text(Some(1), 80).described("Dotted package ID from plugin.json or puffin_plugins.");
    let local_path = Schema::text(Some(1), 4_096).described("Absolute path to a local file on the Linux host running Puffin Bay MCP.");
    let model = Schema::object(vec![
        Field::required(
            "id",
            Schema::text(Some(1), 20).described("Stable object ID within this collection."),
        ),
        Field::required("name", Schema::text(Some(1), 60).described("Name shown in Builder.")),
        Field::required("glb_path", local_path.clone()),
        Field::optional("icon_path", local_path),
        Field::optional("type", Schema::choice(&["model", "character"])),
    ]);
    vec![
        Tool::new(
            "puffin_authoring",
            "Discover where to publish new assets or install plugins for this game. Returns absolute directories in \
             the game's environment, the collection manifest example, plugin API version, and local guides for \
             authoring and playable character animation.",
            vec![],
            Effect::ReadOnly,
        ),
        Tool::new(
            "puffin_import_collection",
            "Import new GLB models into a named Builder collection now. Provide absolute local GLB paths and optional \
             PNG icon paths. The game validates and saves the collection without restarting. Existing IDs get updated \
             and omitted objects stay in the collection. Read puffin_build_catalog with the returned section to place \
             the models.",
            vec![
                Field::required("collection", collection.clone()),
                Field::required(
                    "name",
                    Schema::text(Some(1), 48).described("Display name of the collection in Builder."),
                ),
                Field::required("objects", Schema::array(1, 20, model)),
            ],
            Effect::IslandEdit,
        ),
        Tool::new(
            "puffin_shared_objects",
            "Check live Shared Objects collections. Pass collection for its load state, validation error, and Builder \
             kinds. Files load automatically. Set refresh with a collection ID to import it immediately on request.",
            vec![
                Field::optional("collection", collection),
                Field::optional("refresh", Schema::flag()),
            ],
            Effect::IslandEdit,
        ),
        Tool::new(
            "puffin_plugins",
            "List game plugins, versions, permissions, available ZIP commands, and whether the host has activated \
             them. Pass id for one plugin or follow next_offset.",
            vec![
                Field::optional("id", plugin.clone()),
                Field::optional("offset", Schema::integer(0, 1_000_000)),
            ],
            Effect::ReadOnly,
        ),
        Tool::new(
            "puffin_install_plugin",
            "Inspect or install a ZIP from the Plugins/Incoming directory reported by puffin_authoring. Omit digest \
             to validate and inspect without installing. To install, repeat with the returned digest. For an update, \
             use a changed version and pass installed_digest as replaces. Choose enable=true to activate a package \
             with no permissions immediately. Packages requesting permissions await review in Settings.",
            vec![
                Field::required(
                    "filename",
                    Schema::text(Some(1), 99).described("ZIP filename in Plugins/Incoming, with no directories or URL."),
                ),
                Field::optional("digest", Schema::handle(64).described("Digest from inspection of this ZIP.")),
                Field::optional(
                    "replaces",
                    Schema::handle(64).described("Installed digest returned by inspection when updating an existing plugin."),
                ),
                Field::optional("enable", Schema::flag()),
            ],
            Effect::DestructiveIslandEdit,
        ),
        Tool::new(
            "puffin_run_plugin_command",
            "Run a command from an active ZIP plugin. Check puffin_plugins for command IDs and runtime errors after \
             the queued call.",
            vec![
                Field::required("id", plugin),
                Field::required(
                    "command",
                    Schema::text(Some(1), 40).described("Command ID listed by puffin_plugins."),
                ),
            ],
            Effect::IslandEdit,
        ),
    ]
}
