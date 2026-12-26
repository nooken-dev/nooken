//! Single authoritative model for placement and walking. Every coordinate is in
//! metres. A support supplies a local frame (desk, wall), a holder hides an object
//! in a storage slot (pocket, drive, container or device).
use crate::{plugins, save};
use glam::{IVec2, Mat2, Mat3, Quat, Vec2};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use std::{
    collections::{BTreeMap, HashMap, HashSet},
    fs,
    path::Path,
    sync::{LazyLock, RwLock},
};

// This saved holder key marks items without a numbered pocket slot.
const UNNUMBERED_POCKETS: &str = "@locker";

#[derive(Default, Deserialize)]
#[serde(default)]
struct Spec {
    name: String,
    size: [f32; 3],
    locations: Vec<String>,
    collision: Option<[f32; 2]>,
    accept: Vec<String>,
    capacity: usize,
    segment: bool,
    stroke: Option<String>,
    roof: bool,
    paint: bool,
    yard: bool,
    walk: bool,
    room: bool,
    file: bool,
    small: bool,
    wall: bool,
    under: bool,
    surface: bool,
    shelves: Option<Shelves>,
    placement: placement::Rule,
}

#[derive(Deserialize)]
struct Surface {
    location: String,
    size: [f32; 2],
    build: [f32; 2],
}

static SURFACES: LazyLock<HashMap<String, Surface>> = LazyLock::new(|| serde_json::from_str(plugins::SURFACES).expect("location surfaces"));

fn area_template(area: &str) -> &str {
    area.split_once('~').map_or(area, |(template, _)| template)
}

// Plugin packages add places while they are on. A place may allow building. Its
// objects stay in the save when the package is off and are checked again on return.
static PLACES: LazyLock<RwLock<HashMap<String, (Vec2, bool)>>> = LazyLock::new(Default::default);

pub fn add_place(area: &str, size: Vec2, buildable: bool) -> Result<(), String> {
    let id = area.strip_prefix('@').unwrap_or_default();
    let valid = (1..=64).contains(&id.len()) && id.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'_');

    if !valid || office(area) || SURFACES.contains_key(area) {
        return Err("Choose another place ID.".into());
    }

    if !size.is_finite() || size.min_element() < 2. || size.max_element() > 256. {
        return Err("Choose a place size from 2 to 256 metres.".into());
    }

    PLACES
        .write()
        .map_err(|_| "Places are unavailable.")?
        .insert(area.into(), (size, buildable));
    Ok(())
}

pub fn remove_place(area: &str) {
    if let Ok(mut places) = PLACES.write() {
        places.remove(area);
    }
}

fn place_size(area: &str) -> Option<Vec2> {
    PLACES.read().ok()?.get(area).map(|place| place.0)
}

fn buildable_place(area: &str) -> Option<Vec2> {
    PLACES.read().ok()?.get(area).filter(|place| place.1).map(|place| place.0)
}

// A place whose package is off. Objects saved there wait until it returns.
fn dormant_place(area: &str) -> bool {
    area.starts_with('@') && !area.contains('~') && !office(area) && !SURFACES.contains_key(area) && place_size(area).is_none()
}

fn office(area: &str) -> bool {
    // '@' is not valid in saved object IDs. Existing houses named "office"
    // still resolve to their own interiors.
    let template = area_template(area);

    matches!(template, "@office" | "@office_annex") || template.starts_with("@waterfront_")
}

// A buildable plugin place takes Builder pieces made for the island and the office.
const PLACE_LOCATIONS: [&str; 2] = ["island", "office"];
// What `location` answers for one. Not a location ID, so no catalog entry can name it.
const PLUGIN_PLACE: &str = "@place";

impl Spec {
    // Untagged pieces are shared. Cottage interiors belong to Island too.
    // The rule must not depend on when a place registers: the island loads
    // before any plugin place does, so a place that is not on yet takes the
    // same pieces as a buildable one. Only a buildable place ever saved them.
    fn supports(&self, location: &str) -> bool {
        if location == PLUGIN_PLACE {
            return self.locations.is_empty() || self.locations.iter().any(|id| PLACE_LOCATIONS.contains(&id.as_str()));
        }

        self.locations.is_empty() || self.locations.iter().any(|id| id == location)
    }
}

#[derive(Deserialize)]
struct Shelves {
    levels: Vec<f32>,
    width: f32,
    depth: f32,
    thickness: f32,
}

impl Shelves {
    fn check(&self, extent: Vec2, base: f32, height: f32) -> Result<(), String> {
        if extent.x > self.width * 0.5 + 0.001 || extent.y > self.depth * 0.5 + 0.001 {
            return Err("Keep the item between the posts and on the shelf.".into());
        }

        let Some(index) = self.levels.iter().position(|y| (y - base).abs() < 0.001) else {
            return Err("Choose one of the shelves.".into());
        };

        if let Some(above) = self.levels.get(index + 1)
            && base + height > above - self.thickness + 0.001
        {
            return Err("Too tall here. Try the top shelf.".into());
        }

        Ok(())
    }
}

pub static CATALOG: LazyLock<String> = LazyLock::new(|| {

    // Bundle the installed catalog entries in the same order the game receives them.
    let entries: Vec<_> = std::iter::once(include_str!("../catalog.json"))
        .chain(plugins::CATALOGS.iter().copied())
        .map(|catalog| catalog.trim().strip_prefix('{').unwrap().strip_suffix('}').unwrap().trim())
        .collect();

    format!("{{{}}}", entries.join(","))

});

static ITEMS: LazyLock<BTreeMap<String, Spec>> = LazyLock::new(|| serde_json::from_str(&CATALOG).expect("island catalog"));

static SHARED_OBJECT: LazyLock<Spec> =
    LazyLock::new(|| serde_json::from_str(r#"{"name":"Shared object","placement":{"allow":["dry"]}}"#).expect("shared object spec"));

fn shared_kind(kind: &str) -> bool {
    fn slug(s: &str) -> bool {
        s.len() <= 20
            && s.as_bytes().first().is_some_and(u8::is_ascii_lowercase)
            && s.bytes()
                .all(|byte| byte.is_ascii_lowercase() || byte.is_ascii_digit() || b"-_".contains(&byte))
    }

    kind.strip_prefix("shared.")
        .and_then(|rest| rest.split_once('.'))
        .is_some_and(|(collection, object)| slug(collection) && slug(object))
}

fn item_spec(kind: &str) -> Option<&'static Spec> {
    ITEMS.get(kind).or_else(|| shared_kind(kind).then_some(&SHARED_OBJECT))
}

// A Builder collection piece can act as one of Nooken's own pieces that holds things
// ("acts_as": "table" in its collection.json). It then takes that piece's slots, what
// they accept, its tabletop and its shelves, at its own size. Placement stays that of a
// shared object. The role is saved on each piece, so the save loads before the
// collection does.
static SHARED_ROLES: LazyLock<HashMap<String, Spec>> = LazyLock::new(|| {

    let catalog: BTreeMap<String, Value> = serde_json::from_str(&CATALOG).expect("island catalog");

    catalog
        .into_iter()
        .filter(|(kind, base)| shared_role_base(kind, base))
        .map(|(kind, base)| {

            let mut role = json!({"name": "Shared object", "placement": {"allow": ["dry"]}});

            for field in ["capacity", "accept", "surface", "shelves"] {
                if let Some(value) = base.get(field) {
                    role[field] = value.clone();
                }
            }

            (kind, serde_json::from_value(role).expect("shared role spec"))

        })
        .collect()

});

/// A base piece a shared object may act as: one that holds things or has a tabletop,
/// or the research board, and is not a structure or a plugin's own piece.
fn shared_role_base(kind: &str, base: &Value) -> bool {
    let flag = |name: &str| base.get(name).and_then(Value::as_bool).unwrap_or(false);
    let holds = base.get("capacity").and_then(Value::as_u64).is_some_and(|n| n > 0) || flag("surface");

    (holds || kind == "board")
        && !["room", "roof", "segment", "paint", "yard"].iter().any(|name| flag(name))
        && base.get("plugin").is_none()
        && base.get("locations").and_then(Value::as_array).is_none_or(Vec::is_empty)
}

// Parcel artwork dimensions in metres, shared with the game's PACKED_PROP bounds.
static PARCEL: LazyLock<Spec> = LazyLock::new(|| Spec {
    size: [0.48, 0.38, 0.26],
    ..Spec::default()
});

fn bay() -> String {
    "bay".to_owned()
}

fn outdoors(place: &str) -> bool {
    place == "bay"
        || place
            .strip_prefix("bay_")
            .is_some_and(|s| s.len() == 32 && s.bytes().all(|c| c.is_ascii_hexdigit()))
}

fn valid_region(name: &str, region: &Value) -> bool {
    name != "bay"
        && outdoors(name)
        && region["name"]
            .as_str()
            .is_some_and(|s| !s.trim().is_empty() && s.chars().count() <= 52 && !s.chars().any(char::is_control))
        && matches!(region["style"].as_str(), Some("bay" | "coral" | "alpine" | "autumn" | "mist"))
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(default)]
struct Item {
    id: String,
    kind: String,
    name: String,
    #[serde(default = "bay")]
    area: String,
    x: f32,
    y: f32,
    z: f32,
    yaw: f32,
    style: f32,
    holder: String,
    slot: f32,
    on: String,
    group: String,
    open: bool,
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    packed: bool,
    #[serde(flatten)]
    extra: BTreeMap<String, Value>,
}

fn valid_pattern(v: &Value) -> bool {
    let hex = |s: &Value, n: usize| {
        s.as_str()
            .is_some_and(|s| s.len() == n && s.bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b)))
    };

    v.as_object().is_some_and(|m| m.len() == 3)
        && v["name"].as_str().is_some_and(|s| !s.trim().is_empty() && s.chars().count() <= 40)
        && hex(&v["palette"], 96)
        && hex(&v["pixels"], 576)
}

impl Item {
    fn at(&self) -> Vec2 {
        Vec2::new(self.x, self.z)
    }

    fn label(&self) -> &str {
        if !self.name.is_empty() { &self.name } else { &self.spec().name }
    }

