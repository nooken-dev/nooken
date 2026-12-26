//! Deterministic Sway samples for connectors, tree traversal and recovery races.

use std::ffi::OsStr;
use std::fs;

use serde_json::{Value, json};

use super::{Backgrounds, Owner, Seat, Snapshot, Watcher};
use crate::shortcut::Shortcut;

/// An odd-sized display preserves half-pixel center distances.
fn monitor(name: &str, left: i32, top: i32) -> Value {
    json!({
        "name":name, "active":true, "current_workspace":"1", "focused":name == "main",
        "rect":{"x":left,"y":top,"width":1001,"height":701}
    })
}

/// A floating game under a workspace with an already mapped companion.
fn tree(output: &str) -> Value {
    let frame = json!({"x":0,"y":0,"width":800,"height":600});
    json!({
        "type":"root","nodes":[{
            "type":"output","name":output,"nodes":[{
                "type":"workspace","name":"1",
                "nodes":[
                    {"type":"con","id":10,"pid":1,"name":"Nooken workspace · DP-1","app_id":"GameOS","rect":frame,"fullscreen_mode":1},
                    {"type":"con","id":11,"pid":0,"app_id":"GameOS","rect":frame},
                    {"type":"con","id":12,"pid":3,"app_id":"","window_properties":{"class":"Other"},"rect":frame,"fullscreen_mode":1}
                ],
                "floating_nodes":[{"type":"floating_con","id":13,"pid":2,"app_id":"GameOS","rect":frame}]
            }]
        }]
    })
}

/// Read the game's published shape with no preferences or pending recovery commands.
fn snapshot(seat: &Seat, dedicated: bool) -> Value {
    let directory = tempfile::tempdir().unwrap();
    let windows = seat.windows();
    let game = windows.iter().find(|window| window.owner == Owner::Game);
    let modes = Backgrounds::load(&directory.path().join("missing"), seat);
    serde_json::to_value(Snapshot::new(
        seat,
        &windows,
        game,
        game.map(|window| window.output),
        dedicated,
        modes,
    ))
    .unwrap()
}

/// Capture every requested desktop mutation and emulate compositor acknowledgement.
fn reconcile(watcher: &mut Watcher, seat: &Seat, accept: bool) -> (Option<String>, Vec<String>) {
    let windows = seat.windows();
    let game = windows.iter().find(|window| window.owner == Owner::Game);
    let mut commands = Vec::new();
    let current = watcher
        .reconcile(seat, &windows, game, true, |command| {
            commands.push(command.to_owned());
            Ok(accept)
        })
        .unwrap();
    (current.map(str::to_owned), commands)
}

#[test]
fn output_power_takes_precedence_over_legacy_dpms_and_public_names_sort_independently() {
    let mut reports = json!([
        monitor("main",0,0), monitor("DP-1.2",-999,0), monitor("bad; exit",100,0),
        monitor("__i3",110,0), monitor("asleep",130,0), monitor("legacy",140,0),
        {"name":"gone","active":false}
    ]);
    reports[0]["power"] = true.into();
    reports[0]["dpms"] = false.into();
    reports[0]["current_mode"] = json!({"refresh":143_999});
    reports[1]["scale"] = 1.25.into();
    reports[4]["power"] = false.into();
    reports[4]["dpms"] = true.into();
    reports[5]["dpms"] = false.into();
    let seat = Seat::sample(reports, json!({"type":"root"}));
    assert_eq!(seat.outputs.len(), 2);
    assert_eq!(seat.outputs[0].name(), "main");
    assert_eq!(
        seat.outputs[1].assignment(),
        r#"for_window [app_id="^GameOS$" title="^(Nooken workspace · |Landside workspace · |Puffin Bay workspace · )DP-1\\.2( |$)"] move container to output DP-1.2"#
    );
    let data = snapshot(&seat, false);
    assert_eq!(data["game"], Value::Null);
    assert_eq!(data["game_rect"], json!({}));
    assert_eq!(data["outputs"][0]["name"], "DP-1.2");
    assert_eq!(data["outputs"][0]["refresh"], 0);
    assert_eq!(data["outputs"][1]["refresh"], 143_999);
    assert_eq!(data["panels"]["DP-1.2"]["scale"], 1.25);
    assert_eq!(data["panels"]["main"]["visible"], true);
    assert_eq!(data["backgrounds"]["main"], json!({"mode":"camera","color":"#000000"}));
}

#[test]
fn companion_titles_only_exempt_game_windows_from_fullscreen_coverage() {
    for title in [
        "Nooken workspace · main",
        "Landside workspace · main",
        "Puffin Bay workspace · main (DEBUG)",
    ] {
        let mut sample = tree("main");
        let clients = &mut sample["nodes"][0]["nodes"][0]["nodes"];
        clients[0]["name"] = title.into();
        clients[2]["name"] = title.into();
        let seat = Seat::sample(json!([monitor("main", 0, 0)]), sample);
        let windows = seat.windows();
        assert!(windows[0].owner == Owner::Companion && !windows[0].covers);
        assert!(windows[1].owner == Owner::External && windows[1].covers);
    }
}

