//! Horizontal scrolling workspaces. Columns own their widths and each stacked row owns its height preference.

pub(crate) mod bindings;
mod column;
mod pan;

use godot::builtin::{RealConv, Rect2, Vector2, Vector2Axis as Axis, real};

use super::geometry::{Frames, Slot, WorkArea};
use column::{Column, Row};

/// Geometry used for focus, panning and animation after a successful layout.
struct Viewport {
    /// Original clipping rectangle, including any fractional edge pixels.
    clip: Rect2,
    /// Aligned workspace with the preferences sampled by this projection.
    workspace: WorkArea,
    /// Distance between the last column's right edge and the end of the workspace.
    travel: f64,
}

impl Viewport {
    /// Bound panning to the projected columns. Invalid motion returns to the beginning.
    fn clamp_offset(&self, value: f64) -> f64 {
        value.max(0.0).min(self.travel)
    }

    /// Scroll only far enough to reveal the whole target at the requested starting offset.
    fn reveal(&self, frame: Rect2, offset: f64) -> f64 {
        let room = self.workspace.room;
        let minimum = f64::from(frame.end().x) - f64::from(room.end().x);
        let maximum = f64::from(frame.position.x) - f64::from(room.position.x);
        self.clamp_offset(offset.max(minimum).min(maximum))
    }
}

/// A workspace's persistent columns and the last complete projection in work-area pixels.
#[derive(Default)]
pub(crate) struct Scrolling {
    /// Left-to-right order, including hidden columns waiting to be restored.
    columns: Vec<Column>,
    /// Previous focus anchors the view when earlier columns change size or disappear.
    focused: Option<Slot>,
    /// Absolute client rectangles, ordered by column and then row.
    pub(crate) frames: Frames,
    /// Available after the first successful layout.
    viewport: Option<Viewport>,
    /// Requested scroll position. Animation samples are passed independently to the visibility query.
    offset: f64,
    /// Direct pointer capture belongs to this workspace and its current projection.
    pan: Option<pan::Pan>,
}

impl Scrolling {
    /// Locate a window in the persistent strip, including hidden rows.
    fn location(&self, slot: Slot) -> Option<(usize, usize)> {
        self.columns.iter().enumerate().find_map(|(index, column)| {
            let row = column.rows.iter().position(|row| row.slot == slot)?;
            Some((index, row))
        })
    }

    /// Drop closed windows and insert new columns immediately after the last focus.
    fn synchronize(&mut self, live: &[Slot]) {
        self.columns.retain_mut(|column| {
            column.rows.retain(|row| live.contains(&row.slot));
            !column.rows.is_empty()
        });
        let mut insertion = self
            .focused
            .and_then(|slot| self.location(slot))
            .map_or(self.columns.len(), |(column, _)| column + 1);
        for &slot in live {
            if self.location(slot).is_none() {
                self.columns.insert(insertion, Column::new(slot, 0.5));
                insertion += 1;
            }
        }
    }

    /// Project all shown clients before applying viewport motion. Preserve the old focus's
    /// screen position first, then move only as far as the newly focused window requires.
    pub(crate) fn layout(&mut self, room: Rect2, live: &[Slot], shown: &[Slot], focused: Option<Slot>, gap: f64, minimum: Vector2) {
        self.pan = None;
        let anchor = self.focused.and_then(|slot| self.frames.bounds(slot));
        self.synchronize(live);
        self.frames.entries.clear();
        let Some(workspace) = WorkArea::new(room, gap, minimum) else {
            self.viewport = None;
            self.offset = 0.0;
            return;
        };
        let mut position = f64::from(workspace.room.position.x);
        for column in &self.columns {
            if let Some(width) = column.project(&workspace, position, shown, &mut self.frames) {
                position += width + workspace.gap;
            }
        }
        let viewport = Viewport {
            clip: room,
            travel: (position - workspace.gap - f64::from(workspace.room.end().x)).max(0.0),
            workspace,
        };
        if let (Some(before), Some(after)) = (anchor, self.focused.and_then(|slot| self.frames.bounds(slot))) {
            self.offset += f64::from(after.position.x) - f64::from(before.position.x);
        }
        self.offset = viewport.clamp_offset(self.offset);
        if let Some(slot) = focused
            && let Some(frame) = self.frames.bounds(slot)
        {
            self.offset = viewport.reveal(frame, self.offset);
            self.focused = Some(slot);
        }
        self.viewport = Some(viewport);
    }

