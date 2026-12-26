//! Read-only placement previews for a single independent ground item.
use super::{Item, Land, Obb, Patch, item_spec, outdoors, placement, valid_id};

use std::{
    collections::{BTreeMap, HashSet},
    iter,
};

impl Land {
    /// Return the proposed item only when it cannot affect room dimensions,
    /// mounts, storage, groups, rover parking or the archive. Account for every
    /// patch field so a new operation cannot silently bypass its validation.
    pub(super) fn standalone_put<'a>(&self, patch: &'a Patch) -> Option<&'a Item> {
        let Patch {
            islands,
            locations,
            pocket_slots: None,
            put,
            shelve,
            retrieve,
            remove,
            spill: false,
            tiles,
            player,
            revision: _,
            drive_rover: None,
        } = patch
        else {
            return None;
        };

        let [item] = put.as_slice() else { return None };

        if !islands.is_empty()
            || !locations.is_empty()
            || !shelve.is_empty()
            || !retrieve.is_empty()
            || !remove.is_empty()
            || !tiles.is_empty()
            || player.as_ref().is_some_and(|(area, ..)| *area != item.area)
        {
            return None;
        }

        let spec = item_spec(&item.kind)?;

        if spec.room
            || spec.segment
            || spec.surface
            || spec.wall
            || spec.under
            || !spec.accept.is_empty()
            || item.kind == "moon_rover"
            || !valid_id(&item.id)
            || item.id == "bag"
            || outdoors(&item.id)
            || item.area == item.id
            || self.archive.contains_key(&item.id)
        {
            return None;
        }

        let independent = |object: &Item| object.kind == item.kind && object.stand() && !object.packed && object.group.is_empty();

        (independent(item) && self.objects.get(&item.id).is_none_or(independent)).then_some(item)
    }

    /// Validate one independent item and return the proposed walk blocks. The
    /// candidate is the only moved ground item, so appending it preserves the
    /// order of every conflict partner while omitting its old footprint.
    ///
    /// # Errors
    /// Returns the same record or placement error as a full edit.
    pub(super) fn preview_put(&self, item: &Item) -> Result<BTreeMap<String, Vec<Obb>>, String> {
        let neighbors = self.objects.iter().filter(|(_, other)| {

            if !other.holder.is_empty() || other.id == item.id {
                return false;
            }

            // Mounted coordinates belong to the support's area, which may
            // differ from the area saved on the accessory itself.
            let anchor = if other.on.is_empty() { other } else { &self.objects[&other.on] };

            anchor.area == item.area

        });

        let objects = neighbors.chain(iter::once((&item.id, item)));
        let changed = HashSet::from([item.id.clone()]);

        self.validate_objects(objects.clone(), Some(&changed), false)?;
        // This put changes neither terrain nor covers. Only the candidate
        // needs surface validation, including the same-pose exemption.
        placement::validate(self, self, &changed, false, iter::once(item))?;

        Ok(self.blocks_for(objects.map(|(_, object)| object)))
    }
}

#[cfg(test)]
mod tests {
    use super::super::{Layout, tests::commit};
    use serde_json::{Value, json};
    use std::{fs, path::Path};

    fn fixture(root: &Path) -> Layout {
        let mut layout = Layout::default();

        let setup = json!({
            "put":[
                {"id":"alpha","name":"First","kind":"chair","x":-0.6},
                {"id":"omega","name":"Second","kind":"chair","x":0.6},
                {"id":"moving","kind":"chair","x":6},
                {"id":"home","kind":"house","x":-9,"z":-5},
                {"id":"inside","kind":"chair","area":"home","x":2},
                {"id":"panel","kind":"wall","x":5,"z":6},
                {"id":"shelf","kind":"wall_shelf","area":"home","on":"panel","y":0.52,"z":0.15},
                {"id":"rug","kind":"rug","x":9,"z":6},
                {"id":"stored","kind":"usb","holder":"@locker"},
                {"id":"file","kind":"paper","holder":"bag"}
            ],
            "tiles":{
                "bay:-5:7":{"kind":"water","style":0},
                "bay:3:8":{"kind":"water","style":4},
                "bay:10:3":{"kind":"path","style":0}
            }
        });

        commit(&mut layout, root, setup).unwrap();
        commit(&mut layout, root, json!({"shelve":{"file":"Pockets"}})).unwrap();
        layout
    }

