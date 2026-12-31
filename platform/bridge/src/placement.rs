//! Surface tags supplement the layout's collision and mounting checks. Apply
//! them to new placements and altered terrain, so older saves still load.
use super::{Item, Land, Obb, outdoors, tile_cell};
use glam::{IVec2, Mat2, Vec2};
use serde::Deserialize;
use serde_json::Value;
use std::collections::{BTreeMap, HashMap, HashSet};

#[derive(Clone, Copy, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
enum Tag {
    Dry,
    Soil,
    Path,
    Floor,
    Water,
    Crossing,
    Cover,
    Tabletop,
    Wall,
}

#[derive(Default, Deserialize)]
#[serde(default)]
pub(super) struct Rule {
    allow: Vec<Tag>,
    exclude: Vec<Tag>,
}

impl Rule {
    fn allows(&self, surface: Surface) -> bool {
        let tags = surface.tags();

        self.allow.iter().any(|tag| tags.contains(tag)) && self.exclude.iter().all(|tag| !tags.contains(tag))
    }

    fn tabletop_only(&self) -> bool {
        self.allow == [Tag::Tabletop]
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Surface {
    Soil,
    Path,
    Floor,
    Water,
    Crossing,
    Cover,
    Tabletop,
    Wall,
}

impl Surface {
    fn tags(self) -> &'static [Tag] {
        match self {
            Self::Soil => &[Tag::Dry, Tag::Soil],
            Self::Path => &[Tag::Dry, Tag::Path],
            Self::Floor => &[Tag::Dry, Tag::Floor],
            Self::Water => &[Tag::Water],
            Self::Crossing => &[Tag::Water, Tag::Crossing],
            Self::Cover => &[Tag::Dry, Tag::Cover],
            Self::Tabletop => &[Tag::Tabletop],
            Self::Wall => &[Tag::Wall],
        }
    }

    fn accepts(self, item: &Item) -> bool {
        let rule = &item.spec().placement;

        if item.packed && !rule.tabletop_only() {
            return self.tags().contains(&Tag::Dry);
        }

        rule.allows(self)
    }

    fn rejection(self, item: &Item) -> String {
        let label = item.label();

        if item.spec().placement.tabletop_only() {
            return format!("Set {label} on a table or shelf.");
        }

        match self {
            Self::Water => format!("{label} cannot be placed in water."),
            Self::Crossing => format!("Keep water crossings clear of {label}."),

            Self::Path | Self::Floor | Self::Cover if item.spec().placement.allow.contains(&Tag::Soil) => {
                format!("{label} needs soil. Choose lawn or meadow.")
            }

            _ => format!("{label} cannot be placed on this surface."),
        }
    }
}

struct Terrain<'a>(HashMap<&'a str, HashMap<IVec2, Surface>>);

impl<'a> Terrain<'a> {
    fn new(tiles: impl IntoIterator<Item = (&'a String, &'a Value)>) -> Self {
        let mut regions = Self(HashMap::new());

        for (key, tile) in tiles {

            let Some((area, cell)) = tile_cell(key) else { continue };

            let surface = match tile["kind"].as_str() {
                Some("path") => Surface::Path,
                Some("floor") => Surface::Floor,
                Some("water") if tile["style"].as_f64().unwrap_or_default() >= 3. => Surface::Crossing,
                Some("water") => Surface::Water,
                _ => Surface::Soil,
            };

            regions.0.entry(area).or_default().insert(cell, surface);

        }

        regions
    }

    fn at(&self, area: &str, cell: IVec2) -> Surface {
        self.0
            .get(area)
            .and_then(|tiles| tiles.get(&cell))
            .copied()
            .unwrap_or_else(|| if outdoors(area) { Surface::Soil } else { Surface::Floor })
    }
}

pub(super) fn same_pose(a: &Item, b: &Item) -> bool {
    a.area == b.area
        && a.holder == b.holder
        && a.on == b.on
        && a.packed == b.packed
        && a.at() == b.at()
        && a.y == b.y
        && a.yaw == b.yaw
        && a.dimensions() == b.dimensions()
}

