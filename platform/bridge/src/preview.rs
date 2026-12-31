//! Read-only placement previews for independent puts and same-area group moves.
use super::{Item, Land, Obb, Patch, item_spec, outdoors, placement, valid_id};
use std::collections::{BTreeMap, HashSet};

impl Land {
    /// Only handle puts whose effects are confined to one area. Account for
    /// every patch field so new operations cannot silently bypass validation.
    pub(super) fn preview_ids(&self, patch: &Patch) -> Option<HashSet<String>> {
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
            drive_vehicle: None,
        } = patch
        else {
            return None;
        };

        let area = put.first()?.area.as_str();

        if !islands.is_empty()
            || !locations.is_empty()
            || !shelve.is_empty()
            || !retrieve.is_empty()
            || !remove.is_empty()
            || !tiles.is_empty()
            || player.as_ref().is_some_and(|(place, ..)| place != area)
        {
            return None;
        }

        let mut changed = HashSet::new();

        for item in put {

            let spec = item_spec(&item.kind)?;
            let old = self.objects.get(&item.id);

            if spec.room
                || spec.segment
                || spec.wall
                || !spec.accept.is_empty()
                || spec.vehicle
                || !item.stand()
                || item.packed
                || !valid_id(&item.id)
                || item.id == "bag"
                || outdoors(&item.id)
                || item.area == item.id
                || self.archive.contains_key(&item.id)
                || !changed.insert(item.id.clone())
                || old.is_some_and(|o| o.kind != item.kind || !o.stand() || o.packed || o.group != item.group)
            {
                return None;
            }

            // Only independent single puts may create items or cross areas.
            // Keeping group roots in their original area also preserves the
            // location rules for everything mounted or stored on them.
            if put.len() == 1 {
                if spec.surface || spec.under || !item.group.is_empty() {
                    return None;
                }
            } else if item.area != area || old.is_none_or(|o| o.area != area) {
                return None;
            }

        }