    // Use a real commit on a disposable copy as the oracle. Only a successful
    // commit advances the revision. Both previews and commits return a receipt.
    fn compare(layout: &mut Layout, root: &Path, patch: &Value, standalone: bool) -> Result<Value, String> {
        let before = layout.state();
        let files = || ["island.json", "island.last.json"].map(|name| fs::read(root.join(name)).unwrap());
        let saved = files();
        let text = patch.to_string();
        let directory = tempfile::tempdir().unwrap();

        let mut reference = Layout {
            data: layout.data.clone(),
            ..Layout::default()
        };

        let expected = reference.apply(directory.path(), &text, true).map(|mut receipt| {

            receipt["revision"] = before["revision"].clone();
            receipt

        });

        let actual = layout.apply(root, &text, false);

        assert_eq!(actual, expected, "{patch}");
        assert_eq!(layout.state(), before, "{patch}");
        assert_eq!(files(), saved, "{patch}");
        assert_eq!(
            layout.data.standalone_put(&serde_json::from_str(&text).unwrap()).is_some(),
            standalone,
            "{patch}"
        );

        actual
    }

    #[test]
    fn new_and_moved_chairs_keep_the_first_failure_and_current_revision() {
        let directory = tempfile::tempdir().unwrap();
        let root = directory.path();
        let mut layout = fixture(root);

        for identity in ["a", "moving", "z"] {
            for (position, player, failure) in [
                ([2., 7.5], [0., 5.], None),
                ([0., 0.], [0., 0.], Some("Give Seat and First a little more space.")),
                ([5., 6.64], [5., 6.64], Some("Make room between Souvenir shelf and Seat.")),
                ([-9., -2.06], [-9., -2.06], Some("Keep a clear landing outside each front door.")),
                ([-4.5, 7.5], [-4.5, 7.5], Some("Seat cannot be placed in water.")),
                ([3.5, 8.5], [3.5, 8.5], Some("Keep water crossings clear of Seat.")),
                ([9., 6.], [0., 5.], None),
                ([9., 6.], [9., 6.], Some("Step out of the way before placing this.")),
                ([9., 6.], [0., 0.], Some("Step out of the way before placing this.")),
                ([19., 6.], [0., 0.], Some("Keep the full footprint inside the build area.")),
            ] {

                let patch = json!({
                    "revision":2,"player":["bay",player[0],player[1]],
                    "put":[{"id":identity,"name":"Seat","kind":"chair","x":position[0],"z":position[1]}]
                });

                let expected = failure.map_or_else(|| Ok(json!({"ok":true,"revision":2})), |reason| Err(reason.to_owned()));

                assert_eq!(compare(&mut layout, root, &patch, true), expected, "{patch}");

            }
        }

        let moved = json!({"put":[{"id":"moving","kind":"chair","x":2,"z":7.5,"yaw":0.61}],"player":["bay",6,0]});

        compare(&mut layout, root, &moved, true).unwrap();

        assert!(!layout.can_stand("bay", super::super::Vec2::new(6., 0.), 0.352));
    }