    /// Return a new destination only for a projected client.
    fn reveal(&self, slot: Option<Slot>) -> Option<f64> {
        Some(self.viewport.as_ref()?.reveal(self.frames.bounds(slot?)?, self.offset))
    }

    /// Find the intersecting columns at this animation sample. Monotonic horizontal edges
    /// allow two binary searches even when a column has several vertically stacked rows.
    fn visible_columns(&self, offset: f64) -> &[(Slot, Rect2)] {
        let Some(viewport) = &self.viewport else {
            return &[];
        };
        let shift = real::from_f64(viewport.clamp_offset(offset).round());
        let clip = viewport.clip;
        let entries = &self.frames.entries;
        let start = entries.partition_point(|(_, frame)| frame.position.x - shift + frame.size.x <= clip.position.x);
        let remaining = &entries[start..];
        let end = remaining.partition_point(|(_, frame)| frame.position.x - shift < clip.end().x);
        &remaining[..end]
    }

    /// Skip rows allocated zero pixels when a stack is taller than the available image.
    fn visible(&self, offset: f64) -> impl Iterator<Item = Slot> {
        self.visible_columns(offset)
            .iter()
            .filter_map(|(slot, bounds)| bounds.has_area().then_some(*slot))
    }

    /// Rank candidates by required travel and center distance, preserving strip order on ties.
    fn nearest_visible(&self, origin: Option<Slot>, candidates: &[Slot]) -> Option<Slot> {
        let viewport = self.viewport.as_ref()?;
        let center = origin
            .and_then(|slot| self.frames.bounds(slot))
            .unwrap_or(viewport.workspace.room)
            .center();
        let mut closest = None;
        let mut best = (f64::INFINITY, f32::INFINITY);
        for &(slot, frame) in &self.frames.entries {
            if !candidates.is_empty() && !candidates.contains(&slot) {
                continue;
            }
            let distance = (
                (viewport.reveal(frame, self.offset) - self.offset).abs(),
                center.distance_squared_to(frame.center()),
            );
            if distance < best {
                best = distance;
                closest = Some(slot);
            }
        }
        closest
    }

    /// Remove a persistent row. Keep the last projection available to select a neighbor before reflow.
    fn remove(&mut self, slot: Slot) {
        if let Some((column, row)) = self.location(slot) {
            self.columns[column].rows.remove(row);
            if self.columns[column].rows.is_empty() {
                self.columns.remove(column);
            }
        }
    }

    /// Move vertically between shown rows, or horizontally to the closest center in the next visible column.
    pub(crate) fn neighbor(&self, slot: Slot, direction: Vector2) -> Option<Slot> {
        if !direction.is_finite() || direction == Vector2::ZERO {
            return None;
        }
        let (column, row) = self.location(slot)?;
        let source = self.frames.bounds(slot)?;
        if direction.x == 0.0 {
            let rows = &self.columns[column].rows;
            let visible = |row: &Row| self.frames.bounds(row.slot).map(|_| row.slot);
            return if direction.y < 0.0 {
                rows[..row].iter().rev().find_map(visible)
            } else {
                rows[row + 1..].iter().find_map(visible)
            };
        }
        let nearest = |target: &Column| target.nearest_row(&self.frames, source.center().y);
        if direction.x < 0.0 {
            self.columns[..column].iter().rev().find_map(nearest)
        } else {
            self.columns[column + 1..].iter().find_map(nearest)
        }
    }