#[test]
fn fullscreen_coverage_uses_the_visible_workspace_and_excludes_companions() {
    let seat = Seat::sample(json!([monitor("main", 0, 0)]), tree("main"));
    let windows = seat.windows();
    assert_eq!(windows.iter().map(|window| window.identifier).collect::<Vec<_>>(), [10, 12, 13]);
    let desktop = snapshot(&seat, false);
    assert_eq!(desktop["covered"], json!(["main"]));
    assert_eq!(desktop["game_visible"], false);
    assert_eq!(desktop["panels"]["main"]["visible"], true);
    let dedicated = snapshot(&seat, true);
    assert_eq!(dedicated["game_visible"], true);
    assert_eq!(dedicated["panels"]["main"]["visible"], false);
    let mut sample = tree("main");
    sample["nodes"][0]["nodes"][0]["nodes"][2]["fullscreen_mode"] = 0.into();
    let desktop = snapshot(&Seat::sample(json!([monitor("main", 0, 0)]), sample), false);
    assert_eq!(desktop["covered"], json!([]));
    assert_eq!(desktop["game_visible"], true);
}

#[test]
fn failed_rules_and_failed_moves_retry_without_forgetting_the_game_output() {
    let seat = Seat::sample(json!([monitor("second", 100, 100), monitor("first", 0, 0)]), tree("gone"));
    let mut watcher = Watcher::default();
    let (previous, commands) = reconcile(&mut watcher, &seat, false);
    assert_eq!(previous.as_deref(), Some("gone"));
    assert_eq!(commands.len(), 3);
    assert_eq!(commands[2], "[con_id=13] move container to output second, focus");
    let (current, retried) = reconcile(&mut watcher, &seat, true);
    assert_eq!(current.as_deref(), Some("second"));
    assert_eq!(retried, commands);
    let rehomed = Seat::sample(json!([monitor("second", 0, 0)]), tree("second"));
    assert_eq!(reconcile(&mut watcher, &rehomed, true).1, ["[con_id=12] move scratchpad"]);
}

#[test]
fn unplug_can_require_focus_even_when_sway_already_rehomed_the_game() {
    let mut watcher = Watcher::default();
    let before = Seat::sample(json!([monitor("main", 0, 0), monitor("other", 1000, 0)]), tree("main"));
    reconcile(&mut watcher, &before, true);
    let unavailable = Seat::sample(json!([]), json!({"type":"root"}));
    assert_eq!(reconcile(&mut watcher, &unavailable, true), (None, Vec::new()));
    let after = Seat::sample(json!([monitor("other", 0, 0)]), tree("other"));
    assert_eq!(
        reconcile(&mut watcher, &after, true).1,
        ["[con_id=12] move scratchpad", "[con_id=13] focus"]
    );
    assert_eq!(reconcile(&mut watcher, &after, true).1, ["[con_id=12] move scratchpad"]);
}

#[test]
fn invalid_background_fields_are_repaired_independently_inside_a_valid_override() {
    let seat = Seat::sample(json!([monitor("a", 0, 0), monitor("b", 100, 0), monitor("c", 200, 0)]), tree("a"));
    let directory = tempfile::tempdir().unwrap();
    let path = directory.path().join("preferences");
    fs::write(&path, "not JSON").unwrap();
    let fallback = serde_json::to_value(Backgrounds::load(&path, &seat)).unwrap();
    assert_eq!(fallback["a"], json!({"mode":"camera","color":"#000000"}));
    let preferences = json!({
        "default_background":{"mode":"solid","color":"#abcDEF"},
        "backgrounds":{"a":2,"b":{"mode":"wallpaper","color":"#fff"},"c":{"mode":7,"color":"#0123Fa"}}
    });
    fs::write(&path, preferences.to_string()).unwrap();
    let backgrounds = serde_json::to_value(Backgrounds::load(&path, &seat)).unwrap();
    assert_eq!(backgrounds["a"], json!({"mode":"solid","color":"#abcDEF"}));
    assert_eq!(backgrounds["b"], json!({"mode":"wallpaper","color":"#000000"}));
    assert_eq!(backgrounds["c"], json!({"mode":"camera","color":"#0123Fa"}));
}

#[test]
fn directional_transfer_ranks_both_axes_then_connector_name_and_never_wraps() {
    let seat = Seat::sample(
        json!([
            monitor("main", 0, 0),
            monitor("z", 100, 10),
            monitor("b", 110, 0),
            monitor("left", -250, 0),
            monitor("top", 0, -10)
        ]),
        tree("main"),
    );
    for (direction, expected) in [("left", "left"), ("right", "b"), ("up", "top"), ("down", "z")] {
        let key = Shortcut::parse(OsStr::new("move"), OsStr::new(direction)).unwrap();
        let message = key.route(&seat, |_| unreachable!()).unwrap().unwrap();
        assert_eq!(message["action"], "app");
        assert_eq!(message["targets"]["main"], expected);
        assert!(message["targets"].get(expected).is_none());
    }
}

#[test]
fn invalid_workspace_arguments_and_unfocused_or_detached_destinations_do_nothing() {
    for argument in ["", "1", "10", "15", "011", "11 ", "+11"] {
        assert!(Shortcut::parse(OsStr::new("workspace-number"), OsStr::new(argument)).is_none());
    }
    let seat = Seat::sample(json!([monitor("other", 0, 0)]), tree("other"));
    for shortcut in [Shortcut::Close, Shortcut::Apps, Shortcut::Play("missing")] {
        assert_eq!(shortcut.route(&seat, |_| unreachable!()).unwrap(), None);
    }
    let no_game = Seat::sample(json!([monitor("main", 0, 0)]), json!({"type":"root"}));
    assert_eq!(Shortcut::Apps.route(&no_game, |_| unreachable!()).unwrap(), None);
}