    #[test]
    fn room_limits_location_rules_and_surface_rejections_match_full_edits() {
        let directory = tempfile::tempdir().unwrap();
        let root = directory.path();
        let mut layout = fixture(root);

        for (patch, success) in [
            (
                json!({"put":[{"id":"moving","kind":"chair","area":"home","x":-2}],"player":["home",0,0]}),
                true,
            ),
            (json!({"put":[{"id":"moving","kind":"chair","area":"home","x":2}]}), false),
            (json!({"put":[{"id":"moving","kind":"chair","area":"home","z":4}]}), false),
            (
                json!({"put":[{"id":"inside","kind":"chair","area":"home","x":-2}],"player":["home",5.9,0]}),
                false,
            ),
            (
                json!({"put":[{"id":"inside","kind":"chair","area":"home","x":-2}],"player":["home",2,0]}),
                true,
            ),
            (json!({"put":[{"id":"seat","kind":"chair","area":"missing"}]}), false),
            (json!({"put":[{"id":"seat","kind":"office_chair","area":"@office"}]}), true),
            (json!({"put":[{"id":"seat","kind":"office_chair","area":"home"}]}), false),
            (json!({"put":[{"id":"seat","kind":"chair","style":256,"x":0}]}), false),
            (json!({"put":[{"id":"plant","kind":"flowers","x":9,"z":6}]}), false),
            (json!({"put":[{"id":"plant","kind":"flowers","x":10.5,"z":3.5}]}), false),
            (
                json!({"put":[{"id":"prop","kind":"shared.test.prop","x":3,"z":5,"shared_size":[1,1,1]}]}),
                true,
            ),
            (json!({"put":[{"id":"prop","kind":"shared.test.prop","x":3,"z":5}]}), false),
            (json!({"put":[{"id":"moving","kind":"chair","x":6}],"revision":1}), false),
        ] {
            assert_eq!(compare(&mut layout, root, &patch, true).is_ok(), success, "{patch}");
        }
    }

    #[test]
    fn a_loaded_placement_on_water_can_be_renamed_or_moved_to_safety() {
        let directory = tempfile::tempdir().unwrap();
        let root = directory.path();
        let mut layout = fixture(root);
        let mut saved = layout.state();

        saved["objects"]["moving"] = json!({"id":"moving","kind":"chair","x":-4.5,"z":7.5});
        fs::write(root.join("island.json"), saved.to_string()).unwrap();

        assert_eq!(layout.read(root).unwrap()["recovered"], false);

        for (position, success) in [(-4.5, true), (-4.4, false), (-3., true)] {

            let patch = json!({"put":[{"id":"moving","kind":"chair","name":"Renamed","x":position,"z":7.5}]});

            assert_eq!(compare(&mut layout, root, &patch, true).is_ok(), success);

        }
    }

    #[test]
    fn dependent_or_mixed_edits_still_use_the_full_path() {
        let directory = tempfile::tempdir().unwrap();
        let root = directory.path();
        let mut layout = fixture(root);
        let chair = json!({"id":"seat","kind":"chair","x":2,"z":7.5});

        for patch in [
            json!({"put":[chair],"tiles":{"bay:2:7":{"kind":"water","style":0}}}),
            json!({"put":[chair],"remove":["home"]}),
            json!({"put":[chair],"pocket_slots":0}),
            json!({"put":[chair],"islands":{"invalid":{}}}),
            json!({"put":[chair],"locations":{"invalid":{"kind":"office","areas":{},"name":"Room"}}}),
            json!({"put":[chair],"shelve":{"stored":"Pockets"}}),
            json!({"put":[chair],"retrieve":{"file":null}}),
            json!({"put":[chair],"spill":true}),
            json!({"put":[chair],"drive_rover":"rover"}),
            json!({"put":[chair],"player":["home",2,0]}),
            json!({"put":[chair,{"id":"another","kind":"chair","x":2,"z":7.5}]}),
            json!({"put":[{"id":"file","kind":"chair"}]}),
            json!({"put":[{"id":"moving","kind":"sofa"}]}),
            json!({"put":[{"id":"moving","kind":"chair","holder":"bag"}]}),
            json!({"put":[{"id":"moving","kind":"chair","on":"panel"}]}),
            json!({"put":[{"id":"moving","kind":"chair","group":"set"}]}),
            json!({"put":[{"id":"moving","kind":"chair","packed":true}]}),
            json!({"put":[{"id":"home","kind":"house","x":-10,"z":-5}]}),
            json!({"put":[{"id":"panel","kind":"wall","x":1}]}),
            json!({"put":[{"id":"rug","kind":"rug","x":-8}]}),
            json!({"put":[{"id":"unknown","kind":"unknown"}]}),
        ] {
            let _ = compare(&mut layout, root, &patch, false);
        }
    }
}