    /// Exchange columns as complete units, preserving widths and stacked row preferences.
    pub(crate) fn move_column(&mut self, first: Slot, second: Slot) {
        if let (Some((source, _)), Some((destination, _))) = (self.location(first), self.location(second)) {
            self.columns.swap(source, destination);
        }
    }

    /// Exchange individual windows, retaining each window's preferred height.
    pub(crate) fn swap(&mut self, first: Slot, second: Slot) {
        let (Some((source, first_row)), Some((destination, second_row))) = (self.location(first), self.location(second)) else {
            return;
        };
        if source == destination {
            self.columns[source].rows.swap(first_row, second_row);
        } else if let Ok([left, right]) = self.columns.get_disjoint_mut([source, destination]) {
            std::mem::swap(&mut left.rows[first_row], &mut right.rows[second_row]);
        }
    }

    /// Detach a stacked row at the current width, or attach a single window to its nearest visible neighbor.
    pub(crate) fn toggle_stack(&mut self, slot: Slot) -> bool {
        let Some((index, row)) = self.location(slot) else {
            return false;
        };
        if self.frames.bounds(slot).is_none() {
            return false;
        }
        if self.columns[index].rows.len() > 1 {
            let width = self.columns[index].width;
            self.columns[index].rows.remove(row);
            self.columns.insert(index + 1, Column::new(slot, width));
        } else {
            let destination = self.neighbor(slot, Vector2::LEFT).or_else(|| self.neighbor(slot, Vector2::RIGHT));
            let Some((neighbor, _)) = destination.and_then(|window| self.location(window)) else {
                return false;
            };
            self.columns[neighbor].rows.push(Row::new(slot));
            self.columns.remove(index);
        }
        true
    }

    /// Copy the current rows with a temporary width. Later columns keep their spacing and row heights.
    pub(crate) fn resize_preview(&self, slot: Slot, amount: f64, offset: f64, leading: bool) -> Option<(Frames, f64)> {
        let viewport = self.viewport.as_ref()?;
        let frame = self.frames.bounds(slot)?;
        let width = real::from_f64(viewport.workspace.fit_width(f64::from(frame.size.x) + amount));
        let delta = width - frame.size.x;
        let entries = self
            .frames
            .entries
            .iter()
            .map(|&(window, mut bounds)| {
                match bounds.position.x.total_cmp(&frame.position.x) {
                    std::cmp::Ordering::Less => (),
                    std::cmp::Ordering::Equal => bounds.size.x = width,
                    std::cmp::Ordering::Greater => bounds.position.x += delta,
                }
                (window, bounds)
            })
            .collect();
        let frames = Frames { entries };
        let end = f64::from(frames.entries.last()?.1.end().x);
        let travel = (end - f64::from(viewport.workspace.room.end().x)).max(0.0);
        // The pointer may interrupt a focus scroll before the whole column is visible.
        let anchor = offset + if leading { f64::from(delta) } else { 0.0 };
        Some((frames, anchor.clamp(0.0, travel)))
    }

    /// Resize one column horizontally or redistribute only its visible row heights.
    pub(crate) fn resize(&mut self, slot: Slot, axis: Axis, amount: f64) -> bool {
        if !amount.is_finite() {
            return false;
        }
        let (Some(viewport), Some((column, row)), Some(frame)) = (&self.viewport, self.location(slot), self.frames.bounds(slot)) else {
            return false;
        };
        let workspace = &viewport.workspace;
        let column = &mut self.columns[column];
        match axis {
            Axis::X => {
                column.width = workspace.fit_width(f64::from(frame.size.x) + amount) / workspace.width_base();
                true
            }
            Axis::Y => column.resize_row(row, f64::from(frame.size.y) + amount, workspace, &self.frames),
        }
    }
}

#[cfg(test)]
mod tests;
