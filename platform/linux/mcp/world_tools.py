"""Semantic island actions. The running game resolves IDs and validates edits."""


def tools(tool):
    def number(low, high, kind="number"):
        return {"type": kind, "minimum": low, "maximum": high}

    def integer(low, high):
        return number(low, high, "integer")

    def choice(*values):
        return {"type": "string", "enum": list(values)}

    flag = {"type": "boolean"}
    item = {"type": "string", "minLength": 24, "maxLength": 24}
    kind = {"type": "string", "minLength": 1, "maxLength": 48}
    page = {"offset": integer(0, 1000000), "limit": integer(1, 50)}
    point = {"x": number(-19, 19), "z": number(-15, 15)}
    angle = number(-180, 180)
    style = integer(0, 5)
    pose = {**point, "y": number(0, 3), "on": item, "yaw": angle,
            "style": style, "preview": flag}
    return [
        tool("puffin_area", "Inspect the current island or room, build bounds, player, walking "
             "target, camera, available agent history and a page of islands for puffin_travel. "
             "All object and island IDs are private to this game session. Distances are metres, "
             "angles are degrees. Follow next_offset for more results.", page, [], True),
        tool("puffin_build_catalog", "Find buildable kinds, sets and brushes in this area. "
             "Size lists width, depth and height in metres. Style is a finish index from 0 to 5. "
             "Use a section returned by puffin_shared_objects for a user-created collection. "
             "Use puffin_build for pieces and sets, puffin_paint for brushes.",
             {**page, "section": {"type": "string", "minLength": 1, "maxLength": 27}}, [], True),
        tool("puffin_objects", "Inspect placed objects and bounds, or painted tiles. Defaults to your "
             "current location. Pass an island or house/shop ID as area to plan remotely. "
             "Default layer is objects. Filter by catalog kind. Mounted pieces have local "
             "coordinates relative to their support as well as world coordinates. Personal "
             "files, links, labels and documents stay private. Remove a piece with puffin_despawn "
             "or clear a whole island or room with puffin_clear_area.",
             {**page, "layer": choice("objects", "tiles"), "kind": kind, "area": item}, [], True),
        tool("puffin_inventory", "List non-file items in pockets or a storage container by its "
             "object ID. Use puffin_edit_object to place one or puffin_store to transfer it.",
             {**page, "container": item}, [], True),
        tool("puffin_home_plots", "Find clear outdoor centers for a house, shop or project_home "
             "at this yaw. Check the final position with puffin_build and preview=true.",
             {**page, "yaw": angle}, [], True),
        tool("puffin_build", "Place one catalog object or set at x,z. Use preview=true to check "
             "without saving. For a tabletop or wall, pass its ID as on and use local x,z,yaw, "
             "with y for shelf level or wall height and z=0.131 or -0.131 for a wall face. "
             "A room takes width and depth in two-metre units, an optional roof and 90 degree "
             "turns. A project_home can take a plan. Edits use normal collisions and undo.",
             {"kind": kind, **pose, "plan": choice("study", "workshop", "media"),
              "width": integer(1, 5), "depth": integer(1, 5), "roof": flag}, ["kind", "x", "z"]),
        tool("puffin_build_starter_village", "During the first agent build lesson, place the furnished "
             "Shell Cottage and its entrance path in a clear spot. The game chooses and validates the site. "
             "Use preview=true to check, then call without preview to build. Leaves existing objects in place. "
             "Repeat calls return the existing home.", {"preview": flag}, []),
        tool("puffin_edit_object", "Move, place from storage, rotate or recolor one public object "
             "by ID. Supply both x and z to reposition on the ground or supply on for a support "
             "using local coordinates as in puffin_build. Omit position to keep its current "
             "support. Group movement keeps the pieces together. Preview checks without saving.",
             {"id": item, **pose}, ["id"]),
        tool("puffin_store", "Put an eligible item in pockets or a compatible storage container. "
             "Omit container for pockets. No replacement or deletion. Clear mounted items first.",
             {"id": item, "container": item, "preview": flag}, ["id"]),
        tool("puffin_despawn", "Remove a placed object by ID from puffin_objects in the current "
             "area, including its group and mounted decorations. Refuses protected items, full "
             "containers and occupied rooms. Preview with preview=true. Undo with puffin_history.",
             {"id": item, "preview": flag}, ["id"], destructive=True),
        tool("puffin_clear_area", "Clear all removable furniture, buildings, trees and decorations "
             "from the current island or room. Use the current area ID from puffin_area. For "
             "another island travel there first. Set include_rooms=true to also empty interiors, "
             "include_tiles=true to reset painted ground. Or filter by object kind. Preview with "
             "preview=true. Reports skipped protected or occupied pieces. One puffin_history undo "
             "restores the entire edit.",
             {"area": item, "kind": kind, "include_rooms": flag, "include_tiles": flag,
              "preview": flag}, ["area"], destructive=True),
        tool("puffin_paint", "Paint a rectangle of one-metre tiles from integer x,z toward positive "
             "X and Z. Width and depth default to 1. Use preview=true to check without saving. "
             "Water and meadow are outdoor brushes. Undo restores earlier finishes.",
             {"kind": choice("path", "floor", "water", "meadow"), "style": style,
              "x": integer(-19, 18), "z": integer(-15, 14), "width": integer(1, 10),
              "depth": integer(1, 10), "preview": flag}, ["kind", "x", "z"]),
        tool("puffin_history", "Undo or redo one agent change in this area. Stops at a player edit. "
             "See puffin_area for availability.", {"action": choice("undo", "redo")}, ["action"]),
        tool("puffin_walk", "Walk the player to open ground in the current area using normal "
             "pathfinding. Poll puffin_area to check progress. Use stop=true alone to cancel.",
             {"x": number(-30, 30), "z": number(-30, 30), "stop": flag}, []),
        tool("puffin_camera", "Set the walking camera orbit yaw, downward pitch or zoom distance. "
             "Zoom is in metres and obeys the configured walking camera limits. "
             "Use reset=true alone for defaults. Keeps desktop app focus intact.",
             {"yaw": angle, "pitch": number(7, 64), "zoom": number(1, 80), "reset": flag}, []),
        tool("puffin_travel", "Visit an island by ID from puffin_area with optional x,z, enter a "
             "local house or shop by object ID, exit a room, go home or go to a local object. "
             "Room transitions take a moment. Check puffin_area after arrival.",
             {"action": choice("island", "enter", "exit", "home", "object"), "id": item,
              **point}, ["action"]),
        tool("puffin_interact", "Sit on a seat, stand, open or close a door or gate, or turn an "
             "unlinked in-game desk lamp, wall light or fan on or off. Hold an item from pockets "
             "or put it away. Supply an ID except for stand and put_away. In-game actions only.",
             {"action": choice("sit", "stand", "open", "close", "on", "off", "hold", "put_away"),
              "id": item},
             ["action"]),
    ]
