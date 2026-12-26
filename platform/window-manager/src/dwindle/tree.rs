//! Persistent split topology. Minimizing a window changes its measured footprint only.

use godot::builtin::{Vector2, Vector2Axis as Axis};

use super::super::geometry::{Slot, perpendicular};

/// Automatic splits share surplus between descendants, even when a parent is constrained.
#[derive(Clone, Copy, Default)]
pub(super) enum Preference {
    /// Use equal halves subject to available travel for nested dividers.
    #[default]
    Automatic,
    /// Keep a user-chosen fraction independently of temporary size limits.
    Fixed(f64),
}

impl Preference {
    /// Restore saved root fractions. An exact half designates the default balance.
    #[expect(clippy::float_cmp, reason = "The saved value 0.5 uniquely denotes automatic balancing")]
    pub(super) fn saved(value: f64) -> Self {
        if value.is_finite() && value != 0.5 {
            Self::Fixed(value.clamp(0.0, 1.0))
        } else {
            Self::Automatic
        }
    }

    /// Return the preferred share of client space, excluding the divider.
    pub(super) fn fraction(self) -> f64 {
        match self {
            Self::Automatic => 0.5,
            Self::Fixed(fraction) => fraction,
        }
    }
}

/// A pane is either one client or a complete pair of child panes.
pub(super) enum Content {
    /// A live window that may currently be minimized or floating.
    Window(Slot),
    /// One internal node with two independent subtrees.
    Branch(Box<Split>),
}

/// Topology and the last measured footprint of its visible leaves.
pub(super) struct Pane {
    /// Measured widths and heights in panes, before conversion to pixels.
    pub(super) units: Vector2,
    /// Structural ownership prevents dangling children during pruning.
    pub(super) content: Content,
}

/// A persistent divider, independent of the temporary shape of either side.
pub(super) struct Split {
    /// Stable handle that survives reflow and is retired when the split collapses.
    pub(super) identifier: i64,
    /// Horizontal or vertical direction in which the two panes are arranged.
    pub(super) axis: Axis,
    /// Desired share before applying pixel constraints.
    pub(super) preference: Preference,
    /// Left or upper subtree.
    pub(super) first: Pane,
    /// Right or lower subtree.
    pub(super) second: Pane,
}

impl Pane {
    /// Insert an unmeasured leaf. The next projection determines its visibility.
    pub(super) fn window(slot: Slot) -> Self {
        Self {
            units: Vector2::ZERO,
            content: Content::Window(slot),
        }
    }

    /// Retain live windows, promoting a sole surviving child with its own divider preferences.
    pub(super) fn retain(self, keep: &impl Fn(Slot) -> bool) -> Option<Self> {
        let mut branch = match self.content {
            Content::Window(slot) => return keep(slot).then_some(self),
            Content::Branch(branch) => branch,
        };
        match (branch.first.retain(keep), branch.second.retain(keep)) {
            (Some(first), Some(second)) => {
                branch.first = first;
                branch.second = second;
                Some(Self {
                    units: Vector2::ZERO,
                    content: Content::Branch(branch),
                })
            }
            (survivor, None) | (None, survivor) => survivor,
        }
    }

    /// Walk only until the destination window is found, preserving all other nodes.
    pub(super) fn leaf_mut(&mut self, slot: Slot) -> Option<&mut Content> {
        if matches!(self.content, Content::Window(candidate) if candidate == slot) {
            return Some(&mut self.content);
        }
        let Content::Branch(branch) = &mut self.content else {
            return None;
        };
        branch.first.leaf_mut(slot).or_else(|| branch.second.leaf_mut(slot))
    }

    /// Find an existing split by the handle exported in a previous projection.
    pub(super) fn split_mut(&mut self, identifier: i64) -> Option<&mut Split> {
        let Content::Branch(branch) = &mut self.content else {
            return None;
        };
        if branch.identifier == identifier {
            return Some(branch);
        }
        branch.first.split_mut(identifier).or_else(|| branch.second.split_mut(identifier))
    }

    /// Exchange just the two leaf occupants so geometry and divider handles remain stable.
    pub(super) fn exchange(&mut self, first: Slot, second: Slot) {
        match &mut self.content {
            Content::Window(slot) if *slot == first => *slot = second,
            Content::Window(slot) if *slot == second => *slot = first,
            Content::Window(_) => {}
            Content::Branch(branch) => {
                branch.first.exchange(first, second);
                branch.second.exchange(first, second);
            }
        }
    }

    /// Count visible panes along each axis. Children add along a cut and share its cross axis.
    pub(super) fn measure(&mut self, hidden: &[Slot]) -> Vector2 {
        self.units = match &mut self.content {
            Content::Window(slot) if hidden.contains(slot) => Vector2::ZERO,
            Content::Window(_) => Vector2::ONE,
            Content::Branch(branch) => {
                let first = branch.first.measure(hidden);
                let second = branch.second.measure(hidden);
                let mut units = first.coord_max(second);
                units[branch.axis] = first[branch.axis] + second[branch.axis];
                units
            }
        };
        self.units
    }

    /// Consider the opposite orientation when a new automatic split would squeeze
    /// controls. Compare the entire tree so nearby panes can share the shortage.
    pub(super) fn fit_axis(&mut self, identifier: i64, axis: Axis, capacity: Vector2, hidden: &[Slot]) {
        let pressure = self.measure(hidden) / capacity;
        if pressure[axis] <= 1.0 {
            return;
        }
        if let Some(branch) = self.split_mut(identifier) {
            branch.axis = perpendicular(axis);
        }
        let alternate = self.measure(hidden) / capacity;
        if pressure.x.max(pressure.y) <= alternate.x.max(alternate.y)
            && let Some(branch) = self.split_mut(identifier)
        {
            branch.axis = axis;
        }
    }
}