    fn spec(&self) -> &'static Spec {
        self.role().unwrap_or_else(|| item_spec(&self.kind).expect("validated island item"))
    }

    /// The saved base piece a shared object acts as.
    fn acts_as(&self) -> Option<&str> {
        self.extra.get("acts_as").and_then(Value::as_str)
    }

    /// A shared object's tabletop: its own width and depth, and the saved share of its
    /// height where things stand (a centrepiece or a monitor can rise above it).
    fn tabletop(&self) -> [f32; 3] {
        let mut size = self.dimensions();

        if let Some(ratio) = self.extra.get("tabletop").and_then(Value::as_f64)
            && ratio > 0.
            && ratio <= 1.
        {
            size[2] *= ratio as f32;
        }

        size
    }

    fn role(&self) -> Option<&'static Spec> {
        shared_kind(&self.kind)
            .then(|| self.acts_as().and_then(|base| SHARED_ROLES.get(base)))
            .flatten()
    }

    fn spatial_spec(&self) -> &'static Spec {
        if self.packed { &PARCEL } else { self.spec() }
    }

    // A replacement kind has not yet passed catalog validation.
    fn stroke(&self) -> &str {
        ITEMS.get(&self.kind).and_then(|spec| spec.stroke.as_deref()).unwrap_or(&self.kind)
    }

    fn dimensions(&self) -> [f32; 3] {
        if self.packed {
            PARCEL.size
        } else if let Some(size) = self.shared_size() {
            size
        } else {

            let mut size = self.spec().size;

            if let Some(print) = self.banner_print() {

                size[0] *= print["width"].as_f64().unwrap_or(0.88) as f32 / 0.88;
                size[2] *= print["height"].as_f64().unwrap_or(1.76) as f32 / 1.76;

            }

            size

        }
    }

    // Existing banners keep the dimensions saved by the presentation editor.
    fn banner_print(&self) -> Option<&Value> {
        (self.kind == "meeting_banner").then(|| self.extra.get("meeting")).flatten()
    }

    fn shared_size(&self) -> Option<[f32; 3]> {
        if !shared_kind(&self.kind) {
            return None;
        }

        let values = self.extra.get("shared_size")?.as_array()?;

        if values.len() != 3 {
            return None;
        }

        let mut size = [0.; 3];

        for (index, (value, max)) in values.iter().zip([6., 6., 4.]).enumerate() {

            let metres = value.as_f64()?;

            if !(0.02..=max).contains(&metres) {
                return None;
            }

            size[index] = metres as f32;

        }

        Some(size)
    }

    fn valid_source_pin(&self) -> bool {
        self.kind != "code_pin"
            || (self.extra.get("project").and_then(Value::as_str).is_some_and(valid_id)
                && self
                    .extra
                    .get("relative")
                    .and_then(Value::as_str)
                    .is_some_and(crate::files::relative_path)
                && ["line", "column"].iter().all(|k| {
                    self.extra
                        .get(*k)
                        .and_then(Value::as_f64)
                        .is_some_and(|n| (1.0..=8_388_609.0).contains(&n) && n.fract() == 0.0)
                })
                && !self.extra.contains_key("asset"))
    }

    fn stand(&self) -> bool {
        self.holder.is_empty() && self.on.is_empty() && !self.spatial_spec().roof
    }

    fn lunar_rover(&self) -> bool {
        self.kind == "moon_rover" && area_template(&self.area) == "@moon" && self.stand() && !self.packed
    }

    fn limits(&self) -> (f32, f32) {
        match self.extra.get("size").and_then(Value::as_f64).unwrap_or(1.) as i32 {
            0 => (4., 4.),
            2 => (8., 6.),
            _ => (6., 5.),
        }
    }

    fn bounds(&self, placement: bool) -> Obb {
        let spec = self.spatial_spec();
        let [w, d, _] = self.dimensions();
        let [width, depth] = if placement { [w, d] } else { spec.collision.unwrap_or([w, d]) };
        let axes = Mat2::from_angle(-self.yaw);

        let offset = if spec.wall && !matches!(self.kind.as_str(), "wall_frame" | "wall_cinema") {
            depth * 0.5 - 0.076
        } else {
            0.
        };

        Obb {
            center: self.at() + axes.y_axis * offset,
            half: Vec2::new(width, depth) * 0.5,
            axes,
        }
    }

    /// Check a placement or collision footprint against resolved build limits.
    fn fits_within(&self, bounds: Obb, limits: Vec2) -> bool {
        (self.at().abs() + bounds.span()).cmple(limits + Vec2::splat(0.015)).all()
    }

    fn overlaps_height(&self, other: &Item) -> bool {
        self.y < other.y + other.dimensions()[2] - 0.004 && other.y < self.y + self.dimensions()[2] - 0.004
    }

    fn room_wall(&self, limits: Vec2) -> bool {
        let n = self.bounds(true).axes.y_axis;
        let width = self.spec().size[0] * 0.5;
        let clears = |position: f32, lo: f32, hi: f32| position + width <= lo + 0.02 || position - width >= hi - 0.02;

        if outdoors(&self.area) || self.y < 0.38 || self.y + self.spec().size[2] > 2.641 {
            return false;
        }

        if n.x.abs() < 0.001 {

            if (self.z + n.y * (limits.y - 0.051)).abs() > 0.008 || self.x.abs() + width > limits.x - 0.02 {
                return false;
            }

            if n.y < 0. {
                return self.x.abs() >= width + 1.02;
            }

            // Glass runs match game/plugins/host/location/waterfront/interior.gd on both levels.
            if office(&self.area) {
                return clears(self.x, -6., 6.) && clears(self.x.abs(), 8., 14.);
            }

            (self.x.abs() - 3.).abs() >= width + 0.98

        } else if n.y.abs() < 0.001 {

            if (self.x + n.x * (limits.x - 0.051)).abs() >= 0.008 || self.z.abs() + width > limits.y - 0.02 {
                return false;
            }

            if office(&self.area) {
                return clears(self.z, -10., -6.) && clears(self.z, -4., 2.);
            }

            let opening = if limits.y as i32 % 2 == 0 { 2. } else { 1. };

            self.z.abs() >= opening + width - 0.02

        } else {
            false
        }
    }
}

#[derive(Clone, Copy)]
struct Obb {
    center: Vec2,
    half: Vec2,
    axes: Mat2,
}

impl Obb {
    fn half_on(self, axis: Vec2) -> f32 {
        self.half.dot((self.axes.transpose() * axis).abs())
    }

    fn span(self) -> Vec2 {
        Vec2::new(self.half_on(Vec2::X), self.half_on(Vec2::Y))
    }

    fn touches(self, other: Self, margin: f32) -> bool {
        let delta = self.center - other.center;

        if delta.length_squared() > (self.half.element_sum() + other.half.element_sum() + margin).powi(2) {
            return false;
        }

        [self.axes.x_axis, self.axes.y_axis, other.axes.x_axis, other.axes.y_axis]
            .iter()
            .all(|&n| delta.dot(n).abs() < self.half_on(n) + other.half_on(n) + margin - 0.001)
    }

    fn expel(self, p: Vec2, r: f32) -> Vec2 {
        let rel = p - self.center;

        if rel.length_squared() > (self.half.element_sum() + r).powi(2) {
            return p;
        }

        let local = self.axes.transpose() * rel;
        let diff = local - local.clamp(-self.half, self.half);
        let n = diff.length_squared();

        if n >= r * r {
            return p;
        }

        let push = if n > 1e-12 {
            diff * (r / n.sqrt() - 1.)
        } else {

            let depth = self.half - local.abs();

            if depth.x < depth.y {
                Vec2::X * (depth.x + r).copysign(local.x)
            } else {
                Vec2::Y * (depth.y + r).copysign(local.y)
            }

        };

        p + self.axes * push
    }
}

// The Moon's longitude is measured in equatorial metres. Compare offroad
// footprints on the same tangent plane so the seam and poles have no gaps.
const LUNAR_RADIUS: f32 = 60. / std::f32::consts::PI;

fn lunar_footprint(bounds: Obb, at: Vec2) -> Obb {
    let axes = |p: Vec2| Mat3::from_rotation_z(-p.x / LUNAR_RADIUS) * Mat3::from_rotation_x(p.y / LUNAR_RADIUS);
    let local = axes(at).transpose();
    let frame = axes(bounds.center);
    let normal = (local * frame.y_axis).normalize();
    let tangent = Vec2::new(normal.x, normal.z);
    let distance = tangent.length().atan2(normal.y) * LUNAR_RADIUS;
    let right = local * (frame.x_axis * bounds.axes.x_axis.x + frame.z_axis * bounds.axes.x_axis.y);
    let right = Quat::from_rotation_arc(normal, glam::Vec3::Y) * right;
    let side = Vec2::new(right.x, right.z).try_normalize().unwrap_or(Vec2::X);

    Obb {
        center: tangent.try_normalize().unwrap_or(Vec2::X) * distance,
        half: bounds.half,
        axes: Mat2::from_cols(side, side.perp()),
    }
}

/// Ground collision data for one validation, in the item's own area.
struct GroundItem<'a> {
    /// Source of the saved height and the label used in errors.
    item: &'a Item,
    /// Packed pieces use the parcel's spatial rules.
    spec: &'static Spec,
    /// Full placement footprint, including any wall offset.
    bounds: Obb,
    /// All items count as moved when validating a save.
    moved: bool,
    /// A rover outside the construction belt requires a tangent plane.
    offroad: bool,
}

impl GroundItem<'_> {
    /// Test a pair in the same area, projecting onto this item's plane if
    /// either footprint can cross the lunar seam.
    fn overlaps(&self, other: &Self) -> bool {
        let spec = self.spec;
        let other_spec = other.spec;

        if spec.under != other_spec.under
            || (spec.roof != other_spec.roof && !spec.room && !other_spec.room && !spec.yard && !other_spec.yard)
        {
            return false;
        }

        let margin = if spec.segment && other_spec.segment { -0.088 } else { 0. };
        let bounds = self.bounds;

        let overlap = if self.offroad || other.offroad {
            Obb {
                center: Vec2::ZERO,
                ..bounds
            }
            .touches(lunar_footprint(other.bounds, bounds.center), margin)
        } else {
            bounds.touches(other.bounds, margin)
        };

        // Most pairs fail the cheap distance check in touches. Only resolve
        // saved heights for intersecting footprints.
        overlap && self.item.overlaps_height(other.item)
    }
}

const MAX_WALK_RADIUS: f32 = 0.7;

struct WalkGrid(HashMap<IVec2, Vec<usize>>);

impl WalkGrid {
    const CELL_SIZE: f32 = 3.0;

    fn cell(p: Vec2) -> IVec2 {
        (p / Self::CELL_SIZE).floor().as_ivec2()
    }

    fn new(blocks: &[Obb]) -> Option<Self> {
        if blocks.len() < 24 {
            return None;
        }

        let mut cells: HashMap<IVec2, Vec<usize>> = HashMap::new();

        for (i, block) in blocks.iter().enumerate() {

            // Use the same enclosing radius as expel(), expanded for any
            // valid walker. A little slack covers rounding at cell borders.
            let broad = block.half.element_sum() + MAX_WALK_RADIUS + 0.001;

            if !broad.is_finite() || broad > 30.0 || !block.center.is_finite() {
                return None;
            }

            let lo = Self::cell(block.center - Vec2::splat(broad));
            let hi = Self::cell(block.center + Vec2::splat(broad));

            for z in lo.y..=hi.y {
                for x in lo.x..=hi.x {
                    cells.entry(IVec2::new(x, z)).or_default().push(i);
                }
            }

        }

        Some(Self(cells))
    }

    fn candidates(&self, cell: IVec2) -> &[usize] {
        self.0.get(&cell).map_or(&[], Vec::as_slice)
    }

    fn expel(&self, blocks: &[Obb], mut p: Vec2, r: f32) -> Vec2 {
        let mut cell = Self::cell(p);
        let mut next = 0;

        'visit_cell: loop {

            let candidates = self.candidates(cell);
            let start = candidates.partition_point(|&i| i < next);

            for &i in &candidates[start..] {

                let q = blocks[i].expel(p, r);
                let changed = q != p;

                p = q;

                if !changed {
                    continue;
                }

                let new_cell = Self::cell(p);

                if new_cell != cell {

                    // A push can bring another blocker into range. Resume
                    // from the next blocker in the original resolution order.
                    cell = new_cell;
                    next = i + 1;
                    continue 'visit_cell;

                }

            }

            return p;

        }
    }
}

fn blocked_at(blocks: &[Obb], grid: Option<&WalkGrid>, p: Vec2, r: f32, obstructs: impl Fn(f32) -> bool) -> bool {
    let test = |b: &Obb| obstructs(b.expel(p, r).distance_squared(p));

    if let Some(grid) = grid {
        grid.candidates(WalkGrid::cell(p)).iter().any(|&i| test(&blocks[i]))
    } else {
        blocks.iter().any(test)
    }
}

#[derive(Serialize, Deserialize, Clone)]
struct LocationArea {
    size: [f32; 2],
    #[serde(skip_serializing_if = "Option::is_none")]
    build: Option<[f32; 2]>,
}

#[derive(Serialize, Deserialize, Clone)]
struct LocationInstance {
    kind: String,
    name: String,
    areas: BTreeMap<String, LocationArea>,
}

impl LocationInstance {
    fn valid(&self, id: &str) -> bool {
        id.len() == 32
            && id.bytes().all(|byte| byte.is_ascii_hexdigit())
            && valid_id(&self.kind)
            && self.kind != "island"
            && !self.name.trim().is_empty()
            && self.name.chars().count() <= 52
            && !self.name.chars().any(char::is_control)
            && !self.areas.is_empty()
            && self.areas.iter().all(|(template, room)| {
                template.strip_prefix('@').is_some_and(valid_id)
                    && room.size.iter().all(|size| size.is_finite() && *size > 0.0)
                    && room.build.is_none_or(|build| {
                        build
                            .iter()
                            .zip(room.size)
                            .all(|(limit, size)| limit.is_finite() && *limit > 0.0 && *limit <= size)
                    })
            })
    }
}

#[derive(Default, Serialize, Deserialize, Clone)]
#[serde(default)]
struct Land {
    islands: BTreeMap<String, Value>,
    #[serde(skip_serializing_if = "BTreeMap::is_empty")]
    locations: BTreeMap<String, LocationInstance>,
    objects: BTreeMap<String, Item>,
    // Older islands used an unbounded bag and a separate list of shortcuts.
    // The player migrates both together on the first load.
    #[serde(skip_serializing_if = "Option::is_none")]
    pocket_slots: Option<u8>,
    #[serde(skip_serializing_if = "BTreeMap::is_empty")]
    archive: BTreeMap<String, archive::Entry>,
    tiles: BTreeMap<String, Value>,
    revision: u64,
}

#[derive(Deserialize, Default)]
#[serde(default)]
struct Patch {
    islands: BTreeMap<String, Value>,
    locations: BTreeMap<String, LocationInstance>,
    pocket_slots: Option<u8>,
    put: Vec<Item>,
    shelve: BTreeMap<String, String>,
    retrieve: BTreeMap<String, Option<u32>>,
    remove: Vec<String>,
    spill: bool,
    tiles: BTreeMap<String, Value>,
    player: Option<(String, f32, f32)>,
    revision: Option<f64>,
    drive_rover: Option<String>,
}

