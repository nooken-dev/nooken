//! Measure a visible tree once, then emit its windows and interactive dividers in traversal order.

use godot::builtin::{RealConv, Rect2, Vector2, Vector2Axis as Axis, real};

use super::super::geometry::{Frames, Slot, WorkArea, long_axis, perpendicular};
use super::tree::{Content, Pane, Preference, Split};

/// Physical pixels of extra travel kept in reserve by automatic splits.
const DRAG_ROOM: f64 = 8.0;

/// Reusable work buffers for the most recent projection.
#[derive(Default)]
pub(crate) struct Projection {
    /// Visible windows in tree order.
    pub(crate) frames: Frames,
    /// Visible boundaries in parent-before-child order.
    pub(crate) dividers: Vec<Divider>,
}

/// A draggable boundary and its limits in a particular projection.
pub(crate) struct Divider {
    /// Handle of the persistent split.
    pub(crate) identifier: i64,
    /// Direction in which the divider moves.
    pub(crate) axis: Axis,
    /// Hit rectangle for the divider.
    pub(crate) handle: Rect2,
    /// Total area of both children and the divider.
    pub(crate) area: Rect2,
    /// Applied first-child share of the available client pixels.
    pub(super) fraction: f64,
    /// Smallest first-child share with room for all descendants.
    pub(super) minimum: f64,
    /// Largest first-child share with room for all descendants.
    pub(super) maximum: f64,
}

/// Effective pane and gap dimensions for one pass through the tree.
struct Limits {
    /// Preferred leaf size before fitting the tree.
    preferred: Vector2,
    /// Minimum leaf size after sharing any shortages.
    unit: Vector2,
    /// Largest whole-pixel gaps compatible with this footprint.
    gap: Vector2,
}

impl Limits {
    /// Reserve space for each visible leaf and return no projection if even one pixel cannot fit.
    fn fit(count: Vector2, size: Vector2, gap: f64, preferred: Vector2) -> Option<Self> {
        if count == Vector2::ZERO {
            return None;
        }
        let mut unit = preferred;
        let mut spacing = Vector2::ZERO;
        for axis in [Axis::X, Axis::Y] {
            let panes = f64::from(count[axis]);
            let length = f64::from(size[axis]);
            let gutter = gap.min((length / (4.0 * panes - 1.0)).floor());
            let share = (length - (panes - 1.0) * gutter) / panes;
            if share < 1.0 {
                return None;
            }
            spacing[axis] = real::from_f64(gutter);
            let minimum = f64::from(preferred[axis]);
            if share < minimum {
                let slack = (minimum - share).min(share * 0.2);
                unit[axis] = real::from_f64((share - slack).floor().max(1.0));
            }
        }
        Some(Self {
            preferred,
            unit,
            gap: spacing,
        })
    }
}

impl Divider {
    /// Clamp the preferred ratio against descendant minima and round the shared boundary once.
    fn project(area: Rect2, split: &Split, limits: &Limits, preference: Preference) -> Self {
        let axis = split.axis;
        let gutter = f64::from(limits.gap[axis]);
        let length = f64::from(area.size[axis]);
        let free = length - gutter;
        let stride = f64::from(limits.unit[axis]) + gutter;
        let first = f64::from(split.first.units[axis]);
        let second = f64::from(split.second.units[axis]);
        let low = first * stride - gutter;
        let high = length - second * stride;
        let target = match preference {
            Preference::Automatic => {
                let share = (length + gutter) / (first + second);
                let reserve = share.min(f64::from(limits.preferred[axis]) + gutter + DRAG_ROOM);
                // When both limits coincide, floating point division may invert them by one ULP.
                (free * 0.5).max(first * reserve - gutter).min(length - second * reserve)
            }
            Preference::Fixed(ratio) => free * ratio,
        };
        let cut = target.round().max(low).min(high);
        let mut handle = area;
        handle.position[axis] += real::from_f64(cut);
        handle.size[axis] = limits.gap[axis];
        Self {
            identifier: split.identifier,
            axis,
            handle,
            area,
            fraction: cut / free,
            minimum: low / free,
            maximum: high / free,
        }
    }

    /// Partition the workspace into nonoverlapping child rectangles around the gutter.
    fn children(&self) -> (Rect2, Rect2) {
        let mut first = self.area;
        let mut second = self.area;
        first.size[self.axis] = self.handle.position[self.axis] - self.area.position[self.axis];
        second.position[self.axis] = self.handle.end()[self.axis];
        second.size[self.axis] = self.area.end()[self.axis] - second.position[self.axis];
        (first, second)
    }

