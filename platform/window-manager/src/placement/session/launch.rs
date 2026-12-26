//! Resolve the destination of one application launch within a single computer.
//!
//! Process tokens identify current toplevels. Only the application and instance
//! survive a restart. An explicit restore must never select a different profile.

use std::collections::BTreeMap;

use super::Profile;

/// A command without payload can be satisfied by focusing the existing window.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Intent {
    /// Activate the existing profile or start it when absent.
    Activate,
    /// Forward a URL, file or new-window request even if the process already exists.
    Deliver,
    /// Allocate an unused profile from the requested instance onward.
    Separate,
}

/// All dispositions use the same representative for the currently running process.
#[derive(Debug, Eq, PartialEq)]
pub(super) enum Launch {
    /// No broker request is necessary.
    Focus(String),
    /// Run the broker in an existing profile and keep its current slot.
    Forward(String, i64),
    /// Start a previously unused or stopped profile.
    Start(i64),
}

/// Live root windows take precedence over children sharing the same instance.
#[derive(Default)]
pub(super) struct Running(BTreeMap<i64, String>);

impl Running {
    /// The first surviving child can represent a profile after its root has closed.
    pub(super) fn observe(&mut self, instance: i64, token: String, child: bool) {
        if child {
            self.0.entry(instance).or_insert(token);
        } else {
            self.0.insert(instance, token);
        }
    }

    /// Resolve an exact restore or prefer the most recently used live instance.
    /// A new profile never wraps around to a previously used instance on overflow.
    pub(super) fn resolve(&self, intent: Intent, requested: Option<i64>, recent: impl Iterator<Item = Profile>) -> Option<Launch> {
        if intent == Intent::Separate {
            let mut vacant = requested.unwrap_or_default();
            for (&occupied, _) in self.0.range(vacant..) {
                if occupied != vacant {
                    break;
                }
                vacant = occupied.checked_add(1)?;
            }
            return Some(Launch::Start(vacant));
        }

        let instance = requested.unwrap_or_else(|| {
            let mut last = None;
            for profile in recent {
                last.get_or_insert(profile.instance);
                if self.0.contains_key(&profile.instance) {
                    return profile.instance;
                }
            }
            self.0.keys().next().copied().or(last).unwrap_or_default()
        });
        Some(match self.0.get(&instance) {
            None => Launch::Start(instance),
            Some(token) if intent == Intent::Activate => Launch::Focus(token.clone()),
            Some(token) => Launch::Forward(token.clone(), instance),
        })
    }
}
