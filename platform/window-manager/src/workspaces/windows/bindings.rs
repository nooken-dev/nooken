//! Godot feed snapshots and dispatch of native toplevel commands.

use godot::builtin::{AnyArray, GString, Rect2, Transform3D, VarDictionary, Vector2, real, vdict};
use godot::prelude::{GodotClass, godot_api};

use super::{Arrival, Client, Clients, Floating, Interaction, Kind, NativeWindows, Release, Slot, Visibility};

/// Read a stable, non-empty host identifier. Empty strings must never link two unrelated windows.
fn identifier(info: &VarDictionary, key: &str) -> Option<GString> {
    let value = info.get(key)?.try_to::<GString>().ok()?;
    (!value.is_empty()).then_some(value)
}

/// Missing optional bridge flags default to false.
fn flag(info: &VarDictionary, key: &str) -> bool {
    info.get(key).and_then(|value| value.try_to::<bool>().ok()).unwrap_or_default()
}

/// Take a transient, ordered snapshot. The feed retains sole ownership of live connection data.
fn snapshot(clients: &VarDictionary) -> Clients<GString> {
    let entries = clients.iter_shared().filter_map(|(number, entry)| {
        let slot = Slot::new(number.try_to::<i64>().ok()?)?;
        let info = entry.try_to::<VarDictionary>().ok()?;
        let visibility = match identifier(&info, "state") {
            Some(state) if state == "live" || state == "starting" => {
                if flag(&info, "suspended") || flag(&info, "minimized") {
                    Visibility::Suspended
                } else {
                    Visibility::Visible
                }
            }
            _ => Visibility::Ended,
        };
        Some(Client {
            slot,
            token: identifier(&info, "token")?,
            opener: identifier(&info, "opener"),
            modal_parent: if flag(&info, "modal") { identifier(&info, "parent") } else { None },
            visibility,
        })
    });
    Clients(entries.collect())
}

/// A scene interaction that holds keyboard or pointer focus takes precedence over any new client.
fn interaction(context: &VarDictionary) -> Interaction {
    if flag(context, "held") || flag(context, "editing") || flag(context, "choosing") {
        return Interaction::Busy;
    }
    if flag(context, "using")
        && !flag(context, "overlay")
        && let Some(selected) = context
            .get("selected")
            .and_then(|value| value.try_to::<i64>().ok())
            .and_then(Slot::new)
    {
        return Interaction::Using(selected);
    }
    Interaction::Background
}

/// Native window queue and drop state for this gameplay session.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct LandsideNativeWindows {
    /// Use shared Godot strings for identifiers, retaining no mutable dictionaries between calls.
    state: NativeWindows<GString>,
}

#[godot_api]
impl LandsideNativeWindows {
    /// Queue only additional toplevels with a valid host token and opener.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Array handle")]
    fn arrive(&mut self, windows: AnyArray) {
        for arrival in windows.iter_shared().filter_map(|window| {
            let info = window.try_to::<VarDictionary>().ok()?;
            let kind = if info.contains_key("parent") {
                Kind::Transient
            } else if flag(&info, "picture") {
                Kind::Picture
            } else {
                Kind::Regular
            };
            Some(Arrival {
                token: identifier(&info, "token")?,
                opener: identifier(&info, "opener")?,
                kind,
            })
        }) {
            self.state.arrive(arrival);
        }
    }

    /// Avoid polling scene interaction state and feed metadata while idle.
    #[func]
    fn has_pending(&self) -> bool {
        !self.state.pending.is_empty()
    }

    /// Peek at the next eligible window, resolving its opener at the time of binding.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives owned Dictionary handles")]
    fn next_window(&mut self, clients: VarDictionary, context: VarDictionary) -> VarDictionary {
        let interaction = interaction(&context);
        if matches!(interaction, Interaction::Busy) {
            return VarDictionary::new();
        }
        let Some(placement) = self
            .state
            .next_window(&snapshot(&clients), interaction, flag(&context, "companions"))
        else {
            return VarDictionary::new();
        };
        vdict! {
            "token" => placement.token,
            "origin" => placement.origin.map_or(-1, Slot::number),
            "focus" => placement.focus,
            "transient" => placement.kind == Kind::Transient,
            "picture" => placement.kind == Kind::Picture,
        }
    }

    /// Commit a reservation only after the scene allocated a free screen.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned String handle")]
    fn reserve(&mut self, token: GString) -> bool {
        self.state.reserve(&token)
    }

    /// Invalidate a drag when the source releases its slot.
    #[func]
    fn forget(&mut self, source: i64) {
        if let Some(slot) = Slot::new(source) {
            self.state.forget(slot);
        }
    }

    /// Save the logical pointer coordinate for a possible detached window.
    #[func]
    fn released(&mut self, source: i64, token: GString, point: Vector2, when: i64) {
        self.state.release = Slot::new(source)
            .filter(|_| !token.is_empty() && point.is_finite())
            .map(|source| Release {
                source,
                token,
                point,
                when,
            });
    }

    /// Verify both the original selection and the target token before opening a dropped-on window.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives owned String handles")]
    fn focus_drop(&mut self, source: i64, selected: i64, showing: bool, token: GString, target: GString) -> bool {
        let selected = Slot::new(selected).filter(|_| showing);
        self.state
            .focus_drop(Slot::new(source), selected, &token, (!target.is_empty()).then_some(&target))
    }

    /// Align new spatial windows with their opener's local coordinate system.
    #[func]
    fn beside(frame: Transform3D, width: real) -> Transform3D {
        super::beside(frame, width)
    }

    /// Resolve the initial floating placement in the desktop's physical pixel coordinate system.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Dictionary handle")]
    fn first_offset(&mut self, frame: Rect2, owner: Rect2, info: VarDictionary, density: Vector2, now: i64, order: i64) -> Vector2 {
        let floating = Floating {
            frame,
            owner,
            density,
            order,
        };
        self.state
            .first_offset(floating, identifier(&info, "opener").as_ref(), info.contains_key("parent"), now)
    }

    /// Redirect focus from a parent to the foremost live modal.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Dictionary handle")]
    fn focus_target(number: i64, clients: VarDictionary) -> i64 {
        Slot::new(number).map_or(number, |slot| snapshot(&clients).focus_target(slot).number())
    }

    /// Resolve focus after a minimize or close against the current non-minimized page members.
    #[func]
    #[expect(
        clippy::needless_pass_by_value,
        reason = "Godot #[func] receives owned Dictionary and Array handles"
    )]
    fn restore_after(number: i64, clients: VarDictionary, remaining: AnyArray) -> i64 {
        Slot::new(number)
            .and_then(|slot| snapshot(&clients).restore_after(slot, &Slot::read(&remaining)))
            .map_or(-1, Slot::number)
    }
}
