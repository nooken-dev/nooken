//! Keyboard and drag-and-drop commands. Scene effects are returned only after every
//! model borrow has ended, since a scene reflow immediately calls back into layout.

use godot::builtin::{RealConv, Rect2, Vector2, Vector2Axis as Axis, Vector2i, real};

use super::super::dwindle::projection::neighbor;
use super::{Frames, Mode, Slot, Tiles, Workspace};

/// A desktop effect, including whether a command consumed its input.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub(super) enum Action {
    /// Let the application or a later handler receive the event.
    #[default]
    Ignore,
    /// Hover over a divider belongs to the desktop even before the drag starts.
    Consume,
    /// Retain the initiating button until release or cancellation.
    Capture,
    /// Draw a guide without resizing a live client.
    Guide(Rect2),
    /// Change keyboard ownership.
    Focus(Slot),
    /// Move a floating view relative to its bounds after any required release.
    Move {
        /// Physical displacement.
        delta: Vector2,
        /// A snapped or zoomed client must be freed before moving.
        release: bool,
    },
    /// Request an exact floating client size at its current position.
    Size(Vector2i),
    /// Go through the normal layout picker and profile persistence path.
    SelectDwindle {
        /// Clear floating exceptions only for an explicit layout change.
        tidy: bool,
    },
    /// Recompute and animate the selected desk.
    Refresh {
        /// A movement or stack action also leaves maximization.
        unzoom: bool,
    },
    /// Restore a floating client, clearing both its zoom and snap state.
    Unsnap {
        /// A zoomed, snapped resize first restores the snapped frame.
        unzoom_first: bool,
    },
    /// Exchange two occupants of the scene's shared grid order.
    Reorder {
        /// Window being moved.
        first: Slot,
        /// Window occupying its destination.
        second: Slot,
        /// Keyboard movement also exits zoom.
        unzoom: bool,
    },
    /// Save the root ratio and reflow once.
    Save {
        /// Persistent fraction, independent of any geometry limits.
        ratio: f64,
        /// Discrete commands animate, a completed live drag commits immediately.
        animate: bool,
    },
    /// Commit a scrolling width without changing the saved split ratio.
    CommitColumn,
}

/// Physical information needed when a shortcut addresses a floating client.
pub(super) struct ClientSize {
    /// Last requested size, or zero before any request.
    pub(super) requested: Vector2i,
    /// Native size before the first manual resize.
    pub(super) original: Vector2i,
    /// Upper limit from the live work area, after leaving zoom or snap.
    pub(super) room: Vector2,
}

impl ClientSize {
    /// Adjust a single component, preserving the other dimension exactly.
    fn resize(self, axis: Axis, amount: f64) -> Action {
        let mut pixels = if self.requested == Vector2i::ZERO {
            self.original
        } else {
            self.requested
        };
        if pixels == Vector2i::ZERO || !self.room.is_finite() || self.room[axis] <= 0.0 {
            return Action::Ignore;
        }
        let delta = (Vector2::ONE * real::from_f64(amount.round())).to_vector2i();
        pixels[axis] = pixels[axis]
            .saturating_add(delta[axis])
            .max(128)
            .min(self.room.round().to_vector2i()[axis]);
        Action::Size(pixels)
    }
}

impl Tiles {
    /// Flipping a non-split layout must first materialize the destination tree.
    /// The caller applies this change and then issues the flip against fresh geometry.
    pub(super) fn prepare_flip(&mut self, slot: Slot, zoomed: bool) -> Action {
        match self.mode {
            Mode::Tiled | Mode::Floating => Action::SelectDwindle { tidy: true },
            Mode::Dwindle if self.preferences.floating.remove(&slot) || zoomed => Action::Refresh { unzoom: true },
            Mode::Niri | Mode::Dwindle => Action::Ignore,
        }
    }

    /// Restore any layout hidden behind zoom before measuring a keyboard resize.
    pub(super) fn prepare_resize(&self, slot: Slot, zoomed: bool, snapped: bool) -> Action {
        if !self.tiled(slot) && snapped {
            Action::Unsnap { unzoom_first: zoomed }
        } else if zoomed {
            Action::Refresh { unzoom: true }
        } else {
            Action::Ignore
        }
    }
}

