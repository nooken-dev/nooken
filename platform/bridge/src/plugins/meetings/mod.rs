use serde_json::Value;
use std::{collections::BTreeMap, path::Path};

mod artwork;

pub(super) const CATALOG: &str =
    include_str!("../../../../../game/plugins/bundled/meetings/catalog.json");

fn banner<'a>(kind: &str, extra: &'a BTreeMap<String, Value>) -> Option<&'a Value> {
    (kind == "meeting_banner")
        .then(|| extra.get("meeting"))
        .flatten()
}

pub(super) fn dimensions(
    kind: &str,
    extra: &BTreeMap<String, Value>,
    mut size: [f32; 3],
) -> [f32; 3] {
    // The print sits inside a freestanding frame whose feet keep their depth.
    if let Some(print) = banner(kind, extra) {
        if let Some(width) = print["width"].as_f64() {
            size[0] *= width as f32 / 0.88;
        }
        if let Some(height) = print["height"].as_f64() {
            size[2] *= height as f32 / 1.76;
        }
    }
    size
}

pub(super) fn validate_item(kind: &str, extra: &BTreeMap<String, Value>) -> Result<(), String> {
    if let Some(print) = banner(kind, extra) {
        for (field, max) in [("width", 5.28), ("height", 3.52)] {
            if let Some(value) = print.get(field)
                && !value.as_f64().is_some_and(|n| (0.4..=max).contains(&n))
            {
                return Err("Choose a valid banner size.".into());
            }
        }
    }
    Ok(())
}

pub(super) fn job(name: &str, root: &Path, args: &Value) -> Option<Result<Value, String>> {
    match name {
        "meeting_art" => Some(artwork::store(root, args)),
        _ => None,
    }
}
