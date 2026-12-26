//! Native toplevel focus, queue and placement contracts.

use godot::builtin::{Basis, Rect2, Transform3D, Vector2, Vector3};

use super::{Arrival, Client, Clients, Floating, Interaction, Kind, NativeWindows, Release, Slot, Visibility, beside};

fn slot(number: i64) -> Slot {
    Slot::new(number).unwrap()
}

fn client(number: i64, token: &'static str, parent: Option<&'static str>) -> Client<&'static str> {
    Client {
        slot: slot(number),
        token,
        opener: parent,
        modal_parent: parent,
        visibility: Visibility::Visible,
    }
}

#[test]
fn foreground_follows_the_last_live_modal_and_terminates_on_cycles() {
    let mut clients = Clients(vec![
        client(0, "editor", None),
        client(1, "first", Some("editor")),
        client(2, "second", Some("editor")),
        client(3, "nested", Some("second")),
    ]);
    assert_eq!(clients.focus_target(slot(0)), slot(3));
    clients.0[3].visibility = Visibility::Suspended;
    assert_eq!(clients.focus_target(slot(0)), slot(3));
    clients.0[0].modal_parent = Some("nested");
    assert_eq!(clients.focus_target(slot(0)), slot(0));
    clients.0[2].visibility = Visibility::Ended;
    assert_eq!(clients.focus_target(slot(0)), slot(1));
    assert_eq!(clients.focus_target(slot(2)), slot(2));
    clients.0[1].modal_parent = None;
    assert_eq!(clients.focus_target(slot(0)), slot(0));
    assert_eq!(clients.focus_target(slot(10)), slot(10));
}

#[test]
fn closing_a_child_cannot_focus_a_missing_hidden_or_different_workspace_opener() {
    let mut clients = Clients(vec![client(0, "editor", None), client(1, "dialog", Some("editor"))]);
    clients.0[1].visibility = Visibility::Ended;
    assert_eq!(clients.restore_after(slot(1), &[slot(2), slot(0)]), Some(slot(0)));
    assert_eq!(clients.restore_after(slot(1), &[slot(2)]), None);
    clients.0[0].visibility = Visibility::Suspended;
    assert_eq!(clients.restore_after(slot(1), &[slot(0)]), None);
    clients.0[0].visibility = Visibility::Ended;
    assert_eq!(clients.restore_after(slot(1), &[slot(0)]), None);
    clients.0[0] = client(0, "browser", None);
    assert_eq!(clients.restore_after(slot(1), &[slot(0)]), None);
    clients.0[1] = client(1, "dialog", Some("dialog"));
    assert_eq!(clients.restore_after(slot(1), &[slot(1)]), None);
}

fn arrival(token: &'static str, kind: Kind) -> Arrival<&'static str> {
    Arrival {
        token,
        opener: "editor",
        kind,
    }
}

#[test]
fn a_delayed_bind_rechecks_the_selected_window_and_does_not_steal_focus() {
    let mut windows = NativeWindows::default();
    let mut clients = Clients(vec![client(0, "editor", None)]);
    windows.arrive(arrival("dialog", Kind::Transient));
    windows.arrive(arrival("dialog", Kind::Transient));
    windows.arrive(arrival("other", Kind::Regular));
    assert!(windows.next_window(&clients, Interaction::Busy, false).is_none());
    assert_eq!(windows.pending.len(), 2);
    let placement = windows.next_window(&clients, Interaction::Using(slot(0)), false).unwrap();
    assert!(placement.focus);
    assert_eq!(placement.origin, Some(slot(0)));
    assert_eq!(placement.kind, Kind::Transient);
    assert!(!windows.reserve(&"other"));
    let delayed = windows.next_window(&clients, Interaction::Using(slot(1)), false).unwrap();
    assert!(!delayed.focus);
    assert_eq!(*delayed.token, "dialog");
    clients.0[0].visibility = Visibility::Suspended;
    let hidden = windows.next_window(&clients, Interaction::Using(slot(0)), false).unwrap();
    assert!(!hidden.focus);
    assert_eq!(hidden.origin, Some(slot(0)));
    assert!(windows.reserve(&"dialog"));
    assert!(!windows.reserve(&"dialog"));
    clients.0[0] = client(0, "new", None);
    let remaining = windows.next_window(&clients, Interaction::Using(slot(0)), false).unwrap();
    assert_eq!(*remaining.token, "other");
    assert_eq!(remaining.origin, None);
    assert!(!remaining.focus);
    assert!(windows.reserve(&"other"));
    assert!(windows.next_window(&clients, Interaction::Background, false).is_none());
}

#[test]
fn duplicate_deliveries_skip_bound_windows_and_pictures_follow_connected_displays() {
    let mut windows = NativeWindows::default();
    let clients = Clients(vec![client(0, "editor", None)]);
    windows.arrive(arrival("editor", Kind::Regular));
    windows.arrive(arrival("video", Kind::Picture));
    let picture = windows.next_window(&clients, Interaction::Background, false).unwrap();
    assert_eq!(*picture.token, "video");
    assert_eq!(picture.kind, Kind::Picture);
    assert!(!picture.focus);
    let companion = windows.next_window(&clients, Interaction::Background, true).unwrap();
    assert_eq!(companion.kind, Kind::Regular);
    assert!(windows.reserve(&"video"));
    windows.arrive(arrival("editor", Kind::Regular));
    assert!(windows.next_window(&clients, Interaction::Background, false).is_none());
    assert_eq!(windows.pending.len(), 0);
}

fn floating() -> Floating {
    Floating {
        frame: Rect2::new(Vector2::new(20.0, 15.0), Vector2::new(600.0, 300.0)),
        owner: Rect2::new(Vector2::new(120.0, 60.0), Vector2::new(900.0, 540.0)),
        density: Vector2::new(2.0, 1.5),
        order: 0,
    }
}

fn released() -> NativeWindows<&'static str> {
    NativeWindows {
        release: Some(Release {
            source: slot(0),
            token: "source",
            point: Vector2::new(200.0, 180.0),
            when: 100,
        }),
        ..NativeWindows::default()
    }
}