        Some(changed)
    }

    /// Overlay borrowed records in saved ID order, including mounts whose own
    /// saved area can differ from the area of their support.
    ///
    /// # Errors
    /// Returns the same record or placement error as a full edit.
    pub(super) fn preview_puts(&self, put: &[Item], changed: &HashSet<String>) -> Result<BTreeMap<String, Vec<Obb>>, String> {
        let area = put[0].area.as_str();
        let mut objects: BTreeMap<_, _> = self
            .objects
            .values()
            .filter(|o| o.holder.is_empty() && o.on.is_empty() && o.area == area)
            .map(|o| (o.id.as_str(), o))
            .collect();

        objects.extend(put.iter().map(|o| (o.id.as_str(), o)));

        for item in self.objects.values() {
            if !item.on.is_empty() && objects.contains_key(item.on.as_str()) {
                objects.insert(item.id.as_str(), item);
            }
        }

        let proposed = objects.values().copied();
        let records = proposed.clone().map(|o| (&o.id, o));

        self.validate_objects(records, Some(changed), |id| objects.get(id).copied())?;

        // Keep every spelling of a cell in the same order as a full edit.
        let prefix = format!("{area}:");
        let from_area = self.tiles.range(prefix.clone()..);
        let tiles = from_area.take_while(|(key, _)| key.starts_with(&prefix));

        placement::validate(self, tiles, changed, false, proposed.clone())?;

        // Only wall mounts add walk blocks. Their panels cannot move here.
        Ok(self.blocks_for(proposed))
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
    fn compare(layout: &mut Layout, root: &Path, patch: &Value, eligible: bool) -> Result<Value, String> {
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
        let parsed = serde_json::from_str(&text).unwrap();

        assert_eq!(actual, expected, "{patch}");
        assert_eq!(layout.state(), before, "{patch}");
        assert_eq!(files(), saved, "{patch}");
        assert_eq!(layout.data.preview_ids(&parsed).is_some(), eligible, "{patch}");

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

            let item = json!({"id":"moving","kind":"chair","name":"Renamed","x":position,"z":7.5});

            for patch in [json!({"put":[item]}), json!({"put":[item,{"id":"omega","kind":"chair","x":10}]})] {
                assert_eq!(compare(&mut layout, root, &patch, true).is_ok(), success);
            }

        }
    }

    #[test]
    fn workstation_moves_keep_mounts_player_clearance_and_first_errors_in_id_order() {
        let directory = tempfile::tempdir().unwrap();
        let root = directory.path();
        let mut layout = fixture(root);
        let away = "bay_00000000000000000000000000000001";

        let setup = json!({
            "islands":{(away):{"name":"Gallery","style":"bay"}},
            "put":[
                {"id":"desk","kind":"desk","x":-7,"z":4},
                {"id":"computer","kind":"computer","on":"desk","area":"home","x":-0.2,"y":0.86,"z":-0.19},
                {"id":"keys","kind":"keyboard","on":"desk","x":-0.26,"y":0.86,"z":0.267,"yaw":-0.035},
                {"id":"light","kind":"lamp_desk","on":"desk","x":0.85,"y":0.86,"z":-0.16,"yaw":-0.37},
                {"id":"stick","kind":"usb","on":"desk","x":0.694,"y":0.86,"z":0.25,"yaw":0.19},
                {"id":"note","kind":"paper","holder":"stick"},
                {"id":"moving","kind":"chair","x":-7.14,"z":5.184,"yaw":3.52},
                {"id":"rug","kind":"rug","x":-7.04,"z":4.44},
                {"id":"shelf","kind":"wall_shelf","on":"panel","area":"home","y":1.12,"z":0.15},
                {"id":"other","kind":"chair","area":away,"x":13.2,"z":6}
            ],
            "tiles":{(format!("{away}:11:6")):{"kind":"water","style":0},"bay:3:+8":{"kind":"path","style":0}}
        });

        commit(&mut layout, root, setup).unwrap();

        // Turn the workstation a quarter turn and submit the desk last.
        let rotated = json!([
            {"id":"moving","kind":"chair","x":13.184,"z":6.14,"yaw":5.09},
            {"id":"rug","kind":"rug","x":12.44,"z":6.04,"yaw":std::f32::consts::FRAC_PI_2},
            {"id":"desk","kind":"desk","x":12,"z":6,"yaw":std::f32::consts::FRAC_PI_2}
        ]);
        let blocked = "Step out of the way before placing this.";

        for (x, z, revision, error) in [
            (-7., 4., 3, None),
            (12., 6., 3, Some(blocked)),
            (0.6, 0., 3, Some(blocked)),
            (5., 6.6, 3, Some(blocked)),
            (12., 6., 2, Some("The island changed. Please retry.")),
        ] {

            let patch = json!({"put":rotated,"player":["bay",x,z],"revision":revision});
            let expected = error.map_or_else(|| Ok(json!({"ok":true,"revision":3})), |reason| Err(reason.to_owned()));

            assert_eq!(compare(&mut layout, root, &patch, true), expected);

        }

        assert!(!layout.can_stand("bay", super::super::Vec2::new(-7., 4.), 0.352));

        let detach = json!({"put":[rotated[2],{"id":"keys","kind":"keyboard","x":8,"z":4}]});

        compare(&mut layout, root, &detach, false).unwrap();

        for (desk, seat, reason) in [
            ([0., 0.], [0., 0.], "Give Desk and First a little more space."),
            ([12., 6.], [12., 6.], "Give Seat and Desk a little more space."),
            // The shelf clears the worktop but catches the computer on it.
            ([5., 6.7], [12., 6.], "Make room for Souvenir shelf."),
            ([3.5, 8.5], [-4.5, 7.5], "Keep water crossings clear of Desk."),
            ([12., 6.], [-4.5, 7.5], "Seat cannot be placed in water."),
            ([12., 6.], [-9., -2.06], "Keep a clear landing outside each front door."),
        ] {

            let patch = json!({"put":[
                {"id":"moving","kind":"chair","name":"Seat","x":seat[0],"z":seat[1]},
                {"id":"rug","kind":"rug","x":12,"z":6},
                {"id":"desk","kind":"desk","name":"Desk","x":desk[0],"z":desk[1]}
            ]});

            assert_eq!(compare(&mut layout, root, &patch, true).unwrap_err(), reason);

        }
    }

    #[test]
    fn group_moves_check_both_sides_of_a_cover() {
        let directory = tempfile::tempdir().unwrap();
        let root = directory.path();
        let mut layout = fixture(root);

        let setup = json!({"put":[
            {"id":"rug","kind":"rug","x":9,"z":6,"group":"garden"},
            {"id":"sprig","kind":"flowers","name":"Iris","x":-6,"z":3,"group":"garden"},
            {"id":"fixed","kind":"flowers","name":"Rose","x":-2,"z":3}
        ]});

        commit(&mut layout, root, setup).unwrap();

        // Swapping succeeds only when neither old footprint remains.
        let moves = [(-6., [9., 6.], None), (-6., [-6., 3.], Some("Iris")), (-2., [9., 6.], Some("Rose"))];

        for (rug, plant, error) in moves {

            let patch = json!({"put":[
                {"id":"sprig","kind":"flowers","name":"Iris","x":plant[0],"z":plant[1],"group":"garden"},
                {"id":"rug","kind":"rug","x":rug,"z":3,"group":"garden"}
            ]});

            let expected = error.map(|name| format!("{name} needs soil. Choose lawn or meadow."));

            assert_eq!(compare(&mut layout, root, &patch, true).err(), expected);

        }
    }

    #[test]
    fn dependent_or_mixed_edits_still_use_the_full_path() {
        let directory = tempfile::tempdir().unwrap();
        let root = directory.path();
        let mut layout = fixture(root);
        let chair = json!({"id":"seat","kind":"chair","x":2,"z":7.5});
        let first = json!({"id":"alpha","kind":"chair","x":-2});
        let moving = json!({"id":"moving","kind":"chair","x":8});

        for patch in [
            json!({"put":[first,moving],"tiles":{"bay:8:0":{"kind":"water","style":0}}}),
            json!({"put":[first,moving],"player":["home",2,0]}),
            json!({"put":[first,first]}),
            json!({"put":[first,chair]}),
            json!({"put":[first,{"id":"inside","kind":"chair","x":4}]}),
            json!({"put":[first,{"id":"moving","kind":"chair","area":"home"}]}),
            json!({"put":[first,{"id":"moving","kind":"chair","group":"set"}]}),
            json!({"put":[first,{"id":"moving","kind":"chair","holder":"bag"}]}),
            json!({"put":[first,{"id":"moving","kind":"chair","packed":true}]}),
            json!({"put":[first,{"id":"moving","kind":"sofa"}]}),
            json!({"put":[first,{"id":"panel","kind":"wall","x":1}]}),
            json!({"put":[first,{"id":"home","kind":"house","x":-10,"z":-5}]}),
            json!({"put":[chair],"tiles":{"bay:2:7":{"kind":"water","style":0}}}),
            json!({"put":[chair],"remove":["home"]}),
            json!({"put":[chair],"pocket_slots":0}),
            json!({"put":[chair],"islands":{"invalid":{}}}),
            json!({"put":[chair],"locations":{"invalid":{"kind":"office","areas":{},"name":"Room"}}}),
            json!({"put":[chair],"shelve":{"stored":"Pockets"}}),
            json!({"put":[chair],"retrieve":{"file":null}}),
            json!({"put":[chair],"spill":true}),
            json!({"put":[chair],"drive_vehicle":"vehicle"}),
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
