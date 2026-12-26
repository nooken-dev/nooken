//! Companion output placement, capture and input routing contracts.

use godot::builtin::{Rect2, Vector2};

use super::{Companion, Page, Slot, WorkArea, Zoom, snap};

mod displays;
mod input;

fn slot(number: i64) -> Slot {
    Slot::new(number).unwrap()
}

#[test]
fn attachment_is_idempotent_and_preserves_dock_order() {
    let mut output = Companion::default();
    for number in [3, 1, 5, 1] {
        output.attach(slot(number));
    }
    assert_eq!(output.members().collect::<Vec<_>>(), [slot(3), slot(1), slot(5)]);
    assert_eq!(output.pages(), [Page::FIRST].into());
}

#[test]
fn cycling_uses_only_local_tasks_and_skips_unoccupied_pages() {
    let mut output = Companion::default();
    let last = Page::new(10).unwrap();
    for identifier in [6, 2, 4] {
        output.attach(slot(identifier));
    }
    assert!(output.choose_page(last, Some(slot(2))));
    assert_eq!(output.cycle_window(Some(slot(2)), 1), Some(slot(2)));
    assert_eq!(output.page.cycle(&output.pages(), -1), Some(Page::FIRST));
    assert!(output.choose_page(Page::FIRST, None));
    assert_eq!(output.cycle_window(Some(slot(6)), 1), Some(slot(4)));
    assert_eq!(output.cycle_window(Some(slot(4)), 1), Some(slot(6)));
    assert_eq!(output.cycle_window(Some(slot(6)), -1), Some(slot(4)));
    assert_eq!(output.page.cycle(&output.pages(), 1), Some(last));
    output.detach(slot(2));
    assert_eq!(output.page.cycle(&output.pages(), 1), None);
}

#[test]
fn moving_across_pages_never_imports_the_other_monitors_focus() {
    let mut output = Companion::default();
    let primary = slot(0);
    let secondary = slot(5);
    let second = Page::new(2).unwrap();
    let tenth = Page::new(10).unwrap();
    output.attach(primary);
    output.attach(secondary);
    assert!(output.choose_page(second, Some(secondary)));
    assert_eq!(output.members().collect::<Vec<_>>(), [secondary]);
    assert!(output.shows(secondary, false));
    assert!(!output.shows(secondary, true));
    assert!(!output.shows(primary, false));
    assert!(!output.choose_page(second, None));
    assert!(output.choose_page(tenth, Some(slot(22))));
    assert_eq!(output.pages(), [Page::FIRST, second, tenth].into());
    assert_eq!(output.members().next(), None);
    assert!(!output.focus(slot(22)));
    assert_eq!(output.page, tenth);
    assert!(output.focus(primary));
    assert_eq!(output.page, Page::FIRST);
    assert_eq!(output.pages(), [Page::FIRST, second].into());
    output.detach(secondary);
    assert_eq!(output.pages(), [Page::FIRST].into());
}

#[test]
fn fullscreen_stops_the_camera_only_after_covering_its_page() {
    let mut output = Companion::default();
    let front = slot(0);
    let sibling = slot(1);
    let elsewhere = slot(2);
    output.attach(elsewhere);
    output.choose_page(Page::new(2).unwrap(), None);
    output.attach(front);
    output.attach(sibling);
    assert!(!output.covers_camera(false));
    assert!(!output.behind_zoom(sibling, false));
    assert!(output.toggle(front, Some(front), true));
    assert!(!output.covers_camera(true));
    assert!(output.covers_camera(false));
    assert!(output.behind_zoom(sibling, false));
    assert!(!output.behind_zoom(front, false));
    assert!(!output.behind_zoom(sibling, true));
    assert!(!output.behind_zoom(elsewhere, false));
    assert!(!output.shows(sibling, false));
    assert!(output.toggle(front, Some(front), false));
    assert!(!output.covers_camera(false));
    assert!(output.behind_zoom(sibling, false));
    output.detach(front);
    assert!(!output.behind_zoom(sibling, false));
    assert!(output.shows(sibling, false));
}