fn check_terrain(
    item: &Item,
    bounds: Obb,
    terrain: &Terrain<'_>,
    previous: Option<&Terrain<'_>>,
    clip: Option<(IVec2, IVec2)>,
) -> Result<(), String> {
    let mut lo = (bounds.center - bounds.span()).floor().as_ivec2();
    let mut hi = (bounds.center + bounds.span()).ceil().as_ivec2();

    if let Some((start, end)) = clip {

        lo = lo.max(start);
        hi = hi.min(end);

    }

    for z in lo.y..hi.y {
        for x in lo.x..hi.x {

            let cell = IVec2::new(x, z);
            let surface = terrain.at(&item.area, cell);

            if surface.accepts(item) || previous.is_some_and(|old| !old.at(&item.area, cell).accepts(item)) {
                continue;
            }

            let tile = Obb {
                center: cell.as_vec2() + Vec2::splat(0.5),
                half: Vec2::splat(0.5),
                axes: Mat2::IDENTITY,
            };

            // A footprint can meet a tile edge without occupying that tile.
            if bounds.touches(tile, -0.001) {
                return Err(surface.rejection(item));
            }

        }
    }

    Ok(())
}

/// Only edited cells can introduce a terrain conflict for a stationary item.
/// Elsewhere both sparse maps have the same default surface, so even older
/// placements retain their existing permission to stay.
pub(super) fn preview_tiles(land: &Land, edits: &BTreeMap<String, Value>) -> Result<(), String> {
    let cells: HashSet<_> = edits.keys().filter_map(|key| tile_cell(key)).collect();

    // Several keys can parse to the same cell. Resolve them in the same
    // string order as a commit, including a removal exposing an earlier key.
    let mut tiles: BTreeMap<_, _> = land
        .tiles
        .iter()
        .filter(|(key, _)| tile_cell(key).is_some_and(|pos| cells.contains(&pos)))
        .collect();
    let before = Terrain::new(tiles.iter().map(|(&key, &tile)| (key, tile)));

    tiles.extend(edits);

    let after = Terrain::new(tiles.into_iter().filter(|(_, tile)| !tile.is_null()));
    let mut edited_bounds = HashMap::new();

    // A style change can leave the surface unchanged. Clip the usual
    // row-major footprint walk to each area's actual surface changes.
    for (area, cell) in cells {
        if before.at(area, cell) != after.at(area, cell) {

            let end = cell + IVec2::ONE;
            let span = edited_bounds.entry(area).or_insert((cell, end));

            span.0 = span.0.min(cell);
            span.1 = span.1.max(end);

        }
    }

    if edited_bounds.is_empty() {
        return Ok(());
    }

    for item in land.objects.values() {
        if item.holder.is_empty()
            && item.on.is_empty()
            && let Some(&clip) = edited_bounds.get(item.area.as_str())
            && !item.spatial_spec().wall
        {
            check_terrain(item, item.bounds(true), &after, Some(&before), Some(clip))?;
        }
    }

    Ok(())
}

/// Collect covers or the occupants that cannot sit on them, preserving
/// object order within each area so a move reports the same first conflict.
fn cover_candidates<'a>(objects: impl Iterator<Item = &'a Item>, covers: bool) -> HashMap<&'a str, Vec<(&'a Item, Obb)>> {
    let mut areas = HashMap::new();

    for item in objects.filter(|item| item.holder.is_empty() && item.on.is_empty()) {

        let spec = item.spatial_spec();

        if spec.wall || spec.roof || spec.under != covers {
            continue;
        }

        if !spec.under && Surface::Cover.accepts(item) {
            continue;
        }

        areas
            .entry(item.area.as_str())
            .or_insert_with(Vec::new)
            .push((item, item.bounds(true)));

    }

    areas
}

