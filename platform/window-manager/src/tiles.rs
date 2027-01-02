//! Desktop tile policy. Each workspace owns its persistent tree and strip.
//! Temporary exceptions and remembered widths follow a window when it changes desks.

mod bindings;
mod commands;
mod pointer;

use std::collections::{BTreeMap, BTreeSet};

use godot::builtin::{Rect2, Vector2};

use super::dwindle::Dwindle;
use super::geometry::{Frames, Slot, WorkArea};
use super::scrolling::Scrolling;
use commands::Action;
use pointer::{Drag, GridDivider};

/// The persisted layout names are also the order in the desktop mode picker.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
enum Mode {
    /// A binary split tree with one root per workspace.
    #[default]
    Dwindle,
    /// Each client chooses an independent position and size.
    Floating,
    /// A regular grid in the desktop's current window order.
    Tiled,
    /// A horizontal strip of persistent columns.
    Niri,
}

impl Mode {
    /// Accept old boolean preferences only when a named layout is absent or invalid.
    /// No saved value means the desk still follows the user's configured default.
    fn saved(name: &str, legacy: Option<bool>) -> Option<Self> {
        match name {
            "dwindle" => Some(Self::Dwindle),
            "floating" => Some(Self::Floating),
            "tiled" => Some(Self::Tiled),
            "niri" => Some(Self::Niri),
            _ => legacy.map(|tiled| if tiled { Self::Tiled } else { Self::Floating }),
        }
    }

    /// Stable identifier for profile persistence and the desktop layout menu.
    fn name(self) -> &'static str {
        match self {
            Self::Dwindle => "dwindle",
            Self::Floating => "floating",
            Self::Tiled => "tiled",
            Self::Niri => "niri",
        }
    }
}

/// Window preferences live until the client closes, even when its workspace is inactive.
#[derive(Default)]
struct Preferences {
    /// Explicit exceptions to tiling, independent of minimization or zoom.
    floating: BTreeSet<Slot>,
    /// Physical widths saved by the width-memory shortcut.
    widths: BTreeMap<Slot, f64>,
}

impl Preferences {
    /// Test the frontmost visible frames, including any animation in progress.
    /// A clipped strip cannot accept a drop outside its work area.
    fn drop_target(
        &self,
        moving: Slot,
        point: Vector2,
        clip: Option<Rect2>,
        frames: impl IntoIterator<Item = (Slot, Rect2)>,
    ) -> Option<Slot> {
        if !point.is_finite() || clip.is_some_and(|area| !area.contains_point(point)) {
            return None;
        }
        frames
            .into_iter()
            .find_map(|(slot, frame)| (slot != moving && !self.floating.contains(&slot) && frame.contains_point(point)).then_some(slot))
    }

    /// A reused slot must never inherit the previous client's placement or width.
    fn remove(&mut self, slot: Slot) {
        self.floating.remove(&slot);
        self.widths.remove(&slot);
    }

    /// Change only the selected window, including in the all-floating mode.
    fn toggle(&mut self, slot: Slot, tiled: bool, members: &[Slot]) -> Action {
        if !tiled {
            self.floating.extend(members.iter().copied());
            self.floating.remove(&slot);
            return Action::SelectDwindle { tidy: false };
        }
        if self.floating.remove(&slot) {
            Action::Refresh { unzoom: true }
        } else {
            self.floating.insert(slot);
            Action::Unsnap { unzoom_first: false }
        }
    }

    /// Return a delta for the regular resize command. A zero delta is a valid recall.
    fn width_delta(&mut self, slot: Slot, width: f64, remember: bool) -> Option<f64> {
        if remember {
            self.widths.insert(slot, width);
            return None;
        }
        self.widths.get(&slot).map(|saved| saved - width)
    }
}

/// Physical dimensions and profile settings sampled together for one desktop reflow.
struct Request {
    /// Selected arrangement, independent of the last workspace visited.
    mode: Mode,
    /// Usable physical display rectangle after reserving the dock.
    room: Rect2,
    /// Focus anchors new clients and the scrolling viewport.
    focused: Option<Slot>,
    /// Spacing in physical pixels.
    gap: f64,
    /// Preferred leaf size in physical pixels.
    minimum: Vector2,
    /// Profile preference for the primary grid split.
    ratio: f64,
}

