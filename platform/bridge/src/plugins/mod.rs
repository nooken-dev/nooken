pub(crate) mod snapmaker;

// Keep first-party save metadata available even in builds without the optional
// Godot overlay. A disabled location must never invalidate an existing save.
pub(crate) const CATALOGS: &[&str] = &[include_str!("../../../../plugins/plugins/moon/godot/catalog.json")];
pub(crate) const SURFACES: &str = include_str!("../../../../plugins/plugins/moon/godot/areas.json");
