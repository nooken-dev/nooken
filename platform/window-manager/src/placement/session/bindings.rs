//! Conversion between validated Rust profiles and the existing computer save records.

use std::collections::BTreeSet;

use godot::builtin::{AnyArray, GString, VarArray, VarDictionary, vdict};
use godot::meta::ToGodot;
use godot::prelude::{Gd, GodotClass, godot_api};

use super::super::bindings::{instance, integer};
use super::{CloseStatus, Observation, Page, Profile, Resume, Sessions, Target, Window};

/// Host identifiers are nonempty strings. Display labels may change between sessions.
fn identifier(info: &VarDictionary, field: &str) -> Option<String> {
    info.get(field)?.try_to::<String>().ok().filter(|value| !value.is_empty())
}

/// Missing optional flags in older saves default to false.
fn flag(info: &VarDictionary, field: &str) -> bool {
    info.get(field).and_then(|value| value.try_to::<bool>().ok()).unwrap_or_default()
}

/// Match profiles by registry kind and instance only.
fn profile(info: &VarDictionary) -> Option<Profile> {
    Profile::new(identifier(info, "kind")?, instance(info)?)
}

/// Accept only numbered workspaces supported by the live desktop.
fn page(info: &VarDictionary) -> Option<Page> {
    Page::new(integer(&info.get("workspace")?)?)
}

/// Invalid records cannot launch applications. Preserve the first occurrence in saved order.
fn saved(records: &VarDictionary, owner: &str) -> Option<Vec<Window>> {
    let record = records.get(owner)?.try_to::<VarDictionary>().ok()?;
    let Some(entries) = record.get("open_windows") else {
        return Some(Vec::new());
    };
    let entries = entries.try_to::<AnyArray>().ok()?;
    let mut included = BTreeSet::new();
    let windows = entries.iter_shared().filter_map(|value| {
        let item = value.try_to::<VarDictionary>().ok()?;
        let profile = profile(&item)?;
        if !included.insert(profile.clone()) {
            return None;
        }
        Some(Window {
            profile,
            workspace: page(&item),
            minimized: flag(&item, "minimized"),
        })
    });
    Some(windows.collect())
}

/// No transient host identifier is ever written into a profile.
fn encode(window: &Window) -> VarDictionary {
    let mut record = vdict! {
        "kind" => window.profile.kind.as_str(),
        "instance" => window.profile.instance,
        "minimized" => window.minimized,
    };
    if let Some(workspace) = window.workspace {
        record.set("workspace", workspace.number());
    }
    record
}

/// Accept live restorable windows only. The scene supplies registry and computer availability.
fn observe(entry: &VarDictionary) -> Option<Observation> {
    if !flag(entry, "installed") || !flag(entry, "scoped") {
        return None;
    }
    let info = entry.get("window")?.try_to::<VarDictionary>().ok()?;
    if identifier(&info, "state")? != "live" || flag(&info, "picture") {
        return None;
    }
    Some(Observation {
        owner: identifier(&info, "computer")?,
        window: Window {
            profile: profile(&info)?,
            workspace: Some(page(entry).unwrap_or(Page::FIRST)),
            minimized: flag(&info, "suspended"),
        },
        extra: info.contains_key("opener"),
        focused: flag(entry, "focused"),
    })
}

/// A separate plan allows launch callbacks to query saved profiles or capture a new list.
#[derive(GodotClass)]
#[class(no_init, base = RefCounted)]
struct LandsideWindowResume {
    /// Private to this resume invocation and released after its final focus decision.
    plan: Resume,
}

#[godot_api]
impl LandsideWindowResume {
    /// Launch exact instances in the background without activating their pages individually.
    #[func]
    fn next_launch(&mut self) -> VarDictionary {
        let Some(window) = self.plan.next_launch() else {
            return VarDictionary::new();
        };
        let mut command = encode(window);
        command.set("background", true);
        command
    }

    /// Record acceptance only after the host returns a successful result.
    #[func]
    fn launched(&mut self) {
        self.plan.launched();
    }

    /// The caller supplies the current computer's fresh, ordered host list.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Array handle")]
    fn focus_target(&self, available: AnyArray) -> GString {
        let targets: Vec<Target> = available
            .iter_shared()
            .filter_map(|value| {
                let info = value.try_to::<VarDictionary>().ok()?;
                Some(Target {
                    profile: profile(&info)?,
                    token: identifier(&info, "token")?,
                    extra: info.contains_key("opener"),
                })
            })
            .collect();
        self.plan.focus_target(&targets).map_or_else(GString::default, GString::from)
    }
}

/// Live session history shared by capture, resume and save-and-close commands.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct LandsideWindowSession {
    /// Tracks only prior observations and outstanding close requests.
    state: Sessions,
}

#[godot_api]
impl LandsideWindowSession {
    /// Check the exact application profile for browser session restoration.
    #[func]
    #[expect(
        clippy::needless_pass_by_value,
        reason = "Godot #[func] receives owned Dictionary and String handles"
    )]
    fn saved_app(records: VarDictionary, owner: GString, kind: GString, instance: i64) -> bool {
        saved(&records, &owner.to_string()).is_some_and(|windows| {
            windows
                .iter()
                .any(|window| window.profile.instance == instance && kind == window.profile.kind.as_str())
        })
    }

    /// Compute the minimal set of per-owner list updates from a successful host snapshot.
    #[func]
    #[expect(
        clippy::needless_pass_by_value,
        reason = "Godot #[func] receives owned Array and Dictionary handles"
    )]
    fn capture(&mut self, observations: AnyArray, records: VarDictionary) -> VarDictionary {
        let live = observations
            .iter_shared()
            .filter_map(|value| observe(&value.try_to::<VarDictionary>().ok()?));
        let changes = self.state.capture(live, |owner| saved(&records, owner));
        let mut updates = VarDictionary::new();
        for (owner, windows) in changes {
            let values: VarArray = windows.iter().map(|window| encode(window).to_variant()).collect();
            updates.set(owner.as_str(), &values);
        }
        updates
    }

    /// Snapshot saved identities before launching. Startup side effects cannot mutate this plan.
    #[func]
    #[expect(
        clippy::needless_pass_by_value,
        reason = "Godot #[func] receives owned Dictionary and String handles"
    )]
    fn resume(records: VarDictionary, owner: GString) -> Gd<LandsideWindowResume> {
        let windows = saved(&records, &owner.to_string()).unwrap_or_default();
        Gd::from_object(LandsideWindowResume {
            plan: Resume::new(windows),
        })
    }

    /// Reject the entire request if any owner is invalid.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Array handle")]
    fn begin_close(&mut self, owners: AnyArray, now: i64) -> i64 {
        owners
            .iter_shared()
            .map(|value| value.try_to::<String>().ok())
            .collect::<Option<BTreeSet<_>>>()
            .and_then(|owners| self.state.begin_close(owners, now))
            .unwrap_or_default()
    }

    /// Give the scene either a bounded timer interval or a terminal result.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Array handle")]
    fn poll_close(&mut self, ticket: i64, now: i64, accepted: bool, reliable: bool, active: AnyArray) -> VarDictionary {
        let owners = reliable.then(|| {
            active
                .iter_shared()
                .filter_map(|value| {
                    let info = value.try_to::<VarDictionary>().ok()?;
                    identifier(&info, "computer")
                })
                .collect()
        });
        match self.state.poll_close(ticket, now, accepted, owners.as_ref()) {
            CloseStatus::Wait(interval) => vdict! { "wait" => interval.as_secs_f64() },
            CloseStatus::Finished(stopped) => vdict! { "stopped" => stopped },
        }
    }
}
