//! Godot input and command adapters. Scene callbacks run after each native borrow has ended.

use godot::builtin::{AnyArray, GString, Rect2, VarDictionary, Vector2, vdict};
use godot::obj::EngineEnum;
use godot::prelude::{GodotClass, godot_api};

use super::keyboard::{App, Command, Context, Empty};
use super::pointer::{Binding, Pointer, PointerContext, Surface};
use super::{Chord, Commands, KeyLocation, Mask, MouseButton, Slot, order, pointer};

/// One keyboard and mouse seat per main desktop.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct LandsideDesktopCommands {
    /// Physical input state survives window changes, but never a seat reset.
    seat: Commands,
}

/// Read the short-lived context of a potential shortcut.
fn flag(state: &VarDictionary, key: &str) -> bool {
    state.get(key).and_then(|value| value.try_to::<bool>().ok()).unwrap_or(false)
}

/// Ordinary typing does not need a desktop snapshot.
fn context(state: &VarDictionary) -> Context {
    Context {
        showing: flag(state, "showing"),
        using: flag(state, "using"),
        palette: flag(state, "palette"),
    }
}

impl Command {
    /// A missing action means the next handler may still receive the event.
    fn snapshot(self) -> VarDictionary {
        match self {
            Self::Ignore => VarDictionary::new(),
            Self::Consume => vdict! { "action" => "consume" },
            Self::Page { page, moving, follow } => vdict! {
                "action" => "page", "page" => page.number(), "moving" => moving, "follow" => follow,
            },
            Self::Previous => vdict! { "action" => "previous" },
            Self::CyclePage(step) => vdict! { "action" => "cycle_page", "step" => step },
            Self::CycleApp(step, empty) => vdict! {
                "action" => "cycle_app", "step" => step, "open" => empty == Empty::Open, "consume" => empty != Empty::Pass,
            },
            Self::FocusWorld(step) => vdict! { "action" => "focus_world", "step" => step },
            Self::Nudge(step) => vdict! { "action" => "nudge", "step" => step },
            Self::Tile(step, swap) => vdict! { "action" => "tile", "step" => step, "swap" => swap },
            Self::Resize { height, amount } => vdict! { "action" => "resize", "axis" => i64::from(height), "pixels" => amount },
            Self::Back => vdict! { "action" => "back" },
            Self::Screens => vdict! { "action" => "screens" },
            Self::Stats => vdict! { "action" => "stats" },
            Self::GameFullscreen => vdict! { "action" => "game_fullscreen" },
            Self::Shortcuts => vdict! { "action" => "shortcuts" },
            Self::LauncherShortcuts => vdict! { "action" => "launcher_shortcuts" },
            Self::FollowFocus => vdict! { "action" => "follow" },
            Self::WorkFocus => vdict! { "action" => "work_focus" },
            Self::Layout(step) => vdict! { "action" => "layout", "step" => step },
            Self::Launch(application) => {
                let kind = match application {
                    App::Terminal => "terminal",
                    App::Browser => "browser",
                    App::Files => "files",
                    App::Editor => "editor",
                    App::Calculator => "calculator",
                    App::Agent => "t3",
                };
                vdict! { "action" => "launch", "kind" => kind }
            }
            Self::Edit(key) => vdict! { "action" => "edit", "key" => key.ord() },
            Self::Minimize => vdict! { "action" => "minimize" },
            Self::Close => vdict! { "action" => "close" },
            Self::Fullscreen => vdict! { "action" => "fullscreen" },
            Self::ClientFullscreen => vdict! { "action" => "client_fullscreen" },
            Self::Maximize => vdict! { "action" => "maximize" },
            Self::Width(save) => vdict! { "action" => "width", "save" => save },
            Self::Flip => vdict! { "action" => "flip" },
            Self::Float => vdict! { "action" => "float" },
        }
    }
}

#[godot_api]
impl LandsideDesktopCommands {
    /// File and screen pickers explicitly abandon all active input claims.
    #[func]
    fn reset(&mut self) {
        self.seat = Commands::default();
    }

    /// Track actual left and right Alt key transitions.
    #[func]
    fn track_alt(&mut self, physical: i64, location: KeyLocation, pressed: bool) {
        self.seat.track_alt(physical, location, pressed);
    }

    /// The binding editor and remapped mouse commands also respect `AltGr`.
    #[func]
    fn right_alt(&self) -> bool {
        self.seat.right_alt
    }

    /// Distinguish text entry from a Control+Alt shortcut.
    #[func]
    fn altgr(&self, code: i64, unicode: i64) -> bool {
        self.seat.altgr(Chord::decode(code), unicode)
    }

    /// Match physical Super or the configured `WSLg` prefix.
    #[func]
    fn prefix(&self, modifiers: Mask, alternate: bool) -> bool {
        self.seat.prefix(modifiers, alternate)
    }

