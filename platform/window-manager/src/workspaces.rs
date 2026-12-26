//! Per-computer desktops and the lifecycle of native windows attached to them.
//!
//! A slot identifies a live connection. Changing pages moves its presentation,
//! leaving the process, application profile and owning computer untouched.

use std::collections::{BTreeMap, BTreeSet};

use super::geometry::Slot;

mod bindings;
mod windows;

#[cfg(test)]
mod tests;

/// One of the ten destinations addressable by a number shortcut.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub(super) struct Page(u8);

impl Page {
    /// New computers and windows without a saved placement start here.
    pub(super) const FIRST: Self = Self(1);

    /// Validate numbers arriving from saved profiles and commands.
    pub(super) fn new(number: i64) -> Option<Self> {
        let number = u8::try_from(number).ok()?;
        (1..=10).contains(&number).then_some(Self(number))
    }

    /// Wrap across the occupied workspaces on the current output, including a selected empty one.
    pub(super) fn cycle(self, pages: &BTreeSet<Self>, step: i64) -> Option<Self> {
        if pages.len() < 2 {
            return None;
        }
        let count = i64::try_from(pages.len()).ok()?;
        let position = pages.iter().position(|page| *page == self)?;
        let target = (i64::try_from(position).ok()? + step.rem_euclid(count)) % count;
        pages.iter().nth(usize::try_from(target).ok()?).copied()
    }

    /// Return the one-based number used by the dock and profile format.
    pub(super) fn number(self) -> i64 {
        i64::from(self.0)
    }
}

/// The page can disappear when empty. Its name lives separately in the player's settings.
#[derive(Default)]
struct History {
    /// Preferred focus if the window still belongs to this page and is visible.
    focused: Option<Slot>,
    /// One-shot maximize restoration when the player returns to a desktop.
    maximized: Option<Slot>,
}

impl History {
    /// Remove references before a slot is moved or reused.
    fn forget(&mut self, slot: Slot) {
        if self.focused == Some(slot) {
            self.focused = None;
        }
        if self.maximized == Some(slot) {
            self.maximized = None;
        }
    }
}

/// Requested behavior when a workspace key is pressed.
#[derive(Clone, Copy)]
enum Navigation {
    /// Visit a page without moving the selected client.
    Visit,
    /// Bring the focused client and activate the destination.
    Follow(Slot),
    /// Send the focused client away and keep the current page open.
    Send(Slot),
}

/// Scene changes to apply after a successful navigation command.
#[derive(Debug, PartialEq, Eq)]
struct Visit {
    /// Page to select, including an empty current page after a send.
    destination: Page,
    /// Layout from which the moved window must be detached.
    previous_layout: Option<Page>,
    /// A followed window takes precedence over the destination's remembered focus.
    preferred: Option<Slot>,
}

/// Placement and navigation for one computer, independent of its display or profile name.
struct Desktop {
    /// Currently selected page, even when it has no windows.
    current: Page,
    /// Destination of the previous-workspace shortcut.
    previous: Option<Page>,
    /// Assignment of every connected slot, including minimized windows.
    locations: BTreeMap<Slot, Page>,
    /// Only visited pages have layouts and focus records to retire.
    history: BTreeMap<Page, History>,
}

impl Default for Desktop {
    fn default() -> Self {
        Self {
            current: Page::FIRST,
            previous: None,
            locations: BTreeMap::new(),
            history: BTreeMap::from([(Page::FIRST, History::default())]),
        }
    }
}

impl Desktop {
    /// Querying an unbound slot must not change where it will open.
    fn page(&self, slot: Slot) -> Page {
        self.locations.get(&slot).copied().unwrap_or(Page::FIRST)
    }

    /// Keep the scene's stacking order after filtering out other workspaces.
    fn members(&self, candidates: &[Slot]) -> impl Iterator<Item = Slot> {
        candidates.iter().copied().filter(|slot| self.page(*slot) == self.current)
    }

    /// The dock shows occupied workspaces. Keyboard navigation also includes the active page.
    fn visible(&self, candidates: &[Slot], include_current: bool) -> BTreeSet<Page> {
        let occupied = candidates.iter().map(|slot| self.page(*slot));
        occupied.chain(include_current.then_some(self.current)).collect()
    }

