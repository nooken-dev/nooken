//! Per-computer capture, exact-profile resume and asynchronous save-and-close.

use std::collections::{BTreeMap, BTreeSet, VecDeque};
use std::time::Duration;

use super::Page;

mod bindings;
mod launch;

#[cfg(test)]
mod tests;

/// The application registry resolves the kind. Instances distinguish profiles of the same application.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
struct Profile {
    /// Stable registry identifier, independent of a localized title.
    kind: String,
    /// Zero-based profile within its computer and application.
    instance: i64,
}

impl Profile {
    /// Reject launch sentinels and blank identifiers before comparing saved and live windows.
    fn new(kind: String, instance: i64) -> Option<Self> {
        (!kind.is_empty() && instance >= 0).then_some(Self { kind, instance })
    }
}

/// One durable record. Older records without a workspace use the active page at launch.
#[derive(Clone, Debug, PartialEq, Eq)]
struct Window {
    /// Launch identity, never a transient screen slot or compositor token.
    profile: Profile,
    /// A validated saved workspace, when known.
    workspace: Option<Page>,
    /// Reopen in the background with the original minimized state.
    minimized: bool,
}

/// One live toplevel observed during a successful host enumeration.
struct Observation {
    /// Persistent physical computer identity.
    owner: String,
    /// Restorable metadata of this window.
    window: Window,
    /// Prefer the original window's geometry to extra toplevels sharing its profile.
    extra: bool,
    /// A focused child promotes the entire application profile.
    focused: bool,
}

/// A single enumeration grouped by owner, retaining the compositor's presentation order.
#[derive(Default)]
struct Current {
    /// One representative window per profile.
    windows: Vec<Window>,
    /// Most recently focused profile for the first resume attempt.
    front: Option<Profile>,
}

impl Current {
    /// Additional toplevels stand in for their original only after it has disappeared.
    fn observe(&mut self, observation: Observation) {
        let window = observation.window;
        if observation.focused {
            self.front = Some(window.profile.clone());
        }
        if let Some(existing) = self.windows.iter_mut().find(|entry| entry.profile == window.profile) {
            if !observation.extra {
                *existing = window;
            }
        } else {
            self.windows.push(window);
        }
    }

    /// Keep unlaunched records. Only a profile observed live and then absent counts as closed.
    fn reconcile(self, saved: &[Window], previous: Option<&BTreeSet<Profile>>) -> Vec<Window> {
        let mut pending = self.windows;
        let mut merged = Vec::with_capacity(saved.len().max(pending.len()));
        for record in saved {
            if let Some(index) = pending.iter().position(|window| window.profile == record.profile) {
                merged.push(pending.remove(index));
            } else if previous.is_none_or(|observed| !observed.contains(&record.profile)) {
                merged.push(record.clone());
            }
        }
        merged.extend(pending);
        if let Some(front) = self.front
            && let Some(index) = merged.iter().position(|window| window.profile == front)
        {
            merged[..=index].rotate_right(1);
        }
        merged
    }
}

/// One outstanding request owns its original membership until the host confirms or times out.
struct Closing {
    /// Do not rewrite any of these lists as their windows disappear.
    owners: BTreeSet<String>,
    /// Start time in monotonic milliseconds.
    started: i64,
}

/// Result of one host close observation. Only waiting needs another scene timer.
#[derive(Debug, PartialEq, Eq)]
enum CloseStatus {
    /// Poll again after this interval, bounded by the remaining deadline.
    Wait(Duration),
    /// Acknowledged closure, or failure due to a host error or timeout.
    Finished(bool),
}

impl Closing {
    /// Polling is deliberately slower than the display cycle, independent of frame rate.
    const INTERVAL: Duration = Duration::from_millis(80);

    /// A non-responsive client cannot block the game's exit indefinitely.
    const TIMEOUT: Duration = Duration::from_secs(5);

    /// Failed enumeration is unknown. It cannot stand in for a successful empty observation.
    fn status(&self, now: i64, accepted: bool, active: Option<&BTreeSet<String>>) -> CloseStatus {
        if !accepted || now < self.started {
            return CloseStatus::Finished(false);
        }
        if active.is_some_and(|owners| owners.is_disjoint(&self.owners)) {
            return CloseStatus::Finished(true);
        }
        let elapsed = Duration::from_millis(now.abs_diff(self.started));
        let remaining = Self::TIMEOUT.saturating_sub(elapsed);
        if remaining.is_zero() {
            CloseStatus::Finished(false)
        } else {
            CloseStatus::Wait(Self::INTERVAL.min(remaining))
        }
    }
}

