//! Godot boundary for workspace commands. Scene nodes and save files remain with their owners.

use godot::builtin::{AnyArray, Array, GString, VarDictionary, vdict};
use godot::prelude::{GodotClass, godot_api};

use super::{Desktop, Navigation, Page, Slot, Workspaces};

/// A single state store for all computers in a game session.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct LandsideWorkspaces {
    /// Godot's shared string handles avoid copying owner names during focus checks.
    state: Workspaces<GString>,
}

impl LandsideWorkspaces {
    /// Lazily initialize only the desktops encountered during this session.
    fn desktop(&mut self, owner: GString) -> &mut Desktop {
        self.state.desktops.entry(owner).or_default()
    }
}

#[godot_api]
impl LandsideWorkspaces {
    /// Return the one-based page active on a computer.
    #[func]
    fn at_desk(&mut self, owner: GString) -> i64 {
        self.desktop(owner).current.number()
    }

    /// Resolve a connected or recently detached client to its workspace.
    #[func]
    fn number(&mut self, owner: GString, number: i64) -> i64 {
        Slot::new(number)
            .map_or(Page::FIRST, |slot| self.desktop(owner).page(slot))
            .number()
    }

    /// Enumerate occupied pages in shortcut order, optionally including an empty active page.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Array handle")]
    fn visible(&mut self, owner: GString, candidates: AnyArray, include_current: bool) -> Array<i64> {
        self.desktop(owner)
            .visible(&Slot::read(&candidates), include_current)
            .into_iter()
            .map(Page::number)
            .collect()
    }

    /// Preserve the order of windows supplied by the computer's scene.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Array handle")]
    fn members(&mut self, owner: GString, candidates: AnyArray) -> Array<i64> {
        self.desktop(owner).members(&Slot::read(&candidates)).map(Slot::number).collect()
    }

    /// Return the list of retired layouts so their scene adapters can release them.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Array handle")]
    fn prune(&mut self, owner: GString, used: Array<i64>) -> Array<i64> {
        let occupied: Vec<Page> = used.iter_shared().filter_map(Page::new).collect();
        self.desktop(owner).prune(&occupied).into_iter().map(Page::number).collect()
    }

    /// Attach a fresh client, invalidating any earlier use of this slot.
    #[func]
    fn bind_window(&mut self, owner: GString, number: i64) {
        if let Some(slot) = Slot::new(number) {
            self.state.bind(owner, slot);
        }
    }

    /// Discard all assignments and focus records for a released client.
    #[func]
    fn forget(&mut self, number: i64) {
        if let Some(slot) = Slot::new(number) {
            self.state.forget(slot);
        }
    }

    /// Remember the selected application and identify the page to show.
    #[func]
    fn reveal(&mut self, owner: GString, number: i64) -> i64 {
        let desktop = self.desktop(owner);
        Slot::new(number).map_or(desktop.current, |slot| desktop.reveal(slot)).number()
    }

    /// Return true if changing pages requires a scene refresh.
    #[func]
    fn select_page(&mut self, owner: GString, index: i64) -> bool {
        Page::new(index).is_some_and(|page| self.desktop(owner).select(page))
    }

    /// Fullscreen, compact agent views and hidden clients are temporary presentations.
    #[func]
    fn remember_maximized(&mut self, owner: GString, number: i64, fullscreen: i64, compact: bool, hidden: bool) {
        if let Some(slot) = Slot::new(number) {
            self.desktop(owner).remember_maximized(slot, Slot::new(fullscreen), compact, hidden);
        }
    }

    /// Consume the pending maximize request on the first desktop focus.
    #[func]
    fn restore_maximized(&mut self, owner: GString, number: i64) -> bool {
        self.desktop(owner).restore_maximized(Slot::new(number))
    }

    /// Return the previous page for layout cleanup, or zero for a no-op.
    #[func]
    fn place(&mut self, owner: GString, number: i64, index: i64) -> i64 {
        let (Some(slot), Some(page)) = (Slot::new(number), Page::new(index)) else {
            return 0;
        };
        self.desktop(owner).place(slot, page).map_or(0, Page::number)
    }

    /// Plan a visit, move-and-follow or send-and-stay operation before dispatching scene callbacks.
    #[func]
    fn navigate(&mut self, owner: GString, index: i64, selected: i64, moving: bool, follow: bool) -> VarDictionary {
        let Some(page) = Page::new(index) else {
            return VarDictionary::new();
        };
        let command = match (moving, Slot::new(selected), follow) {
            (false, _, _) => Navigation::Visit,
            (true, Some(slot), true) => Navigation::Follow(slot),
            (true, Some(slot), false) => Navigation::Send(slot),
            (true, None, _) => return VarDictionary::new(),
        };
        let Some(visit) = self.desktop(owner).navigate(page, command) else {
            return VarDictionary::new();
        };
        vdict! {
            "page" => visit.destination.number(),
            "previous" => visit.previous_layout.map_or(0, Page::number),
            "preferred" => visit.preferred.map_or(-1, Slot::number),
        }
    }

    /// Select a visible client, or return the empty-workspace sentinel.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Array handle")]
    fn focus_target(&mut self, owner: GString, candidates: AnyArray, preferred: i64) -> i64 {
        self.desktop(owner)
            .focus(&Slot::read(&candidates), Slot::new(preferred))
            .map_or(-1, Slot::number)
    }

    /// Compute a cyclic page destination, returning zero when there is nowhere to go.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Array handle")]
    fn cycle(&mut self, owner: GString, candidates: AnyArray, step: i64) -> i64 {
        self.desktop(owner).cycle(&Slot::read(&candidates), step).map_or(0, Page::number)
    }

    /// Return the page used before the last switch on this computer.
    #[func]
    fn previous(&mut self, owner: GString) -> i64 {
        self.desktop(owner).previous.map_or(0, Page::number)
    }
}