impl Workspace<'_> {
    /// A vertical scrolling move swaps individual rows. A horizontal move carries
    /// every stacked sibling with the selected column.
    pub(super) fn swap(&mut self, first: Slot, second: Slot, unzoom: bool) -> Action {
        let frames = self.frames();
        if first == second || frames.bounds(first).is_none() || frames.bounds(second).is_none() {
            return Action::Ignore;
        }
        match self.tiles.mode {
            Mode::Dwindle if !self.tree.swap(first, second) => return Action::Ignore,
            Mode::Niri => self.strip.swap(first, second),
            Mode::Tiled => return Action::Reorder { first, second, unzoom },
            Mode::Floating | Mode::Dwindle => {}
        }
        Action::Refresh { unzoom }
    }

    /// Focus can reach floating windows. Movement only exchanges tiled occupants.
    /// Under zoom, preserve the underlying split geometry instead of the maximized frame.
    fn target(&self, slot: Slot, step: Vector2, mut extras: Frames) -> Option<Slot> {
        if self.tiles.mode == Mode::Niri {
            return if self.strip.frames.bounds(slot).is_some() {
                self.strip.neighbor(slot, step)
            } else {
                neighbor(&extras, slot, step)
            };
        }
        let frames = self.frames();
        extras.entries.retain(|(other, _)| frames.bounds(*other).is_none());
        if extras.entries.is_empty() {
            return neighbor(frames, slot, step);
        }
        extras.entries.extend_from_slice(&frames.entries);
        neighbor(&extras, slot, step)
    }

    /// Resolve a directional command in physical pixels. Floating movement uses the
    /// restored client bounds, which become available only after scene reflow.
    pub(super) fn direction(&mut self, slot: Slot, step: Vector2, moving: bool, release: bool, extras: Frames) -> Action {
        if !step.is_finite() || step == Vector2::ZERO {
            return Action::Ignore;
        }
        if moving && !self.tiles.tiled(slot) {
            return Action::Move {
                delta: step * 64.0,
                release,
            };
        }
        let extras = if moving { Frames::default() } else { extras };
        let Some(target) = self.target(slot, step, extras) else {
            return Action::Ignore;
        };
        if !moving {
            return Action::Focus(target);
        }
        if self.tiles.mode == Mode::Niri && step.x != 0.0 {
            self.strip.move_column(slot, target);
            return Action::Refresh { unzoom: true };
        }
        self.swap(slot, target, true)
    }

    /// Toggle an adjacent split or join/detach a scrolling row without moving other desktops.
    pub(super) fn flip(&mut self, slot: Slot) -> Action {
        match self.tiles.mode {
            Mode::Niri if self.strip.toggle_stack(slot) => Action::Refresh { unzoom: true },
            Mode::Dwindle if self.tree.toggle_split(slot) => Action::Refresh { unzoom: false },
            _ => Action::Ignore,
        }
    }

    /// Make keyboard and pointer resizes observe identical divider and column constraints.
    pub(super) fn resize(&mut self, slot: Slot, axis: Axis, amount: f64, client: ClientSize) -> Action {
        if !amount.is_finite() {
            return Action::Ignore;
        }
        if !self.tiles.tiled(slot) {
            return client.resize(axis, amount);
        }
        match self.tiles.mode {
            Mode::Niri if self.strip.resize(slot, axis, amount) => Action::Refresh { unzoom: false },
            Mode::Dwindle if self.tree.resize(slot, axis, None, amount) => Action::Save {
                ratio: self.tree.root_ratio(),
                animate: true,
            },
            Mode::Tiled if self.tiles.show_dividers => {
                let (Some(primary), Some(area), Some(bounds)) = (&self.tiles.primary, &self.tiles.area, self.frames().bounds(slot)) else {
                    return Action::Ignore;
                };
                primary.resize(area, bounds, axis, amount)
            }
            _ => Action::Ignore,
        }
    }
}
