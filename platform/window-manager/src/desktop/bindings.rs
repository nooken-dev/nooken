//! Godot boundary for the desktop. Operations mutate only data or return scene instructions.

mod clients;
mod exposure;
mod layout;
mod roster;

use godot::builtin::{Array, Dictionary, GString, Vector2};
use godot::prelude::{GodotClass, godot_api};

use super::{PanelExtent, Presentation, Slot};
use layout::Projection;
use roster::Membership;

/// One live desktop manages all its computers, with at most one displayed page.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct LandsideDesktop {
    /// A single mode keeps panel, zoom and fullscreen identities consistent.
    mode: Presentation,
    /// Shared with the tile adapter for explicit reorder commands.
    order: Array<i64>,
    /// Last active application on each computer, independent of the current page.
    front: Dictionary<GString, i64>,
    /// Connections currently displayed by each Godot view.
    tokens: Dictionary<i64, GString>,
    /// Relative snap anchors shared with the save adapter.
    snaps: Dictionary<i64, Vector2>,
    /// Configuration remains fixed for one reconciliation pass.
    projection: Option<Projection>,
    /// Compare typed window records without serializing them into a string every poll.
    membership: Membership,
    /// Pending starts follow the launch token if a screen is recycled.
    starts: Vec<clients::Start>,
}

/// Convert a missing internal selection to Godot's conventional negative slot.
fn number(slot: Option<Slot>) -> i64 {
    slot.map_or(-1, Slot::number)
}

#[godot_api]
impl LandsideDesktop {
    /// A single panel or maximized view temporarily covers the normal layout.
    #[func]
    fn exclusive(&self) -> i64 {
        number(self.mode.exclusive())
    }

    /// Return the active zoom, including the compact agent and fullscreen forms.
    #[func]
    fn maximized(&self) -> i64 {
        number(self.mode.maximized())
    }

    /// Expose the frameless client to Godot's direct display path.
    #[func]
    fn fullscreen(&self) -> i64 {
        number(self.mode.fullscreen_slot())
    }

    /// An agent can be temporarily fullscreen without losing its compact return state.
    #[func]
    fn agent(&self) -> i64 {
        number(self.mode.conversation())
    }

    /// Only panel presentations request centering from the scene.
    #[func]
    fn panel(&self) -> i64 {
        number(self.mode.panel())
    }

    /// Apply the scene's open mode after revealing its owning workspace.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives owned handles")]
    fn open_window(&mut self, owner: GString, identifier: i64, mode: i64, restore: bool) {
        let Some(slot) = Slot::new(identifier) else { return };
        match mode {
            0 => self.mode.reveal(slot, restore),
            1 => self.mode = Presentation::Conversation(slot),
            2 => self.mode = Presentation::Panel(slot, PanelExtent::Original),
            _ => return,
        }
        self.front.set(&owner, identifier);
    }

    /// Release overrides when the game leaves the desk or chooses a new layout.
    #[func]
    fn show_layout(&mut self) {
        self.mode = Presentation::Desktop;
    }

    /// External workspace and tiling commands release zoom without uncentering a panel.
    #[func]
    fn set_maximized(&mut self, identifier: i64) {
        self.mode.set_maximized(Slot::new(identifier));
    }

    /// The workspace adapter also needs to explicitly clear fullscreen when changing pages.
    #[func]
    fn set_fullscreen(&mut self, identifier: i64) {
        self.mode.set_fullscreen(Slot::new(identifier));
    }

    /// Toggle borderless display. The caller retires any direct presenter first.
    #[func]
    fn toggle_fullscreen(&mut self, identifier: i64, agent: bool) {
        if let Some(slot) = Slot::new(identifier) {
            self.mode.fullscreen(slot, agent);
        }
    }

    /// A compact conversation expands before the next toggle restores the desktop.
    #[func]
    fn toggle_zoom(&mut self, identifier: i64, was_compact: bool) {
        if let Some(slot) = Slot::new(identifier) {
            self.mode.zoom(slot, was_compact);
        }
    }

    /// A compact conversation and a tiled window cannot be pulled out of their layout.
    #[func]
    fn can_restore(&self, identifier: i64, tiled: bool, compact: bool) -> bool {
        identifier >= 0 && !tiled && (self.snaps.contains_key(identifier) || (self.maximized() == identifier && !compact))
    }

    /// Clear snap and solo state. A true result asks the host to stop direct presentation.
    #[func]
    fn restore(&mut self, identifier: i64) -> bool {
        self.snaps.remove(identifier);
        Slot::new(identifier).is_some_and(|slot| self.mode.release(slot))
    }
}
