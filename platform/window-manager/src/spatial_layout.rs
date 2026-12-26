//! In-world monitor placement. Geometry follows the avatar, while the scene
//! owns client views, camera projection and synchronization of screen nodes.

mod arc;
mod bindings;
mod markers;

#[cfg(test)]
mod tests;

use godot::builtin::math::ApproxEq;
use godot::builtin::{Transform3D, Vector2, real};

use crate::geometry::Slot;
use arc::{Avatar, Panel};

/// Physical case and the logical dimensions of its last desktop view.
#[derive(Clone, Copy)]
struct Screen {
    /// Local monitor identifier in insertion order.
    slot: Slot,
    /// Opening inside the bezel in metres.
    aperture: Vector2,
    /// Original uniform scale, including any deliberate edits.
    scale: real,
    /// Last logical desktop size or zero before the first capture.
    flat: Vector2,
    /// An intentional placement takes priority over future desktop sizes.
    placed: bool,
}

impl Screen {
    /// A screen with a flat view but no placement is newly entering the island.
    fn fresh(self) -> bool {
        needs_placement(self.placed, self.flat)
    }

    /// Apply the user's scale or fit the current desktop view the first time.
    fn panel(self) -> Panel {
        Panel::fitted(self.aperture, self.scale, self.flat, self.placed)
    }
}

/// A screen inherits its desktop dimensions only before its first placement.
fn needs_placement(placed: bool, flat: Vector2) -> bool {
    !placed && flat != Vector2::ZERO
}

/// Track the displayed logical size before a flat view closes. Preserve
/// deliberately reshaped frames even if the app subsequently changes aspect.
fn remember_view(
    selected: bool,
    size: Vector2,
    density: Vector2,
    previous: Vector2,
    frame: Vector2,
    placed: bool,
) -> Option<(Vector2, bool)> {
    if (!selected && placed)
        || !size.is_finite()
        || !density.is_finite()
        || size.x <= 0.0
        || size.y <= 0.0
        || density.x <= 0.0
        || density.y <= 0.0
    {
        return None;
    }
    let flat = size / density;
    let changed = frame == Vector2::ZERO && previous != Vector2::ZERO && !previous.approx_eq(&flat);
    Some((flat, placed && !changed))
}

/// Center the requested app and retain the insertion order of all others.
/// Entering Arrange preserves an existing desk. Explicit Gather always rebuilds it.
fn arrange(avatar: &Avatar, screens: &mut [Screen], selected: Option<Slot>, editing: bool) -> Vec<Transform3D> {
    if let Some(index) = screens.iter().position(|screen| Some(screen.slot) == selected) {
        screens[..=index].rotate_right(1);
    } else if editing {
        return Vec::new();
    }
    if editing && (screens.len() < 2 || !screens[1..].iter().all(|screen| screen.fresh())) {
        return Vec::new();
    }
    let panels: Vec<_> = screens.iter().map(|screen| screen.panel()).collect();
    avatar.arrange(&panels)
}

/// Ownership as seen by the picker. Starting or suspended clients still hold their slots.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Occupancy {
    /// The client released its screen, or failed to acquire it.
    Free,
    /// Another client might present a new buffer.
    Held,
}

impl Occupancy {
    /// Compare host labels directly without allocating a Rust string on every frame.
    fn from_host(label: &impl PartialEq<&'static str>) -> Self {
        if *label == "" || *label == "closed" || *label == "error" {
            Self::Free
        } else {
            Self::Held
        }
    }
}

/// Reuse the first unoccupied slot outside the picker's explicit exclusion.
fn free_slot(mut states: impl Iterator<Item = (Slot, Occupancy)>, skip: Option<Slot>) -> Option<Slot> {
    states.find_map(|(slot, status)| (Some(slot) != skip && status == Occupancy::Free).then_some(slot))
}

/// One pending neighbour retains its source until selection or cancellation.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Preview {
    /// Screen to reselect on cancellation.
    anchor: Slot,
    /// Empty neighbouring frame that may become a live client.
    target: Slot,
}

impl Preview {
    /// A failed allocation cannot claim the anchor or leave a half-active preview.
    fn start(anchor: Slot, target: Slot) -> Option<Self> {
        (anchor != target).then_some(Self { anchor, target })
    }
}