#[test]
fn only_the_next_independent_child_can_consume_the_release_point() {
    let mut windows = released();
    let owner = Some(&"source");
    let centered = Vector2::new(250.0, 165.0);
    let cascade = centered + Vector2::new(104.0, 69.0);
    assert_eq!(windows.first_offset(floating(), owner, true, 105), centered);
    assert_eq!(windows.first_offset(floating(), Some(&"other"), false, 110), cascade);
    assert_eq!(windows.first_offset(floating(), owner, false, 1699), Vector2::new(225.0, 240.0));
    assert_eq!(windows.first_offset(floating(), owner, false, 1699), cascade);
    assert_eq!(released().first_offset(floating(), owner, false, 1700), cascade);
    assert_eq!(released().first_offset(floating(), owner, false, 99), cascade);
    let mut narrow = floating();
    narrow.frame.size.x = 100.0;
    assert_eq!(released().first_offset(narrow, owner, false, 110), Vector2::new(350.0, 240.0));
}

#[test]
fn recycling_or_completing_a_drop_prevents_late_pointer_placement() {
    let mut windows = released();
    windows.forget(slot(1));
    assert!(windows.release.is_some());
    windows.forget(slot(0));
    assert!(windows.release.is_none());
    let source = Some(slot(0));
    for (selected, token, expected) in [
        (source, Some(&"target"), true),
        (Some(slot(1)), Some(&"target"), false),
        (None, Some(&"target"), false),
        (source, Some(&"new"), false),
        (source, None, false),
    ] {
        let mut windows = released();
        assert_eq!(windows.focus_drop(source, selected, &"target", token), expected);
        assert!(windows.release.is_none());
    }
}

#[test]
fn unrelated_windows_alternate_on_the_physical_cascade_and_wrap_after_six() {
    let mut windows = released();
    let mut window = floating();
    window.owner = Rect2::default();
    for (index, factor) in [(-1, 0.0), (0, 0.0), (1, 1.0), (2, -2.0), (5, 5.0), (6, 0.0), (7, 1.0)] {
        window.order = index;
        assert_eq!(windows.first_offset(window, None, false, 100), Vector2::new(104.0, 69.0) * factor);
    }
    assert!(windows.release.is_some());
}

#[test]
fn spatial_placement_uses_the_opener_axis_and_leaves_a_gap() {
    let rotated = Basis::from_cols(Vector3::FORWARD, Vector3::UP, Vector3::RIGHT);
    let source = Transform3D::new(rotated, Vector3::new(1.0, 2.0, 3.0));
    assert_eq!(beside(source, 1.0).origin, source.origin + Vector3::FORWARD * 2.22);
    assert_eq!(beside(source, 3.0).origin, source.origin + Vector3::FORWARD * 3.22);
    assert_eq!(beside(source, 3.0).basis, rotated);
}