    /// Release each unused layout once while preserving the active empty page.
    fn prune(&mut self, occupied: &[Page]) -> Vec<Page> {
        let mut discarded = Vec::new();
        self.history.retain(|page, _| {
            let keep = *page == self.current || occupied.contains(page);
            if !keep {
                discarded.push(*page);
            }
            keep
        });
        discarded
    }

    /// Switch without overwriting the previous destination on repeated selection.
    fn select(&mut self, page: Page) -> bool {
        if self.current == page {
            return false;
        }
        self.previous = Some(self.current);
        self.current = page;
        self.history.entry(page).or_default();
        true
    }

    /// Record focus before the scene switches. Unbound app launches join the current workspace.
    fn reveal(&mut self, slot: Slot) -> Page {
        let page = *self.locations.entry(slot).or_insert(self.current);
        self.history.entry(page).or_default().focused = Some(slot);
        page
    }

    /// Record a normal maximized window only if it still belongs to this page.
    fn remember_maximized(&mut self, slot: Slot, fullscreen: Option<Slot>, compact: bool, hidden: bool) {
        if fullscreen.is_none() && !compact && !hidden && self.page(slot) == self.current {
            self.history.entry(self.current).or_default().maximized = Some(slot);
        }
    }

    /// An explicit focus change consumes restoration even when the chosen window differs.
    fn restore_maximized(&mut self, selected: Option<Slot>) -> bool {
        let saved = self.history.get_mut(&self.current).and_then(|page| page.maximized.take());
        saved.is_some() && saved == selected
    }

    /// Move only one computer's assignment, returning the previous layout when it changed.
    fn place(&mut self, slot: Slot, destination: Page) -> Option<Page> {
        let before = self.locations.insert(slot, destination).unwrap_or(Page::FIRST);
        if before == destination {
            return None;
        }
        if let Some(history) = self.history.get_mut(&before) {
            history.forget(slot);
        }
        Some(before)
    }

    /// Decide the page and focus together. An invalid move leaves the current selection untouched.
    fn navigate(&mut self, target: Page, command: Navigation) -> Option<Visit> {
        let previous_layout = match command {
            Navigation::Visit => None,
            Navigation::Follow(slot) | Navigation::Send(slot) => Some(self.place(slot, target)?),
        };
        let destination = if matches!(command, Navigation::Send(_)) {
            self.current
        } else {
            target
        };
        let preferred = match command {
            Navigation::Follow(slot) => Some(slot),
            Navigation::Visit | Navigation::Send(_) => None,
        };
        Some(Visit {
            destination,
            previous_layout,
            preferred,
        })
    }

    /// Resolve focus against the latest eligible slots after the scene has switched.
    fn focus(&self, candidates: &[Slot], preferred: Option<Slot>) -> Option<Slot> {
        let remembered = self.history.get(&self.current).and_then(|history| history.focused);
        let eligible = |slot: &Slot| self.page(*slot) == self.current && candidates.contains(slot);
        preferred
            .filter(eligible)
            .or_else(|| remembered.filter(eligible))
            .or_else(|| self.members(candidates).next())
    }

    /// Wrap in either direction without stepping through unoccupied inactive pages.
    fn cycle(&self, candidates: &[Slot], step: i64) -> Option<Page> {
        self.current.cycle(&self.visible(candidates, true), step)
    }

    /// Remove a slot from all page-local state before the next application can reuse it.
    fn forget(&mut self, slot: Slot) {
        self.locations.remove(&slot);
        for history in self.history.values_mut() {
            history.forget(slot);
        }
    }
}

/// Computer identifiers are opaque. A saved placement may refer to a different computer.
#[derive(Default)]
struct Workspaces<Owner> {
    /// Independent histories keyed by the stable computer owner identifier.
    desktops: BTreeMap<Owner, Desktop>,
}

impl<Owner: Ord> Workspaces<Owner> {
    /// Attach an application to the page active on its own computer.
    fn bind(&mut self, owner: Owner, slot: Slot) {
        self.forget(slot);
        let desktop = self.desktops.entry(owner).or_default();
        desktop.locations.insert(slot, desktop.current);
    }

    /// A process slot can have independent saved positions for multiple computers.
    fn forget(&mut self, slot: Slot) {
        for desktop in self.desktops.values_mut() {
            desktop.forget(slot);
        }
    }
}
