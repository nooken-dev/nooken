//! An archive entry retains the whole placement, including the local frame and
//! slot. Keep it in the same atomic island revision as live objects. An archived
//! file still owns its bytes and version history. No filesystem paths move.
use super::{ITEMS, Item, Land, Patch, outdoors, valid_id};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    collections::HashSet,
    time::{SystemTime, UNIX_EPOCH},
};

#[derive(Clone, Debug, Deserialize, Serialize)]
pub(super) struct Entry {
    item: Item,
    place: String,
    stamp: u64,
}

fn eligible(item: &Item) -> bool {
    (matches!(item.kind.as_str(), "link" | "code_pin")
        || ITEMS.get(&item.kind).is_some_and(|s| s.file))
        && item.group.is_empty()
        && item.valid_source_pin()
}

fn valid_place(place: &str) -> bool {
    !place.trim().is_empty() && place.len() <= 2048 && !place.chars().any(char::is_control)
}

pub(super) fn validate(data: &Land) -> Result<(), String> {
    for (id, record) in &data.archive {
        if id != &record.item.id
            || !valid_id(id)
            || id == "bag"
            || outdoors(id)
            || data.objects.contains_key(id)
            || !eligible(&record.item)
            || !valid_place(&record.place)
        {
            return Err("A file is already in the archive or has invalid details.".into());
        }
    }
    Ok(())
}

pub(super) fn apply(
    next: &mut Land,
    changed: &mut HashSet<String>,
    patch: &Patch,
) -> Result<Value, String> {
    if patch.shelve.is_empty() && patch.retrieve.is_empty() {
        return Ok(json!({"ok":true}));
    }
    if !patch.put.is_empty()
        || !patch.remove.is_empty()
        || !patch.islands.is_empty()
        || !patch.tiles.is_empty()
        || (!patch.retrieve.is_empty() && !patch.shelve.is_empty())
    {
        return Err("Finish the current move before changing the archive.".into());
    }
    if !patch.shelve.is_empty() {
        let stamp = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs();
        let mut archived = json!({});
        for (id, place) in &patch.shelve {
            let item = next
                .objects
                .remove(id)
                .ok_or("One of these files has moved.")?;
            if !eligible(&item) {
                return Err("Choose individual files and links. Ungroup them first.".into());
            }
            let entry = Entry {
                item,
                place: place.clone(),
                stamp,
            };
            archived[id] = json!(entry);
            next.archive.insert(id.clone(), entry);
            changed.insert(id.clone());
        }
        return Ok(json!({"ok":true,"archived":archived}));
    }
    let mut restored = Vec::new();
    for (id, slot) in &patch.retrieve {
        let mut item = next
            .archive
            .remove(id)
            .ok_or("That file has already been restored.")?
            .item;
        // None means restore the original pose exactly. The normal spatial
        // validator rejects missing supports, occupied slots and collisions.
        if let Some(slot) = slot {
            if *slot > 16_777_215 {
                return Err("Choose a valid pocket.".into());
            }
            item.holder = "bag".into();
            item.slot = *slot as f32;
            item.on.clear();
            item.area = "bay".into();
            item.x = 0.;
            item.y = 0.;
            item.z = 0.;
            item.yaw = 0.;
        }
        restored.push(json!(item));
        next.objects.insert(id.clone(), item);
        changed.insert(id.clone());
    }
    Ok(json!({"ok":true,"restored":restored}))
}

#[cfg(test)]
mod tests {
    use super::super::{Layout, tests::commit};
    use serde_json::json;

