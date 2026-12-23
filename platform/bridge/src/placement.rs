//! Surface tags supplement the layout's collision and mounting checks. Apply
//! them to new placements and altered terrain, so older saves still load.
use super::{Item, Land, Obb, outdoors, tile_cell};
use glam::{IVec2, Mat2, Vec2};
use serde::Deserialize;
use std::collections::{HashMap, HashSet};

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

#[derive(Clone, Copy)]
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
    fn new(land: &'a Land) -> Self {
        let mut regions = Self(HashMap::new());

        for (key, tile) in &land.tiles {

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

fn check_terrain(item: &Item, bounds: Obb, terrain: &Terrain<'_>, previous: Option<&Terrain<'_>>) -> Result<(), String> {
    let lo = (bounds.center - bounds.span()).floor().as_ivec2();
    let hi = (bounds.center + bounds.span()).ceil().as_ivec2();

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

fn on_ground(item: &Item) -> bool {
    item.holder.is_empty() && item.on.is_empty() && !item.spatial_spec().wall && !item.spatial_spec().roof
}

// Rugs and loose river steps can sit under compatible dry pieces. They
// provide no soil and do not turn the terrain below into solid ground.
fn check_cover(item: &Item, bounds: Obb, next: &Land) -> Result<(), String> {
    let is_cover = item.spatial_spec().under;

    if !is_cover && Surface::Cover.accepts(item) {
        return Ok(());
    }

    for other in next.objects.values().filter(|other| other.area == item.area && on_ground(other)) {

        if other.spatial_spec().under == is_cover {
            continue;
        }

        let occupant = if is_cover { other } else { item };

        if !Surface::Cover.accepts(occupant) && bounds.touches(other.bounds(true), -0.001) {
            return Err(Surface::Cover.rejection(occupant));
        }

    }

    Ok(())
}

pub(super) fn validate(previous: &Land, next: &Land, changed: &HashSet<String>, ground_edited: bool) -> Result<(), String> {
    let mut terrain = None;
    let mut old_terrain = None;

    for item in next.objects.values().filter(|item| item.holder.is_empty()) {

        let moved = changed.contains(&item.id) && !previous.objects.get(&item.id).is_some_and(|old| same_pose(old, item));

        if !moved && !ground_edited {
            continue;
        }

        if item.spatial_spec().wall || !item.on.is_empty() {

            let surface = if item.spatial_spec().wall {
                Surface::Wall
            } else {
                Surface::Tabletop
            };

            if moved && !surface.accepts(item) {
                return Err(surface.rejection(item));
            }

            continue;

        }

        let bounds = item.bounds(true);

        let old = if moved {
            None
        } else {
            Some(&*old_terrain.get_or_insert_with(|| Terrain::new(previous)))
        };

        check_terrain(item, bounds, terrain.get_or_insert_with(|| Terrain::new(next)), old)?;

        if moved && on_ground(item) {
            check_cover(item, bounds, next)?;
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

    #[test]
    fn catalog_has_a_placement_rule_for_every_placeable_kind() {
        for (kind, spec) in ITEMS.iter().filter(|(_, spec)| !spec.paint) {

            assert!(!spec.placement.allow.is_empty(), "{kind}");

            assert_eq!(spec.placement.allow.contains(&super::Tag::Tabletop), spec.small, "{kind}");
            assert_eq!(spec.placement.allow.contains(&super::Tag::Wall), spec.wall, "{kind}");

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