/// Check surfaces after layout validation, keeping older placements valid
/// until they move or a terrain edit introduces a new conflict.
///
/// # Errors
/// Returns the first surface rejection in object order.
pub(super) fn validate<'a>(
    previous: &Land,
    tiles: impl Iterator<Item = (&'a String, &'a Value)> + Clone,
    changed: &HashSet<String>,
    ground_edited: bool,
    objects: impl Iterator<Item = &'a Item> + Clone,
) -> Result<(), String> {
    let mut terrain = None;
    let mut old_terrain = None;
    let mut covers = None;
    let mut occupants = None;

    for item in objects.clone().filter(|item| item.holder.is_empty()) {

        let moved = changed.contains(&item.id) && !previous.objects.get(&item.id).is_some_and(|old| same_pose(old, item));

        if !moved && !ground_edited {
            continue;
        }

        let spec = item.spatial_spec();

        if spec.wall || !item.on.is_empty() {

            let surface = if spec.wall { Surface::Wall } else { Surface::Tabletop };

            if moved && !surface.accepts(item) {
                return Err(surface.rejection(item));
            }

            continue;

        }

        let bounds = item.bounds(true);

        let old = if moved {
            None
        } else {
            Some(&*old_terrain.get_or_insert_with(|| Terrain::new(&previous.tiles)))
        };

        check_terrain(item, bounds, terrain.get_or_insert_with(|| Terrain::new(tiles.clone())), old, None)?;

        // Rugs and loose river steps provide no soil. Index each side only
        // when a moved ground item needs to check the opposite side.
        if !moved || spec.roof {
            continue;
        }

        let candidates = if spec.under {
            &mut occupants
        } else if !Surface::Cover.accepts(item) {
            &mut covers
        } else {
            continue;
        };

        let areas = candidates.get_or_insert_with(|| cover_candidates(objects.clone(), !spec.under));
        let Some(neighbors) = areas.get(item.area.as_str()) else { continue };

        for &(other, other_bounds) in neighbors {
            if bounds.touches(other_bounds, -0.001) {

                let occupant = if spec.under { other } else { item };

                return Err(Surface::Cover.rejection(occupant));

            }
        }

    }

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::super::{ITEMS, Layout};
    use serde_json::{Value, json};
    use std::{fs, path::Path};

    fn edit(world: &mut Layout, root: &Path, patch: Value, commit: bool) -> Result<Value, String> {
        world.apply(root, &patch.to_string(), commit)
    }

    // Commit the same patch against a fresh copy. Only the receipt's revision
    // differs. Neither a successful nor a rejected preview can touch the save.
    fn compare_preview(world: &mut Layout, root: &Path, patch: Value) -> Result<Value, String> {
        let before = world.state();
        let params = patch.to_string();
        let path = root.join("island.json");
        let saved = fs::read(&path).unwrap();
        let mut reference = Layout::default();

        reference.read(root).unwrap();

        let actual = world.apply(root, &params, false);
        let scratch = tempfile::tempdir().unwrap();

        let expected = reference.apply(scratch.path(), &params, true).map(|mut receipt| {

            assert_eq!(receipt["revision"], before["revision"].as_u64().unwrap() + 1);

            receipt["revision"] = before["revision"].clone();
            receipt

        });

        assert_eq!(actual, expected, "{patch}");
        assert_eq!(world.state(), before);
        assert_eq!(fs::read(path).unwrap(), saved);

        assert!(!root.join("island.last.json").exists());

        actual
    }

    #[test]
    fn tile_previews_preserve_old_placements_aliases_and_conflict_order() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut world = Layout::default();
        let water = json!({"kind":"water","style":0});
        let crossing = json!({"kind":"water","style":3});
        let lawn = json!({"kind":"meadow","style":1});
        let path = json!({"kind":"path","style":2});

        let saved = json!({
            "revision":7,
            "objects":{
                "a":{"id":"a","kind":"plant","name":"Palm","x":0.8,"z":0.5,"yaw":0.6},
                "b":{"id":"b","kind":"flowers","name":"Daisy","x":-3.5,"z":0.5},
                "c":{"id":"c","kind":"rock","name":"Stone","x":4.5,"z":0.5},
                "d":{"id":"d","kind":"stepping_stones","name":"Steps","x":8.5,"z":1}
            },
            "tiles":{"bay:0:0":water,"bay:-4:+0":water,"bay:-4:0":lawn,"bay:4:0":water}
        });

        fs::write(root.join("island.json"), saved.to_string()).unwrap();
        world.read(root).unwrap();

        for tiles in [
            json!({"bay:0:0":crossing}),
            json!({"bay:0:0":null,"missing":null}),
            json!({"bay:-4:+0":path}),
            json!({"bay:-4:0":null,"bay:-4:+0":null}),
            json!({"bay:7:0":crossing,"bay:8:2":crossing}),
            json!({"bay:4:0":null,"bay:5:0":water}),
        ] {

            let receipt = compare_preview(&mut world, root, json!({"tiles":tiles,"revision":7})).unwrap();

            assert_eq!(receipt, json!({"ok":true,"revision":7}));

        }

        for (tiles, reason) in [
            (json!({"bay:1:0":water,"bay:-4:0":path}), "Palm cannot be placed in water."),
            (json!({"bay:-4:0":null}), "Daisy cannot be placed in water."),
            (json!({"bay:-4:00":path}), "Daisy needs soil. Choose lawn or meadow."),
            (json!({"bay:4:0":crossing}), "Keep water crossings clear of Stone."),
            (json!({"bay:8:1":crossing}), "Keep water crossings clear of Steps."),
            (
                json!({"bay:1:0":water,"bay:19:0":lawn}),
                "Remove flooring outside the new room first.",
            ),
        ] {

            let patch = json!({"tiles":tiles,"player":["bay",4.5,0.5]});

            assert_eq!(compare_preview(&mut world, root, patch).unwrap_err(), reason);

        }
    }

    #[test]
    fn tile_previews_check_full_footprints_in_row_order_across_areas() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut world = Layout::default();
        let island = "bay_00000000000000000000000000000001";

        let setup = json!({
            "islands":{(island):{"name":"Brook","style":"bay"}},
            "put":[
                {"id":"a","kind":"chair","name":"Seat"},
                {"id":"b","kind":"wall_clock","name":"Clock","packed":true,"x":3.5,"z":0.5},
                {"id":"c","kind":"roof","name":"Roof","x":6.,"z":1.,"y":2.64},
                {"id":"d","kind":"shared.qa.bar","shared_size":[4.6,0.2,1.0],"x":10.5,"z":5.5,"yaw":std::f32::consts::FRAC_PI_4},
                {"id":"e","kind":"tulips","name":"Flower","area":island,"x":0.5,"z":0.5}
            ]
        });

        let water = json!({"kind":"water","style":0});
        let crossing = json!({"kind":"water","style":4});

        edit(&mut world, root, setup, true).unwrap();

        // Both cells touch the chair. The first row wins over string-key order.
        for (tiles, reason) in [
            (json!({"bay:-1:0":water,"bay:0:-1":crossing}), "Keep water crossings clear of Seat."),
            (json!({"bay:3:0":water}), "Clock cannot be placed in water."),
            (json!({"bay:5:0":water}), "Roof cannot be placed in water."),
            (json!({"bay:12:3":water}), "Shared object cannot be placed in water."),
            (
                json!({"bay:14:0":water,(format!("{island}:0:0")):water}),
                "Flower cannot be placed in water.",
            ),
        ] {
            assert_eq!(compare_preview(&mut world, root, json!({"tiles":tiles})).unwrap_err(), reason);
        }

        // This corner lies inside the rotated bar's bounding box but outside its footprint.
        compare_preview(&mut world, root, json!({"tiles":{"bay:12:7":water}})).unwrap();
    }

    #[test]
    fn tile_previews_keep_player_revision_and_mixed_patch_checks() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut world = Layout::default();
        let tiles = json!({"bay:2:1":{"kind":"path","style":1}});
        let chair = json!({"id":"chair","kind":"chair"});

        edit(&mut world, root, json!({"put":[chair]}), true).unwrap();

        for bad in [
            json!({"kind":"path","style":1.5}),
            json!({"kind":"water","style":6}),
            json!({"kind":"chair","style":0}),
            json!({"kind":"floor"}),
        ] {

            let patch = json!({"tiles":{"bay:2:1":bad}});

            assert_eq!(
                compare_preview(&mut world, root, patch).unwrap_err(),
                "Remove flooring outside the new room first."
            );

        }

        for (fields, reason) in [
            (json!({"player":["bay",0,0]}), "Step out of the way before placing this."),
            (json!({"player":["gone",0,0]}), "Leave the room first."),
            (json!({"player":["@office",16,0]}), "Move closer to the middle of the room first."),
            (json!({"revision":0,"player":["gone",0,0]}), "The island changed. Please retry."),
            (json!({"pocket_slots":0}), "Choose between 1 and 10 pocket slots."),
            (json!({"put":[{"id":"chair","kind":"desk"}]}), "Item type cannot be changed."),
            (json!({"islands":{"bad":{}}}), "Choose a valid island and name."),
            (
                json!({"locations":{"bad":{"kind":"office","name":"Office","areas":{}}}}),
                "Choose a valid location and name.",
            ),
            (
                json!({"shelve":{"chair":"Home"}}),
                "Finish the current move before changing the archive.",
            ),
            (
                json!({"retrieve":{"chair":null}}),
                "Finish the current move before changing the archive.",
            ),
        ] {

            let mut patch = fields;

            patch["tiles"] = tiles.clone();

            assert_eq!(compare_preview(&mut world, root, patch).unwrap_err(), reason);

        }

        let remove = json!({"tiles":tiles,"remove":["chair"],"player":["bay",0,0]});

        compare_preview(&mut world, root, remove).unwrap();

        let spill = compare_preview(&mut world, root, json!({"tiles":tiles,"spill":true})).unwrap();

        assert_eq!(spill["spilled"], json!([]));
    }

    #[test]
    fn catalog_has_a_placement_rule_for_every_placeable_kind() {
        for (kind, spec) in ITEMS.iter().filter(|(_, spec)| !spec.paint) {

            assert!(!spec.placement.allow.is_empty(), "{kind}");

            assert_eq!(spec.placement.allow.contains(&super::Tag::Tabletop), spec.small, "{kind}");
            assert_eq!(spec.placement.allow.contains(&super::Tag::Wall), spec.wall, "{kind}");

        }
    }

    #[test]
    fn moving_cover_checks_only_ground_occupants_in_order_on_its_own_island() {
        let directory = tempfile::tempdir().unwrap();
        let root = directory.path();
        let mut world = Layout::default();
        let island = "bay_1aa1b295cfe94da6b88c4fa49ff1c572";

        let setup = json!({
            "islands":{(island):{"name":"Cedar","style":"bay"}},
            "put":[
                {"id":"away","kind":"flowers","area":island},
                {"id":"bagged","kind":"flowers","holder":"bag"},
                {"id":"boxed","kind":"flowers","packed":true},
                {"id":"right","kind":"flowers","name":"Right","x":4.6},
                {"id":"left","kind":"tulips","name":"Left","x":3.4}
            ]
        });

        edit(&mut world, root, setup, true).unwrap();
        edit(&mut world, root, json!({"put":[{"id":"rug","kind":"rug"}]}), true).unwrap();

        let original = world.state();

        for commit in [false, true] {

            let patch = json!({"put":[{"id":"rug","kind":"rug","x":4}]});

            assert_eq!(
                edit(&mut world, root, patch, commit).unwrap_err(),
                "Left needs soil. Choose lawn or meadow."
            );
            assert_eq!(world.state(), original);

        }
    }

    #[test]
    fn moving_onto_cover_keeps_terrain_and_cover_errors_in_item_order() {
        let directory = tempfile::tempdir().unwrap();
        let root = directory.path();
        let mut world = Layout::default();
        let setup = json!({"put":[{"id":"rug","kind":"rug"}],"tiles":{"bay:4:0":{"kind":"water","style":1}}});

        edit(&mut world, root, setup, true).unwrap();

        for (wet, expected) in [
            ("a", "Wet cannot be placed in water."),
            ("z", "Dry needs soil. Choose lawn or meadow."),
        ] {

            let patch = json!({"put":[
                {"id":"0cover","kind":"rug","x":-6},
                {"id":"1plant","kind":"flowers","x":8},
                {"id":"dry","kind":"flowers","name":"Dry"},
                {"id":wet,"kind":"flowers","name":"Wet","x":4.5,"z":0.5}
            ]});

            assert_eq!(edit(&mut world, root, patch, false).unwrap_err(), expected);

        }
    }

    #[test]
    fn office_location_tags_follow_supports_containers_and_parcels() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut world = Layout::default();

        let setup = json!({"put":[
            {"id":"table","kind":"desk","area":"@office"},
            {"id":"pens","kind":"office_supplies","on":"table","y":0.86},
            {"id":"chest","kind":"case","area":"@office_annex"},
            {"id":"spare","kind":"office_supplies","holder":"chest"},
            {"id":"house","kind":"house","x":-8},
            {"id":"island_table","kind":"desk"},
            {"id":"parcel","kind":"office_chair","packed":true,"holder":"bag"}
        ]});

        edit(&mut world, root, setup, true).unwrap();

        let before = world.state();

        for invalid in [
            json!({"id":"tall","kind":"christmas_tree","area":"@office","x":5}),
            json!({"id":"tree","kind":"fir","area":"@office_annex","packed":true,"x":5}),
            json!({"id":"home","kind":"house","area":"@office","x":8}),
            json!({"id":"chair","kind":"office_chair","area":"house"}),
            json!({"id":"parcel","kind":"office_chair","packed":true,"x":5}),
            json!({"id":"pens","kind":"office_supplies","area":"@office","on":"island_table","y":0.86}),
            json!({"id":"table","kind":"desk","x":6}),
            json!({"id":"chest","kind":"case","x":6}),
        ] {
            for commit in [false, true] {

                let error = edit(&mut world, root, json!({"put":[invalid]}), commit).unwrap_err();

                assert!(error.contains("location"), "{invalid}: {error}");

                assert_eq!(world.state(), before);

            }
        }

        for brush in ["meadow", "path", "water"] {

            let paint = json!({"tiles":{"@office:1:2":{"kind":brush,"style":0}}});

            assert!(edit(&mut world, root, paint, true).is_err());

        }

        let unpack = json!({"put":[{"id":"parcel","kind":"office_chair","area":"@office","x":3}]});

        edit(&mut world, root, unpack, true).unwrap();

        assert_eq!(world.read(root).unwrap()["objects"]["parcel"]["area"], "@office");
    }

    #[test]
    fn stored_groups_must_have_a_shared_destination_including_packed_contents() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut world = Layout::default();

        let stored = json!({"put":[
            {"id":"box","kind":"case","holder":"bag","packed":true,"group":"set"},
            {"id":"pens","kind":"office_supplies","holder":"box","packed":true},
            {"id":"seat","kind":"chair","holder":"bag","slot":1,"packed":true,"group":"set"}
        ]});

        edit(&mut world, root, stored, true).unwrap();

        let incompatible = json!({"put":[{"id":"pine","kind":"fir","holder":"bag","slot":2,"packed":true,"group":"set"}]});

        let mut place = json!({"put":[
            {"id":"box","kind":"case","packed":true,"group":"set"},
            {"id":"seat","kind":"chair","x":2,"group":"set"}
        ]});

        for commit in [false, true] {

            assert!(edit(&mut world, root, place.clone(), commit).unwrap_err().contains("location"));
            assert!(
                edit(&mut world, root, incompatible.clone(), commit)
                    .unwrap_err()
                    .contains("location")
            );

        }

        for object in place["put"].as_array_mut().unwrap() {
            object["area"] = json!("@office");
        }

        edit(&mut world, root, place, true).unwrap();

        assert_eq!(world.read(root).unwrap()["objects"]["pens"]["holder"], "box");
    }

    #[test]
    fn wet_ground_checks_the_rotated_footprint_and_exclusions_override_water() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut world = Layout::default();

        edit(
            &mut world,
            root,
            json!({"tiles":{
                "bay:2:0":{"kind":"water","style":1},
                "bay:5:0":{"kind":"water","style":4.0}
            }}),
            true,
        )
        .unwrap();

        for kind in ["plant", "computer", "paper", "meeting_banner"] {

            let patch = json!({"put":[{"id":"prop","kind":kind,"x":1.91,"z":0.5,"yaw":0.6}]});
            let before = world.state();

            for commit in [false, true] {

                assert!(
                    edit(&mut world, root, patch.clone(), commit).unwrap_err().contains("in water"),
                    "{kind}"
                );

                assert_eq!(world.state(), before);

            }

        }

        edit(
            &mut world,
            root,
            json!({"put":[{"id":"steps","kind":"stepping_stones","x":2.5,"z":0.5}]}),
            true,
        )
        .unwrap();

        let crossing = json!({"put":[{"id":"rock","kind":"rock","x":5.5,"z":0.5}]});

        assert!(edit(&mut world, root, crossing, false).unwrap_err().contains("crossings"));

        let paint = json!({"tiles":{"bay:2:0":{"kind":"water","style":3}}});

        assert!(edit(&mut world, root, paint, true).unwrap_err().contains("crossings"));
    }

    #[test]
    fn props_can_use_their_tagged_surfaces_and_brushes_cannot_invalidate_them() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut world = Layout::default();

        edit(
            &mut world,
            root,
            json!({"put":[
                {"id":"table","kind":"table","x":5.,"z":5.},
                {"id":"cake","kind":"gingerbread","on":"table","y":0.72},
                {"id":"flowers","kind":"tulips","x":1.5,"z":2.5},
                {"id":"palm","kind":"plant","x":3.5,"z":2.5},
                {"id":"rug","kind":"rug","x":5.,"z":5.}
            ], "tiles":{
                "bay:1:2":{"kind":"meadow","style":3},
                "bay:3:2":{"kind":"path","style":0}
            }}),
            true,
        )
        .unwrap();

        for kind in ["path", "floor"] {

            let patch = json!({"tiles":{"bay:1:2":{"kind":kind,"style":0}}});

            assert!(edit(&mut world, root, patch, true).unwrap_err().contains("needs soil"));

        }

        let cover = json!({"put":[{"id":"rug","kind":"rug","x":1.5,"z":2.5}]});

        assert!(edit(&mut world, root, cover, true).unwrap_err().contains("needs soil"));

        for packed in [false, true] {

            let cake = json!({"put":[{"id":"cake","kind":"gingerbread","x":0.5,"z":0.5,"packed":packed}]});

            assert!(edit(&mut world, root, cake, false).unwrap_err().contains("table or shelf"));

        }

        let wet = json!({"tiles":{"bay:5:5":{"kind":"water","style":2}}});

        assert!(edit(&mut world, root, wet, true).unwrap_err().contains("in water"));

        let before = world.state();

        world.read(root).unwrap();

        assert_eq!(world.state(), before);
    }

    #[test]
    fn older_placements_can_load_and_receive_metadata_edits_or_move_to_safety() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();

        fs::write(
            root.join("island.json"),
            json!({
                "objects":{"palm":{"id":"palm","kind":"plant","x":0.8,"z":0.5}},
                "tiles":{"bay:0:0":{"kind":"water","style":0}},
                "revision":7
            })
            .to_string(),
        )
        .unwrap();

        let mut world = Layout::default();

        assert_eq!(world.read(root).unwrap()["recovered"], false);

        let rename = json!({"put":[{"id":"palm","kind":"plant","x":0.8,"z":0.5,"name":"Old palm"}]});

        edit(&mut world, root, rename, true).unwrap();

        let widen = json!({"tiles":{"bay:1:0":{"kind":"water","style":0}}});

        assert!(edit(&mut world, root, widen, true).unwrap_err().contains("in water"));

        let relocate = json!({"put":[{"id":"palm","kind":"plant","x":3.5,"z":0.5,"name":"Old palm"}]});

        edit(&mut world, root, relocate, true).unwrap();

        assert_eq!(world.read(root).unwrap()["objects"]["palm"]["x"], 3.5);
    }
}
