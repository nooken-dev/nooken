#[cfg(any(windows, target_os = "linux"))]
pub(crate) mod home_assistant;
pub(crate) mod snapmaker;

// Keep first-party save metadata available even in builds without the optional
// Godot overlay. A disabled location must never invalidate an existing save.
pub(crate) const CATALOGS: &[&str] = &[include_str!("../../../../plugins/moon/godot/catalog.json")];
pub(crate) const SURFACES: &str = include_str!("../../../../plugins/moon/godot/areas.json");
