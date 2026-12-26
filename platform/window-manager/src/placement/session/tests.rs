//! Capture, close and resume lifecycle regression tests.

use std::collections::{BTreeMap, BTreeSet};
use std::time::Duration;

use super::launch::{Intent, Launch, Running};
use super::{CloseStatus, Observation, Page, Profile, Resume, Sessions, Target, Window};

fn app(instance: i64) -> Profile {
    Profile::new("editor".into(), instance).unwrap()
}

#[test]
fn exact_launch_never_substitutes_a_live_profile_or_reuses_a_child_before_its_root() {
    let mut live = Running::default();
    live.observe(2, "first-child".into(), true);
    live.observe(2, "second-child".into(), true);
    let activate = |windows: &Running| windows.resolve(Intent::Activate, Some(2), [app(3)].into_iter());
    assert_eq!(activate(&live), Some(Launch::Focus("first-child".into())));
    live.observe(2, "root".into(), false);
    live.observe(2, "last-child".into(), true);
    assert_eq!(activate(&live), Some(Launch::Focus("root".into())));
    assert_eq!(
        live.resolve(Intent::Deliver, Some(2), std::iter::empty()),
        Some(Launch::Forward("root".into(), 2))
    );
    assert_eq!(
        live.resolve(Intent::Activate, Some(1), [app(2)].into_iter()),
        Some(Launch::Start(1))
    );
}

#[test]
fn recent_launch_prefers_open_profiles_before_restoring_an_absent_one() {
    let mut live = Running::default();
    let recent = || [app(5), app(2), app(3)].into_iter();
    assert_eq!(live.resolve(Intent::Activate, None, std::iter::empty()), Some(Launch::Start(0)));
    assert_eq!(live.resolve(Intent::Activate, None, recent()), Some(Launch::Start(5)));
    live.observe(1, "unlisted".into(), false);
    assert_eq!(
        live.resolve(Intent::Activate, None, recent()),
        Some(Launch::Focus("unlisted".into()))
    );
    live.observe(3, "older".into(), false);
    live.observe(2, "newer".into(), false);
    assert_eq!(live.resolve(Intent::Activate, None, recent()), Some(Launch::Focus("newer".into())));
}

#[test]
fn separate_launch_fills_holes_without_wrapping_occupied_profiles() {
    let mut live = Running::default();
    for number in [0, 1, 3, 4, i64::MAX] {
        live.observe(number, number.to_string(), false);
    }
    let separate = |start| live.resolve(Intent::Separate, start, [app(3)].into_iter());
    assert_eq!(separate(None), Some(Launch::Start(2)));
    assert_eq!(separate(Some(3)), Some(Launch::Start(5)));
    assert_eq!(separate(Some(i64::MAX)), None);
}

fn window(instance: i64, page: i64) -> Window {
    Window {
        profile: app(instance),
        workspace: Page::new(page),
        minimized: false,
    }
}

fn live(owner: &str, window: Window) -> Observation {
    Observation {
        owner: owner.into(),
        window,
        extra: false,
        focused: false,
    }
}

#[test]
fn rejects_launch_sentinels_without_conflating_instances() {
    assert_eq!(Profile::new(String::new(), 1), None);
    assert_eq!(Profile::new("editor".into(), -1), None);
    assert_ne!(Profile::new("editor".into(), 0), Profile::new("editor".into(), 1));
}

#[test]
fn capture_prefers_primary_geometry_and_promotes_a_focused_childs_profile() {
    let mut sessions = Sessions::default();
    let primary = Window {
        minimized: true,
        ..window(1, 8)
    };
    let dialog = Observation {
        extra: true,
        focused: true,
        ..live("desk", window(1, 4))
    };
    let other = live("desk", window(0, 1));
    let changes = sessions.capture([other, dialog, live("desk", primary.clone())], |_| Some(Vec::new()));
    assert_eq!(changes["desk"], [primary.clone(), window(0, 1)]);
    let dialog = Observation {
        extra: true,
        ..live("desk", window(1, 5))
    };
    let changes = sessions.capture([live("desk", primary), dialog, live("desk", window(0, 1))], |owner| {
        changes.get(owner).cloned()
    });
    assert_eq!(changes, BTreeMap::new());
}

#[test]
fn a_child_remains_restorable_after_the_original_window_exits() {
    let mut sessions = Sessions::default();
    let first = Observation {
        extra: true,
        ..live("desk", window(2, 4))
    };
    let second = Observation {
        extra: true,
        ..live("desk", window(2, 5))
    };
    let changes = sessions.capture([first, second], |_| Some(vec![window(2, 1)]));
    assert_eq!(changes["desk"], [window(2, 4)]);
}

