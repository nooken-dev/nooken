//! Stock and configurable shortcuts, keyboard ownership and launcher focus.

use godot::builtin::Vector2;
use godot::obj::{EngineBitfield, EngineEnum};

use super::super::keyboard::{App, Command, Context, Empty};
use super::super::{Chord, Commands, Key, KeyLocation, Mask, Page};

fn desktop() -> Context {
    Context {
        showing: true,
        using: true,
        palette: false,
    }
}

fn number(key: Key) -> i64 {
    i64::from(key.ord())
}

fn chord(key: Key, modifiers: Mask) -> Chord {
    Chord::decode(number(key) | i64::try_from(modifiers.ord()).unwrap())
}

fn stock(key: Key, modifiers: Mask) -> Command {
    Commands::default().stock(chord(key, modifiers | Mask::META), number(key), 0, desktop(), false)
}

#[test]
fn right_alt_and_printable_text_do_not_claim_the_control_alt_alias() {
    let mut seat = Commands::default();
    let alias = Mask::CTRL | Mask::ALT;
    let key = chord(Key::Q, alias);
    assert!(seat.altgr(key, 64));
    assert!(!seat.altgr(chord(Key::SPACE, alias), 32));
    assert_eq!(seat.stock(key, number(Key::Q), 64, desktop(), false), Command::Ignore);
    seat.track_alt(number(Key::ALT), KeyLocation::LEFT, true);
    assert!(seat.prefix(alias, true));
    assert!(!seat.prefix(alias, false));
    assert!(!seat.altgr(key, 64));
    assert_eq!(seat.stock(key, number(Key::Q), 64, desktop(), false), Command::Close);
    seat.track_alt(number(Key::ALT), KeyLocation::RIGHT, true);
    assert!(seat.altgr(key, 0));
    assert!(!seat.prefix(alias, true));
    assert!(!seat.switcher(chord(Key::TAB, Mask::ALT)));
    assert!(seat.prefix(Mask::META, false));
    seat.track_alt(number(Key::ALT), KeyLocation::RIGHT, false);
    assert!(seat.prefix(alias, true));
    seat.track_alt(number(Key::ALT), KeyLocation::LEFT, false);
    assert!(seat.altgr(key, 64));
}

#[test]
fn remapped_repeats_use_the_canonical_key_but_releases_use_physical_identity() {
    let mut seat = Commands::default();
    let physical = number(Key::DELETE);
    let resize = chord(Key::MINUS, Mask::META);
    assert!(seat.suppress_bound_repeat(physical, resize));
    assert!(!seat.suppress_stock_repeat(physical, true));
    seat.claimed.insert(physical);
    assert!(!seat.suppress_bound_repeat(physical, resize));
    assert!(seat.suppress_bound_repeat(physical, chord(Key::F, Mask::META)));
    assert!(seat.suppress_stock_repeat(physical, true));
    seat.claimed.insert(number(Key::MINUS));
    assert!(!seat.suppress_stock_repeat(number(Key::MINUS), true));
    assert!(seat.suppress_stock_repeat(number(Key::MINUS), false));
    seat.claimed.insert(number(Key::F));
    assert!(seat.repeated_letter(number(Key::F)));
    assert!(!seat.repeated_letter(number(Key::MINUS)));
    seat.claimed.remove(&physical);
    assert!(seat.suppress_bound_repeat(physical, resize));
}

#[test]
fn a_non_us_number_row_and_resize_keys_follow_their_physical_positions() {
    let seat = Commands::default();
    for digit in 0..=9 {
        let page = Page::new(if digit == 0 { 10 } else { digit }).unwrap();
        for (modifiers, moving, follow) in [
            (Mask::META, false, true),
            (Mask::META | Mask::SHIFT, true, true),
            (Mask::META | Mask::SHIFT | Mask::ALT, true, false),
        ] {
            let physical = number(Key::KEY_0) + digit;
            let key = chord(Key::A, modifiers);
            assert_eq!(
                seat.stock(key, physical, 0, desktop(), false),
                Command::Page { page, moving, follow }
            );
            assert_eq!(seat.stock(key, physical, 0, desktop(), true), Command::Consume);
        }
    }
    for (physical, amount) in [(Key::MINUS, -100), (Key::EQUAL, 100)] {
        let key = chord(Key::F, Mask::META);
        assert_eq!(
            seat.stock(key, number(physical), 0, desktop(), true),
            Command::Resize { height: false, amount }
        );
    }
    assert_eq!(stock(Key::KEY_5, Mask::CTRL), Command::Ignore);
    assert_eq!(stock(Key::KEY_5, Mask::ALT), Command::Ignore);
}

