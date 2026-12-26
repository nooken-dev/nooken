//! Godot contract for persisted placement and asynchronous game-window operations.

use godot::builtin::{AnyArray, Rect2i, VarArray, VarDictionary, Variant, Vector2i, varray, vdict};
use godot::meta::ToGodot;
use godot::prelude::{GodotClass, godot_api};

use super::super::bindings::{integer, number};
use super::output::{Action, Transfer};
use super::wayland::{Previous, Switch};
use super::{Placement, WorkArea, screen_slot};
use std::time::Duration;

impl Placement {
    /// Reject partially valid saves before using a single field, including the monitor index.
    fn decode(saved: &Variant) -> Option<Self> {
        let values = saved.try_to::<AnyArray>().ok()?;
        if values.len() != 6 {
            return None;
        }
        let screen = i32::try_from(integer(&values.get(0)?)?).ok()?;
        let offset = [number(&values.get(1)?)?, number(&values.get(2)?)?];
        if !(0..=256).contains(&screen) || !offset.iter().all(|fraction| (0.0..=1.0).contains(fraction)) {
            return None;
        }
        let pixels = |value: Variant| {
            if !(1.0..=65_536.0).contains(&number(&value)?) {
                return None;
            }
            value.try_to_relaxed::<i32>().ok()
        };
        Some(Self {
            screen,
            offset,
            size: Vector2i::new(pixels(values.get(3)?)?, pixels(values.get(4)?)?),
            maximized: values.get(5)?.try_to::<bool>().ok()?,
        })
    }

    /// Preserve the original array shape across JSON and binary saves.
    fn encode(&self) -> VarArray {
        varray![
            self.screen,
            self.offset[0],
            self.offset[1],
            self.size.x,
            self.size.y,
            self.maximized
        ]
    }
}

/// One controller per game window. Static helpers also apply to separate media windows.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct LandsideHostWindow {
    /// Current configure sequence, independent of the Godot process-frame waiter.
    switch: Switch,
    /// Output moves may await several frames but must never issue competing commands.
    transfer: Option<Transfer>,
}

#[godot_api]
impl LandsideHostWindow {
    /// Check all six fields before accepting an existing preference.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Variant")]
    fn valid(saved: Variant) -> bool {
        Placement::decode(&saved).is_some()
    }

    /// Select a connected display even after unplugging the saved monitor.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Variant")]
    fn screen_slot(saved: Variant, fallback: i32, count: i32) -> i32 {
        screen_slot(Placement::decode(&saved).as_ref(), fallback, count)
    }

    /// Bound the native minimum to the decorated area available on this display.
    #[func]
    fn minimum(work: Rect2i, frame: Vector2i, minimum: Vector2i) -> Vector2i {
        WorkArea::new(work, Rect2i::new(Vector2i::ZERO, frame)).minimum(minimum)
    }

    /// Return a usable client rectangle in physical host coordinates.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Variant")]
    fn fit(work: Rect2i, frame: Rect2i, minimum: Vector2i, proposed: Rect2i, saved: Variant) -> Rect2i {
        WorkArea::new(work, frame).fit(minimum, proposed, Placement::decode(&saved).as_ref())
    }

    /// Record a resizable game or video window.
    #[func]
    fn store_rect(screen: i32, work: Rect2i, outer: Rect2i, size: Vector2i) -> VarArray {
        Placement::capture(screen, work, outer, size).encode()
    }

    /// Store the maximized flag without overwriting the last ordinary size.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Variant")]
    fn maximize(saved: Variant, screen: i32, default_size: Vector2i) -> VarArray {
        Placement::maximize(Placement::decode(&saved), screen, default_size).encode()
    }

    /// Reject a competing display selection until the active transfer has completed.
    #[func]
    fn begin_transfer(&mut self, target: i32, direct: bool) -> bool {
        if self.transfer.is_some() || self.switch.busy() {
            return false;
        }
        self.transfer = Some(Transfer::new(target, direct));
        true
    }

    /// Poll live outputs after every host command. Never retain a borrowed Godot window.
    #[func]
    fn transfer_action(&mut self, current: i32, count: i32, fullscreen: bool, milliseconds: i64) -> Action {
        let Some(transfer) = &mut self.transfer else {
            return Action::Failed;
        };
        let action = transfer.advance(
            current,
            count,
            fullscreen,
            u64::try_from(milliseconds).map_or(Duration::ZERO, Duration::from_millis),
        );
        if action.finished() {
            self.transfer = None;
        }
        action
    }

    /// Only the first caller should start an asynchronous waiter.
    #[func]
    fn request(&mut self, fullscreen: bool) -> bool {
        self.switch.request(fullscreen)
    }

    /// Return the desired state for a shortcut or settings query.
    #[func]
    fn requested(&self, active: bool) -> bool {
        self.switch.requested(active)
    }

    /// Return the fullscreen flag to send to the host, or nil to signal completion.
    #[func]
    fn begin(&mut self, active: bool, windowed_size: Vector2i, maximized: bool, remove_frame: bool) -> Variant {
        let mode = if maximized {
            Previous::Maximized
        } else if windowed_size == Vector2i::ZERO {
            Previous::Other
        } else {
            Previous::Windowed(windowed_size)
        };
        self.switch
            .begin(active, mode, remove_frame)
            .map_or_else(Variant::nil, |enter| enter.to_variant())
    }

    /// Deliver restoration commands only after the host has left fullscreen.
    #[func]
    fn complete(&mut self, active: bool) -> VarDictionary {
        let Some(restore) = self.switch.complete(active) else {
            return VarDictionary::new();
        };
        let size = match restore.mode {
            Previous::Windowed(size) => size,
            Previous::Maximized | Previous::Other => Vector2i::ZERO,
        };
        vdict! {
            "size" => size,
            "maximized" => restore.mode == Previous::Maximized,
            "decorations" => restore.decorations,
        }
    }
}
