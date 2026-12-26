//! Island building, travel and inventory tools.

use super::schema::{Field, Schema};
use super::{Effect, Tool, paginated};

/// Returns the world tool definitions in discovery order.
pub(super) fn tools() -> Vec<Tool> {
    let mut tools = Vec::from(inspection());
    tools.extend(edit());
    tools.extend(paint_and_history());
    tools.extend(movement());
    tools
}

/// Describes the world, catalog and inventory inspection tools.
fn inspection() -> [Tool; 5] {
    [
        Tool::new(
            "nooken_area",
            "Inspect the current island or room, build bounds, player, walking target, camera, available agent \
             history and a page of islands for nooken_travel. All object and island IDs are private to this game \
             session. Distances are metres, angles are degrees. Follow next_offset for more results.",
            paginated([]),
            Effect::ReadOnly,
        ),
        Tool::new(
            "nooken_build_catalog",
            "Find buildable kinds, sets and brushes in this area. Size lists width, depth and height in metres. Style \
             is a finish index from 0 to 5. Use a section returned by nooken_shared_objects for a user-created \
             collection. Use nooken_build for pieces and sets, nooken_paint for brushes.",
            paginated([Field::optional("section", Schema::text(Some(1), 27))]),
            Effect::ReadOnly,
        ),
        Tool::new(
            "nooken_objects",
            "Inspect placed objects and bounds, or painted tiles. Defaults to your current location. Pass an island \
             or house/shop ID as area to plan remotely. Default layer is objects. Filter by catalog kind. Mounted \
             pieces have local coordinates relative to their support as well as world coordinates. Personal files, \
             links, labels and documents stay private. Remove a piece with nooken_despawn or clear a whole island or \
             room with nooken_clear_area.",
            paginated([
                Field::optional("layer", Schema::choice(&["objects", "tiles"])),
                Field::optional("kind", Schema::text(Some(1), 48)),
                Field::optional("area", Schema::handle(24)),
            ]),
            Effect::ReadOnly,
        ),
        Tool::new(
            "nooken_inventory",
            "List non-file items in pockets or a storage container by its object ID. Use nooken_edit_object to place \
             one or nooken_store to transfer it.",
            paginated([Field::optional("container", Schema::handle(24))]),
            Effect::ReadOnly,
        ),
        Tool::new(
            "nooken_home_plots",
            "Find clear outdoor centers for a house, shop or project_home at this yaw. Check the final position with \
             nooken_build and preview=true.",
            paginated([Field::optional("yaw", Schema::number(-180, 180))]),
            Effect::ReadOnly,
        ),
    ]
}

/// Describes tools for adding, editing or removing objects.
fn edit() -> [Tool; 6] {
    [
        Tool::new(
            "nooken_build",
            "Place one catalog object or set at x,z. Use preview=true to check without saving. For a tabletop or \
             wall, pass its ID as on and use local x,z,yaw, with y for shelf level or wall height and z=0.131 or \
             -0.131 for a wall face. A room takes width and depth in two-metre units, an optional roof and 90 degree \
             turns. A project_home can take a plan. Edits use normal collisions and undo.",
            [
                Field::required("kind", Schema::text(Some(1), 48)),
                Field::required("x", Schema::number(-19, 19)),
                Field::required("z", Schema::number(-15, 15)),
            ]
            .into_iter()
            .chain(mount_pose())
            .chain([
                Field::optional("plan", Schema::choice(&["study", "workshop", "media"])),
                Field::optional("width", Schema::integer(1, 5)),
                Field::optional("depth", Schema::integer(1, 5)),
                Field::optional("roof", Schema::flag()),
            ])
            .collect(),
            Effect::IslandEdit,
        ),
        Tool::new(
            "nooken_build_starter_village",
            "During the first agent build lesson, place the furnished Shell Cottage and its entrance path in a clear \
             spot. The game chooses and validates the site. Use preview=true to check, then call without preview to \
             build. Leaves existing objects in place. Repeat calls return the existing home.",
            vec![Field::optional("preview", Schema::flag())],
            Effect::IslandEdit,
        ),
        Tool::new(
            "nooken_edit_object",
            "Move, place from storage, rotate or recolor one public object by ID. Supply both x and z to reposition \
             on the ground or supply on for a support using local coordinates as in nooken_build. Omit position to \
             keep its current support. Group movement keeps the pieces together. Preview checks without saving.",
            [
                Field::required("id", Schema::handle(24)),
                Field::optional("x", Schema::number(-19, 19)),
                Field::optional("z", Schema::number(-15, 15)),
            ]
            .into_iter()
            .chain(mount_pose())
            .collect(),
            Effect::IslandEdit,
        ),
        Tool::new(
            "nooken_store",
            "Put an eligible item in pockets or a compatible storage container. Omit container for pockets. No \
             replacement or deletion. Clear mounted items first.",
            vec![
                Field::required("id", Schema::handle(24)),
                Field::optional("container", Schema::handle(24)),
                Field::optional("preview", Schema::flag()),
            ],
            Effect::IslandEdit,
        ),
        Tool::new(
            "nooken_despawn",
            "Remove a placed object by ID from nooken_objects in the current area, including its group and mounted \
             decorations. Refuses protected items, full containers and occupied rooms. Preview with preview=true. \
             Undo with nooken_history.",
            vec![
                Field::required("id", Schema::handle(24)),
                Field::optional("preview", Schema::flag()),
            ],
            Effect::DestructiveIslandEdit,
        ),
        Tool::new(
            "nooken_clear_area",
            "Clear all removable furniture, buildings, trees and decorations from the current island or room. Use the \
             current area ID from nooken_area. For another island travel there first. Set include_rooms=true to also \
             empty interiors, include_tiles=true to reset painted ground. Or filter by object kind. Preview with \
             preview=true. Reports skipped protected or occupied pieces. One nooken_history undo restores the entire \
             edit.",
            vec![
                Field::required("area", Schema::handle(24)),
                Field::optional("kind", Schema::text(Some(1), 48)),
                Field::optional("include_rooms", Schema::flag()),
                Field::optional("include_tiles", Schema::flag()),
                Field::optional("preview", Schema::flag()),
            ],
            Effect::DestructiveIslandEdit,
        ),
    ]
}

