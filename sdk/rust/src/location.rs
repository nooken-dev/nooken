//! Data for saved gameplay destinations. Serialize a [Location] to JSON and
//! list that file in the package manifest's `locations` array.

use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

/// A destination available through Travel after the package is enabled.
#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Location {
    /// Stable contribution ID, scoped to this package.
    pub id: String,
    /// Display label in Travel.
    pub name: String,
    /// First floor visited and the starting point for new destinations.
    pub entrance: String,
    /// Host environment shared by all floors.
    pub environment: Environment,
    /// Floor order in the in-game directory.
    pub floors: Vec<Floor>,
}

/// A host-rendered room style. Both styles can use the shared Builder catalog.
#[derive(Clone, Copy, Debug, Deserialize, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Environment {
    /// An enclosed room with ordinary walls.
    Room,
    /// A 32 × 24 metre waterfront floor with windows, curtains and office furniture.
    Waterfront,
}

/// A floor template. Each destination instance gets its own copy of the furnishings.
#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Floor {
    /// Stable ID within the location.
    pub id: String,
    /// Name shown in the directory and on arrival.
    pub name: String,
    /// Optional description of the floor.
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub description: String,
    /// Half width and half depth of the floor in metres.
    pub size: [u8; 2],
    /// Lobby coordinates in metres.
    pub spawn: [f64; 2],
    /// The destination of elevator interaction on this floor, if any.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub elevator_to: Option<String>,
    /// Initial editable objects. IDs and links are scoped to this floor.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub furnishings: Vec<Furnishing>,
}

/// An editable object from Nooked's shared Builder catalog.
#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Furnishing {
    /// Stable key within the floor.
    pub id: String,
    /// Stock Builder kind, such as `office_desk` or `plant`.
    pub kind: String,
    /// Position in metres. Mounted objects use coordinates relative to their support.
    pub position: [f64; 3],
    /// Facing angle in radians.
    #[serde(default)]
    pub yaw: f64,
    /// Stock material index.
    #[serde(default)]
    pub style: u8,
    /// Optional label for a door or workstation.
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub name: String,
    /// Whether a door starts open.
    #[serde(default, skip_serializing_if = "is_false")]
    pub open: bool,
    /// The floor-local key of the support under this object.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub on: Option<String>,
    /// The floor-local computer linked to this chair or keyboard.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub computer: Option<String>,
    /// Stock project template for a workstation or project board.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub project: Option<Project>,
    /// Routing from a sorter to a floor-local plotter or storage prop.
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub routes: BTreeMap<String, String>,
}

fn is_false(value: &bool) -> bool {
    !value
}

/// A template supplied by Nooked for an in-game project.
#[derive(Clone, Copy, Debug, Deserialize, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Project {
    /// The standard studio project.
    Studio,
    /// The standard writing project.
    Paper,
}