/// Session-local evidence of past observations and pending close operations.
#[derive(Default)]
struct Sessions {
    /// Only identities are retained. The save remains the sole source of persisted positions.
    seen: BTreeMap<String, BTreeSet<Profile>>,
    /// Separate tickets prevent one callback from releasing another request's protection.
    closing: BTreeMap<i64, Closing>,
    /// Monotonic ticket counter. Zero is reserved for an invalid request.
    next_ticket: i64,
}

impl Sessions {
    /// Return changed lists only, leaving the database untouched until the scene applies them.
    fn capture(
        &mut self,
        observations: impl IntoIterator<Item = Observation>,
        mut read: impl FnMut(&str) -> Option<Vec<Window>>,
    ) -> BTreeMap<String, Vec<Window>> {
        let mut current: BTreeMap<String, Current> = self.seen.keys().map(|owner| (owner.clone(), Current::default())).collect();
        for observation in observations {
            current.entry(observation.owner.clone()).or_default().observe(observation);
        }
        let mut changes = BTreeMap::new();
        for (owner, live) in current {
            if self.closing.values().any(|request| request.owners.contains(&owner)) {
                continue;
            }
            let previous = self.seen.remove(&owner);
            let Some(saved) = read(&owner) else {
                continue;
            };
            if !live.windows.is_empty() {
                self.seen
                    .insert(owner.clone(), live.windows.iter().map(|window| window.profile.clone()).collect());
            }
            let windows = live.reconcile(&saved, previous.as_ref());
            if windows != saved {
                changes.insert(owner, windows);
            }
        }
        changes
    }

    /// Begin a close transaction for physical computers. The shared desktop has an empty identity.
    fn begin_close(&mut self, owners: BTreeSet<String>, now: i64) -> Option<i64> {
        if owners.is_empty() || owners.iter().any(String::is_empty) {
            return None;
        }
        self.next_ticket = self.next_ticket.checked_add(1)?;
        self.closing.insert(self.next_ticket, Closing { owners, started: now });
        Some(self.next_ticket)
    }

    /// End a request exactly once. A late callback must not affect a newer transaction.
    fn poll_close(&mut self, ticket: i64, now: i64, accepted: bool, active: Option<&BTreeSet<String>>) -> CloseStatus {
        let Some(request) = self.closing.get(&ticket) else {
            return CloseStatus::Finished(false);
        };
        let status = request.status(now, accepted, active);
        if matches!(status, CloseStatus::Finished(_)) {
            for owner in &request.owners {
                self.seen.remove(owner);
            }
            self.closing.remove(&ticket);
        }
        status
    }
}

/// A live client eligible to receive focus after a successful resume launch.
struct Target {
    /// Exact profile that produced this window.
    profile: Profile,
    /// Host token resolved from the fresh enumeration.
    token: String,
    /// Prefer the main window to its auxiliary toplevels.
    extra: bool,
}

/// One synchronous resume operation. Launch callbacks can reenter session capture safely.
struct Resume {
    /// Saved order with duplicate profiles removed before launching.
    remaining: VecDeque<Window>,
    /// The candidate currently being dispatched to the host.
    pending: Option<Window>,
    /// Only successfully launched profiles may receive focus.
    launched: Vec<Profile>,
}

impl Resume {
    /// Every call receives its own plan so nested callbacks cannot overwrite active progress.
    fn new(saved: Vec<Window>) -> Self {
        Self {
            remaining: saved.into(),
            pending: None,
            launched: Vec::new(),
        }
    }

    /// A failed launch is skipped when advancing, without modifying the save.
    fn next_launch(&mut self) -> Option<&Window> {
        self.pending = self.remaining.pop_front();
        self.pending.as_ref()
    }

    /// Mark the current attempt successful, at most once.
    fn launched(&mut self) {
        if let Some(window) = self.pending.take() {
            self.launched.push(window.profile);
        }
    }

    /// Match successful launches in saved order against the final list of available windows.
    fn focus_target<'snapshot>(&self, available: &'snapshot [Target]) -> Option<&'snapshot str> {
        self.launched.iter().find_map(|profile| {
            available
                .iter()
                .filter(|window| window.profile == *profile)
                .min_by_key(|window| window.extra)
                .map(|window| window.token.as_str())
        })
    }
}
