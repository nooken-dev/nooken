//! Resolve a container's direct children before applying the removal. This
//! only suggests floor positions. Layout::apply validates and saves the whole
//! edit, so even a packed room can never lose a file or orphan a nested drive.
use super::{Item, Land, Mat2, Obb, Patch, Vec2, outdoors, plots};
use std::collections::{BTreeMap, HashSet};

// A mounted device (e.g. a USB drive on a desk) has local coordinates.
fn pose<'a>(land: &'a Land, item: &'a Item) -> (&'a str, Obb) {
    let mut bounds = item.bounds(true);
    if let Some(base) = land.objects.get(&item.on) {
        let support = base.bounds(true);
        bounds.center = support.center + support.axes * bounds.center;
        bounds.axes = support.axes * bounds.axes;
        (&base.area, bounds)
    } else {
        (&item.area, bounds)
    }
}

fn obstacles(
    land: &Land,
    area: &str,
    omit: &HashSet<&str>,
    player: Vec2,
    limits: Vec2,
) -> Vec<Obb> {
    let block = |center, half| Obb {
        center,
        half,
        axes: Mat2::IDENTITY,
    };
    let mut occupied = vec![block(player, Vec2::splat(0.42))];
    if !outdoors(area) {
        occupied.push(block(Vec2::new(0., limits.y - 0.73), Vec2::new(0.84, 0.73)));
    }
    for o in land.objects.values() {
        if omit.contains(o.id.as_str()) || !o.holder.is_empty() || o.spec().under || o.spec().roof {
            continue;
        }
        let (place, bounds) = pose(land, o);
        if place != area {
            continue;
        }
        occupied.push(bounds);
        if o.spec().room {
            occupied.push(plots::landing(bounds));
        }
    }
    let prefix = format!("{area}:");
    for (key, tile) in &land.tiles {
        if tile["kind"] != "water" {
            continue;
        }
        if let Some((x, z)) = key.strip_prefix(&prefix).and_then(|k| k.split_once(':'))
            && let (Ok(x), Ok(z)) = (x.parse::<f32>(), z.parse::<f32>())
        {
            occupied.push(block(Vec2::new(x + 0.5, z + 0.5), Vec2::splat(0.5)));
        }
    }
    occupied
}

// Fill staggered rows from the centre out. Reuse the remaining candidates
// for each shape, even for a 256-file drive. No repeated world validations.
fn offsets(item: &Item, radius: f32, gap: f32) -> Vec<Vec2> {
    let [w, d, _] = item.dimensions();
    let step = Vec2::new(w + gap, d + gap);
    let width = (radius / step.x).ceil() as i32;
    let depth = (radius / step.y).ceil() as i32;
    let mut cells = Vec::new();
    for row in -depth..=depth {
        for col in -width..=width {
            let p = Vec2::new(col as f32 + (row & 1) as f32 * 0.5, row as f32) * step;
            if p.length_squared() <= radius * radius {
                cells.push(p);
            }
        }
    }
    cells.sort_by(|a, b| b.length_squared().total_cmp(&a.length_squared()));
    cells
}

pub(super) fn plan(land: &Land, patch: &Patch) -> Result<Vec<Item>, String> {
    let mut omit: HashSet<_> = patch.remove.iter().map(String::as_str).collect();
    let mut contents = BTreeMap::<&str, Vec<&Item>>::new();
    for item in land.objects.values() {
        let parent = if item.holder.is_empty() {
            &item.on
        } else {
            &item.holder
        };
        if omit.contains(parent.as_str())
            && !omit.contains(item.id.as_str())
            && !patch.put.iter().any(|m| m.id == item.id)
        {
            if item.spec().wall {
                return Err("Take the decorations off the wall first.".into());
            }
            contents.entry(parent).or_default().push(item);
        }
    }
    if contents.is_empty() {
        return Ok(Vec::new());
    }
    let (area, x, z) = patch
        .player
        .as_ref()
        .ok_or("Choose a container in the current area.")?;
    let limits = land.dimensions(area).ok_or("Visit this area first.")?;
    omit.extend(contents.values().flatten().map(|o| o.id.as_str()));
    let mut occupied = obstacles(land, area, &omit, Vec2::new(*x, *z), limits);
    let mut drops = Vec::new();
    for (id, mut children) in contents {
        let source = land.objects.get(id).ok_or("This container moved.")?;
        let (place, origin) = pose(land, source);
        if place != area || !source.holder.is_empty() {
            return Err("Visit this container first.".into());
        }
        let radius = (0.65 * (children.len() as f32).sqrt()).max(2.6);
        // Give a few items more room to tumble and be picked individually.
        let gap = if children.len() <= 12 { 0.23 } else { 0.09 };
        let mut available = BTreeMap::new();
        children.sort_by_key(|o| o.slot as usize);
        for (i, child) in children.into_iter().enumerate() {
            let mut item = child.clone();
            item.holder.clear();
            item.on.clear();
            item.slot = 0.;
            item.area.clone_from(area);
            item.y = 0.;
            item.yaw = -origin.axes.x_axis.to_angle() + (i as f32 * 2.4).sin() * 0.055;
            let cells = available
                .entry(&child.kind)
                .or_insert_with(|| offsets(child, radius, gap));
            loop {
                let offset = cells
                    .pop()
                    .ok_or("Clear a little more floor space near this container first.")?;
                let spot = origin.center + origin.axes * offset;
                item.x = spot.x;
                item.z = spot.y;
                let b = item.bounds(true);
                if (spot.abs() + b.span()).cmple(limits).all()
                    && occupied.iter().all(|other| !b.touches(*other, 0.018))
                {
                    occupied.push(b);
                    drops.push(item);
                    break;
                }
            }
        }
    }
    Ok(drops)
}