/// Current desktop state outside the two persistent workspace models.
#[derive(Default)]
struct Tiles {
    /// Last projected mode, including the layout beneath any zoomed client.
    mode: Mode,
    /// Session-wide client preferences.
    preferences: Preferences,
    /// Physical bounds and constraints shared by the committed layout and its resize preview.
    area: Option<WorkArea>,
    /// Grid frames in desktop order, empty for a floating layout.
    grid: Frames,
    /// A two- or three-window grid may expose a single draggable split.
    primary: Option<GridDivider>,
    /// Zoom may suppress handles while preserving the underlying navigation map.
    show_dividers: bool,
    /// A drag belongs to exactly one projection. Reflow invalidates it.
    drag: Option<Drag>,
}

impl Tiles {
    /// Cancel pointer capture and prevent hidden controls from accepting input.
    fn hide_dividers(&mut self) {
        self.show_dividers = false;
        self.drag = None;
    }

    /// Floating exceptions never contribute to a tiler's visible geometry.
    fn tiled(&self, slot: Slot) -> bool {
        self.mode != Mode::Floating && !self.preferences.floating.contains(&slot)
    }
}

/// One synchronous operation on the selected desk. The scene retains ownership of both
/// models so switching desktops preserves their identities and every layout preference.
struct Workspace<'desk> {
    /// Session preferences and current input state.
    tiles: &'desk mut Tiles,
    /// The selected desk's binary split tree.
    tree: &'desk mut Dwindle,
    /// The selected desk's scrolling columns.
    strip: &'desk mut Scrolling,
}

impl Workspace<'_> {
    /// Read the last projection directly from its owner, including while zoomed.
    fn frames(&self) -> &Frames {
        match self.tiles.mode {
            Mode::Dwindle => &self.tree.projection.frames,
            Mode::Niri => &self.strip.frames,
            Mode::Tiled | Mode::Floating => &self.tiles.grid,
        }
    }

    /// Project only shown, non-floating slots in live workspace order. The tree needs a
    /// list of hidden leaves, while the grid and strip consume the complementary list.
    fn calculate(&mut self, request: &Request, live: &[Slot], shown: &[Slot]) -> f64 {
        let tiles = &mut *self.tiles;
        tiles.hide_dividers();
        tiles.mode = request.mode;
        tiles.primary = None;
        tiles.grid.entries.clear();
        tiles.area = None;
        tiles.show_dividers = request.mode != Mode::Floating;
        let visible = |slot: &Slot| shown.contains(slot) && !tiles.preferences.floating.contains(slot);
        match request.mode {
            Mode::Dwindle => {
                let hidden: Vec<_> = live.iter().copied().filter(|slot| !visible(slot)).collect();
                self.tree
                    .layout(request.room, live, request.focused, request.gap, &hidden, request.minimum);
                tiles.area = WorkArea::new(request.room, request.gap, request.minimum);
                self.tree.root_ratio()
            }
            Mode::Niri => {
                let columns: Vec<_> = live.iter().copied().filter(visible).collect();
                self.strip
                    .layout(request.room, live, &columns, request.focused, request.gap, request.minimum);
                tiles.area = WorkArea::new(request.room, request.gap, request.minimum);
                request.ratio
            }
            Mode::Tiled => {
                let selected: Vec<_> = live.iter().copied().filter(visible).collect();
                tiles.area = WorkArea::new(request.room, request.gap, request.minimum);
                if let (Some(area), Ok(count)) = (&tiles.area, u32::try_from(selected.len())) {
                    let mut slots = selected.into_iter();
                    area.layout(count, request.ratio, |bounds| {
                        if let Some(slot) = slots.next() {
                            tiles.grid.entries.push((slot, bounds));
                        }
                    });
                    tiles.primary = GridDivider::new(area, count, &tiles.grid);
                }
                request.ratio
            }
            Mode::Floating => request.ratio,
        }
    }
}

#[cfg(test)]
mod tests;