    /// Record a handled physical press after its synchronous scene effect.
    #[func]
    fn claim(&mut self, physical: i64) {
        self.seat.claimed.insert(physical);
    }

    /// Consume a matching release exactly once.
    #[func]
    fn release(&mut self, physical: i64) -> bool {
        self.seat.claimed.remove(&physical)
    }

    /// Retain shortcut ownership through menu and focus changes.
    #[func]
    fn claimed(&self, physical: i64) -> bool {
        self.seat.claimed.contains(&physical)
    }

    /// Check held letters before offering them to the dock or shortcut recorder.
    #[func]
    fn repeated_letter(&self, physical: i64) -> bool {
        self.seat.repeated_letter(physical)
    }

    /// The stock prefix must still be down for directional or resize repeat.
    #[func]
    fn suppress_stock_repeat(&self, physical: i64, prefix: bool) -> bool {
        self.seat.suppress_stock_repeat(physical, prefix)
    }

    /// A remapped shortcut repeats according to its original action and physical press.
    #[func]
    fn suppress_bound_repeat(&self, physical: i64, canonical: i64) -> bool {
        self.seat.suppress_bound_repeat(physical, Chord::decode(canonical))
    }

    /// Ctrl+F8 can enter the desktop even without an active window.
    #[func]
    fn cycle_shortcut(code: i64) -> VarDictionary {
        Chord::decode(code).cycle_shortcut().snapshot()
    }

    /// Alt+Tab is eligible before requiring the desktop prefix.
    #[func]
    fn switcher(&self, code: i64) -> bool {
        self.seat.switcher(Chord::decode(code))
    }

    /// Resolve stock keyboard navigation, preserving the physical number row.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Dictionary handle")]
    fn stock(&self, code: i64, physical: i64, unicode: i64, state: VarDictionary) -> VarDictionary {
        self.seat
            .stock(Chord::decode(code), physical, unicode, context(&state), flag(&state, "repeat"))
            .snapshot()
    }

    /// Use canonical actions after a custom shortcut lookup.
    #[func]
    #[expect(
        clippy::needless_pass_by_value,
        reason = "Godot #[func] receives owned String and Dictionary handles"
    )]
    fn bound(binding: String, canonical: i64, state: VarDictionary) -> VarDictionary {
        Chord::decode(canonical)
            .bound(&binding, context(&state), flag(&state, "repeat"))
            .snapshot()
    }

    /// Route workspace and launch chords while the launcher owns the search field.
    #[func]
    fn launcher(code: i64, alias: bool, empty: bool) -> VarDictionary {
        Chord::decode(code).launcher(alias, empty).snapshot()
    }

    /// Cycle in the actual dock's order, including a direction-dependent fallback for stale focus.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Array handle")]
    fn cycle(windows: AnyArray, selected: i64, direction: i64) -> i64 {
        order::cycle(&Slot::read(&windows), Slot::new(selected), direction).map_or(-1, Slot::number)
    }

    /// Validate the frontmost window before the scene projects any spatial screens.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Array handle")]
    fn front(windows: AnyArray, selected: i64) -> i64 {
        order::front(&Slot::read(&windows), Slot::new(selected)).map_or(-1, Slot::number)
    }

    /// Use the available layout names supplied by the picker in their current order.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives owned Array and String handles")]
    fn layout(choices: AnyArray, selected: GString, direction: i64) -> GString {
        let choices: Vec<_> = choices.iter_shared().filter_map(|choice| choice.try_to::<GString>().ok()).collect();
        order::layout(&choices, &selected, direction).cloned().unwrap_or(selected)
    }

    /// Choose wheel and drag behavior from the current scene and binding.
    #[func]
    #[expect(
        clippy::needless_pass_by_value,
        reason = "Godot #[func] receives owned String and Dictionary handles"
    )]
    fn pointer(&mut self, button: MouseButton, pressed: bool, action: String, prefix: bool, state: VarDictionary) -> Pointer {
        let binding = if !action.is_empty() {
            Binding::Custom(&action)
        } else if prefix {
            Binding::Stock
        } else {
            Binding::None
        };
        let surface = if flag(&state, "desktop") {
            Surface::Desktop
        } else if flag(&state, "launcher") {
            Surface::Launcher
        } else {
            Surface::Other
        };
        let context = PointerContext {
            surface,
            busy: flag(&state, "busy"),
            palette: flag(&state, "palette"),
        };
        self.seat.pointer(button, pressed, binding, &context)
    }

    /// Commit the initiating button only after the scene has found a window under the pointer.
    #[func]
    fn capture(&mut self, button: MouseButton) {
        self.seat.capture(button);
    }

    /// Compute a floating resize corner in the same physical pixels used by the hit test.
    #[func]
    fn resize_edge(frame: Rect2, point: Vector2) -> Vector2 {
        pointer::edge(frame, point)
    }
}