impl Patch {
    fn tiles_only(&self) -> bool {
        // Account for every field so a new kind of edit cannot silently bypass validation.
        matches!(self, Self {
            islands, locations, pocket_slots: None, put, shelve, retrieve, remove, spill: false,
            tiles, player: _, revision: _, drive_rover: None,
        } if !tiles.is_empty() && islands.is_empty() && locations.is_empty() && put.is_empty()
            && shelve.is_empty() && retrieve.is_empty() && remove.is_empty())
    }
}

#[path = "archive.rs"]
mod archive;
#[path = "footpath.rs"]
mod footpath;
#[path = "placement.rs"]
mod placement;
#[path = "plots.rs"]
mod plots;
#[path = "preview.rs"]
mod preview;
#[path = "spill.rs"]
mod spill;

#[derive(Default)]
pub struct Layout {
    planner: footpath::Planner,
    // One more lazy search worker shared by all couriers. The player never
    // waits behind a courier or loses a click destination when it replans.
    courier: footpath::Planner,
    data: Land,
    blocks: BTreeMap<String, Vec<Obb>>,
    // Derived once per committed layout, with the same order as blocks.
    walk_grids: BTreeMap<String, WalkGrid>,
}

fn valid_id(s: &str) -> bool {
    !s.is_empty() && s.len() < 96 && s.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'-' || c == b'_')
}

fn as_vec((x, z): (f32, f32)) -> Vec2 {
    Vec2::new(x, z)
}

fn tile_cell(key: &str) -> Option<(&str, IVec2)> {
    let (area, coords) = key.split_once(':')?;
    let (x, z) = coords.split_once(':')?;

    Some((area, IVec2::new(x.parse().ok()?, z.parse().ok()?)))
}

fn valid_tile(key: &str, tile: &Value, data: &Land) -> bool {
    let Some((area, cell)) = tile_cell(key) else {
        return false;
    };

    let Some(limits) = data.build_limits(area) else {
        return false;
    };

    let Some(kind) = tile["kind"].as_str() else {
        return false;
    };

    cell.cmpge(-limits.as_ivec2()).all()
        && cell.cmplt(limits.as_ivec2()).all()
        && ITEMS.get(kind).is_some_and(|spec| spec.paint && spec.supports(data.location(area)))
        && tile["style"].as_f64().is_some_and(|v| {
            v.fract() == 0.
                && match kind {
                    "path" | "floor" => (0.0..=15.0).contains(&v),
                    "water" | "meadow" => outdoors(area) && (0.0..=5.0).contains(&v),
                    _ => false,
                }
        })
}

impl Land {
    fn location_area(&self, area: &str) -> Option<(&LocationInstance, &LocationArea)> {
        let (template, id) = area.split_once('~')?;
        let instance = self.locations.get(id)?;

        Some((instance, instance.areas.get(template)?))
    }

    fn location(&self, area: &str) -> &str {
        if office(area) {
            return "office";
        }

        if let Some((instance, _)) = self.location_area(area) {
            return if area_template(area).starts_with("@room_") {
                "island"
            } else {
                &instance.kind
            };
        }

        if buildable_place(area).is_some() || dormant_place(area) {
            return PLUGIN_PLACE;
        }

        SURFACES.get(area).map_or("island", |surface| &surface.location)
    }

    fn surface_build_area(&self, area: &str) -> Option<Vec2> {
        if let Some((_, room)) = self.location_area(area) {
            return room.build.map(Vec2::from_array);
        }

        SURFACES.get(area).map(|surface| Vec2::from_array(surface.build))
    }

    fn build_limits(&self, area: &str) -> Option<Vec2> {
        if place_size(area).is_some() {
            return buildable_place(area);
        }

        self.surface_build_area(area).or_else(|| self.dimensions(area))
    }

    fn fits_build_area(&self, item: &Item, bounds: Obb) -> bool {
        self.build_limits(&item.area).is_some_and(|limits| item.fits_within(bounds, limits))
    }

    fn parked_rover_blocks(&self, area: &str, at: Vec2, radius: f32, except: Option<&str>) -> bool {
        area_template(area) == "@moon"
            && self
                .objects
                .values()
                .filter(|item| item.area == area && item.lunar_rover() && except != Some(item.id.as_str()))
                .any(|item| {

                    let bounds = item.bounds(false);

                    !self.fits_build_area(item, bounds) && lunar_footprint(bounds, at).expel(Vec2::ZERO, radius).length_squared() > 0.000002

                })
    }

    fn dimensions(&self, area: &str) -> Option<Vec2> {
        if area.contains('~') {
            return self.location_area(area).map(|(_, room)| Vec2::from_array(room.size));
        }

        if let Some(surface) = SURFACES.get(area) {
            return Some(Vec2::from_array(surface.size));
        }

        if area == "bay" || self.islands.contains_key(area) {
            return Some(Vec2::new(19., 15.));
        }

        if office(area) {
            return Some(Vec2::new(16., 12.));
        }

        if let Some(size) = place_size(area) {
            return Some(size);
        }

        let house = self.objects.get(area)?;

        if !ITEMS.get(&house.kind)?.room {
            return None;
        }

        Some(as_vec(house.limits()))
    }

    /// Check the item's catalog restrictions on its actual floor, even when
    /// a patch moves only the support. Use the original kind for parcels.
    /// Items in Pockets have no fixed location.
    ///
    /// # Errors
    /// Returns the item's location error if the destination cannot host it.
    fn check_location(&self, item: &Item, spec: &Spec, container: &Item) -> Result<(), String> {
        if spec.locations.is_empty() {
            return Ok(());
        }

        let anchor = self.objects.get(&container.on).unwrap_or(container);

        // A room is judged by the place it stands in, as the Builder does.
        let room = self.objects.get(&anchor.area);
        let district = room.map_or(anchor.area.as_str(), |room| room.area.as_str());
        let nested = room.is_some_and(|room| self.surface_build_area(&room.area).is_some()) && spec.room;

        if !spec.supports(self.location(district)) || nested {
            return Err(format!("{} cannot be placed in this location.", item.label()));
        }

        Ok(())
    }

    /// Validate every record, checking ground pairs involving a changed
    /// object on edits and all ground pairs on load.
    ///
    /// # Errors
    /// Returns the first invalid record or spatial conflict in layout order.
    fn validate(&self, changed: Option<&HashSet<String>>, loading: bool) -> Result<(), String> {
        if self.pocket_slots.is_some_and(|count| !(1..=10).contains(&count)) {
            return Err("Choose between 1 and 10 pocket slots.".into());
        }

        if self.islands.iter().any(|(name, record)| !valid_region(name, record)) {
            return Err("Choose a valid island and name.".into());
        }

        if self.locations.iter().any(|(id, location)| !location.valid(id)) {
            return Err("Choose a valid location and name.".into());
        }

        archive::validate(self)?;
        self.validate_objects(self.objects.iter(), changed, loading)?;

        self.validate_tiles(&self.tiles)
    }