#[test]
fn capture_retains_unlaunched_profiles_and_only_removes_seen_windows_on_their_own_computer() {
    let mut sessions = Sessions::default();
    let initial = vec![window(0, 3), window(1, 4)];
    let first = sessions.capture([live("home", window(1, 5)), live("lab", window(0, 1))], |_| Some(initial.clone()));
    assert_eq!(first["home"], [window(0, 3), window(1, 5)]);
    assert_eq!(first["lab"], [window(0, 1), window(1, 4)]);
    let second = sessions.capture([live("lab", window(0, 1))], |owner| first.get(owner).cloned());
    assert_eq!(second["home"], [window(0, 3)]);
    assert!(!second.contains_key("lab"));
    let third = sessions.capture([], |owner| first.get(owner).cloned());
    assert_eq!(third["lab"], [window(1, 4)]);
    assert!(!third.contains_key("home"));
    assert_eq!(sessions.capture([], |_| Some(initial.clone())), BTreeMap::new());
}

#[test]
fn closing_freezes_each_requested_profile_but_allows_other_desks_to_change() {
    let mut sessions = Sessions::default();
    let original = sessions.capture([live("home", window(1, 1)), live("lab", window(2, 3))], |_| Some(Vec::new()));
    let ticket = sessions.begin_close(["home".into()].into(), 100).unwrap();
    let changes = sessions.capture([live("lab", window(2, 5))], |owner| original.get(owner).cloned());
    assert_eq!(changes, BTreeMap::from([("lab".into(), vec![window(2, 5)])]));
    let remaining: BTreeSet<String> = ["lab".into()].into();
    assert_eq!(
        sessions.poll_close(ticket, 180, true, Some(&remaining)),
        CloseStatus::Finished(true)
    );
    let changes = sessions.capture([live("lab", window(2, 5))], |owner| changes.get(owner).cloned());
    assert_eq!(changes, BTreeMap::new());
    assert_eq!(
        sessions.poll_close(ticket, 181, true, Some(&remaining)),
        CloseStatus::Finished(false)
    );
}

#[test]
fn interrupted_closes_cannot_report_success_from_a_missing_host_snapshot() {
    let mut sessions = Sessions::default();
    assert_eq!(sessions.begin_close(BTreeSet::new(), 0), None);
    assert_eq!(sessions.begin_close(["desk".into(), String::new()].into(), 0), None);
    let owners: BTreeSet<String> = ["desk".into(), "lab".into()].into();
    let active = ["lab".into()].into();
    let ticket = sessions.begin_close(owners.clone(), 100).unwrap();
    assert_eq!(
        sessions.poll_close(ticket, 110, true, None),
        CloseStatus::Wait(Duration::from_millis(80))
    );
    assert_eq!(
        sessions.poll_close(ticket, 5090, true, Some(&active)),
        CloseStatus::Wait(Duration::from_millis(10))
    );
    assert_eq!(sessions.poll_close(ticket, 5100, true, None), CloseStatus::Finished(false));
    let rejected = sessions.begin_close(owners.clone(), 6000).unwrap();
    assert_eq!(
        sessions.poll_close(rejected, 6001, false, Some(&BTreeSet::new())),
        CloseStatus::Finished(false)
    );
    let reversed = sessions.begin_close(owners, 6000).unwrap();
    assert_eq!(sessions.poll_close(reversed, 5999, true, None), CloseStatus::Finished(false));
    assert_eq!(sessions.closing.len(), 0);
}

#[test]
fn overlapping_close_callbacks_do_not_expose_a_partially_parked_computer() {
    let mut sessions = Sessions::default();
    let first = sessions.begin_close(["home".into()].into(), 10).unwrap();
    let second = sessions.begin_close(["home".into(), "lab".into()].into(), 20).unwrap();
    assert_ne!(first, second);
    assert_eq!(sessions.poll_close(first, 30, false, None), CloseStatus::Finished(false));
    assert_eq!(
        sessions.capture([live("home", window(0, 5))], |_| Some(Vec::new())),
        BTreeMap::new()
    );
    assert_eq!(
        sessions.poll_close(second, 50, true, Some(&BTreeSet::new())),
        CloseStatus::Finished(true)
    );
    let changes = sessions.capture([live("home", window(0, 5))], |_| Some(Vec::new()));
    assert_eq!(changes["home"], [window(0, 5)]);
}

#[test]
fn resume_skips_failed_or_withdrawn_launches_and_resolves_the_exact_primary_instance() {
    let mut plan = Resume::new(vec![window(1, 2), window(0, 3), window(2, 6)]);
    assert_eq!(plan.next_launch(), Some(&window(1, 2)));
    assert_eq!(plan.next_launch(), Some(&window(0, 3)));
    plan.launched();
    plan.launched();
    assert_eq!(plan.next_launch(), Some(&window(2, 6)));
    plan.launched();
    assert_eq!(plan.next_launch(), None);
    assert_eq!(plan.launched, [app(0), app(2)]);
    let targets = [
        Target {
            profile: app(1),
            token: "failed".into(),
            extra: false,
        },
        Target {
            profile: app(2),
            token: "later".into(),
            extra: false,
        },
        Target {
            profile: app(0),
            token: "child".into(),
            extra: true,
        },
        Target {
            profile: app(0),
            token: "primary".into(),
            extra: false,
        },
    ];
    assert_eq!(plan.focus_target(&targets), Some("primary"));
    assert_eq!(plan.focus_target(&targets[..3]), Some("child"));
    assert_eq!(plan.focus_target(&targets[..2]), Some("later"));
    assert_eq!(plan.focus_target(&targets[..1]), None);
}
