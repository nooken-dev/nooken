//! Per-column widths and the weighted distribution of a stack's free height.

use godot::builtin::{RealConv, Rect2, real};

use super::super::geometry::{Frames, Slot, WorkArea, fitted_gap};

/// A retained window and its share of the column's flexible height.
pub(super) struct Row {
    /// Client identity independent of the current row position.
    pub(super) slot: Slot,
    /// Relative height above the reserved minimum.
    weight: f64,
}

impl Row {
    /// Start an unresized window with an equal share.
    pub(super) fn new(slot: Slot) -> Self {
        Self { slot, weight: 1.0 }
    }
}

/// A persistent column in left-to-right strip order.
pub(super) struct Column {
    /// Top-to-bottom order, including hidden rows.
    pub(super) rows: Vec<Row>,
    /// Proportional width excluding one gap, preserved across viewport changes.
    pub(super) width: f64,
}

/// The vertical budget shared by projection and interactive row resizing.
struct Heights {
    /// Pixel separation between visible rows.
    gap: f64,
    /// Guaranteed height per visible row.
    minimum: f64,
    /// Pixels distributed in proportion to row weights.
    flexible: f64,
}

impl Heights {
    /// Reserve the preferred height or half of each fair share, whichever fits.
    fn new(workspace: &WorkArea, count: usize) -> Option<Self> {
        let count = u32::try_from(count).ok().filter(|count| *count > 0)?;
        let height = workspace.room.size.y;
        let gap = fitted_gap(height, count, workspace.gap);
        let free = f64::from(height) - f64::from(count - 1) * gap;
        let minimum = f64::from(workspace.minimum.y).min((free / f64::from(count) * 0.5).floor());
        Some(Self {
            gap,
            minimum,
            flexible: free - f64::from(count) * minimum,
        })
    }
}

impl WorkArea {
    /// Base for proportional widths. Two half-width columns and one gap fit an even workspace.
    pub(super) fn width_base(&self) -> f64 {
        (f64::from(self.room.size.x) - self.gap).max(1.0)
    }

    /// Keep every column narrow enough to be revealed completely on focus.
    pub(crate) fn fit_width(&self, requested: f64) -> f64 {
        requested.round().max(f64::from(self.minimum.x)).min(f64::from(self.room.size.x))
    }
}

impl Column {
    /// Create a column around one client, with the requested fractional width.
    pub(super) fn new(slot: Slot, width: f64) -> Self {
        Self {
            rows: vec![Row::new(slot)],
            width,
        }
    }

    /// Emit all shown rows and return their common width. Entirely hidden columns consume no space.
    pub(super) fn project(&self, workspace: &WorkArea, position: f64, shown: &[Slot], frames: &mut Frames) -> Option<f64> {
        let visible = self.rows.iter().filter(|row| shown.contains(&row.slot));
        let heights = Heights::new(workspace, visible.clone().count())?;
        let width = workspace.fit_width(self.width * workspace.width_base());
        let total: f64 = visible.clone().map(|row| row.weight).sum();
        let mut previous = 0.0;
        let mut cumulative = 0.0;
        for (index, row) in (0_u32..).zip(visible) {
            cumulative += row.weight;
            let boundary = (f64::from(index + 1) * heights.minimum + heights.flexible * cumulative / total).round();
            let bounds = Rect2::from_components(
                real::from_f64(position),
                workspace.room.position.y + real::from_f64(previous + f64::from(index) * heights.gap),
                real::from_f64(width),
                real::from_f64(boundary - previous),
            );
            frames.entries.push((row.slot, bounds));
            previous = boundary;
        }
        Some(width)
    }

    /// Find the visible row whose center is closest to the source window's vertical center.
    pub(super) fn nearest_row(&self, frames: &Frames, center: f32) -> Option<Slot> {
        self.rows
            .iter()
            .filter_map(|row| Some((row.slot, (frames.bounds(row.slot)?.center().y - center).abs())))
            .min_by(|(_, left), (_, right)| left.total_cmp(right))
            .map(|(slot, _)| slot)
    }

    /// Adjust the selected row's weight while preserving the relative shares of all other visible rows.
    pub(super) fn resize_row(&mut self, index: usize, requested: f64, workspace: &WorkArea, frames: &Frames) -> bool {
        let selected = self.rows[index].slot;
        let visible = self.rows.iter().filter(|row| frames.bounds(row.slot).is_some());
        let count = visible.clone().count();
        let Some(heights) = Heights::new(workspace, count) else {
            return false;
        };
        if count < 2 || heights.flexible <= 2.0 {
            return false;
        }
        let others: f64 = visible.filter(|row| row.slot != selected).map(|row| row.weight).sum();
        let share = (requested - heights.minimum).clamp(1.0, heights.flexible - 1.0);
        let weight = others * share / (heights.flexible - share);
        if !weight.is_finite() || weight <= 0.0 {
            return false;
        }
        self.rows[index].weight = weight;
        true
    }
}