    /// Check the supplied records against the island's rooms and supports.
    ///
    /// # Errors
    /// Returns the first invalid object or spatial conflict in iteration order.
    fn validate_objects<'a>(
        &'a self,
        objects: impl Iterator<Item = (&'a String, &'a Item)>,
        changed: Option<&HashSet<String>>,
        loading: bool,
    ) -> Result<(), String> {
        let mut slots = HashSet::new();
        let mut groups = BTreeMap::new();
        let mut destinations = BTreeMap::new();

        #[derive(Default)]
        struct Space<'a> {
            ground: Vec<GroundItem<'a>>,
            mounted: Vec<(&'a Item, Obb)>,
            doorways: Vec<Obb>,
        }

        let mut spaces: BTreeMap<&str, Space> = BTreeMap::new();
        let mut surfaces: BTreeMap<&str, Vec<(&Item, Obb)>> = BTreeMap::new();

        for (key, o) in objects {

            item_spec(&o.kind).ok_or("Unknown kind of object.")?;

            if shared_kind(&o.kind) && o.shared_size().is_none() {
                return Err("A shared object needs its saved width, depth and height.".into());
            }

            if o.extra.contains_key("acts_as") && o.role().is_none() {
                return Err("This piece acts as a kind of piece that can't hold things.".into());
            }

            let spec = o.spec();

            if let Some(print) = o.banner_print() {
                for (field, max) in [("width", 5.28), ("height", 3.52)] {
                    if let Some(value) = print.get(field)
                        && !value.as_f64().is_some_and(|size| (0.4..=max).contains(&size))
                    {
                        return Err("Choose a valid banner size.".into());
                    }
                }
            }

            if !valid_id(&o.id) || o.id != *key || (key == "bag" || outdoors(key)) || spec.paint {
                return Err("This item needs a valid identity.".into());
            }

            if !o.at().is_finite()
                || !o.y.is_finite()
                || !o.yaw.is_finite()
                || !o.style.is_finite()
                || o.y < -0.01
                || o.y > 4.5
                || o.style < 0.
                || o.style > 255.
            {
                return Err("Position or colour is outside the build area.".into());
            }

            if !o.valid_source_pin() {
                return Err("A source pin needs a file and position inside its work corner.".into());
            }

            if o.packed && (spec.file || spec.room || spec.roof || !o.on.is_empty() || o.holder.is_empty() && o.y.abs() > 0.001) {
                return Err("Set the packed item on the ground or floor.".into());
            }

            if let Some(pattern) = o.extra.get("pattern")
                && (!matches!(o.kind.as_str(), "crest_rug" | "garden_flag" | "studio_sign") || !valid_pattern(pattern))
            {
                return Err("The pattern needs a name, 16 thread colours and 24 × 24 stitches.".into());
            }

            if !o.group.is_empty() {

                let loc = (&o.area, &o.holder, &o.on);

                if let Some(prev) = groups.insert(&o.group, loc)
                    && loc != prev
                {
                    return Err("Keep the group together, or ungroup it first.".into());
                }

            }

            if !o.holder.is_empty() {

                if !o.on.is_empty() || spec.room || spec.roof || (o.holder != UNNUMBERED_POCKETS && (spec.segment || spec.wall)) {
                    return Err("Choose a place on the island for this structure.".into());
                }

                if !o.slot.is_finite() || o.slot < 0. || o.slot.fract() != 0. || !slots.insert((&o.holder, o.slot as usize)) {
                    return Err("Two items would occupy the same slot.".into());
                }

                if o.holder == "bag" {
                    if self.pocket_slots.is_some_and(|n| o.slot >= f32::from(n)) {
                        return Err("Numbered pocket slots are full. Free a slot or add one.".into());
                    }
                } else if o.holder != UNNUMBERED_POCKETS {

                    let parent = self
                        .objects
                        .get(&o.holder)
                        .ok_or("Take everything out before moving this container away.")?;

                    item_spec(&parent.kind).ok_or("Unknown container.")?;

                    let spec_p = parent.spec();

                    if !spec_p
                        .accept
                        .iter()
                        .any(|k| k == &o.kind || k == "file" && spec.file || k == "small" && spec.small)
                    {
                        return Err(format!("{} doesn't fit in {}.", o.label(), parent.label()));
                    }

                    if o.slot as usize >= spec_p.capacity {
                        return Err(format!("{} is full.", parent.label()));
                    }

                }

                let mut cursor = o;

                for _ in 0..8 {

                    let Some(parent) = self.objects.get(&cursor.holder) else {
                        break;
                    };

                    if parent.id == o.id {
                        return Err("Objects cannot contain themselves.".into());
                    }

                    cursor = parent;

                }

                if !matches!(cursor.holder.as_str(), "" | "bag" | UNNUMBERED_POCKETS) {
                    return Err("Use fewer nested containers.".into());
                }

                if cursor.holder.is_empty() {
                    self.check_location(o, spec, cursor)?;
                } else if !cursor.group.is_empty() && !spec.locations.is_empty() {

                    // A packed group travels together. If the intersection is
                    // empty, the whole group would be hidden at every stop.
                    let allowed = destinations.entry(&cursor.group).or_insert_with(|| spec.locations.clone());

                    allowed.retain(|location| spec.locations.contains(location));

                    if allowed.is_empty() {
                        return Err("These pieces share no compatible location. Ungroup them first.".into());
                    }

                }

                continue;

            }

            self.check_location(o, spec, o)?;

            if !o.on.is_empty() {

                let parent = self.objects.get(&o.on).ok_or("Move the items resting on it first.")?;

                item_spec(&parent.kind).ok_or("Unknown mounting surface.")?;

                let ps = parent.spec();
                // A shared object's tabletop is as wide and high as the piece itself.
                let top = if parent.role().is_some() { parent.tabletop() } else { ps.size };

                if parent.packed || !parent.holder.is_empty() || !parent.on.is_empty() || parent.id == o.id {
                    return Err("Clear the surface before putting it away.".into());
                }

                let bounds = o.bounds(true);

                if spec.wall {
                    if !matches!(parent.kind.as_str(), "wall" | "window")
                        || o.x.abs() + bounds.half.x > ps.size[0] * 0.5 + 0.005
                        || bounds.axes.y_axis.y * o.z.signum() < 0.999
                        || o.y + spec.size[2] > ps.size[2]
                        || o.y < 0.38
                        || o.z.abs() < 0.10
                        || o.z.abs() > 0.25
                    {
                        return Err("Pick the face of a wall with enough space.".into());
                    }
                } else {

                    if !spec.small || !ps.surface {
                        return Err("Choose a suitable tabletop.".into());
                    }

                    let extent = o.at().abs() + bounds.span();

                    if let Some(shelves) = &ps.shelves {
                        shelves.check(extent, o.y, spec.size[2])?;
                    } else if extent.x > top[0] * 0.5 + 0.026 || extent.y > top[1] * 0.5 + 0.026 || (o.y - top[2]).abs() > 0.02 {
                        return Err("Keep the entire object on the table.".into());
                    }

                }

                let surface = surfaces.entry(&o.on).or_default();

                for (p, b) in surface.iter() {
                    if o.overlaps_height(p) && bounds.touches(*b, 0.) {
                        return Err(format!("Make room beside {}.", p.label()));
                    }
                }

                surface.push((o, bounds));

                let support = parent.bounds(true);

                let world = Obb {
                    center: support.center + support.axes * bounds.center,
                    axes: support.axes * bounds.axes,
                    half: bounds.half,
                };

                spaces.entry(&parent.area).or_default().mounted.push((o, world));
                continue;

            }

            let spec = o.spatial_spec();

            let Some(limits) = self.build_limits(&o.area) else {

                if dormant_place(&o.area) && (loading || !changed.is_some_and(|ids| ids.contains(key))) {
                    continue;
                }

                return Err("This room is not available.".into());

            };

            if spec.yard && !outdoors(&o.area) {
                return Err("This piece belongs outdoors.".into());
            }

            if spec.wall && (self.surface_build_area(&o.area).is_some() || !o.room_wall(limits)) {
                return Err("Choose a solid wall, away from doors and windows.".into());
            }

            let b = o.bounds(true);

            // A driven rover can be parked past the construction belt. Its
            // center still uses the globe's canonical longitude and latitude.
            let fits = o.fits_within(b, limits);
            let offroad = !fits && o.lunar_rover();
            let lunar_parking = offroad
                && self
                    .dimensions(&o.area)
                    .is_some_and(|size| o.at().abs().cmple(size - Vec2::ONE + Vec2::splat(0.015)).all());

            if !spec.wall && !fits && !lunar_parking {
                return Err("Keep the full footprint inside the build area.".into());
            }

            if spec.room {

                let door = b.center + b.axes.y_axis * (b.half.y + 0.74);

                if (door.abs() + Vec2::splat(0.39)).cmpgt(limits).any() {
                    return Err("Leave space for the front door.".into());
                }

                spaces.entry(&o.area).or_default().doorways.push(Obb {
                    center: door,
                    half: Vec2::new(0.75, 0.67),
                    axes: b.axes,
                });

            }

            if !outdoors(&o.area)
                && self.surface_build_area(&o.area).is_none()
                && place_size(&o.area).is_none()
                && !spec.walk
                && b.touches(
                    Obb {
                        center: Vec2::new(0., limits.y - 0.73),
                        half: Vec2::new(0.84, 0.73),
                        axes: Mat2::IDENTITY,
                    },
                    0.,
                )
            {
                return Err("Leave a path to the room exit.".into());
            }

            let moved = changed.is_none_or(|ids| ids.contains(key));

            spaces.entry(&o.area).or_default().ground.push(GroundItem {
                item: o,
                spec,
                bounds: b,
                moved,
                offroad,
            });

        }

        // A loaded layout is checked in full. A drag preview only has to
        // compare the pieces being moved with the other pieces in that space.
        for space in spaces.values() {

            for (index, current) in space.ground.iter().enumerate() {

                if !current.moved {
                    continue;
                }

                for (other_index, other) in space.ground.iter().enumerate() {

                    if other.moved && other_index >= index {
                        continue;
                    }

                    if current.overlaps(other) {
                        return Err(format!(
                            "Give {} and {} a little more space.",
                            current.item.label(),
                            other.item.label()
                        ));
                    }

                }

            }

            // A projecting shelf can meet a cabinet or another accessory even
            // though its own panel and the other support do not overlap.
            for &(item, world) in &space.mounted {

                if !item.spec().wall {
                    continue;
                }

                for other in &space.ground {
                    if other.item.id != item.on && item.overlaps_height(other.item) && world.touches(other.bounds, -0.002) {
                        return Err(format!("Make room between {} and {}.", item.label(), other.item.label()));
                    }
                }

                for &(other, bounds) in &space.mounted {
                    if other.on != item.on && item.overlaps_height(other) && world.touches(bounds, -0.002) {
                        return Err(format!("Make room for {}.", item.label()));
                    }
                }

            }

            for entry in &space.doorways {
                for other in &space.ground {
                    if !other.spec.walk && !other.spec.roof && entry.touches(other.bounds, -0.025) {
                        return Err("Keep a clear landing outside each front door.".into());
                    }
                }
            }

        }

        Ok(())
    }

    fn validate_tiles<'a>(&self, tiles: impl IntoIterator<Item = (&'a String, &'a Value)>) -> Result<(), String> {
        for (k, v) in tiles {
            if !valid_tile(k, v, self) && !tile_cell(k).is_some_and(|(area, _)| dormant_place(area)) {
                return Err("Remove flooring outside the new room first.".into());
            }
        }

        Ok(())
    }

    /// Check the player's room and clearance against the proposed obstacles.
    ///
    /// # Errors
    /// Returns the first missing room, room edge or obstruction error.
    fn validate_player(&self, player: Option<(String, f32, f32)>, blocks: &BTreeMap<String, Vec<Obb>>) -> Result<(), String> {
        if let Some((area, x, z)) = player {

            let position = Vec2::new(x, z);
            let limits = self.dimensions(&area).ok_or("Leave the room first.")?;

            if !outdoors(&area) && (position.abs() + Vec2::splat(0.352)).cmpgt(limits).any() {
                return Err("Move closer to the middle of the room first.".into());
            }

            if self.parked_rover_blocks(&area, position, 0.352, None)
                || blocks.get(&area).is_some_and(|shapes| {
                    shapes
                        .iter()
                        .any(|boundary| boundary.expel(position, 0.352).distance_squared(position) > 0.000002)
                })
            {
                return Err("Step out of the way before placing this.".into());
            }

        }

        Ok(())
    }

    fn blocks(&self) -> BTreeMap<String, Vec<Obb>> {
        self.blocks_for(self.objects.values())
    }

    /// Build walk obstacles for the given records, resolving wall mounts on
    /// their original supports in the same order as a full island rebuild.
    fn blocks_for<'a>(&self, objects: impl Iterator<Item = &'a Item>) -> BTreeMap<String, Vec<Obb>> {
        let mut map: BTreeMap<String, Vec<Obb>> = BTreeMap::new();

        for o in objects {

            let s = o.spatial_spec();

            if s.walk || o.y >= 1.68 || o.dimensions()[2] + o.y <= 0.13 {
                continue;
            }

            if s.wall && !o.on.is_empty() {

                let parent = &self.objects[&o.on];
                let pose = parent.bounds(true);
                let local = o.bounds(false);

                let world = Obb {
                    center: pose.center + pose.axes * local.center,
                    axes: pose.axes * local.axes,
                    half: local.half,
                };

                map.entry(parent.area.clone()).or_default().push(world);
                continue;

            }

            if !o.stand() {
                continue;
            }

            let b = o.bounds(false);
            let blocks = map.entry(o.area.clone()).or_default();

            if !o.packed && (matches!(o.kind.as_str(), "arch" | "rose_arch") || o.open && matches!(o.kind.as_str(), "door" | "gate")) {
                for sign in [-1., 1.] {
                    blocks.push(Obb {
                        center: b.center + b.axes.x_axis * sign * 0.849,
                        // Opening only removes solid space. Keep the jamb inside the closed footprint.
                        half: Vec2::new(0.151, b.half.y),
                        axes: b.axes,
                    })
                }
            } else {
                blocks.push(b)
            }

        }

        map
    }
}

/// Saved objects and floor tiles that could not load, kept as they were saved.
#[derive(Default)]
struct SetAside {
    objects: BTreeMap<String, Value>,
    tiles: BTreeMap<String, Value>,
    reasons: BTreeMap<String, String>,
}

impl SetAside {
    fn is_empty(&self) -> bool {
        self.objects.is_empty() && self.tiles.is_empty()
    }

    fn object(&mut self, key: String, saved: Value, reason: String) {
        self.reasons.insert(key.clone(), reason);
        self.objects.insert(key, saved);
    }

    // What the player is told: each object's name, and where its JSON is kept.
    fn summary(&self, file: &str) -> Value {
        let objects: Vec<Value> = self
            .objects
            .iter()
            .map(|(key, saved)| {

                let kind = saved["kind"].as_str().unwrap_or_default();
                let name = saved["name"]
                    .as_str()
                    .filter(|name| !name.is_empty())
                    .or_else(|| ITEMS.get(kind).map(|spec| spec.name.as_str()))
                    .unwrap_or(kind);

                json!({"id": key, "kind": kind, "name": name, "reason": self.reasons[key]})

            })
            .collect();

        json!({"file": file, "objects": objects, "tiles": self.tiles.len()})
    }
}

// Parents load before what they hold, carry or contain.
fn load_order(objects: &BTreeMap<String, Item>) -> Vec<String> {
    let depth = |item: &Item| {

        let mut cursor = item;
        let mut depth = 0;

        while depth < 16 {

            let parent = [&cursor.holder, &cursor.on, &cursor.area].into_iter().find(|key| !key.is_empty());

            let Some(next) = parent.and_then(|key| objects.get(key)) else {
                break;
            };

            cursor = next;
            depth += 1;

        }

        depth

    };

    let mut keys: Vec<_> = objects.iter().map(|(key, item)| (depth(item), key.clone())).collect();

    keys.sort();
    keys.into_iter().map(|(_, key)| key).collect()
}

/// Read a save. One object that no longer fits never costs the whole island:
/// it is set aside with its saved JSON and everything else loads.
fn parse(bytes: &[u8]) -> Result<(Land, SetAside), String> {
    let mut raw: Value = serde_json::from_slice(bytes).map_err(|e| e.to_string())?;
    let mut aside = SetAside::default();
    let mut saved = BTreeMap::new();
    let mut objects = BTreeMap::new();

    if let Some(Value::Object(map)) = raw.get_mut("objects") {
        for (key, value) in std::mem::take(map) {
            match Item::deserialize(&value) {
                Ok(item) => {

                    objects.insert(key.clone(), item);
                    saved.insert(key, value);

                }

                Err(e) => aside.object(key, value, e.to_string()),
            }
        }
    }

    let mut data: Land = serde_json::from_value(raw).map_err(|e| e.to_string())?;

    data.objects = objects;

    // Older islands could store a drive in a computer's only slot. Unnumbered
    // Pockets can take those drives without replacing anything in the quick bar.
    let drives: Vec<_> = data
        .objects
        .values()
        .filter(|item| {
            item.kind == "usb" && item.slot == 0. && data.objects.get(&item.holder).is_some_and(|parent| parent.kind == "computer")
        })
        .map(|item| item.id.clone())
        .collect();

    if !drives.is_empty() {

        let occupied: HashSet<_> = data
            .objects
            .values()
            .filter(|item| item.holder == UNNUMBERED_POCKETS)
            .map(|item| item.slot as usize)
            .collect();
        let free = (0..).filter(|slot| !occupied.contains(slot));

        for (id, slot) in drives.into_iter().zip(free) {
            if let Some(drive) = data.objects.get_mut(&id) {

                drive.holder = UNNUMBERED_POCKETS.to_owned();
                drive.slot = slot as f32;

            }
        }

    }

    if aside.is_empty() && data.validate(None, true).is_ok() {
        return Ok((data, aside));
    }

    let objects = std::mem::take(&mut data.objects);
    let tiles = std::mem::take(&mut data.tiles);

    // The rest of the save has to stand on its own.
    data.validate(None, true)?;

    for key in load_order(&objects) {

        data.objects.insert(key.clone(), objects[&key].clone());

        if let Err(reason) = data.validate(Some(&HashSet::from([key.clone()])), true) {

            data.objects.remove(&key);
            aside.object(key.clone(), saved.remove(&key).unwrap_or_default(), reason);

        }

    }

    for (key, tile) in tiles {
        if valid_tile(&key, &tile, &data) || tile_cell(&key).is_some_and(|(area, _)| dormant_place(area)) {
            data.tiles.insert(key, tile);
        } else {
            aside.tiles.insert(key, tile);
        }
    }

    data.validate(None, true)?;
    Ok((data, aside))
}

