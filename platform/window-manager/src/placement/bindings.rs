//! Read and update the established Godot save format without retaining profile dictionaries.

use godot::builtin::{
    AnyArray, GString, Rect2, Transform3D, VarArray, VarDictionary, Variant, VariantType, Vector2, Vector2i, real, varray, vdict,
};
use godot::meta::ToGodot;
use godot::prelude::{GodotClass, godot_api};

use super::{Floating, Frame, Pose, snap};

/// JSON returns both integers and floating-point numbers depending on the loader.
pub(super) fn number(value: &Variant) -> Option<f64> {
    if !matches!(value.get_type(), VariantType::INT | VariantType::FLOAT) {
        return None;
    }
    value.try_to_relaxed::<f64>().ok().filter(|value| value.is_finite())
}

/// Decode integral profile fields without silently truncating fractions or accepting booleans.
pub(super) fn integer(value: &Variant) -> Option<i64> {
    if value.get_type() == VariantType::INT {
        return value.try_to::<i64>().ok();
    }
    if number(value)?.fract() != 0.0 {
        return None;
    }
    value.try_to_relaxed::<i64>().ok()
}

/// Missing instance numbers in older profiles refer to the primary application.
pub(crate) fn instance(info: &VarDictionary) -> Option<i64> {
    info.get("instance")
        .map_or(Some(0), |value| integer(&value))
        .filter(|instance| *instance >= 0)
}

/// Parse exact-length numeric vectors before indexing them, rejecting malformed user settings.
fn numbers<const LENGTH: usize>(record: &VarDictionary, key: &str) -> Option<[f64; LENGTH]> {
    let array = record.get(key)?.try_to::<AnyArray>().ok()?;
    if array.len() != LENGTH {
        return None;
    }
    let mut components = [0.0; LENGTH];
    for (value, component) in array.iter_shared().zip(&mut components) {
        *component = number(&value)?;
    }
    Some(components)
}

/// Placement policy independent of the scene's screen nodes and persistent database.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct LandsideWindowPlaces;

#[godot_api]
impl LandsideWindowPlaces {
    /// A transient or closed slot must never read or overwrite the original profile's geometry.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Dictionary handle")]
    fn can_remember(info: VarDictionary, installed: bool) -> bool {
        installed
            && !info.contains_key("opener")
            && instance(&info).is_some()
            && info
                .get("state")
                .and_then(|value| value.try_to::<GString>().ok())
                .is_some_and(|state| state == "live" || state == "starting")
    }

    /// Snap placement is independent of spatial area validity. A frame depends on a valid pose.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Dictionary handle")]
    fn restore_screen(record: VarDictionary, known_area: bool, surface: Vector2, max_tilt: real) -> VarDictionary {
        let mut restored = VarDictionary::new();
        if let Some(edge) = numbers(&record, "snap").and_then(snap) {
            restored.set("snap", edge);
        }
        if !known_area {
            return restored;
        }
        let Some(pose) = numbers(&record, "pose")
            .and_then(Pose::decode)
            .and_then(|pose| pose.upright(max_tilt))
        else {
            return restored;
        };
        restored.set("pose", pose);
        let stretch = record.get("stretch_content").and_then(|value| value.try_to::<bool>().ok());
        let density = record.get("frame_density").and_then(|value| number(&value));
        if let Some(frame) = numbers(&record, "frame").and_then(|values| Frame::decode(values, surface, stretch, density)) {
            restored.set("frame", frame.extent);
            restored.set("stretch", frame.stretch);
        }
        restored
    }

    /// Write the spatial portion in place. Existing snap and floating entries stay untouched.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned String handle")]
    fn save_screen(record: VarDictionary, area: GString, transform: Transform3D, frame: Vector2, stretch: bool, surface: Vector2) -> bool {
        let Some(pose) = Pose::new(transform) else {
            return false;
        };
        if frame != Vector2::ZERO && Frame::decode([frame.x.into(), frame.y.into()], surface, Some(stretch), None).is_none() {
            return false;
        }
        let mut record = record;
        let values: VarArray = pose.encode().into_iter().map(|value| value.to_variant()).collect();
        record.set("area", &area);
        record.set("pose", &values);
        if frame == Vector2::ZERO {
            record.remove("frame");
        } else {
            record.set("frame", &varray![frame.x, frame.y]);
        }
        if stretch {
            record.set("stretch_content", true);
        } else {
            record.remove("stretch_content");
        }
        record.remove("frame_density");
        true
    }

    /// A snap preserves the last free window geometry for an eventual unsnap.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Variant handle")]
    fn save_flat(record: VarDictionary, edge: Variant, room: Rect2, at: Vector2, pixels: Vector2i) -> bool {
        let mut record = record;
        if edge.is_nil() {
            let Some(window) = Floating::capture(room, at, pixels) else {
                return false;
            };
            record.remove("snap");
            record.set("floating", &varray![window.relative.x, window.relative.y, pixels.x, pixels.y]);
        } else {
            let Some(snap) = edge
                .try_to::<Vector2>()
                .ok()
                .and_then(|edge| snap([f64::from(edge.x), f64::from(edge.y)]))
            else {
                return false;
            };
            record.set("snap", &varray![snap.x, snap.y]);
        }
        true
    }

    /// Recover the saved floating position for the current physical work area.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Dictionary handle")]
    fn floating(record: VarDictionary, room: Rect2) -> VarDictionary {
        let Some(window) = numbers(&record, "floating").and_then(Floating::decode) else {
            return VarDictionary::new();
        };
        let Some(at) = window.position(room) else {
            return VarDictionary::new();
        };
        vdict! { "at" => at, "pixels" => window.pixels }
    }
}