#[test]
fn switcher_fallback_depends_on_the_invoking_shortcut_and_the_desktop_prefix() {
    let seat = Commands::default();
    let key = chord(Key::TAB, Mask::ALT | Mask::SHIFT);
    assert_eq!(
        seat.stock(key, number(Key::TAB), 0, desktop(), false),
        Command::CycleApp(-1, Empty::Pass)
    );
    assert_eq!(key.bound("next", desktop(), false), Command::CycleApp(1, Empty::Consume));
    assert_eq!(key.bound("prev", desktop(), false), Command::CycleApp(-1, Empty::Consume));
    assert_eq!(chord(Key::F8, Mask::CTRL).cycle_shortcut(), Command::CycleApp(1, Empty::Open));
    assert_eq!(
        chord(Key::F8, Mask::CTRL | Mask::SHIFT).cycle_shortcut(),
        Command::CycleApp(-1, Empty::Open)
    );
    assert_eq!(chord(Key::F8, Mask::CTRL | Mask::ALT).cycle_shortcut(), Command::Ignore);
    assert_eq!(stock(Key::TAB, Mask::CTRL), Command::Previous);
    assert_eq!(stock(Key::TAB, Mask::default()), Command::CyclePage(1));
    assert_eq!(stock(Key::TAB, Mask::SHIFT), Command::CyclePage(-1));
}

#[test]
fn held_arrows_only_repeat_explicit_movement_and_keep_world_and_desktop_routes_distinct() {
    let world = Context {
        showing: false,
        ..desktop()
    };
    for (key, delta) in [
        (Key::LEFT, Vector2::LEFT),
        (Key::RIGHT, Vector2::RIGHT),
        (Key::UP, Vector2::UP),
        (Key::DOWN, Vector2::DOWN),
    ] {
        let normal = chord(key, Mask::META);
        let shift = chord(key, Mask::META | Mask::SHIFT);
        assert_eq!(normal.bound("focus", desktop(), true), Command::Consume);
        assert_eq!(shift.bound("swap", desktop(), true), Command::Tile(delta, true));
        assert_eq!(normal.bound("focus", world, false), Command::FocusWorld(delta));
        assert_eq!(shift.bound("swap", world, false), Command::Nudge(delta));
        assert_eq!(shift.bound("swap", Context::default(), false), Command::Consume);
    }
    assert_eq!(stock(Key::LEFT, Mask::default()), Command::CycleApp(-1, Empty::Consume));
    assert_eq!(stock(Key::RIGHT, Mask::default()), Command::CycleApp(1, Empty::Consume));
    assert_eq!(stock(Key::DOWN, Mask::default()), Command::Tile(Vector2::DOWN, false));
    assert_eq!(stock(Key::LEFT, Mask::CTRL), Command::Ignore);
}

#[test]
fn resize_steps_preserve_axis_sign_and_modifier_precedence() {
    for (modifiers, pixels) in [
        (Mask::default(), 100),
        (Mask::CTRL, 300),
        (Mask::ALT, 25),
        (Mask::CTRL | Mask::ALT, 25),
    ] {
        for (key, amount) in [(Key::MINUS, -pixels), (Key::PLUS, pixels), (Key::EQUAL, pixels)] {
            assert_eq!(stock(key, modifiers), Command::Resize { height: false, amount });
            assert_eq!(stock(key, modifiers | Mask::SHIFT), Command::Resize { height: true, amount });
            assert_eq!(chord(key, modifiers).bound("size", Context::default(), true), Command::Consume);
        }
    }
}