// Keep what was set aside, and the save it came from, in the save folder.
fn quarantine(root: &Path, source: &Path, bytes: &[u8], revision: u64, aside: &SetAside) -> Result<String, String> {
    let name = format!("quarantine/island-r{revision}.json");
    let folder = root.join("quarantine");

    fs::create_dir_all(&folder).map_err(|e| e.to_string())?;

    let record = json!({
        "from": source.file_name().and_then(|name| name.to_str()).unwrap_or_default(),
        "revision": revision,
        "note": "These pieces could not load and were set aside. The save they came from is kept beside this file.",
        "reasons": aside.reasons,
        "objects": aside.objects,
        "tiles": aside.tiles,
    });

    save::atomic(&root.join(&name), &serde_json::to_vec_pretty(&record).map_err(|e| e.to_string())?)?;
    save::atomic(&folder.join(format!("island-r{revision}.original.json")), bytes)?;
    Ok(name)
}

impl Layout {
    fn set_walk_blocks(&mut self, blocks: BTreeMap<String, Vec<Obb>>) {
        self.walk_grids = blocks
            .iter()
            .filter_map(|(area, boxes)| WalkGrid::new(boxes).map(|grid| (area.clone(), grid)))
            .collect();
        self.blocks = blocks;
    }

    fn state(&self) -> Value {
        serde_json::to_value(&self.data).expect("layout contains JSON data")
    }

    pub fn read(&mut self, root: &Path) -> Result<Value, String> {
        let path = root.join("island.json");
        let backup = root.join("island.last.json");
        let mut recovered = false;
        let mut set_aside = Value::Null;

        if path.exists() || backup.exists() {

            let load = |p: &Path| {

                let bytes = fs::read(p).map_err(|e| e.to_string())?;

                parse(&bytes).map(|(data, aside)| (data, aside, bytes))

            };

            let (data, aside, bytes, source) = match load(&path) {
                Ok((d, aside, bytes)) => (d, aside, bytes, &path),

                Err(reason) => {

                    let (data, aside, bytes) =
                        load(&backup).map_err(|_| format!("Could not load the island. Saved files were left intact. {reason}"))?;

                    recovered = true;
                    (data, aside, bytes, &backup)

                }
            };

            if !aside.is_empty() {

                let file = quarantine(root, source, &bytes, data.revision, &aside)
                    .map_err(|e| format!("Could not keep the pieces that failed to load. Saved files were left intact. {e}"))?;

                set_aside = aside.summary(&file);

            }

            self.data = data;

        }

        self.set_walk_blocks(self.data.blocks());

        let mut value = self.state();

        value["recovered"] = json!(recovered);
        value["set_aside"] = set_aside;
        Ok(value)
    }

    pub fn apply(&mut self, root: &Path, params: &str, commit: bool) -> Result<Value, String> {
        let mut patch: Patch = serde_json::from_str(params).map_err(|e| e.to_string())?;

        if patch.revision.is_some_and(|r| r != self.data.revision as f64) {
            return Err("The island changed. Please retry.".into());
        } else if !commit && let Some(item) = self.data.standalone_put(&patch) {

            let blocks = self.data.preview_put(item)?;

            self.data.validate_player(patch.player, &blocks)?;
            return Ok(json!({"ok":true,"revision":self.data.revision}));

        }

        // Reads and commits have already validated the island. Paint cannot
        // change a room, a support or the collision shapes under the player.
        if !commit && patch.tiles_only() {

            self.data.validate_tiles(patch.tiles.iter().filter(|(_, tile)| !tile.is_null()))?;
            placement::preview_tiles(&self.data, &patch.tiles)?;
            self.data.validate_player(patch.player, &self.blocks)?;
            return Ok(json!({"ok":true,"revision":self.data.revision}));

        }

        let mut next = self.data.clone();

        if patch.pocket_slots.is_some() {
            next.pocket_slots = patch.pocket_slots;
        }

        let mut changed = HashSet::new();
        let mut receipt = archive::apply(&mut next, &mut changed, &patch)?;

        if patch.spill {

            let drops = spill::plan(&self.data, &patch)?;

            receipt["spilled"] = json!(drops);
            patch.put.extend(drops);

        }

        for (id, record) in patch.islands {
            if record.is_null() {
                next.islands.remove(&id);
            } else {
                next.islands.insert(id, record);
            }
        }

        next.locations.extend(patch.locations);

        for id in patch.remove {
            if let Some(o) = next.objects.remove(&id) {

                if o.spec().file {
                    return Err("Put files in a pocket instead of removing them.".into());
                }

                changed.insert(id);

            }
        }

        for item in patch.put {

            if item.lunar_rover()
                && !next.fits_build_area(&item, item.bounds(true))
                && !next.objects.get(&item.id).is_some_and(|old| {
                    old.lunar_rover() && (patch.drive_rover.as_deref() == Some(item.id.as_str()) || placement::same_pose(old, &item))
                })
            {
                return Err("Keep the full footprint inside the build area.".into());
            }

            if let Some(old) = next.objects.get(&item.id)
                && old.kind != item.kind
            {

                // Refit an existing opening in place. The spatial validator
                // still checks occupied faces, the avatar and all attachments.
                let refit = matches!(
                    (old.stroke(), item.stroke()),
                    ("wall" | "door" | "window" | "arch", "wall" | "door" | "window" | "arch") | ("fence" | "gate", "fence" | "gate")
                );

                if !refit {
                    return Err("Item type cannot be changed.".into());
                }

            }

            changed.insert(item.id.clone());
            next.objects.insert(item.id.clone(), item);

        }

        let ground_edited = !patch.tiles.is_empty();

        for (k, v) in patch.tiles {
            if v.is_null() {
                next.tiles.remove(&k);
            } else {
                next.tiles.insert(k, v);
            }
        }

        next.validate(Some(&changed), false)?;
        placement::validate(&self.data, &next, &changed, ground_edited, next.objects.values())?;

        let blocks = next.blocks();

        next.validate_player(patch.player, &blocks)?;

        if commit {

            next.revision += 1;
            save::island(root, (self.data.revision > 0).then_some(&self.data), &next)?;
            self.data = next;
            self.set_walk_blocks(blocks);

        }

        receipt["revision"] = json!(self.data.revision);
        Ok(receipt)
    }

    /// A spawn point must be clear *before* taking a step. A zero sweep in a
    /// tight space may legitimately return its original (invalid) input.
    pub fn can_stand(&self, area: &str, p: Vec2, radius: f32) -> bool {
        let Some(limits) = self.data.dimensions(area) else {
            return false;
        };

        if !p.is_finite() || !radius.is_finite() {
            return false;
        }

        let r = radius.clamp(0.12, MAX_WALK_RADIUS) - 0.0005;

        let bounds = if outdoors(area) {
            Vec2::splat(44.)
        } else {
            limits - Vec2::splat(r)
        };

        if p.abs().cmpgt(bounds).any() {
            return false;
        }

        let blocks = self.blocks.get(area).map_or(&[][..], Vec::as_slice);

        !self.data.parked_rover_blocks(area, p, r, None)
            && !blocked_at(blocks, self.walk_grids.get(area), p, r, |distance| {
                distance >= 1e-10 || distance.is_nan()
            })
    }

    /// `can_stand` without the walking block of one saved object. A vehicle being
    /// driven still owns its parked footprint until its new pose is saved.
    pub fn can_stand_except(&self, area: &str, p: Vec2, radius: f32, except: &str) -> bool {
        let Some(own) = self.data.objects.get(except).filter(|o| o.area == area).map(|o| o.bounds(false)) else {
            return self.can_stand(area, p, radius);
        };

        let Some(limits) = self.data.dimensions(area) else {
            return false;
        };

        if !p.is_finite() || !radius.is_finite() {
            return false;
        }

        let r = radius.clamp(0.12, MAX_WALK_RADIUS) - 0.0005;

        let bounds = if outdoors(area) {
            Vec2::splat(44.)
        } else {
            limits - Vec2::splat(r)
        };

        if p.abs().cmpgt(bounds).any() {
            return false;
        }

        let same =
            |b: &Obb| b.center.abs_diff_eq(own.center, 1e-4) && b.half.abs_diff_eq(own.half, 1e-4) && b.axes.abs_diff_eq(own.axes, 1e-4);

        let blocks = self.blocks.get(area).map_or(&[][..], Vec::as_slice);

        !self.data.parked_rover_blocks(area, p, r, Some(except))
            && !blocks.iter().filter(|b| !same(b)).any(|b| {

                let d = b.expel(p, r).distance_squared(p);

                d >= 1e-10 || d.is_nan()

            })
    }

    /// Sweep a circular body through oriented walls in small substeps. Every
    /// substep resolves contact and slides. Invalid corners keep the last safe pose.
    pub fn walk(&self, area: &str, from: Vec2, delta: Vec2, radius: f32) -> Vec2 {
        let Some(limits) = self.data.dimensions(area) else {
            return from;
        };

        if !from.is_finite() || !delta.is_finite() || !radius.is_finite() {
            return from;
        }

        let r = radius.clamp(0.12, MAX_WALK_RADIUS);

        // Outside the build area the terrain mesh supplies a separate shoreline and dock.
        let bounds = if outdoors(area) {
            Vec2::splat(44.)
        } else {
            limits - Vec2::splat(r)
        };

        let mut p = from.clamp(-bounds, bounds);
        let blocks = self.blocks.get(area).map_or(&[][..], Vec::as_slice);
        let grid = self.walk_grids.get(area);
        let step_count = ((delta.length() / (0.45 * r)).ceil() as usize).clamp(1, 1024);
        let step = delta.clamp_length_max(0.45 * r * 1024.) / step_count as f32;

        for _ in 0..step_count {

            let mut q = (p + step).clamp(-bounds, bounds);

            for _ in 0..5 {

                let initial = q;

                q = if let Some(grid) = grid {
                    grid.expel(blocks, q, r)
                } else {
                    blocks.iter().fold(q, |q, b| b.expel(q, r))
                };

                q = q.clamp(-bounds, bounds);

                if initial.distance_squared(q) < 1e-10 {
                    break;
                }

            }

            if !blocked_at(blocks, grid, q, r - 0.0005, |d| d > 1e-9) {
                p = q
            }

        }

        p
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::f32::consts::{FRAC_PI_2, TAU};

    #[test]
    fn walking_grid_matches_the_ordered_sweep() {
        let mut boxes = Vec::new();

        for z in -4i32..4 {
            for x in -5i32..5 {

                let center = Vec2::new(x as f32 * 2.71, z as f32 * 2.82);

                boxes.push(Obb {
                    center,
                    half: Vec2::new(0.44 + (x % 3).abs() as f32 * 0.37, 0.74),
                    axes: Mat2::from_angle((x * 3 + z) as f32 * 0.23),
                });

            }
        }

        // A push can cross a cell boundary before reaching a later blocker.
        for center in [Vec2::new(2.87, 1.5), Vec2::new(3.35, 1.3)] {
            boxes.push(Obb {
                center,
                half: Vec2::new(0.29, 0.53),
                axes: Mat2::IDENTITY,
            });
        }

        let mut indexed = Layout::default();

        indexed.set_walk_blocks(BTreeMap::from([("bay".into(), boxes.clone())]));

        assert!(indexed.walk_grids.contains_key("bay"));

        let mut linear = Layout::default();

        linear.blocks.insert("bay".into(), boxes);

        for i in 0..5000 {

            let direction = i as f32 * 2.399963;

            let start = if i % 5 == 0 {
                Vec2::new(2.99, 1.5)
            } else {
                Vec2::new(direction.cos() * 15.0, (direction * 0.739).sin() * 13.0)
            };

            let delta = Vec2::new(direction.sin(), direction.cos()) * (i % 11) as f32 * 0.15;
            let r = 0.12 + (i % 7) as f32 * 0.10;

            assert_eq!(
                indexed.walk("bay", start, delta, r),
                linear.walk("bay", start, delta, r),
                "sweep {i} from {start:?} by {delta:?} at radius {r}"
            );
            assert_eq!(
                indexed.can_stand("bay", start, r),
                linear.can_stand("bay", start, r),
                "stand {i} at {start:?} and radius {r}"
            );

        }
    }

    pub(super) fn commit(l: &mut Layout, root: &Path, p: Value) -> Result<Value, String> {
        l.apply(root, &p.to_string(), true)
    }

    #[test]
    fn ground_conflicts_keep_the_first_pair_for_edits_and_full_loads() {
        let directory = tempfile::tempdir().unwrap();
        let mut layout = Layout::default();
        let fixed = json!({"id":"c","kind":"chair","name":"Fixed"});
        let first = json!({"id":"a","kind":"chair","name":"First"});
        let second = json!({"id":"b","kind":"chair","name":"Second"});

        commit(&mut layout, directory.path(), json!({"put":[fixed]})).unwrap();

        let original = layout.state();
        let patch = json!({"put":[second,first]}).to_string();

        for commit in [false, true] {

            let error = layout.apply(directory.path(), &patch, commit).unwrap_err();

            assert_eq!(error, "Give First and Fixed a little more space.");
            assert_eq!(layout.state(), original);

        }

        let save = json!({"objects":{"a":first,"b":second,"c":fixed}});

        let unchecked: Land = serde_json::from_value(save.clone()).unwrap();

        assert_eq!(
            unchecked.validate(None, true).unwrap_err(),
            "Give Second and First a little more space."
        );

        let (loaded, aside) = parse(save.to_string().as_bytes()).unwrap();

        assert_eq!(loaded.objects.keys().map(String::as_str).collect::<Vec<_>>(), ["a"]);
        assert_eq!(aside.reasons["b"], "Give Second and First a little more space.");
    }

    #[test]
    fn rotated_shared_footprint_respects_the_exact_height_clearance() {
        let directory = tempfile::tempdir().unwrap();
        let mut layout = Layout::default();
        let base = json!({"id":"base","kind":"shared.qa.base","shared_size":[2.,0.2,0.5],"yaw":FRAC_PI_2});

        commit(&mut layout, directory.path(), json!({"put":[base]})).unwrap();

        let clearance = 0.5_f32 - 0.004;
        let preview = |height: f32| json!({"put":[{"id":"top","kind":"chair","z":1.2,"y":height}]}).to_string();

        layout.apply(directory.path(), &preview(clearance), false).unwrap();

        let error = layout.apply(directory.path(), &preview(clearance.next_down()), false).unwrap_err();

        assert_eq!(error, "Give Studio chair and Shared object a little more space.");
    }

    #[test]
    fn pocket_limit_covers_reloads_swaps_and_archive_restores() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut land = Layout::default();
        let mut drive = json!({"id":"drive","kind":"usb","holder":"bag","slot":35});
        let note = json!({"id":"note","kind":"paper","holder":"drive"});
        let pin = json!({"id":"pin","kind":"link","holder":"bag","slot":2});

        commit(&mut land, root, json!({"put":[drive,note,pin]})).unwrap();

        assert_eq!(land.read(root).unwrap()["objects"]["drive"]["slot"], 35.);

        assert!(commit(&mut land, root, json!({"pocket_slots":3})).is_err());

        drive["holder"] = json!("@locker");
        commit(&mut land, root, json!({"pocket_slots":3,"put":[drive]})).unwrap();
        commit(&mut land, root, json!({"shelve":{"pin":"Pockets"}})).unwrap();
        commit(&mut land, root, json!({"pocket_slots":1})).unwrap();

        let snapshot = land.read(root).unwrap();

        assert_eq!(snapshot["pocket_slots"], 1);
        assert_eq!(snapshot["objects"]["note"]["holder"], "drive");

        for patch in [
            json!({"pocket_slots":0}),
            json!({"pocket_slots":11}),
            json!({"retrieve":{"pin":null}}),
            json!({"retrieve":{"pin":1}}),
            json!({"put":[{"id":"x","kind":"usb","holder":"bag","slot":1}]}),
        ] {

            assert!(land.apply(root, &patch.to_string(), false).is_err());
            assert!(commit(&mut land, root, patch).is_err());

        }

        assert_eq!(land.read(root).unwrap(), snapshot);

        commit(&mut land, root, json!({"retrieve":{"pin":0}})).unwrap();

        assert_eq!(land.state()["objects"]["pin"]["slot"], 0.);
    }

