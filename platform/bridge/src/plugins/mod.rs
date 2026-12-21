use serde_json::Value;
use std::{collections::BTreeMap, path::Path};

#[cfg(any(windows, target_os = "linux"))]
pub(crate) mod home_assistant;
mod meetings;
pub(crate) mod snapmaker;

// Keep first-party save metadata available even in builds without the optional
// Godot overlay. A disabled location must never invalidate an existing save.
pub(crate) const CATALOGS: &[&str] = &[meetings::CATALOG, include_str!("../../../../plugins/moon/godot/catalog.json")];
pub(crate) const SURFACES: &str = include_str!("../../../../plugins/moon/godot/areas.json");

pub(crate) fn dimensions(kind: &str, extra: &BTreeMap<String, Value>, size: [f32; 3]) -> [f32; 3] {
    meetings::dimensions(kind, extra, size)
}

pub(crate) fn validate_item(kind: &str, extra: &BTreeMap<String, Value>) -> Result<(), String> {
    meetings::validate_item(kind, extra)
}

pub(crate) fn job(name: &str, root: &Path, args: &Value) -> Option<Result<Value, String>> {
    meetings::job(name, root, args)
}
