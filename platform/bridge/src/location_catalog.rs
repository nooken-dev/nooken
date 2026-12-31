//! Data-only location definitions. The game persists these before any plugin
//! can create furniture. Never deserialize arbitrary files from a profile.
use super::{Spec, Surface, plugins, save};
use serde::Deserialize;
use serde_json::Value;

use std::{
    collections::HashMap,
    fs,
    io::{Cursor, Read},
    path::Path,
    sync::OnceLock,
};

#[derive(Deserialize)]
struct Definitions {
    catalog: HashMap<String, Spec>,
    surfaces: HashMap<String, Surface>,
}

// Immutable, content-addressed records allow placement to borrow item specs
// without locking the hot path. Storage is bounded by the reviewed releases.
static DEFINITIONS: [OnceLock<Definitions>; plugins::RELEASES.len()] = [const { OnceLock::new() }; plugins::RELEASES.len()];

fn registered() -> impl Iterator<Item = &'static Definitions> {
    #[cfg(test)]
    let slots = DEFINITIONS.iter().chain([&TEST_SLOT]);
    #[cfg(not(test))]
    let slots = DEFINITIONS.iter();

    slots.filter_map(OnceLock::get)
}

pub(super) fn item(kind: &str) -> Option<&'static Spec> {
    registered().find_map(|data| data.catalog.get(kind))
}

pub(super) fn surface(template: &str) -> Option<&'static Surface> {
    registered().find_map(|data| data.surfaces.get(template))
}

fn register(index: usize, data: &[u8]) -> Result<Value, String> {
    if blake3::hash(data).to_hex().as_str() != plugins::RELEASES[index].layout {
        return Err("The saved location definitions failed verification.".into());
    }

    let definitions: Definitions = serde_json::from_slice(data).map_err(|e| e.to_string())?;
    let _ = DEFINITIONS[index].set(definitions);
    let mut document: Value = serde_json::from_slice(data).map_err(|e| e.to_string())?;

    Ok(document["catalog"].take())
}

pub(crate) fn install(root: &Path, data: &[u8]) -> Result<Value, String> {
    let digest = blake3::hash(data).to_hex();
    let index = plugins::RELEASES
        .iter()
        .position(|entry| entry.layout == digest.as_str())
        .ok_or("Unrecognized location definitions.")?;
    let catalog = register(index, data)?;
    let folder = root.join("Plugins/Layouts");

    fs::create_dir_all(&folder).map_err(|e| e.to_string())?;

    let path = folder.join(format!("{digest}.json"));

    if !fs::metadata(&path).is_ok_and(|meta| meta.len() == data.len() as u64) || fs::read(&path).as_deref().ok() != Some(data) {
        save::atomic(&path, data)?;
    }

    Ok(catalog)
}

// When opening an older save or restoring a backup, the player may have
// the reviewed ZIP but no data cache yet. Extract only the pinned JSON.
// No Godot resources or scripts are mounted by this path.
fn recover(root: &Path, release: &plugins::Release) -> Option<Vec<u8>> {
    if release.archive.is_empty() {
        return None;
    }

    let directory = fs::read_dir(root.join("Plugins")).ok()?;

    for entry in directory.flatten() {

        let name = entry.file_name();
        let name = name.to_string_lossy();

        if !name.starts_with("plugin-nooken.") || !name.ends_with(".zip") || !entry.file_type().is_ok_and(|kind| kind.is_file()) {
            continue;
        }

        let Ok(file) = fs::File::open(entry.path()) else { continue };
        let mut data = Vec::new();

        if file.take(16 * 1024 * 1024 + 1).read_to_end(&mut data).is_err() || blake3::hash(&data).to_hex().as_str() != release.archive {
            continue;
        }

        let mut package = zip::ZipArchive::new(Cursor::new(data)).ok()?;
        let mut layout = Vec::new();

        package
            .by_name("layout.json")
            .ok()?
            .take(128 * 1024 + 1)
            .read_to_end(&mut layout)
            .ok()?;
        return Some(layout);

    }

    None
}

pub(crate) fn catalog(root: &Path) -> Result<String, String> {
    // Builder displays entries in source order. Preserve the stock catalog
    // verbatim even when additional definitions are present.
    let mut catalog = include_str!("../catalog.json")
        .trim_end()
        .strip_suffix('}')
        .expect("stock catalog is an object")
        .to_owned();

    for (index, entry) in plugins::RELEASES.iter().enumerate() {

        let path = root.join("Plugins/Layouts").join(format!("{}.json", entry.layout));

        let cached = fs::File::open(&path).and_then(|file| {

            let mut data = Vec::new();

            file.take(128 * 1024 + 1).read_to_end(&mut data)?;
            Ok(data)

        });

        let items = match cached {
            Ok(data) if blake3::hash(&data).to_hex().as_str() == entry.layout => register(index, &data)?,

            missing => match recover(root, entry) {
                Some(data) => install(root, &data)?,
                None if missing.is_err_and(|error| error.kind() == std::io::ErrorKind::NotFound) => continue,
                None => return Err("The saved location definitions failed verification.".into()),
            },
        };

        if let Value::Object(entries) = items {
            for (kind, item) in entries {
                catalog.push_str(&format!(",{}:{item}", Value::String(kind)));
            }
        }

    }

    catalog.push('}');
    Ok(catalog)
}

#[cfg(test)]
static TEST_SLOT: OnceLock<Definitions> = OnceLock::new();

#[cfg(test)]
pub(super) fn example() {
    TEST_SLOT.get_or_init(|| {
        serde_json::from_str(
            r#"{
        "surfaces":{"@globe":{"location":"globe","size":[61,31],"build":[59,14],"circumference":120}},
        "catalog":{
            "observatory":{"name":"Observatory","locations":["globe"],"room":true,"size":[5.8,4.4,4.4],"placement":{"allow":["dry"]}},
            "signal":{"name":"Signal","locations":["globe"],"size":[1,1,1],"placement":{"allow":["dry"]}},
            "buggy":{"name":"Buggy","locations":["globe"],"vehicle":true,"size":[2.2,3,2.15],"placement":{"allow":["dry"]}}
        }
    }"#,
        )
        .unwrap()
    });
}

#[test]
fn rejects_unknown_or_changed_layouts() {
    let root = tempfile::tempdir().unwrap();

    assert!(install(root.path(), b"{}").is_err());

    let folder = root.path().join("Plugins/Layouts");

    fs::create_dir_all(&folder).unwrap();
    fs::write(folder.join(format!("{}.json", plugins::RELEASES[0].layout)), b"{}").unwrap();

    assert!(catalog(root.path()).is_err());
}
