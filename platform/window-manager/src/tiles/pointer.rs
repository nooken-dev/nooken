//! Divider hit testing, guide and live geometry previews, and resize commits.

use godot::builtin::{RealConv, Rect2, Vector2, Vector2Axis as Axis, real};

use super::super::dwindle::projection::{Divider, Projection};
use super::super::grid::primary_axis;
use super::{Action, Frames, Mode, Slot, WorkArea, Workspace};

/// The grid exposes one adjustable boundary in eligible two- or three-pane layouts.
pub(super) struct GridDivider {
    /// Total number of visible occupants.
    pub(super) count: u32,
    /// Direction in which dragging moves the boundary.
    pub(super) axis: Axis,
    /// The gap between the two primary panes.
    pub(super) handle: Rect2,
}

impl GridDivider {
    /// Use the emitted first pane's edge so fractional splits share a rounded pixel.
    pub(super) fn new(area: &WorkArea, count: u32, frames: &Frames) -> Option<Self> {
        let axis = primary_axis(area.room, count)?;
        let mut handle = area.room;
        handle.position[axis] = frames.entries.first()?.1.end()[axis];
        handle.size[axis] = frames.entries.get(1)?.1.position[axis] - handle.position[axis];
        Some(Self { count, axis, handle })
    }

    /// Increase the selected pane's share whether it precedes or follows the handle.
    pub(super) fn resize(&self, area: &WorkArea, bounds: Rect2, axis: Axis, amount: f64) -> Action {
        if self.axis != axis {
            return Action::Ignore;
        }
        let mut pointer = self.handle.center();
        pointer[axis] += real::from_f64(if bounds.center()[axis] < pointer[axis] { amount } else { -amount });
        Action::Save {
            ratio: area.split_ratio(self.count, pointer),
            animate: true,
        }
    }
}

/// A grid and a split share the same input behavior but own different resize constraints.
#[derive(Clone, Copy)]
pub(super) enum Boundary<'layout> {
    /// A primary split and the work area used to compute its share.
    Grid(&'layout GridDivider, &'layout WorkArea),
    /// A visible split with descendant-aware minimum and maximum shares.
    Split(&'layout Divider),
}

impl Boundary<'_> {
    /// Return the motion axis, hit rectangle and combined bounds of the two panes.
    fn geometry(self) -> (Axis, Rect2, Rect2) {
        match self {
            Self::Grid(primary, area) => (primary.axis, primary.handle, area.room),
            Self::Split(split) => (split.axis, split.handle, split.area),
        }
    }

    /// Use the same share calculation as release, rounded to the displayed pixel.
    fn preview(self, point: Vector2) -> Action {
        let (axis, mut rectangle, area) = self.geometry();
        let fraction = match self {
            Self::Grid(primary, area) => area.split_ratio(primary.count, point),
            Self::Split(split) => {
                let Some(fraction) = split.pointer_fraction(point) else {
                    return Action::Ignore;
                };
                fraction
            }
        };
        let length = f64::from(area.size[axis]) - f64::from(rectangle.size[axis]);
        rectangle.position[axis] = area.position[axis] + real::from_f64((fraction * length).round());
        Action::Guide(rectangle)
    }
}

/// Only these two buttons can own a desktop resize.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Button {
    /// Direct manipulation of a divider.
    Left,
    /// Modifier drag from the interior of a pane.
    Right,
}

/// Relevant mouse transitions after Godot has routed the event to the desktop.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Input {
    /// Motion or an unrelated button transition.
    Motion,
    /// A direct left press on a divider.
    Press,
    /// A double press restores automatic balance.
    Reset,
    /// Commit only if the same button acquired capture.
    Release(Button),
}

/// Capture stores physical offsets from the displayed frame at press time.
#[derive(Clone, Copy)]
pub(super) enum Drag {
    /// Index into this projection's parent-first divider sequence.
    Divider {
        /// Reflow clears capture before publishing a new sequence.
        index: usize,
        /// Offset avoids jumping when the pointer did not land exactly at the center.
        offset: Vector2,
        /// Initiating mouse button.
        button: Button,
    },
    /// A scrolling column follows the edge nearest the initial pointer.
    Column(ColumnDrag),
}

