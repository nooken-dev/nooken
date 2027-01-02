//! Persistent binary tiling. Topology survives transient visibility changes and zero-sized outputs.

pub(crate) mod bindings;
pub(crate) mod projection;
mod tree;

use godot::builtin::{RealConv, Rect2, Vector2, Vector2Axis as Axis, real};

use super::geometry::{Slot, WorkArea, long_axis, perpendicular};
use projection::{Projection, neighbor};
use tree::{Content, Pane, Preference, Split};

/// A requested edge is distinct from resizing by a window's width or height.
#[derive(Clone, Copy, PartialEq, Eq)]
pub(crate) enum Edge {
    /// Left or upper edge.
    Leading,
    /// Right or lower edge.
    Trailing,
}

impl Edge {
    /// Choose the boundary at the requested side of a nonzero direction.
    fn from_direction(component: f32) -> Self {
        if component > 0.0 { Self::Trailing } else { Self::Leading }
    }

    /// Convert a positive amount of growth into a signed movement of this boundary.
    fn displacement(self, pixels: f64) -> f32 {
        real::from_f64(match self {
            Self::Leading => -pixels,
            Self::Trailing => pixels,
        })
    }
}

/// One desk's durable layout and the last projected geometry used by input.
#[derive(Default)]
pub(crate) struct Dwindle {
    /// Empty desks have no root. Every branch owns exactly two children.
    root: Option<Pane>,
    /// Creation order provides an anchor when every window is hidden.
    order: Vec<Slot>,
    /// Last focus within this tree, independent of any newly opened client.
    focused: Option<Slot>,
    /// Applied only to the next split with two visible children.
    next_axis: Option<Axis>,
    /// Preferred root fraction for the next pair after collapse.
    seed: Preference,
    /// Monotonic per desk, including across clear operations.
    serial: i64,
    /// Published rectangles and active divider handles.
    pub(crate) projection: Projection,
}

impl Dwindle {
    /// Clear the desk while keeping old handles retired.
    fn clear(&mut self) {
        self.root = None;
        self.order.clear();
        self.projection.clear();
        self.focused = None;
        self.next_axis = None;
        self.seed = Preference::Automatic;
    }

    /// Report the unconstrained root preference even when a branch is temporarily hidden.
    pub(crate) fn root_ratio(&self) -> f64 {
        match &self.root {
            Some(Pane {
                content: Content::Branch(branch),
                ..
            }) => branch.preference.fraction(),
            _ => self.seed.fraction(),
        }
    }

    /// Restore the desk preference into the current root or the next pair.
    fn set_root_ratio(&mut self, fraction: f64) {
        self.seed = Preference::saved(fraction);
        if let Some(Pane {
            content: Content::Branch(branch),
            ..
        }) = &mut self.root
        {
            branch.preference = self.seed;
        }
    }

    /// Remove closed slots in one traversal, keeping the layout of surviving windows.
    fn retain(&mut self, keep: impl Fn(Slot) -> bool) -> bool {
        let previous = self.order.len();
        self.order.retain(|slot| keep(*slot));
        if previous == self.order.len() {
            return false;
        }
        self.seed = Preference::saved(self.root_ratio());
        self.root = self.root.take().and_then(|pane| pane.retain(&keep));
        self.focused = self.focused.filter(|slot| keep(*slot));
        self.projection.clear();
        true
    }

    /// Select a visible insertion point, or the last live slot when all clients are hidden.
    fn anchor(&self, requested: Option<Slot>) -> Option<Slot> {
        let frames = &self.projection.frames;
        requested
            .filter(|slot| frames.bounds(*slot).is_some())
            .or_else(|| self.focused.filter(|slot| frames.bounds(*slot).is_some()))
            .or_else(|| frames.entries.last().map(|(slot, _)| *slot))
            .or_else(|| self.order.last().copied())
    }

    /// Split one leaf, leaving sibling identities, preferences and outstanding handles intact.
    fn insert(&mut self, slot: Slot, target: Slot, workspace: &WorkArea, hidden: &[Slot]) {
        let Some(root) = &mut self.root else {
            return;
        };
        let preference = if self.order.len() == 1 { self.seed } else { Preference::Automatic };
        let Some(content) = root.leaf_mut(target) else {
            return;
        };
        let frame = self.projection.frames.bounds(target);
        let visible = frame.is_some() && !hidden.contains(&slot);
        let forced = if visible { self.next_axis.take() } else { None };
        let axis = forced.unwrap_or_else(|| long_axis(frame.unwrap_or(workspace.room).size));
        self.serial += 1;
        *content = Content::Branch(Box::new(Split {
            identifier: self.serial,
            axis,
            preference,
            first: Pane::window(target),
            second: Pane::window(slot),
        }));
        self.order.push(slot);
        if visible && forced.is_none() {
            let spacing = Vector2::ONE * real::from_f64(workspace.gap);
            root.fit_axis(
                self.serial,
                axis,
                (workspace.room.size + spacing) / (workspace.minimum + spacing),
                hidden,
            );
        }
    }