#[test]
fn fullscreen_scope_and_split_commands_require_the_matching_focused_window() {
    let world = Context {
        showing: false,
        ..desktop()
    };
    assert_eq!(stock(Key::F, Mask::default()), Command::Fullscreen);
    assert_eq!(stock(Key::F, Mask::ALT), Command::Maximize);
    assert_eq!(stock(Key::F, Mask::CTRL), Command::ClientFullscreen);
    assert_eq!(stock(Key::F, Mask::CTRL | Mask::ALT), Command::ClientFullscreen);
    assert_eq!(chord(Key::F, Mask::META).bound("fill", world, false), Command::Fullscreen);
    assert_eq!(
        chord(Key::F, Mask::META | Mask::ALT).bound("maximize", world, false),
        Command::Ignore
    );
    assert_eq!(stock(Key::HOME, Mask::default()), Command::Width(false));
    assert_eq!(stock(Key::HOME, Mask::ALT), Command::Width(true));
    assert_eq!(stock(Key::J, Mask::default()), Command::Flip);
    assert_eq!(stock(Key::T, Mask::default()), Command::Float);
    for key in [Key::J, Key::T, Key::HOME] {
        assert_eq!(chord(key, Mask::META).bound("", world, false), Command::Ignore);
    }
    for (key, expected) in [(Key::M, Command::Minimize), (Key::Q, Command::Close), (Key::W, Command::Close)] {
        let shortcut = chord(key, Mask::META);
        assert_eq!(shortcut.bound("", world, false), expected);
        assert_eq!(shortcut.bound("", Context::default(), false), Command::Ignore);
        assert_eq!(shortcut.bound("", desktop(), true), Command::Ignore);
    }
}

#[test]
fn launcher_typing_stays_local_except_for_the_shortcut_index() {
    assert_eq!(chord(Key::K, Mask::META).launcher(false, false), Command::LauncherShortcuts);
    assert_eq!(
        chord(Key::SLASH, Mask::CTRL | Mask::ALT).launcher(true, false),
        Command::LauncherShortcuts
    );
    assert_eq!(chord(Key::P, Mask::META).launcher(false, true), Command::FollowFocus);
    assert_eq!(chord(Key::ENTER, Mask::META | Mask::ALT).launcher(false, true), Command::Ignore);
    assert_eq!(chord(Key::TAB, Mask::META | Mask::CTRL).launcher(false, true), Command::Previous);
    for (key, modifiers, application) in [
        (Key::ENTER, Mask::default(), App::Terminal),
        (Key::KP_ENTER, Mask::CTRL, App::Agent),
        (Key::ENTER, Mask::SHIFT, App::Browser),
        (Key::F, Mask::SHIFT, App::Files),
        (Key::B, Mask::SHIFT, App::Browser),
        (Key::N, Mask::SHIFT, App::Editor),
        (Key::Q, Mask::SHIFT, App::Calculator),
        (Key::A, Mask::SHIFT | Mask::CTRL, App::Agent),
    ] {
        let shortcut = chord(key, Mask::META | modifiers);
        assert_eq!(shortcut.launcher(false, false), Command::Ignore);
        assert_eq!(shortcut.launcher(false, true), Command::Launch(application));
        assert_eq!(stock(key, modifiers), Command::Launch(application));
    }
}

#[test]
fn edit_shortcuts_cannot_intercept_palette_input_or_type_after_focus_changes() {
    let palette = Context {
        palette: true,
        ..desktop()
    };
    let seat = Commands::default();
    for key in [Key::A, Key::C, Key::X, Key::V] {
        let shortcut = chord(key, Mask::META);
        assert_eq!(stock(key, Mask::default()), Command::Edit(key));
        assert_eq!(seat.stock(shortcut, number(key), 0, palette, false), Command::Ignore);
        assert_eq!(seat.stock(shortcut, number(key), 0, desktop(), true), Command::Consume);
        assert_eq!(shortcut.bound("copy", Context::default(), false), Command::Consume);
    }
}

#[test]
fn layout_and_focus_commands_remain_available_without_a_selected_app() {
    assert_eq!(
        chord(Key::L, Mask::META).bound("layout", Context::default(), false),
        Command::Layout(1)
    );
    assert_eq!(
        chord(Key::L, Mask::META | Mask::ALT).bound("layout_prev", Context::default(), false),
        Command::Layout(-1)
    );
    assert_eq!(
        chord(Key::P, Mask::META).bound("focus", Context::default(), false),
        Command::WorkFocus
    );
    assert_eq!(stock(Key::ESCAPE, Mask::SHIFT), Command::Back);
    assert_eq!(stock(Key::K, Mask::default()), Command::Shortcuts);
    assert_eq!(stock(Key::F8, Mask::default()), Command::Screens);
    assert_eq!(stock(Key::F9, Mask::default()), Command::Stats);
    assert_eq!(stock(Key::F11, Mask::default()), Command::GameFullscreen);
    assert_eq!(Chord::decode(-1).bound("", desktop(), false), Command::Ignore);
    assert_eq!(Chord::decode(0x10_ffff).bound("", desktop(), false), Command::Ignore);
}