    /// Share the same descendant limits between the live guide and the eventual resize.
    pub(crate) fn pointer_fraction(&self, pointer: Vector2) -> Option<f64> {
        if !pointer.is_finite() {
            return None;
        }
        let gap = f64::from(self.handle.size[self.axis]);
        let free = f64::from(self.area.size[self.axis]) - gap;
        let offset = f64::from(pointer[self.axis]) - f64::from(self.area.position[self.axis]) - gap * 0.5;
        Some((offset / free).max(self.minimum).min(self.maximum))
    }

    /// Preserve a constrained preference when the pointer stays on the same physical pixel.
    pub(super) fn drag(&self, pointer: Vector2, preference: Preference) -> Option<Preference> {
        let fraction = self.pointer_fraction(pointer)?;
        let free = f64::from(self.area.size[self.axis]) - f64::from(self.handle.size[self.axis]);
        let previous = match preference {
            Preference::Automatic => self.fraction,
            Preference::Fixed(saved) => saved.max(self.minimum).min(self.maximum),
        };
        let moved = ((free * fraction).round() - (free * previous).round()).abs();
        (moved >= 1.0).then_some(Preference::Fixed(fraction))
    }
}

impl Projection {
    /// Invalidate all old hit targets and reuse the allocated storage.
    pub(super) fn clear(&mut self) {
        self.frames.entries.clear();
        self.dividers.clear();
    }

    /// Ignore collapsed branches and project each visible leaf into the assigned rectangle.
    pub(super) fn update(&mut self, root: &mut Pane, workspace: &WorkArea, hidden: &[Slot]) {
        self.clear();
        let count = root.measure(hidden);
        if let Some(limits) = Limits::fit(count, workspace.room.size, workspace.gap, workspace.minimum) {
            self.place(root, workspace.room, &limits, None);
        }
    }

    /// Reuse measured footprints when a pointer overrides one visible split.
    pub(super) fn resize_preview(&mut self, root: &Pane, workspace: &WorkArea, divider: i64, point: Vector2) {
        self.clear();
        if let Some(limits) = Limits::fit(root.units, workspace.room.size, workspace.gap, workspace.minimum) {
            self.place(root, workspace.room, &limits, Some((divider, point)));
        }
    }

    /// Visit each visible subtree, omitting any divider whose other side is hidden.
    fn place(&mut self, pane: &Pane, area: Rect2, limits: &Limits, resize: Option<(i64, Vector2)>) {
        match &pane.content {
            Content::Window(slot) => self.frames.entries.push((*slot, area)),
            Content::Branch(branch) if branch.first.units == Vector2::ZERO => self.place(&branch.second, area, limits, resize),
            Content::Branch(branch) if branch.second.units == Vector2::ZERO => self.place(&branch.first, area, limits, resize),
            Content::Branch(branch) => {
                let mut divider = Divider::project(area, branch, limits, branch.preference);
                if let Some((identifier, point)) = resize
                    && identifier == branch.identifier
                    && let Some(preference) = divider.drag(point, branch.preference)
                {
                    divider = Divider::project(area, branch, limits, preference);
                }
                let (first, second) = divider.children();
                self.dividers.push(divider);
                self.place(&branch.first, first, limits, resize);
                self.place(&branch.second, second, limits, resize);
            }
        }
    }
}

/// Pick the next window in the requested direction. Prefer aligned edges to diagonals,
/// then use the edge gap, center distance, reading order and slot number to resolve ties.
pub(crate) fn neighbor(frames: &Frames, slot: Slot, direction: Vector2) -> Option<Slot> {
    let here = frames.bounds(slot)?;
    if !here.has_area() || !here.is_finite() || !direction.is_finite() || direction == Vector2::ZERO {
        return None;
    }
    let axis = long_axis(direction.abs());
    let cross = perpendicular(axis);
    let step = direction[axis].signum();
    let mut closest = None;
    for &(other, there) in &frames.entries {
        if other == slot || !there.has_area() || !there.is_finite() {
            continue;
        }
        let delta = there.center() - here.center();
        if delta[axis] * step <= 0.0 {
            continue;
        }
        let aligned = here.position[cross] < there.end()[cross] && there.position[cross] < here.end()[cross];
        let gap = if step > 0.0 {
            there.position[axis] - here.end()[axis]
        } else {
            here.position[axis] - there.end()[axis]
        };
        let rank = (
            !aligned,
            if aligned { gap.max(0.0) } else { 0.0 },
            delta.length_squared(),
            there.position[cross],
            other,
        );
        if closest.is_none_or(|best| rank < best) {
            closest = Some(rank);
        }
    }
    closest.map(|(_, _, _, _, window)| window)
}
