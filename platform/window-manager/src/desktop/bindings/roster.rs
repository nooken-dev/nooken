//! Connection order, per-computer preferences and the dock's change detector.

use godot::builtin::{Array, Dictionary, GString, VarDictionary};
use godot::prelude::godot_api;

use super::clients::{flag, text};
use super::{LandsideDesktop, Slot, number};
use crate::desktop::{available, preferred};

/// A typed snapshot prevents collisions between adjacent user-provided title and token strings.
#[derive(PartialEq)]
struct Entry {
    /// Connected physical monitor.
    identifier: i64,
    /// Process lifetime as seen by the launch broker.
    token: GString,
    /// A suspended window remains part of its desktop.
    suspended: bool,
    /// Current caption for the dock and resume list.
    title: GString,
    /// Presentation role can change without a title change.
    kind: GString,
}

/// Compare consecutive polls in place. Unchanged polls perform no string formatting.
#[derive(Default)]
pub(super) struct Membership {
    /// Ordered clients retained between consecutive queries.
    entries: Vec<Entry>,
    /// Index of the next live entry expected during this pass.
    index: usize,
    /// The catalog can change even while every client stays resident.
    revision: Option<i64>,
    /// Any earlier entry already requires a dock refresh.
    changed: bool,
}

impl Membership {
    /// Compare and overwrite a single entry, retaining the buffer across passes.
    fn observe(&mut self, entry: Entry) {
        if let Some(previous) = self.entries.get_mut(self.index) {
            if *previous != entry {
                *previous = entry;
                self.changed = true;
            }
        } else {
            self.entries.push(entry);
            self.changed = true;
        }
        self.index += 1;
    }

    /// Retire surplus records when a previously observed window disappears.
    fn finish(&mut self, revision: i64) -> bool {
        let changed = self.changed || self.index != self.entries.len() || self.revision != Some(revision);
        self.entries.truncate(self.index);
        self.index = 0;
        self.changed = false;
        self.revision = Some(revision);
        changed
    }
}

/// Only nonnegative connected monitor numbers can participate in focus and allocation.
fn members(input: &Array<i64>) -> Vec<Slot> {
    input.iter_shared().filter_map(Slot::new).collect()
}

#[godot_api(secondary)]
impl LandsideDesktop {
    /// Shared order is changed in place by grid swap commands.
    #[func]
    fn ordering(&self) -> Array<i64> {
        self.order.clone()
    }

    /// Expose previous focus to session persistence and desktop shortcuts.
    #[func]
    fn focus_history(&self) -> Dictionary<GString, i64> {
        self.front.clone()
    }

    /// A background workspace query must not reorder already mapped clients.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives owned handles")]
    fn ordered(&mut self, candidates: Array<i64>) -> Array<i64> {
        for identifier in candidates.iter_shared() {
            if identifier >= 0 && !self.order.contains(identifier) {
                self.order.push(identifier);
            }
        }
        self.order
            .iter_shared()
            .filter(|identifier| candidates.contains(*identifier))
            .collect()
    }

    /// Select a requested visible client, then the previous focus, then the first member.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives owned handles")]
    fn choose(&self, owner: GString, candidates: Array<i64>, requested: i64) -> i64 {
        let preferences = [Some(requested), self.front.get(&owner)]
            .into_iter()
            .flatten()
            .filter_map(Slot::new);
        number(preferred(&members(&candidates), preferences))
    }

    /// Prefer a surviving parent, then an adjacent column, then the frontmost survivor.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives owned handles")]
    fn restore_focus(candidates: Array<i64>, parent: i64, neighbor: i64, stack: Array<i64>) -> i64 {
        let mut stack = members(&stack);
        stack.reverse();
        let choices = [parent, neighbor].into_iter().filter_map(Slot::new).chain(stack);
        number(preferred(&members(&candidates), choices))
    }

    /// Choose a slot before asking the world to create another physical screen.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives owned handles")]
    fn free_screen(empty: Array<i64>, local: Array<i64>, requested: i64, pending: i64) -> i64 {
        number(available(
            &members(&empty),
            &members(&local),
            Slot::new(requested),
            Slot::new(pending),
        ))
    }

    /// Record focus only after the host has accepted this computer's live client.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives owned handles")]
    fn remember(&mut self, owner: GString, identifier: i64) {
        if identifier >= 0 {
            self.front.set(&owner, identifier);
        }
    }

    /// True when a reused scene node must discard resources from an earlier process.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives owned handles")]
    fn bind_client(&mut self, identifier: i64, token: GString) -> bool {
        self.tokens.insert(identifier, &token).is_none_or(|existing| existing != token)
    }

    /// A companion monitor keeps the process but owns its own placement.
    #[func]
    fn detach(&mut self, identifier: i64) {
        self.tokens.remove(identifier);
        self.restore(identifier);
    }

    /// Retire references before a physical screen can be reused by a different process.
    #[func]
    fn forget(&mut self, identifier: i64) {
        self.detach(identifier);
        self.order.erase(identifier);
        let removed: Vec<_> = self
            .front
            .iter_shared()
            .filter_map(|(owner, current)| (current == identifier).then_some(owner))
            .collect();
        for owner in removed {
            self.front.remove(&owner);
        }
    }

    /// Inspect all clients in a single crossing. Only changes that require
    /// scene or broker effects are returned to Godot. Pictures have no dock row.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives owned dictionary handles")]
    fn poll_clients(&mut self, clients: VarDictionary, pictures: VarDictionary) -> VarDictionary {
        let mut effects = VarDictionary::new();
        for (key, entry) in clients.iter_shared() {
            let Some(slot) = key.try_to::<i64>().ok().and_then(Slot::new) else {
                continue;
            };
            let Ok(info) = entry.try_to::<VarDictionary>() else { continue };
            let identifier = slot.number();
            let picture = pictures.contains_key(identifier);
            if text(&info, "state").is_some_and(|state| state == "closed" || state == "error") {
                effects.set(identifier, if picture { "forget_picture" } else { "remove" });
                continue;
            }
            if picture {
                continue;
            }
            let suspended = flag(&info, "suspended");
            let minimized = flag(&info, "minimized");
            if minimized && !suspended {
                effects.set(identifier, "minimize");
            }
            self.membership.observe(Entry {
                identifier,
                token: text(&info, "token").unwrap_or_default(),
                suspended: suspended || minimized,
                title: text(&info, "title").unwrap_or_default(),
                kind: text(&info, "app_kind").or_else(|| text(&info, "kind")).unwrap_or_default(),
            });
        }
        effects
    }

    /// Only the end of a complete poll can detect removal of the last client.
    #[func]
    fn changed(&mut self, revision: i64) -> bool {
        self.membership.finish(revision)
    }
}