#[cfg(test)]
mod tests {
    use super::super::{Layout, Vec2, tests::commit};
    use serde_json::json;

    #[test]
    fn full_shelf_releases_one_layer_in_the_right_room() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut world = Layout::default();
        let mut items = vec![
            json!({"id":"office","kind":"house"}),
            json!({"id":"s","kind":"shelf","area":"office","x":-4.8,"z":-4.,"yaw":0.31}),
            json!({"id":"drive","kind":"usb","holder":"s"}),
            json!({"id":"inside","kind":"paper","holder":"drive","asset":"untouched"}),
            json!({"id":"desk","kind":"desk","area":"office","x":-3.,"z":-2.}),
        ];
        for i in 1..48 {
            items.push(json!({"id":format!("p{i}"),"kind":"paper","holder":"s","slot":i}));
        }
        commit(&mut world, root, json!({"put":items})).unwrap();
        let patch = json!({"remove":["s"],"spill":true,"player":["office",-4.8,-3.]});
        let before = world.state();
        let preview = world.apply(root, &patch.to_string(), false).unwrap();
        assert_eq!(world.state(), before);
        let result = commit(&mut world, root, patch).unwrap();
        assert_eq!(preview["spilled"], result["spilled"]);
        assert_eq!(result["spilled"].as_array().unwrap().len(), 48);
        let after = world.read(root).unwrap();
        assert_eq!(after["objects"]["inside"], before["objects"]["inside"]);
        assert!(!world.data.objects.contains_key("s"));
        for o in world
            .data
            .objects
            .values()
            .filter(|o| o.kind == "paper" && o.id != "inside" || o.id == "drive")
        {
            assert!(o.stand() && o.area == "office" && o.y == 0.);
            assert!(o.at().distance(Vec2::new(-4.8, -3.)) > 0.35);
        }
    }

    #[test]
    fn mounted_drive_drops_beside_its_desk_only_on_explicit_request() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut world = Layout::default();
        let mut items = vec![
            json!({"id":"desk","kind":"desk","x":7.5,"z":-3.,"yaw":0.47}),
            json!({"id":"drive","kind":"usb","on":"desk","x":0.44,"y":0.86}),
        ];
        for i in 0..256 {
            items.push(json!({"id":format!("p{i}"),"kind":"paper","holder":"drive","slot":i}));
        }
        commit(&mut world, root, json!({"put":items})).unwrap();
        let before = world.state();
        assert!(commit(&mut world, root, json!({"remove":["drive"]})).is_err());
        assert_eq!(world.state(), before);
        let patch = json!({"remove":["drive"],"spill":true,"player":["bay",7.5,-1.8]});
        let result = commit(&mut world, root, patch).unwrap();
        assert_eq!(result["spilled"].as_array().unwrap().len(), 256);
        world.read(root).unwrap();
        let desk = &world.data.objects["desk"];
        for item in world.data.objects.values().filter(|o| o.kind == "paper") {
            assert!(item.stand() && item.area == "bay" && item.at().distance(desk.at()) < 6.);
            assert!(!item.bounds(true).touches(desk.bounds(true), 0.));
        }
    }

    #[test]
    fn no_dry_floor_keeps_all_items_and_the_container() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut world = Layout::default();
        let mut patch =
            json!({"put":[{"id":"case","kind":"case"},{"id":"disk","kind":"usb","holder":"case"}]});
        for x in -19..19 {
            for z in -15..15 {
                patch["tiles"][format!("bay:{x}:{z}")] = json!({"kind":"water","style":0});
            }
        }
        commit(&mut world, root, patch).unwrap();
        let before = world.state();
        let error = commit(
            &mut world,
            root,
            json!({"remove":["case"],"spill":true,"player":["bay",1.,1.]}),
        )
        .unwrap_err();
        assert!(error.contains("floor"), "{error}");
        world.read(root).unwrap();
        assert_eq!(world.state(), before);
    }
}