#[test]
fn focus_redirection_prevents_zooming_a_modal_parent_and_detach_releases_the_camera() {
    let mut output = Companion::default();
    let parent = slot(0);
    let dialog = slot(2);
    output.attach(parent);
    output.attach(dialog);
    assert!(!output.toggle(parent, Some(dialog), false));
    assert_eq!(output.zoom, None);
    assert!(output.toggle(dialog, Some(dialog), false));
    assert_eq!(output.zoom, Some(Zoom::Maximized(dialog)));
    assert!(!output.shows(parent, false));
    assert!(output.shows(dialog, false));
    assert!(output.toggle(dialog, Some(dialog), true));
    assert_eq!(output.zoom, Some(Zoom::Fullscreen(dialog)));
    assert!(output.focus(dialog));
    assert_eq!(output.zoom, Some(Zoom::Fullscreen(dialog)));
    assert!(output.focus(parent));
    assert_eq!(output.zoom, None);
    assert!(output.toggle(parent, Some(parent), true));
    output.seat.frame(parent, true);
    output.detach(parent);
    assert_eq!(output.zoom, None);
    assert_eq!(output.seat.grabbed(), None);
    assert!(output.shows(dialog, false));
    output.attach(parent);
    assert!(!output.can_restore(parent));
}

fn area(width: f32, height: f32) -> WorkArea {
    WorkArea::new(Rect2::from_components(10.0, 15.0, width, height), 10.0, Vector2::new(208.0, 134.0)).unwrap()
}

#[test]
fn edge_anchors_survive_resize_and_explicit_zoom_but_detaching_a_drag_restores_free_placement() {
    let mut output = Companion::default();
    let client = slot(1);
    output.attach(client);
    let wide = area(1500.0, 900.0);
    let small = area(805.0, 601.0);
    let viewport = Vector2::new(825.0, 651.0);
    for edge in [
        Vector2::ZERO,
        Vector2::RIGHT,
        Vector2::new(0.0, 0.5),
        Vector2::new(1.0, 0.5),
        Vector2::DOWN,
        Vector2::new(0.5, 1.0),
        Vector2::ONE,
    ] {
        let original = snap(&wide, wide.room.position + wide.room.size * edge, 24.0, 1.5).unwrap();
        assert!(output.pin(client, wide.room, original));
        assert!(output.can_restore(client));
        assert_eq!(output.frame(client, &wide, viewport), Some(original));
        let resized = snap(&small, small.room.position + small.room.size * edge, 24.0, 1.0);
        assert_eq!(output.frame(client, &small, viewport), resized);
        assert!(output.toggle(client, Some(client), true));
        assert_eq!(output.frame(client, &small, viewport), Some(Rect2::new(Vector2::ZERO, viewport)));
        assert!(output.toggle(client, Some(client), true));
        assert_eq!(output.frame(client, &small, viewport), resized);
        output.unsnap(client);
        assert!(!output.can_restore(client));
        assert_eq!(output.frame(client, &small, viewport), None);
    }
}

#[test]
fn top_edge_maximizes_and_density_adjusts_the_snap_radius() {
    let mut output = Companion::default();
    let client = slot(1);
    output.attach(client);
    let work = area(1600.0, 900.0);
    let point = Vector2::new(work.room.center().x, 46.0);
    assert_eq!(snap(&work, point, 24.0, 1.0), None);
    assert_eq!(snap(&work, point, 24.0, 1.5), Some(work.room));
    assert_eq!(snap(&work, point, 24.0, 0.0), None);
    assert_eq!(snap(&work, Vector2::new(f32::NAN, 0.0), 24.0, 1.0), None);
    assert!(!output.pin(client, work.room, Rect2::default()));
    assert!(!output.pin(slot(2), work.room, work.room));
    assert!(output.pin(client, work.room, work.room));
    assert_eq!(output.zoom, Some(Zoom::Maximized(client)));
    output.choose_page(Page::new(3).unwrap(), None);
    assert_eq!(output.zoom, None);
}

#[test]
fn unchanged_buffers_stay_idle_and_reusing_a_slot_invalidates_the_submission_cache() {
    let mut output = Companion::default();
    let client = slot(8);
    assert!(!output.needs_frame(client, 2, true));
    output.attach(client);
    assert!(output.needs_frame(client, 2, false));
    assert!(!output.needs_frame(client, 2, false));
    assert!(output.needs_frame(client, 2, true));
    assert!(output.needs_frame(client, 4, false));
    assert!(!output.needs_frame(client, 4, false));
    output.detach(client);
    output.attach(client);
    assert!(output.needs_frame(client, 4, false));
}
