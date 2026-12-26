//! Interaction regressions at the layout and focus boundary.

use super::*;
use crate::geometry::WorkArea;

/// Use the same bounds as a live desktop with the dock reserved.
fn area() -> WorkArea {
    WorkArea::new(Rect2::from_components(10.0, 10.0, 1260.0, 712.0), 12.0, Vector2::new(208.0, 134.0)).unwrap()
}

#[test]
fn only_a_settled_fullscreen_client_can_hide_the_world() {
    let slot = Slot::new(2).unwrap();
    let mut desktop = Presentation::Desktop;
    assert!(!desktop.covers_world(false));
    assert!(!desktop.expands_over_page());
    desktop.set_maximized(Some(slot));
    assert!(desktop.expands_over_page());
    assert!(!desktop.covers_world(false));
    desktop.fullscreen(slot, false);
    assert!(desktop.expands_over_page());
    assert!(!desktop.covers_world(true));
    assert!(desktop.covers_world(false));
    for mut private in [Presentation::Conversation(slot), Presentation::Panel(slot, PanelExtent::Original)] {
        private.fullscreen(slot, true);
        assert!(!private.expands_over_page());
        assert!(!private.covers_world(true));
        assert!(private.covers_world(false));
    }
}

#[test]
fn conversation_restores_its_own_mode_after_fullscreen() {
    let selected = Slot::new(0).unwrap();
    let other = Slot::new(1).unwrap();
    let mut mode = Presentation::Conversation(selected);
    mode.fullscreen(selected, true);
    assert_eq!(mode.maximized(), Some(selected));
    mode.reveal(selected, false);
    assert_eq!(
        mode,
        Presentation::Fullscreen {
            slot: selected,
            conversation: true
        }
    );
    mode.fullscreen(selected, true);
    assert_eq!(mode, Presentation::Conversation(selected));
    mode.reveal(other, false);
    assert_eq!(mode, Presentation::Desktop);
    mode.reveal(selected, true);
    assert_eq!(mode, Presentation::Maximized(selected));
    mode.fullscreen(selected, false);
    assert!(mode.release(selected));
    assert_eq!(mode, Presentation::Desktop);
    assert!(!mode.release(selected));
}

#[test]
fn panel_zoom_and_fullscreen_preserve_its_center_and_return_to_the_single_panel() {
    let slot = Slot::new(7).unwrap();
    let original = Presentation::Panel(slot, PanelExtent::Original);
    let mut mode = original;
    mode.zoom(slot, false);
    assert_eq!(mode.panel(), Some(slot));
    assert_eq!(mode.maximized(), Some(slot));
    mode.zoom(slot, false);
    assert_eq!(mode, original);
    mode.fullscreen(slot, false);
    assert_eq!(mode.fullscreen_slot(), Some(slot));
    assert_eq!(mode.panel(), Some(slot));
    mode.fullscreen(slot, false);
    assert_eq!(mode, original);
    mode.set_maximized(Some(slot));
    mode.set_fullscreen(Some(slot));
    mode.set_fullscreen(None);
    assert_eq!(mode, original);
    mode.set_maximized(Some(slot));
    mode.set_maximized(None);
    assert_eq!(mode, original);
    mode.set_fullscreen(Some(slot));
    assert!(mode.release(slot));
    assert_eq!(mode, Presentation::Desktop);
}

#[test]
fn reopening_a_panel_on_the_normal_desktop_releases_its_centering() {
    let slot = Slot::new(5).unwrap();
    let mut mode = Presentation::Panel(slot, PanelExtent::Maximized);
    mode.reveal(slot, false);
    assert_eq!(mode, Presentation::Maximized(slot));
    mode.reveal(Slot::new(1).unwrap(), false);
    assert_eq!(mode, Presentation::Desktop);
}

#[test]
fn removed_slots_cannot_leave_a_hidden_exclusive_view() {
    let original = Slot::new(2).unwrap();
    let next = Slot::new(4).unwrap();
    for mut mode in [
        Presentation::Panel(original, PanelExtent::Original),
        Presentation::Panel(original, PanelExtent::Maximized),
        Presentation::Panel(original, PanelExtent::Fullscreen),
        Presentation::Conversation(original),
        Presentation::Maximized(original),
        Presentation::Fullscreen {
            slot: original,
            conversation: false,
        },
    ] {
        mode.reconcile(&[original, next]);
        assert_eq!(mode.exclusive(), Some(original));
        assert!(!mode.release(next));
        mode.reconcile(&[next]);
        assert_eq!(mode, Presentation::Desktop);
    }
}

#[test]
fn focus_prefers_visible_relatives_and_then_the_topmost_survivor() {
    let [parent, adjacent, hidden, first] = [0, 1, 2, 3].map(|number| Slot::new(number).unwrap());
    let candidates = [first, parent, adjacent];
    assert_eq!(preferred(&candidates, [parent, adjacent]), Some(parent));
    assert_eq!(preferred(&candidates, [hidden, adjacent, parent]), Some(adjacent));
    assert_eq!(preferred(&candidates, [hidden]), Some(first));
    assert_eq!(preferred(&[], [first]), None);
}

#[test]
fn automatic_monitor_selection_respects_pending_and_local_screens() {
    let [distant, local, pending] = [0, 1, 2].map(|number| Slot::new(number).unwrap());
    let empty = [distant, pending, local];
    assert_eq!(available(&empty, &[pending, local], None, Some(pending)), Some(local));
    assert_eq!(available(&empty, &[local], Some(pending), Some(pending)), Some(pending));
    assert_eq!(available(&[distant], &[local], None, None), Some(distant));
    assert_eq!(available(&[pending], &[], None, Some(pending)), None);
}

#[test]
fn anchors_survive_dock_and_resolution_changes_without_pixel_drift() {
    let workspace = area();
    let larger = WorkArea::new(room(Vector2::new(1920.0, 1080.0), 10.0, 72.5, true), 12.0, workspace.minimum).unwrap();
    assert_eq!(larger.room, Rect2::from_components(10.0, 83.0, 1900.0, 987.0));
    for edge in [
        Vector2::ZERO,
        Vector2::ONE,
        Vector2::new(0.0, 0.5),
        Vector2::new(0.5, 1.0),
        Vector2::new(1.0, 0.5),
    ] {
        let original = projection::snapped(&workspace, edge).unwrap();
        assert_eq!(projection::anchor(workspace.room, original), Some(edge));
        let changed = projection::snapped(&larger, edge).unwrap();
        assert_eq!(projection::anchor(larger.room, changed), Some(edge));
        assert!(larger.room.encloses(changed));
    }
    assert_eq!(projection::anchor(workspace.room, workspace.room), None);
    assert_eq!(projection::anchor(workspace.room, Rect2::default()), None);
}

#[test]
fn a_panel_keeps_the_tiled_frame_and_fullscreen_ignores_the_dock() {
    let slot = Slot::new(1).unwrap();
    let bounds = area().room;
    let viewport = Vector2::new(1280.0, 800.0);
    let tile = Rect2::from_components(10.0, 10.0, 624.0, 712.0);
    let frame = |mode| projection::placement(mode, slot, bounds, viewport, Some(Vector2::new(0.8, 0.92)), tile);
    assert_eq!(frame(Presentation::Panel(slot, PanelExtent::Original)), tile);
    assert_eq!(frame(Presentation::Maximized(slot)), bounds);
    assert_eq!(
        frame(Presentation::Fullscreen { slot, conversation: false }),
        Rect2::new(Vector2::ZERO, viewport)
    );
    assert_eq!(frame(Presentation::Conversation(slot)).size, Vector2::new(1008.0, 655.0));
}