    #[test]
    fn original_positions_follow_their_container_and_keep_disk_identity() {
        let tmp = tempfile::tempdir().unwrap();
        let path = tmp.path();
        let mut layout = Layout::default();
        let mut drive = json!({"id":"drive","kind":"usb","holder":"bag","slot":3});
        let file = json!({"id":"image","kind":"photo","holder":"drive","slot":2,"asset":"stored-photo","name":"珊瑚","caption":"Seaside"});
        let link = json!({"id":"page","kind":"link","x":2.5,"z":-1.25,"yaw":0.1,"url":"https://example.org/"});
        commit(&mut layout, path, json!({"put":[drive,file,link]})).unwrap();
        let before = layout.state();
        let mut saved = layout
            .apply(
                path,
                r#"{"shelve":{"image":"Drive","page":"Beach"}}"#,
                false,
            )
            .unwrap();
        assert_eq!(layout.state(), before);
        assert_eq!(saved["archived"]["image"]["item"]["asset"], "stored-photo");
        saved = commit(
            &mut layout,
            path,
            json!({"shelve":{"image":"Drive","page":"Beach"}}),
        )
        .unwrap();
        assert_eq!(saved["archived"]["page"]["place"], "Beach");
        assert!(saved["archived"]["page"]["stamp"].as_u64().unwrap() > 0);
        drive["slot"] = json!(8);
        commit(&mut layout, path, json!({"put":[drive]})).unwrap();
        let mut reopened = Layout::default();
        let disk = reopened.read(path).unwrap();
        assert_eq!(disk["objects"].as_object().unwrap().len(), 1);
        assert_eq!(disk["archive"]["image"]["item"], before["objects"]["image"]);
        let result = commit(
            &mut reopened,
            path,
            json!({"retrieve":{"page":null,"image":null}}),
        )
        .unwrap();
        assert_eq!(result["restored"].as_array().unwrap().len(), 2);
        let after = reopened.state();
        assert_eq!(after["objects"]["page"], before["objects"]["page"]);
        assert_eq!(after["objects"]["image"], before["objects"]["image"]);
        assert_eq!(after["objects"]["drive"]["slot"].as_f64(), Some(8.));
        assert!(after.get("archive").is_none());
    }

    #[test]
    fn reject_partial_archive_and_never_overwrite_new_occupants() {
        let tmp = tempfile::tempdir().unwrap();
        let path = tmp.path();
        let mut layout = Layout::default();
        let first = json!({"id":"first","kind":"paper","holder":"bag","slot":1});
        let next = json!({"id":"next","kind":"photo","holder":"bag","slot":1});
        let other = json!({"id":"other","kind":"code","holder":"bag","slot":2});
        let case = json!({"id":"trunk","kind":"case"});
        commit(&mut layout, path, json!({"put":[first,other,case]})).unwrap();
        for wrong in [
            json!({"shelve":{"first":"Pockets","trunk":"Field"}}),
            json!({"shelve":{"first":"Pockets","z":"Unknown"}}),
            json!({"shelve":{"first":"Pockets"},"put":[next]}),
            json!({"shelve":{"first":"Pockets"},"revision":0}),
            json!({"shelve":{"first":"\n"}}),
            json!({"remove":["first"]}),
        ] {
            assert!(commit(&mut layout, path, wrong).is_err());
            assert_eq!(layout.state()["revision"], 1);
        }
        commit(
            &mut layout,
            path,
            json!({"shelve":{"first":"Pockets","other":"Pockets"}}),
        )
        .unwrap();
        commit(&mut layout, path, json!({"put":[next]})).unwrap();
        let blocked = layout.state();
        for wrong in [
            json!({"retrieve":{"first":null,"other":null}}),
            json!({"retrieve":{"first":0,"other":0}}),
            json!({"retrieve":{"first":1}}),
            json!({"retrieve":{"first":9,"z":null}}),
            json!({"retrieve":{"first":4294967295_u32}}),
            json!({"put":[{"id":"first","kind":"photo","holder":"bag","slot":0}]}),
        ] {
            assert!(commit(&mut layout, path, wrong).is_err());
            assert_eq!(layout.state(), blocked);
        }
        let mut fresh = Layout::default();
        assert!(!fresh.read(path).unwrap()["recovered"].as_bool().unwrap());
        assert_eq!(fresh.state(), blocked);
        commit(&mut fresh, path, json!({"retrieve":{"first":4,"other":2}})).unwrap();
        assert_eq!(fresh.state()["objects"]["first"]["slot"].as_f64(), Some(4.));
        assert_eq!(fresh.state()["objects"]["next"]["slot"].as_f64(), Some(1.));
    }
}