    /// Synchronize live slots and compute a new snapshot. Hidden leaves retain their original places.
    pub(crate) fn layout(&mut self, room: Rect2, live: &[Slot], focused: Option<Slot>, gap: f64, hidden: &[Slot], minimum: Vector2) {
        self.retain(|slot| live.contains(&slot) || hidden.contains(&slot));
        self.projection.clear();
        let Some(workspace) = WorkArea::new(room, gap, minimum) else {
            return;
        };
        let mut anchor = focused.filter(|slot| self.order.contains(slot)).or(self.focused);
        for &slot in live {
            if self.order.contains(&slot) {
                continue;
            }
            if let Some(root) = &mut self.root {
                self.projection.update(root, &workspace, hidden);
                anchor = self.anchor(anchor);
                if let Some(target) = anchor {
                    self.insert(slot, target, &workspace, hidden);
                }
            } else {
                self.root = Some(Pane::window(slot));
                self.order.push(slot);
            }
            if !hidden.contains(&slot) {
                anchor = Some(slot);
            }
        }
        if let Some(root) = &mut self.root {
            self.projection.update(root, &workspace, hidden);
        }
        let frames = &self.projection.frames;
        self.focused = focused
            .filter(|slot| frames.bounds(*slot).is_some())
            .or_else(|| anchor.filter(|slot| frames.bounds(*slot).is_some()))
            .or_else(|| frames.entries.last().map(|(slot, _)| *slot))
            .or(self.focused);
    }

    /// Project one temporary divider change without editing the tree or its hit targets.
    pub(crate) fn resize_preview(&self, workspace: &WorkArea, divider: i64, point: Vector2) -> Option<Projection> {
        let mut projection = Projection::default();
        projection.resize_preview(self.root.as_ref()?, workspace, divider, point);
        Some(projection)
    }

    /// Apply a drag only to an active, visible divider. Stale handles are harmless.
    pub(crate) fn drag(&mut self, identifier: i64, pointer: Vector2) -> bool {
        let Some(divider) = self.projection.dividers.iter().find(|divider| divider.identifier == identifier) else {
            return false;
        };
        let Some(split) = self.root.as_mut().and_then(|root| root.split_mut(identifier)) else {
            return false;
        };
        let Some(preference) = divider.drag(pointer, split.preference) else {
            return false;
        };
        split.preference = preference;
        true
    }

    /// Return a visible manual split to automatic balancing.
    pub(crate) fn reset(&mut self, identifier: i64) -> bool {
        if !self.projection.dividers.iter().any(|divider| divider.identifier == identifier) {
            return false;
        }
        let Some(split) = self.root.as_mut().and_then(|root| root.split_mut(identifier)) else {
            return false;
        };
        if matches!(split.preference, Preference::Automatic) {
            return false;
        }
        split.preference = Preference::Automatic;
        true
    }

    /// Flip the closest visible parent. A single pane arms a one-shot override for the next split.
    pub(crate) fn toggle_split(&mut self, slot: Slot) -> bool {
        let Some(frame) = self.projection.frames.bounds(slot) else {
            return false;
        };
        let parent = self.projection.dividers.iter().rev().find(|divider| divider.area.encloses(frame));
        if let Some(divider) = parent
            && let Some(split) = self.root.as_mut().and_then(|root| root.split_mut(divider.identifier))
        {
            split.axis = perpendicular(split.axis);
        } else {
            self.next_axis = Some(perpendicular(self.next_axis.unwrap_or_else(|| long_axis(frame.size))));
        }
        true
    }

    /// Move the nearest matching ancestor. On an outer edge, move the opposite divider in the same direction.
    pub(crate) fn resize(&mut self, slot: Slot, axis: Axis, edge: Option<Edge>, pixels: f64) -> bool {
        if !pixels.is_finite() || pixels == 0.0 {
            return false;
        }
        let Some(frame) = self.projection.frames.bounds(slot) else {
            return false;
        };
        let mut choice = None;
        for divider in self.projection.dividers.iter().rev() {
            if divider.axis != axis || !divider.area.encloses(frame) {
                continue;
            }
            let side = if divider.handle.position[axis] >= frame.end()[axis] {
                Edge::Trailing
            } else {
                Edge::Leading
            };
            let candidate = (divider.identifier, divider.handle.center(), edge.unwrap_or(side));
            if edge.is_none_or(|requested| requested == side) {
                choice = Some(candidate);
                break;
            }
            choice.get_or_insert(candidate);
        }
        let Some((identifier, mut pointer, side)) = choice else {
            return false;
        };
        pointer[axis] += side.displacement(pixels);
        self.drag(identifier, pointer)
    }

    /// Exchange only visible windows, preserving every split and the previous frame snapshot.
    pub(crate) fn swap(&mut self, first: Slot, second: Slot) -> bool {
        let frames = &self.projection.frames;
        if first == second || frames.bounds(first).is_none() || frames.bounds(second).is_none() {
            return false;
        }
        let Some(root) = &mut self.root else {
            return false;
        };
        root.exchange(first, second);
        true
    }

    /// Exchange the source with its nearest visible neighbor, stopping at the desk edge.
    fn swap_direction(&mut self, slot: Slot, direction: Vector2) -> bool {
        neighbor(&self.projection.frames, slot, direction).is_some_and(|other| self.swap(slot, other))
    }
}

#[cfg(test)]
mod tests;