/// The presented column geometry and pointer sample stay fixed for the whole drag.
#[derive(Clone, Copy)]
pub(super) struct ColumnDrag {
    /// Visible row holding the column.
    slot: Slot,
    /// Presented rectangle at press time, including any ongoing animation.
    frame: Rect2,
    /// Physical horizontal position at press time.
    start: f32,
    /// Negative for the left edge and positive for the right.
    side: f32,
}

impl ColumnDrag {
    /// The preview and release use the same delta from the displayed width.
    fn width(self, point: Vector2, area: &WorkArea) -> f64 {
        let distance = (f64::from(point.x) - f64::from(self.start)) * f64::from(self.side);
        area.fit_width(f64::from(self.frame.size.x) + distance)
    }
}

/// Temporary layout geometry with the data needed to draw its controls.
pub(super) enum ResizePreview<'layout> {
    /// Grid panes and their single divider, subject to the current pixel constraints.
    Grid(Frames, GridDivider, &'layout WorkArea),
    /// The split tree and every affected child divider.
    Split(Projection),
    /// The scrolling strip and its anchored viewport sample.
    Column(Frames, f64),
}

impl Workspace<'_> {
    /// Keep painted divider order and hit priority identical, even for nested panes.
    pub(super) fn boundaries(&self) -> impl Iterator<Item = Boundary<'_>> {
        let active = self.tiles.show_dividers;
        let grid = self.tiles.primary.as_ref().zip(self.tiles.area.as_ref()).filter(|_| active);
        let splits = if active && self.tiles.mode == Mode::Dwindle {
            self.tree.projection.dividers.as_slice()
        } else {
            &[]
        };
        grid.into_iter()
            .map(|(primary, area)| Boundary::Grid(primary, area))
            .chain(splits.iter().map(Boundary::Split))
    }

    /// Modifier-right drag resizes the nearest containing split or the displayed column.
    pub(super) fn begin_size(&mut self, slot: Slot, point: Vector2, presented: Rect2) -> bool {
        let Some(frame) = self.frames().bounds(slot) else {
            return false;
        };
        if !point.is_finite() || !self.tiles.show_dividers {
            return false;
        }
        let drag = if self.tiles.mode == Mode::Niri {
            if !presented.is_finite() || !presented.has_area() {
                return false;
            }
            Drag::Column(ColumnDrag {
                slot,
                frame: presented,
                start: point.x,
                side: if point.x < presented.center().x { -1.0 } else { 1.0 },
            })
        } else {
            let closest = self
                .boundaries()
                .enumerate()
                .filter_map(|(index, boundary)| {
                    let (axis, rectangle, area) = boundary.geometry();
                    let offset = rectangle.center() - point;
                    area.encloses(frame).then_some((offset[axis].abs(), index, offset))
                })
                .min_by(|left, right| left.0.total_cmp(&right.0));
            let Some((_, index, offset)) = closest else {
                return false;
            };
            Drag::Divider {
                index,
                offset,
                button: Button::Right,
            }
        };
        self.tiles.drag = Some(drag);
        true
    }

    /// Skip collecting floating client rectangles when the pointer misses all handles.
    pub(super) fn accepts(&self, point: Vector2) -> bool {
        self.tiles.drag.is_some() || self.boundaries().any(|boundary| boundary.geometry().1.contains_point(point))
    }

    /// Snapshot a held drag without replacing the committed frames, preferences, or pointer targets.
    pub(super) fn resize_preview(&self, point: Vector2, offset: f64) -> Option<ResizePreview<'_>> {
        if !point.is_finite() || !offset.is_finite() {
            return None;
        }
        let area = self.tiles.area.as_ref()?;
        match self.tiles.drag? {
            Drag::Divider { index, offset, .. } => match self.boundaries().nth(index)? {
                Boundary::Grid(primary, area) => {
                    let ratio = area.split_ratio(primary.count, point + offset);
                    let mut frames = Frames::default();
                    let mut slots = self.tiles.grid.entries.iter().map(|&(slot, _)| slot);
                    area.layout(primary.count, ratio, |bounds| {
                        if let Some(slot) = slots.next() {
                            frames.entries.push((slot, bounds));
                        }
                    });
                    let divider = GridDivider::new(area, primary.count, &frames)?;
                    Some(ResizePreview::Grid(frames, divider, area))
                }
                Boundary::Split(split) => self
                    .tree
                    .resize_preview(area, split.identifier, point + offset)
                    .map(ResizePreview::Split),
            },
            Drag::Column(drag) => {
                let amount = drag.width(point, area) - f64::from(drag.frame.size.x);
                self.strip
                    .resize_preview(drag.slot, amount, offset, drag.side < 0.0)
                    .map(|(frames, offset)| ResizePreview::Column(frames, offset))
            }
        }
    }

    /// A reset animates. A held resize already showed its preview and commits at once.
    fn commit(&mut self, index: usize, point: Vector2, reset: bool) -> Action {
        let Some(boundary) = self.boundaries().nth(index) else {
            return Action::Ignore;
        };
        let ratio = match boundary {
            Boundary::Grid(primary, area) => {
                if reset {
                    0.5
                } else {
                    area.split_ratio(primary.count, point)
                }
            }
            Boundary::Split(split) => {
                let identifier = split.identifier;
                if reset {
                    self.tree.reset(identifier);
                } else {
                    self.tree.drag(identifier, point);
                }
                self.tree.root_ratio()
            }
        };
        self.tiles.drag = None;
        Action::Save { ratio, animate: reset }
    }

    /// A drag owns all mouse events until cancellation or a matching release.
    fn update_drag(&mut self, drag: Drag, point: Vector2, input: Input) -> Action {
        match drag {
            Drag::Divider { index, offset, button } => {
                let adjusted = point + offset;
                if input == Input::Release(button) {
                    self.commit(index, adjusted, false)
                } else {
                    self.boundaries()
                        .nth(index)
                        .map_or(Action::Ignore, |boundary| boundary.preview(adjusted))
                }
            }
            Drag::Column(drag) => {
                let Some(area) = &self.tiles.area else {
                    return Action::Ignore;
                };
                let width = drag.width(point, area);
                if input == Input::Release(Button::Right) {
                    self.tiles.drag = None;
                    self.strip.resize(drag.slot, Axis::X, width - f64::from(drag.frame.size.x));
                    Action::CommitColumn
                } else {
                    let mut frame = drag.frame;
                    frame.size.x = real::from_f64(width);
                    Action::Guide(frame.intersect(area.room).unwrap_or_default())
                }
            }
        }
    }

    /// A visible floating client shields the hit region, using its actual animation sample.
    pub(super) fn pointer(&mut self, point: Vector2, input: Input, mut floating: impl Iterator<Item = Rect2>) -> Action {
        if !point.is_finite() {
            return Action::Ignore;
        }
        if let Some(drag) = self.tiles.drag {
            return self.update_drag(drag, point, input);
        }
        let hit = self.boundaries().enumerate().find_map(|(index, boundary)| {
            let (_, rectangle, _) = boundary.geometry();
            rectangle.contains_point(point).then_some((index, rectangle.center() - point))
        });
        let Some((index, offset)) = hit else {
            return Action::Ignore;
        };
        if floating.any(|rectangle| rectangle.contains_point(point)) {
            return Action::Ignore;
        }
        match input {
            Input::Reset => self.commit(index, point, true),
            Input::Press => {
                self.tiles.drag = Some(Drag::Divider {
                    index,
                    offset,
                    button: Button::Left,
                });
                Action::Capture
            }
            Input::Motion | Input::Release(_) => Action::Consume,
        }
    }
}