/// Describes the common optional support, transform and finish of a placed object.
fn mount_pose() -> [Field; 5] {
    [
        Field::optional("y", Schema::number(0, 3)),
        Field::optional("on", Schema::handle(24)),
        Field::optional("yaw", Schema::number(-180, 180)),
        Field::optional("style", Schema::integer(0, 5)),
        Field::optional("preview", Schema::flag()),
    ]
}

/// Describes painting and edit history navigation.
fn paint_and_history() -> [Tool; 2] {
    [
        Tool::new(
            "nooken_paint",
            "Paint a rectangle of one-metre tiles from integer x,z toward positive X and Z. Width and depth default \
             to 1. Use preview=true to check without saving. Water and meadow are outdoor brushes. Undo restores \
             earlier finishes.",
            vec![
                Field::required("kind", Schema::choice(&["path", "floor", "water", "meadow"])),
                Field::required("x", Schema::integer(-19, 18)),
                Field::required("z", Schema::integer(-15, 14)),
                Field::optional("style", Schema::integer(0, 5)),
                Field::optional("width", Schema::integer(1, 10)),
                Field::optional("depth", Schema::integer(1, 10)),
                Field::optional("preview", Schema::flag()),
            ],
            Effect::IslandEdit,
        ),
        Tool::new(
            "nooken_history",
            "Undo or redo one agent change in this area. Stops at a player edit. See nooken_area for availability.",
            vec![Field::required("action", Schema::choice(&["undo", "redo"]))],
            Effect::IslandEdit,
        ),
    ]
}

/// Describes player movement, travel and interaction.
fn movement() -> [Tool; 4] {
    [
        Tool::new(
            "nooken_walk",
            "Walk the player to open ground in the current area using normal pathfinding. Poll nooken_area to check \
             progress. Use stop=true alone to cancel.",
            vec![
                Field::optional("x", Schema::number(-30, 30)),
                Field::optional("z", Schema::number(-30, 30)),
                Field::optional("stop", Schema::flag()),
            ],
            Effect::IslandEdit,
        ),
        Tool::new(
            "nooken_camera",
            "Set the walking camera orbit yaw, downward pitch or zoom distance. Zoom is in metres and obeys the \
             configured walking camera limits. Use reset=true alone for defaults. Keeps desktop app focus intact.",
            vec![
                Field::optional("yaw", Schema::number(-180, 180)),
                Field::optional("pitch", Schema::number(7, 64)),
                Field::optional("zoom", Schema::number(1, 80)),
                Field::optional("reset", Schema::flag()),
            ],
            Effect::IslandEdit,
        ),
        Tool::new(
            "nooken_travel",
            "Visit an island by ID from nooken_area with optional x,z, enter a local house or shop by object ID, exit \
             a room, go home or go to a local object. Room transitions take a moment. Check nooken_area after \
             arrival.",
            vec![
                Field::required("action", Schema::choice(&["island", "enter", "exit", "home", "object"])),
                Field::optional("id", Schema::handle(24)),
                Field::optional("x", Schema::number(-19, 19)),
                Field::optional("z", Schema::number(-15, 15)),
            ],
            Effect::IslandEdit,
        ),
        Tool::new(
            "nooken_interact",
            "Sit on a seat, stand, open or close a door or gate, or turn an unlinked in-game desk lamp, wall light or \
             fan on or off. Hold an item from pockets or put it away. Supply an ID except for stand and put_away. \
             In-game actions only.",
            vec![
                Field::required(
                    "action",
                    Schema::choice(&["sit", "stand", "open", "close", "on", "off", "hold", "put_away"]),
                ),
                Field::optional("id", Schema::handle(24)),
            ],
            Effect::IslandEdit,
        ),
    ]
}
