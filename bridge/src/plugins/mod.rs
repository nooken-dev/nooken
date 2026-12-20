use serde_json::Value;
use std::{collections::BTreeMap, path::Path};

#[cfg(any(windows, target_os = "linux"))]
pub(crate) mod home_assistant;
mod meetings;
pub(crate) mod snapmaker;

pub(crate) const CATALOGS: &[&str] = &[meetings::CATALOG];

pub(crate) fn dimensions(kind: &str, extra: &BTreeMap<String, Value>, size: [f32; 3]) -> [f32; 3] {
    meetings::dimensions(kind, extra, size)
}

pub(crate) fn validate_item(kind: &str, extra: &BTreeMap<String, Value>) -> Result<(), String> {
    meetings::validate_item(kind, extra)
}

pub(crate) fn job(name: &str, root: &Path, args: &Value) -> Option<Result<Value, String>> {
    meetings::job(name, root, args)
}
