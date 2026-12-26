//! The outputs.json contract consumed by the game's companion display controller.

use std::collections::{BTreeMap, BTreeSet};

use serde::Serialize;

use crate::background::Backgrounds;
use crate::seat::{Rect, Seat, Window};

/// Game clients expect an empty object before the island maps.
#[derive(PartialEq, Eq, Serialize)]
#[serde(untagged)]
enum GameArea {
    /// Observed island bounds.
    Mapped(Rect),
    /// No current island window.
    Absent {},
}

/// Public output summary, sorted by name independently of compositor order.
#[derive(PartialEq, Eq, Serialize)]
struct Monitor {
    /// Physical connector name.
    name: String,
    /// Desktop bounds.
    rect: Rect,
    /// Mode refresh rate in millihertz.
    refresh: i32,
}

/// Companion docking and rendering state for one live output.
#[derive(PartialEq, Serialize)]
struct Panel {
    /// Which monitor hosted the island at the time of the tree sample.
    game_here: bool,
    /// A companion is needed if the main window is absent or obscured.
    visible: bool,
    /// Desktop bounds.
    rect: Rect,
    /// Pixel density.
    scale: f64,
}

/// Comparing complete snapshots avoids waking file watchers while nothing has changed.
#[derive(PartialEq, Serialize)]
pub(crate) struct Snapshot {
    /// Effective island connector after a successful recovery command.
    game: Option<String>,
    /// Last reported bounds, independent of any pending monitor move.
    game_rect: GameArea,
    /// Live monitor geometry.
    outputs: Vec<Monitor>,
    /// Desired background for each live connector.
    pub(crate) backgrounds: Backgrounds,
    /// Outputs with an unrelated fullscreen window on their visible workspace.
    covered: BTreeSet<String>,
    /// Dock state keyed by connector.
    panels: BTreeMap<String, Panel>,
    /// Whether the island should keep rendering.
    game_visible: bool,
}

impl Snapshot {
    /// Combine the sampled tree and the effective post-hotplug connector. The game
    /// receives the actual panel location until Sway reports the completed move.
    pub(crate) fn new(
        seat: &Seat,
        windows: &[Window<'_>],
        game: Option<&Window<'_>>,
        current: Option<&str>,
        dedicated: bool,
        backgrounds: Backgrounds,
    ) -> Self {
        let visible =
            |name: &str, window: &Window<'_>| seat.output(name).and_then(|output| output.workspace.as_deref()) == Some(window.workspace);
        let covered: BTreeSet<_> = windows
            .iter()
            .filter(|window| {
                !dedicated
                    && window.covers
                    && game.is_none_or(|island| island.identifier != window.identifier)
                    && visible(window.output, window)
            })
            .map(|window| window.output.to_owned())
            .collect();
        let game_visible = game
            .zip(current)
            .is_some_and(|(island, name)| !covered.contains(name) && visible(name, island));
        let mut outputs = Vec::with_capacity(seat.outputs.len());
        let mut panels = BTreeMap::new();
        for output in &seat.outputs {
            let name = output.name();
            let game_here = game.is_some_and(|island| island.output == name);
            outputs.push(Monitor {
                name: name.to_owned(),
                rect: output.rect,
                refresh: output.refresh,
            });
            panels.insert(
                name.to_owned(),
                Panel {
                    game_here,
                    visible: !game_here || !game_visible,
                    rect: output.rect,
                    scale: output.scale,
                },
            );
        }
        outputs.sort_unstable_by(|first, second| first.name.cmp(&second.name));
        Self {
            game: current.map(str::to_owned),
            game_rect: game.map_or(GameArea::Absent {}, |island| GameArea::Mapped(island.rect)),
            outputs,
            backgrounds,
            covered,
            panels,
            game_visible,
        }
    }
}