    #[test]
    fn source_pins_are_portable_locators_not_file_assets() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut land = Layout::default();
        let pin =
            json!({"id":"here","kind":"code_pin","holder":"drive","project":"studio","relative":"src/island.ts","line":9.0,"column":3});
        let drive = json!({"id":"drive","kind":"usb","holder":"bag"});

        commit(&mut land, root, json!({"put":[drive,pin]})).unwrap();

        for (key, value) in [
            ("relative", json!("C:/a")),
            ("relative", json!("../a")),
            ("relative", json!("a/.git/head")),
            ("project", json!("../bad")),
            ("line", json!(0)),
            ("column", json!(1.34)),
            ("column", json!(10_000_000)),
            ("asset", json!("bad")),
        ] {

            let mut bad = pin.clone();

            bad[key] = value;

            assert!(commit(&mut land, root, json!({"put":[bad]})).is_err());

        }

        commit(&mut land, root, json!({"remove":["here"]})).unwrap();
    }

    #[test]
    fn opening_from_a_valid_contact_never_grows_the_jamb() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();

        for kind in ["door", "gate"] {
            for i in 0..12 {

                let yaw = TAU * (i as f32 / 12.);
                let rotation = Mat2::from_angle(-yaw);
                let mut l = Layout::default();
                let mut door = json!({"kind":kind, "id":"hinge","yaw":yaw});

                commit(&mut l, root, json!({"put":[door]})).unwrap();
                door["open"] = json!(true);

                for side in [-1., 1.] {
                    for x in [-0.98, -0.83, -0.71, -0.62, 0.62, 0.71, 0.83, 0.98] {

                        let start = rotation * Vec2::new(x, side * 2.);
                        let stop = l.walk("bay", start, rotation.y_axis * side * -2., 0.366);

                        assert!(l.can_stand("bay", stop, 0.366));

                        let preview = json!({"player":["bay",stop.x,stop.y],"put":[door]});
                        let ok = l.apply(root, &preview.to_string(), false);

                        assert!(ok.is_ok(), "{kind} {yaw} {x} {side} {stop:?} {ok:?}");

                    }
                }

            }
        }
    }

    #[test]
    fn rotated_continuous_walls_and_doorways() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();

        for i in 0..32 {

            let yaw = TAU * (i as f32 / 32.);
            let rotation = Mat2::from_angle(-yaw);
            let mut l = Layout::default();
            let p = rotation.y_axis * 2.5;
            let mut door = json!({"kind":"door","id":"hinge","yaw":yaw});
            let line = rotation.x_axis * 2.;

            commit(&mut l,root,json!({"put":[door,{"id":"left","kind":"wall","x":-line.x,"z":-line.y,"yaw":yaw},{"id":"right","kind":"wall","x":line.x,"z":line.y,"yaw":yaw}]})).unwrap();

            for offset in -24..=24 {

                let start = p + rotation.x_axis * offset as f32 * 0.1;
                let end = l.walk("bay", start, -p * 3., 0.36);

                assert!(end.dot(rotation.y_axis) >= 0.439, "tunnel: {start} -> {end}");

            }

            door["open"] = json!(true);
            commit(&mut l, root, json!({"put":[door]})).unwrap();

            assert!(l.walk("bay", p, -p * 2., 0.36).distance(-p) < 0.001);

            door["open"] = json!(false);

            assert!(commit(&mut l, root, json!({"player":["bay",0,0],"put":[door]})).is_err());

        }
    }

    #[test]
    fn patterns_travel_with_their_prop_and_validate_before_writing() {
        let tmp = tempfile::tempdir().unwrap();
        let mut l = Layout::default();
        let pattern = json!({"name":"礁石","palette":"1d6a90".repeat(16),"pixels":"f0".repeat(288)});
        let mut flag = json!({"id":"flag_coral","kind":"garden_flag","pattern":pattern});

        commit(&mut l, tmp.path(), json!({"put":[flag]})).unwrap();

        for (key, value) in [
            ("pixels", json!("b".repeat(575))),
            ("palette", json!("g".repeat(96))),
            ("name", json!(" ")),
        ] {

            flag["pattern"] = pattern.clone();
            flag["pattern"][key] = value;

            assert!(commit(&mut l, tmp.path(), json!({"put":[flag]})).is_err());

        }
    }

    #[test]
    fn walk_against_room_edges_and_inside_corners() {
        let tmp = tempfile::tempdir().unwrap();
        let mut l = Layout::default();

        commit(
            &mut l,
            tmp.path(),
            json!({"put":[
                {"id":"home","kind":"house","size":0},
                {"area":"home","id":"w","kind":"wall","x":1},
                {"area":"home","id":"e","kind":"window","z":1,"yaw":FRAC_PI_2}
            ]}),
        )
        .unwrap();

        assert!(!l.can_stand("home", Vec2::ZERO, 0.366));
        assert!(!l.can_stand("home", Vec2::new(3.9, 0.), 0.366));
        assert!(l.can_stand("home", Vec2::ONE, 0.366));

        let mut p = Vec2::ONE;
        let mut seed = 0x23daffeeu32;

        for _ in 0..5000 {

            seed = seed.wrapping_mul(1664525).wrapping_add(1013904223);

            let delta = Vec2::from_angle(seed as f32 * TAU / u32::MAX as f32) * 4.;

            p = l.walk("home", p, delta, 0.36);

            for b in &l.blocks["home"] {
                assert!(b.expel(p, 0.359).distance(p) < 0.0001)
            }

            assert!(p.abs().max_element() <= 3.641);

        }

        let q = l.walk("home", Vec2::ONE, Vec2::splat(-1.5), 0.36);

        assert!((q - Vec2::splat(0.44)).length() < 0.001);
        assert!(commit(&mut l, tmp.path(), json!({"remove":["home"]})).is_err());
    }

    #[test]
    fn displays_keep_real_xyz_positions_and_leave_clearance() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut l = Layout::default();
        let rack = json!({"id":"rack","kind":"display_rack","yaw":0.75});
        let file = |id: &str, kind: &str, x: f32, y: f32, z: f32| json!({"id":id,"kind":kind,"on":"rack","x":x,"y":y,"z":z});
        let photo = file("p", "photo", 0., 0.30, 0.1);
        let drive = file("stick", "usb", 0., 1.02, 0.1);
        let frame = file("frame", "frame", 0., 1.74, 0.1);

        commit(&mut l, root, json!({"put":[rack,photo,drive,frame]})).unwrap();

        for invalid in [
            file("a", "paper", 0., 0.30, 0.1),
            file("a", "tape", 0.64, 0.34, 0.),
            file("a", "fan", 0.61, 1.02, 0.),
            file("a", "code", 0.79, 0.30, 0.),
            file("a", "code", 0.55, 0.30, 0.27),
            file("a", "plotter", 0., 1.74, 0.),
        ] {
            assert!(commit(&mut l, root, json!({"put":[invalid]})).is_err());
        }

        assert!(commit(&mut l, root, json!({"remove":["rack"]})).is_err());

        let mut moved = rack;

        moved["x"] = json!(4.);
        moved["yaw"] = json!(FRAC_PI_2);
        commit(&mut l, root, json!({"put":[moved]})).unwrap();

        let mut saved = Layout::default();
        let world = saved.read(root).unwrap();

        for item in [photo, drive, frame] {

            let restored = &world["objects"][item["id"].as_str().unwrap()];

            assert_eq!(restored["on"], "rack");

            for coord in ["x", "y", "z"] {
                assert_eq!(restored[coord], item[coord]);
            }

        }

        assert!(!saved.can_stand("bay", Vec2::new(4., 0.), 0.366));
    }

    #[test]
    fn files_stay_with_containers_and_mounts() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut l = Layout::default();
        let photo = json!({"id":"p","kind":"photo","holder":"drive","asset":"uuid"});
        let mut drive = json!({"id":"drive","kind":"usb","on":"station","x":0.85,"y":0.86,"z":0.25});
        let desk = json!({"id":"station","kind":"desk","yaw":FRAC_PI_2});
        let mac = json!({"id":"mac","kind":"computer","on":"station","y":0.86});

        commit(&mut l, root, json!({"put":[photo,drive,desk,mac]})).unwrap();

        for patch in [
            json!({"remove":["drive"]}),
            json!({"remove":["station"]}),
            json!({"put":[{"id":"drive","kind":"usb","holder":"mac"}]}),
            json!({"put":[{"id":"p","kind":"photo","holder":"mac"}]}),
            json!({"put":[{"id":"q","kind":"tape","holder":"drive","slot":0}]}),
            json!({"put":[{"id":"mac","kind":"computer","on":"station","x":1.24,"y":0.86}]}),
            json!({"revision":0,"remove":["mac"]}),
            json!({"remove":["p"]}),
        ] {
            assert!(commit(&mut l, root, patch).is_err())
        }

        drive["holder"] = json!("bag");
        drive["on"] = json!("");
        commit(&mut l, root, json!({"put":[drive]})).unwrap();

        assert_eq!(l.data.revision, 2);

        let mut l2 = Layout::default();
        let world = l2.read(root).unwrap();

        assert_eq!(world["objects"]["drive"]["holder"], "bag");
        assert_eq!(world["objects"]["p"]["asset"], "uuid");

        fs::write(root.join("island.json"), b"interrupt").unwrap();

        let recovered = l2.read(root).unwrap();

        assert_eq!(recovered["recovered"], true);
        assert_eq!(recovered["revision"], 1);
        assert_eq!(recovered["objects"]["drive"]["on"], "station");
    }

    #[test]
    fn island_snapshots_follow_the_recovered_revision() {
        let directory = tempfile::tempdir().unwrap();
        let root = directory.path();
        let current = root.join("island.json");
        let backup = root.join("island.last.json");
        let mut layout = Layout::default();

        commit(&mut layout, root, json!({"tiles":{"bay:0:3":{"kind":"path","style":1}}})).unwrap();

        let first = fs::read(&current).unwrap();

        assert!(!backup.exists());

        commit(&mut layout, root, json!({"tiles":{"bay:0:3":null}})).unwrap();

        assert_eq!(fs::read(&backup).unwrap(), first);

        fs::write(&current, b"interrupted").unwrap();

        let mut restored = Layout::default();

        assert_eq!(restored.read(root).unwrap()["recovered"], true);

        commit(&mut restored, root, json!({"revision":1,"put":[{"id":"panel","kind":"wall"}]})).unwrap();

        let saved = Layout::default().read(root).unwrap();

        assert_eq!(saved["recovered"], false);
        assert_eq!(saved["revision"], 2);
        assert_eq!(saved["tiles"]["bay:0:3"]["style"], 1);
        assert_eq!(saved["objects"]["panel"]["kind"], "wall");
        assert_eq!(fs::read(&backup).unwrap(), first);
    }

    #[test]
    fn failed_island_publication_keeps_the_live_layout_and_cleans_up() {
        for blocked in ["island.last.json", "island.json"] {

            let directory = tempfile::tempdir().unwrap();
            let root = directory.path();
            let mut layout = Layout::default();
            let edit = json!({"revision":1,"put":[{"id":"panel","kind":"wall"}]});

            commit(&mut layout, root, json!({})).unwrap();

            let previous = layout.state();
            let path = root.join(blocked);

            if path.exists() {
                fs::remove_file(&path).unwrap();
            }

            fs::create_dir(&path).unwrap();

            assert!(commit(&mut layout, root, edit.clone()).is_err());

            assert_eq!(layout.state(), previous);

            assert!(layout.can_stand("bay", Vec2::ZERO, 0.366));

            assert_eq!(fs::read_dir(root).unwrap().count(), 2);
            assert_eq!(Layout::default().read(root).unwrap()["revision"], 1);

            fs::remove_dir(&path).unwrap();
            commit(&mut layout, root, edit).unwrap();

            assert!(!layout.can_stand("bay", Vec2::ZERO, 0.366));

        }
    }

    #[test]
    fn old_desk_drives_are_returned_to_pockets_when_loading_an_island() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut layout = Layout::default();

        commit(
            &mut layout,
            root,
            json!({"pocket_slots":4,"put":[
                {"id":"pc","kind":"computer","x":4.0},
                {"id":"drive","kind":"usb","holder":"bag","slot":1},
                {"id":"photo","kind":"photo","holder":"drive","asset":"uuid"},
                {"id":"other","kind":"usb","holder":UNNUMBERED_POCKETS,"slot":0}
            ]}),
        )
        .unwrap();

        let mut old = layout.state();

        old["objects"]["drive"]["holder"] = json!("pc");
        old["objects"]["drive"]["slot"] = json!(0);

        let bytes = serde_json::to_vec(&old).unwrap();
        let path = root.join("island.json");

        fs::write(&path, &bytes).unwrap();
        fs::write(root.join("island.last.json"), &bytes).unwrap();

        for recovered in [false, true] {

            let loaded = layout.read(root).unwrap();

            assert_eq!(loaded["recovered"], recovered);
            assert_eq!(loaded["objects"]["drive"]["holder"], UNNUMBERED_POCKETS);
            assert_eq!(loaded["objects"]["drive"]["slot"], 1.0);
            assert_eq!(loaded["objects"]["other"]["slot"], 0.0);
            assert_eq!(loaded["objects"]["photo"]["holder"], "drive");
            assert_eq!(loaded["objects"]["photo"]["asset"], "uuid");

            fs::write(&path, b"interrupt").unwrap();

        }
    }

    #[test]
    fn only_panels_and_matching_openings_can_be_refitted() {
        let tmp = tempfile::tempdir().unwrap();
        let mut l = Layout::default();
        let root = tmp.path();

        for kind in ["wall", "door", "arch", "window", "wall"] {
            commit(&mut l, root, json!({"put":[{"id":"panel","kind":kind}]})).unwrap();
        }

        for kind in ["gate", "shelf", "code", "unknown"] {
            assert!(commit(&mut l, root, json!({"put":[{"id":"panel","kind":kind}]})).is_err());
        }

        for kind in ["fence", "gate", "fence"] {
            commit(&mut l, root, json!({"put":[{"id":"gate","kind":kind,"x":3}]})).unwrap();
        }

        for kind in [
            "wall",
            "office_divider",
            "door",
            "office_divider",
            "window",
            "office_divider",
            "arch",
        ] {
            commit(&mut l, root, json!({"put":[{"id":"glass","kind":kind,"area":"@office"}]})).unwrap();
        }

        let island = json!({"put":[{"id":"panel","kind":"office_divider"}]});

        assert!(commit(&mut l, root, island).unwrap_err().contains("location"));
    }

    #[test]
    fn separate_islands_have_separate_footprints_and_doorways() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut l = Layout::default();
        let a = "bay_1aa1b295cfe94da6b88c4fa49ff1c572";
        let b = "bay_2aa1b295cfe94da6b88c4fa49ff1c572";

        assert!(commit(&mut l, root, json!({"put":[{"id":"house","area":a,"kind":"house"}]})).is_err());

        commit(
            &mut l,
            root,
            json!({"islands":{
                (a):{"name":"Cedar Point","style":"alpine"},
                (b):{"name":"Autumn","style":"autumn"}},
                "put":[{"id":"home","area":a,"kind":"house"},{"id":"r","area":b,"kind":"case","z":3},
                    {"id":"same","kind":"house"}],
                "tiles":{(format!("{a}:0:0")):{"kind":"floor","style":1}}
            }),
        )
        .unwrap();

        assert!(!l.can_stand(a, Vec2::ZERO, 0.35));
        assert!(l.can_stand(b, Vec2::ZERO, 0.35));
        assert!(l.can_stand(b, Vec2::new(0., 18.), 0.35));
        assert!(commit(&mut l, root, json!({"islands":{(a):null}})).is_err());
        assert!(commit(&mut l, root, json!({"islands":{"bay":{"name":"No","style":"bay"}}})).is_err());

        let mut other = Layout::default();

        assert_eq!(other.read(root).unwrap()["islands"][a]["name"], "Cedar Point");
    }

    #[test]
    fn lunar_build_limits_and_room_ownership_survive_reload() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut layout = Layout::default();

        commit(
            &mut layout,
            root,
            json!({"put":[
                {"id":"airlock","kind":"moon_habitat","area":"@moon"},
                {"id":"lantern","kind":"moon_beacon","area":"airlock"},
                {"id":"desk","kind":"desk","area":"@moon","x":6}
            ]}),
        )
        .unwrap();

        let mut loaded = Layout::default();

        loaded.read(root).unwrap();

        assert!(loaded.can_stand("@moon", Vec2::new(60., 30.), 0.366));
        assert!(!loaded.can_stand("@moon", Vec2::ZERO, 0.366));

        for (area, kind, z) in [
            ("@moon", "moon_crate", 22),
            ("bay", "moon_beacon", 5),
            ("airlock", "moon_habitat", 0),
            ("@moon", "office_elevator", 6),
        ] {

            let patch = json!({"put":[{"id":"outside","area":area,"kind":kind,"z":z}]});

            assert!(commit(&mut loaded, root, patch).is_err(), "{area} {kind}");

        }

        assert!(commit(&mut loaded, root, json!({"tiles":{"@moon:0:19":{"kind":"floor","style":2}}})).is_err());
    }

    #[test]
    fn plugin_places_are_walk_only() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut l = Layout::default();

        add_place("@test_place", Vec2::new(6., 4.), false).unwrap();

        assert!(l.can_stand("@test_place", Vec2::new(5., 3.), 0.366));
        assert!(!l.can_stand("@test_place", Vec2::new(7., 0.), 0.366));

        let built = commit(&mut l, root, json!({"put":[{"id":"desk","kind":"desk","area":"@test_place"}]}));

        assert!(built.unwrap_err().contains("not available"));

        for (area, size) in [("@office", 4.), ("@a-b", 4.), ("plain", 4.), ("@wide", 257.), ("@tiny", 1.)] {
            assert!(add_place(area, Vec2::splat(size), false).is_err(), "{area}");
        }

        remove_place("@test_place");

        assert!(!l.can_stand("@test_place", Vec2::ZERO, 0.366));
    }

    #[test]
    fn buildable_places_keep_their_objects_while_the_package_is_off() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut l = Layout::default();

        add_place("@test_yard", Vec2::new(8., 8.), true).unwrap();
        commit(&mut l, root, json!({"put":[{"id":"desk","kind":"desk","area":"@test_yard","x":2}]})).unwrap();
        remove_place("@test_yard");

        let mut loaded = Layout::default();

        loaded.read(root).unwrap();

        assert!(loaded.data.objects.contains_key("desk"), "the desk waits for its place");

        let moved = commit(&mut loaded, root, json!({"put":[{"id":"desk2","kind":"desk","area":"@test_yard"}]}));

        assert!(
            moved.unwrap_err().contains("not available"),
            "nothing new is built in a missing place"
        );

        add_place("@test_yard", Vec2::new(8., 8.), true).unwrap();
        commit(
            &mut loaded,
            root,
            json!({"put":[{"id":"desk2","kind":"desk","area":"@test_yard","x":-2}]}),
        )
        .unwrap();

        let outside = commit(
            &mut loaded,
            root,
            json!({"put":[{"id":"desk3","kind":"desk","area":"@test_yard","x":9}]}),
        );

        assert!(outside.is_err(), "a buildable place keeps its edges");

        commit(
            &mut loaded,
            root,
            json!({"put":[{"id":"bench","kind":"office_desk","area":"@test_yard","z":-2.5},
            {"id":"seat","kind":"garden_bench","area":"@test_yard","z":2.5}]}),
        )
        .expect("a buildable place takes office and island pieces");

        let tree = commit(
            &mut loaded,
            root,
            json!({"put":[{"id":"pine","kind":"fir","area":"@test_yard","x":2,"z":2.5}]}),
        );

        assert!(tree.unwrap_err().contains("outdoors"), "outdoor-only pieces stay on the island");

        remove_place("@test_yard");
    }

    #[test]
    fn office_pieces_in_a_place_load_before_the_place_returns() {
        // The game loads the island before any plugin registers its place.
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut l = Layout::default();

        add_place("@test_atrium", Vec2::new(40., 40.), true).unwrap();

        commit(
            &mut l,
            root,
            json!({"put":[{"id":"board","kind":"office_whiteboard","area":"@test_atrium","x":16.5,"z":13,"style":4},
            {"id":"lamp","kind":"office_desk","area":"@test_atrium","x":-6}],
            "tiles":{"@test_atrium:3:4":{"kind":"floor","style":2}}}),
        )
        .expect("a buildable place takes office pieces and floor");

        remove_place("@test_atrium");

        let mut loaded = Layout::default();
        let value = loaded.read(root).expect("the island loads while the place is off");

        assert!(value["set_aside"].is_null(), "nothing is set aside: {}", value["set_aside"]);

        assert_eq!(value["objects"]["board"]["kind"], "office_whiteboard");

        assert!(loaded.data.tiles.contains_key("@test_atrium:3:4"));

        commit(&mut loaded, root, json!({"put":[{"id":"desk","kind":"desk","x":3}]})).expect("other changes save while the place is off");
        add_place("@test_atrium", Vec2::new(40., 40.), true).unwrap();
        commit(
            &mut loaded,
            root,
            json!({"put":[{"id":"board","kind":"office_whiteboard","area":"@test_atrium","x":10,"z":13}]}),
        )
        .expect("the board moves again once the place is back");

        assert!(!root.join("quarantine").exists());

        remove_place("@test_atrium");
    }

    #[test]
    fn a_collection_piece_acting_as_a_table_or_screen_holds_things_and_loads_them() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut l = Layout::default();

        let table = json!({"id":"meeting","kind":"shared.atrium-lounge.calendar","x":4,"shared_size":[1.5,1.5,1.1],
            "acts_as":"table","tabletop":0.4});

        let projector = json!({"id":"projector","kind":"shared.atrium-office.projector","x":-4,"shared_size":[3.0,0.64,2.5],
            "acts_as":"wall_cinema"});

        commit(&mut l, root, json!({"put":[table, projector]})).expect("collection pieces with a role place like any other");

        // Things stand at the saved tabletop height (0.4 of 1.1 m), inside the piece's own footprint.
        commit(
            &mut l,
            root,
            json!({"put":[{"id":"mug","kind":"plant","on":"meeting","x":0.1,"z":-0.1,"y":0.44}]}),
        )
        .expect("an item stands on the meeting table");

        assert!(
            commit(
                &mut l,
                root,
                json!({"put":[{"id":"tall","kind":"plant","on":"meeting","x":-0.1,"y":1.1}]})
            )
            .is_err(),
            "not at the top of the centrepiece"
        );
        assert!(
            commit(
                &mut l,
                root,
                json!({"put":[{"id":"far","kind":"plant","on":"meeting","x":0.9,"y":0.44}]})
            )
            .is_err(),
            "not off the edge"
        );

        commit(
            &mut l,
            root,
            json!({"put":[{"id":"pic","kind":"photo","holder":"projector","asset":"uuid"}]}),
        )
        .expect("a photo goes into the projector");

        assert!(
            commit(
                &mut l,
                root,
                json!({"put":[{"id":"pic2","kind":"photo","holder":"projector","slot":1,"asset":"uuid"}]})
            )
            .is_err(),
            "the projector holds one"
        );

        // Without a role a collection piece holds nothing, and an unknown role is refused.
        let plain = json!({"id":"sofa","kind":"shared.atrium-lounge.sofa","x":0,"z":6,"shared_size":[2.6,0.85,0.95]});

        commit(&mut l, root, json!({"put":[plain]})).unwrap();

        assert!(
            commit(
                &mut l,
                root,
                json!({"put":[{"id":"cup","kind":"plant","on":"sofa","x":0,"y":0.95}]})
            )
            .is_err()
        );

        for role in ["lamp", "house", "shared.atrium-lounge.sofa", "office_desk"] {

            let piece = json!({"id":"odd","kind":"shared.atrium-lounge.pot","x":-8,"z":6,"shared_size":[0.7,0.7,1.4],"acts_as":role});

            assert!(commit(&mut l, root, json!({"put":[piece]})).is_err(), "{role} is not a role");

        }

        // The role is saved on each piece, so it all loads before the collection is back.
        let mut loaded = Layout::default();
        let value = loaded.read(root).expect("the island loads");

        assert!(value["set_aside"].is_null(), "nothing is set aside: {}", value["set_aside"]);

        assert_eq!(value["objects"]["mug"]["on"], "meeting");
        assert_eq!(value["objects"]["pic"]["holder"], "projector");
    }

    #[test]
    fn one_bad_object_is_set_aside_and_the_rest_loads() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut l = Layout::default();

        commit(
            &mut l,
            root,
            json!({"put":[{"id":"desk","kind":"desk","x":2},
            {"id":"drive","kind":"usb","holder":"bag","slot":1},{"id":"note","kind":"paper","holder":"drive"}]}),
        )
        .unwrap();

        // Pieces a newer rule, a missing collection or a damaged file would reject.
        let path = root.join("island.json");
        let mut saved: Value = serde_json::from_slice(&fs::read(&path).unwrap()).unwrap();
        let objects = saved["objects"].as_object_mut().unwrap();

        objects.insert(
            "board".into(),
            json!({"id":"board","kind":"office_whiteboard","area":"bay","x":-5,"style":4}),
        );
        objects.insert(
            "crate".into(),
            json!({"id":"crate","kind":"no_such_kind","area":"bay","x":-3,"z":4}),
        );
        objects.insert("letter".into(), json!({"id":"letter","kind":"paper","holder":"crate"}));
        objects.insert("twin".into(), json!({"id":"twin","kind":"desk","area":"bay","x":2}));
        objects.insert("torn".into(), json!({"id":"torn","kind":"desk","x":"left"}));
        saved["tiles"] = json!({"bay:1:1":{"kind":"path","style":1},"bay:0:0":{"kind":"path","style":99}});

        let bytes = serde_json::to_vec(&saved).unwrap();

        fs::write(&path, &bytes).unwrap();
        fs::write(root.join("island.last.json"), &bytes).unwrap();

        let mut loaded = Layout::default();
        let value = loaded.read(root).expect("one bad piece never stops the island loading");
        let kept: HashSet<_> = loaded.data.objects.keys().map(String::as_str).collect();

        assert_eq!(kept, HashSet::from(["desk", "drive", "note"]));

        assert!(loaded.data.tiles.contains_key("bay:1:1") && loaded.data.tiles.len() == 1);

        assert_eq!(value["recovered"], false);

        let aside = &value["set_aside"];
        let file = aside["file"].as_str().unwrap();
        let names: Vec<_> = aside["objects"]
            .as_array()
            .unwrap()
            .iter()
            .map(|o| o["name"].as_str().unwrap())
            .collect();

        assert_eq!(
            names,
            ["Rolling whiteboard", "no_such_kind", "Document", "Oak workbench", "Oak workbench"]
        );
        assert_eq!(aside["tiles"], 1);

        assert!(
            aside["objects"][0]["reason"]
                .as_str()
                .unwrap()
                .contains("cannot be placed in this location")
        );

        // Each piece is kept exactly as it was saved, beside the whole original save.
        let record: Value = serde_json::from_slice(&fs::read(root.join(file)).unwrap()).unwrap();

        for id in ["board", "crate", "letter", "twin", "torn"] {

            assert_eq!(record["objects"][id], saved["objects"][id], "{id}");

            assert!(record["reasons"][id].is_string(), "{id}");

        }

        assert_eq!(record["tiles"]["bay:0:0"], saved["tiles"]["bay:0:0"]);
        assert_eq!(fs::read(root.join(file.replace(".json", ".original.json"))).unwrap(), bytes);

        // The next save leaves them out, and the island loads clean.
        commit(&mut loaded, root, json!({"put":[{"id":"chair","kind":"desk","x":-4}]})).unwrap();

        let again = Layout::default().read(root).unwrap();

        assert!(again["set_aside"].is_null());
        assert!(again["objects"].get("board").is_none() && again["objects"].get("chair").is_some());
    }

    #[test]
    fn a_save_that_cannot_stand_without_its_objects_still_falls_back() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut l = Layout::default();

        commit(&mut l, root, json!({"put":[{"id":"desk","kind":"desk","x":2}]})).unwrap();
        commit(&mut l, root, json!({"put":[{"id":"desk2","kind":"desk","x":-3}]})).unwrap();
        fs::write(root.join("island.json"), br#"{"pocket_slots":50,"objects":{}}"#).unwrap();

        let value = Layout::default().read(root).unwrap();

        assert_eq!(value["recovered"], true);

        assert!(value["objects"].get("desk").is_some() && value["set_aside"].is_null());

        fs::write(root.join("island.last.json"), b"not json").unwrap();

        assert!(Layout::default().read(root).unwrap_err().contains("Could not load the island"));
        assert!(!root.join("quarantine").exists());
    }

    #[test]
    fn a_driven_rover_can_park_beyond_the_build_belt_and_reload() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut layout = Layout::default();

        commit(
            &mut layout,
            root,
            json!({"put":[
                {"id":"rover","kind":"moon_rover","area":"@moon","z":10},
                {"id":"other","kind":"moon_rover","area":"@moon","x":8,"z":10}
            ]}),
        )
        .unwrap();

        let parked = json!({"id":"rover","kind":"moon_rover","area":"@moon","x":59.5,"z":21});

        assert!(commit(&mut layout, root, json!({"put":[parked]})).is_err());

        commit(&mut layout, root, json!({"drive_rover":"rover", "put":[parked]})).unwrap();

        let other_side = json!({"id":"other","kind":"moon_rover","area":"@moon","x":-59.5,"z":21});

        assert!(commit(&mut layout, root, json!({"drive_rover":"other", "put":[other_side]})).is_err());

        let mut loaded = Layout::default();

        assert_eq!(loaded.read(root).unwrap()["objects"]["rover"]["z"], 21.);

        assert!(!loaded.can_stand("@moon", Vec2::new(-59.5, 21.), 0.366));
        assert!(loaded.can_stand("@moon", Vec2::new(-59.5, 24.), 0.366));
    }

    #[test]
    fn office_floors_walk_and_save_independently() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut l = Layout::default();
        let mut door = json!({"id":"entry","kind":"door","area":"@office"});

        commit(
            &mut l,
            root,
            json!({"put":[door,{"id":"lift","kind":"office_elevator","area":"@office_annex","x":5},{"id":"pine","kind":"fir"}],
                "tiles":{"@office_annex:-16:11":{"kind":"floor","style":2}}}),
        )
        .unwrap();

        for area in ["@office", "@office_annex"] {

            assert!(l.home_plots(area, Vec2::ZERO, 0.).is_empty());
            assert!(l.can_stand(area, Vec2::new(-15.6, 11.6), 0.366));
            assert!(!l.can_stand(area, Vec2::new(-15.7, 11.6), 0.366));
            assert!(!l.can_stand(area, Vec2::new(15.6, 11.7), 0.366));

            let edge = l.walk(area, Vec2::new(15., 11.), Vec2::splat(3.), 0.366);

            assert!(edge.abs_diff_eq(Vec2::new(15.634, 11.634), 0.001));

            let exit = Vec2::new(0., 12.);

            l.request_approach(area, Vec2::new(0., 7.), "@exit", exit, 0.366, vec![]);

            let route = l.poll_path().unwrap();

            assert!(l.in_reach(area, *route.last().unwrap(), "@exit", exit));

            let block_exit = json!({"put":[{"id":"box","kind":"case","area":area,"z":11.25}]});

            assert!(commit(&mut l, root, block_exit).unwrap_err().contains("room exit"));

        }

        let cross = |l: &Layout| l.walk("@office", Vec2::Y, Vec2::NEG_Y * 2., 0.366).y;

        assert!(cross(&l) > 0.);
        assert!(l.can_stand("@office_annex", Vec2::ZERO, 0.366));
        assert!(!l.can_stand("@office_annex", Vec2::new(5., 0.), 0.366));

        door["open"] = json!(true);
        commit(&mut l, root, json!({"put":[door]})).unwrap();

        let mut restored = Layout::default();
        let saved = restored.read(root).unwrap();

        assert_eq!(saved["recovered"], false);
        assert_eq!(saved["tiles"]["@office_annex:-16:11"]["style"], 2);

        assert!(cross(&restored) < -0.9);
        assert!(!restored.can_stand("bay", Vec2::ZERO, 0.366));
    }

    #[test]
    fn office_wall_mounts_miss_the_windows_and_exit() {
        let tmp = tempfile::tempdir().unwrap();
        let mut l = Layout::default();

        let mut mount = |x: f32, z: f32, yaw: f32| {

            let clock = json!({"id":"clock","kind":"wall_clock","area":"@office","x":x,"y":1.2,"z":z,"yaw":yaw});

            commit(&mut l, tmp.path(), json!({"put":[clock]})).is_ok()

        };

        for sign in [-1., 1.] {

            assert!(mount(sign * 7., -11.949, 0.));
            assert!(!mount(sign * 10., -11.949, 0.));
            assert!(!mount(sign, -11.949, 0.));
            assert!(mount(sign * 15.949, -5., -sign * FRAC_PI_2));
            assert!(!mount(sign * 15.949, -8., -sign * FRAC_PI_2));
            assert!(!mount(sign * 15.949, -3., -sign * FRAC_PI_2));

        }

        assert!(!mount(0., 11.949, TAU / 2.));
        assert!(mount(6., 11.949, TAU / 2.));
    }

    #[test]
    fn valid_preview_does_not_commit() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path();
        let mut l = Layout::default();
        let wall = json!({"id":"a","kind":"wall","x":1});
        let preview = json!({"put":[wall],"tiles":{"bay:1:-1":{"kind":"floor","style":2}}});

        l.apply(root, &preview.to_string(), false).unwrap();

        assert_eq!(l.data.revision, 0);

        assert!(!root.join("island.json").exists());

        commit(&mut l, root, preview).unwrap();

        assert!(commit(&mut l, root, json!({"put":[{"id":"a2","kind":"desk","x":1}]})).is_err());
        assert!(commit(&mut l, root, json!({"tiles":{"bay:20:10":{"kind":"path","style":1}}})).is_err());
    }
}
