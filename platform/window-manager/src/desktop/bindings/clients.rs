//! Snapshot the host's window list and finish asynchronous launches.
//!
//! The broker can unbind a slot while an application starts. Only the token
//! identifies that launch until a live client can be added to the resume list.

use std::collections::BTreeMap;

use godot::builtin::{AnyArray, GString, VarArray, VarDictionary, vdict};
use godot::meta::ToGodot;
use godot::prelude::godot_api;

use super::{LandsideDesktop, Slot};
use crate::placement::instance;

/// Read optional broker metadata without coercing numbers into process tokens.
pub(super) fn text(info: &VarDictionary, field: &str) -> Option<GString> {
    info.get(field)?.try_to::<GString>().ok()
}

/// Older broker records omit optional booleans.
pub(super) fn flag(info: &VarDictionary, field: &str) -> bool {
    info.get(field).and_then(|value| value.try_to::<bool>().ok()).unwrap_or_default()
}

/// Ignore unassigned slots, which share the empty token.
fn token(info: &VarDictionary) -> Option<GString> {
    text(info, "token").filter(|value| !value.is_empty())
}

/// Physical screen order comes before stable profile order for unattached clients.
#[derive(PartialEq, Eq, PartialOrd, Ord)]
enum Position {
    /// An assigned monitor is always first.
    Bound(Slot),
    /// The random token must never influence the order of profiles in the picker.
    Detached(GString, GString, i64),
}

/// The first launch can complete after its screen has been given to another app.
pub(super) struct Start {
    /// Broker identity retained until the process is live or known to have closed.
    token: GString,
    /// Most recent scene binding requested while starting.
    slot: Slot,
}

impl Start {
    /// A different token on the same slot identifies a different process.
    fn bound(&self, clients: &VarDictionary) -> Option<VarDictionary> {
        let info = clients.get(self.slot.number())?.try_to::<VarDictionary>().ok()?;
        (token(&info).as_ref() == Some(&self.token)).then_some(info)
    }
}

#[godot_api(secondary)]
impl LandsideDesktop {
    /// Include detached clients and exclude picture-in-picture overlays from normal launch targets.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives owned container handles")]
    fn list_windows(windows: AnyArray, clients: VarDictionary) -> VarArray {
        let slots: BTreeMap<_, _> = clients
            .iter_shared()
            .filter_map(|(number, info)| {
                Some((
                    token(&info.try_to::<VarDictionary>().ok()?)?,
                    Slot::new(number.try_to::<i64>().ok()?)?,
                ))
            })
            .collect();
        let mut records: Vec<_> = windows
            .iter_shared()
            .filter_map(|entry| {
                let info = entry.try_to::<VarDictionary>().ok()?;
                let state = text(&info, "state")?;
                if (state != "live" && state != "starting") || flag(&info, "picture") {
                    return None;
                }
                let position = match slots.get(&token(&info)?) {
                    Some(slot) => Position::Bound(*slot),
                    None => Position::Detached(
                        text(&info, "computer").or_else(|| text(&info, "owner")).unwrap_or_default(),
                        text(&info, "kind")?,
                        instance(&info)?,
                    ),
                };
                Some((position, entry))
            })
            .collect();
        records.sort_by(|first, second| first.0.cmp(&second.0));
        records.into_iter().map(|(_, entry)| entry).collect()
    }

    /// Hold a starting process for later. A live observation is ready for focus now.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned dictionary handle")]
    fn track_start(&mut self, identifier: i64, info: VarDictionary) -> bool {
        let (Some(slot), Some(token), Some(state)) = (Slot::new(identifier), token(&info), text(&info, "state")) else {
            return false;
        };
        let pending = &mut self.starts;
        if state == "starting" {
            if let Some(previous) = pending.iter_mut().find(|start| start.token == token) {
                previous.slot = slot;
            } else {
                pending.push(Start { token, slot });
            }
        } else {
            pending.retain(|start| start.token != token);
        }
        state == "live"
    }

    /// The usual poll avoids fetching and sorting a second host window list.
    #[func]
    fn has_starts(&self) -> bool {
        !self.starts.is_empty()
    }

    /// Only launches displaced from their original screen need a broker enumeration.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned dictionary handle")]
    fn needs_windows(&self, clients: VarDictionary) -> bool {
        self.starts.iter().any(|start| start.bound(&clients).is_none())
    }

    /// Failed enumerations leave detached launches pending. Only a still-bound
    /// foreground launch can replace the resume target of the current desktop.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives owned container handles")]
    fn finish_starts(&mut self, clients: VarDictionary, windows: AnyArray, reliable: bool, active: i64) -> VarArray {
        let detached: BTreeMap<_, _> = windows
            .iter_shared()
            .filter_map(|entry| {
                let info = entry.try_to::<VarDictionary>().ok()?;
                Some((token(&info)?, info))
            })
            .collect();
        let mut ready = VarArray::new();
        self.starts.retain(|start| {
            let current = start.bound(&clients);
            let focused = current.is_some() && start.slot.number() == active;
            let Some(info) = current.as_ref().or_else(|| detached.get(&start.token)) else {
                return !reliable;
            };
            if let Some(state) = text(info, "state") {
                if state == "starting" {
                    return true;
                }
                if state == "live" {
                    ready.push(&vdict! { "window" => info, "focus" => focused }.to_variant());
                }
            }
            false
        });
        ready
    }
}
