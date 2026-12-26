//! Workspace assignment, movement, pruning and restoration contracts.

use super::{Desktop, Navigation, Page, Slot, Workspaces};

fn slot(number: i64) -> Slot {
    Slot::new(number).unwrap()
}

#[test]
fn accepts_only_workspace_shortcut_numbers() {
    for invalid in [i64::MIN, -1, 0, 11, 257, i64::MAX] {
        assert_eq!(Page::new(invalid), None);
    }
    for number in 1..=10 {
        assert_eq!(Page::new(number).unwrap().number(), number);
    }
}

#[test]
fn computers_keep_independent_assignments_until_a_slot_is_reused() {
    let mut desktops = Workspaces::default();
    let screen = slot(0);
    desktops.desktops.entry("lab").or_default().select(Page(5));
    desktops.bind("lab", screen);
    let home = desktops.desktops.entry("home").or_default();
    home.select(Page(3));
    home.place(screen, Page(3));
    home.reveal(screen);
    home.remember_maximized(screen, None, false, false);
    assert_eq!(home.page(screen), Page(3));
    assert_eq!(desktops.desktops["lab"].page(screen), Page(5));
    desktops.bind("lab", screen);
    let home = desktops.desktops.get_mut("home").unwrap();
    assert_eq!(home.page(screen), Page::FIRST);
    assert_eq!(home.current, Page(3));
    assert!(!home.restore_maximized(Some(screen)));
    assert_eq!(home.focus(&[screen], None), None);
    desktops.forget(screen);
    assert_eq!(desktops.desktops["lab"].page(screen), Page::FIRST);
}

#[test]
fn cycling_includes_an_empty_active_page_but_skips_other_empty_pages() {
    let mut desktop = Desktop::default();
    let windows = [slot(1), slot(0), slot(2)];
    assert_eq!(desktop.cycle(&windows, 1), None);
    desktop.place(slot(0), Page(10));
    desktop.select(Page(5));
    assert_eq!(desktop.visible(&windows, false), [Page(1), Page(10)].into());
    assert_eq!(desktop.cycle(&windows, 1), Some(Page(10)));
    assert_eq!(desktop.cycle(&windows, -1), Some(Page(1)));
    assert_eq!(desktop.cycle(&windows, i64::MAX), Some(Page(10)));
    assert_eq!(desktop.cycle(&windows, i64::MIN), Some(Page(10)));
    assert!(!desktop.select(Page(5)));
    assert_eq!(desktop.previous, Some(Page(1)));
    assert!(desktop.select(desktop.previous.unwrap()));
    assert_eq!(desktop.previous, Some(Page(5)));
}

#[test]
fn pruning_discards_inactive_empty_layouts_once_and_keeps_minimized_windows() {
    let mut desktop = Desktop::default();
    desktop.select(Page(2));
    desktop.reveal(slot(0));
    desktop.select(Page(3));
    desktop.select(Page(4));
    assert_eq!(desktop.prune(&[Page(2)]), [Page(1), Page(3)]);
    assert_eq!(desktop.prune(&[Page(2)]), []);
    assert!(desktop.history.contains_key(&Page(4)));
    desktop.select(Page(2));
    assert_eq!(desktop.focus(&[], None), None);
    assert_eq!(desktop.focus(&[slot(0)], None), Some(slot(0)));
    desktop.forget(slot(0));
    desktop.select(Page(4));
    assert_eq!(desktop.prune(&[]), [Page(2)]);
}

#[test]
fn moving_the_last_window_can_leave_an_empty_page_or_follow_its_focus() {
    let mut desktop = Desktop::default();
    let window = slot(0);
    desktop.reveal(window);
    desktop.remember_maximized(window, None, false, false);
    let sent = desktop.navigate(Page(4), Navigation::Send(window)).unwrap();
    assert_eq!(sent.previous_layout, Some(Page(1)));
    assert_eq!(sent.destination, Page(1));
    assert_eq!(sent.preferred, None);
    assert_eq!(desktop.focus(&[window], sent.preferred), None);
    assert!(!desktop.restore_maximized(Some(window)));
    assert_eq!(desktop.navigate(Page(4), Navigation::Send(window)), None);
    let visit = desktop.navigate(Page(4), Navigation::Visit).unwrap();
    assert_eq!(visit.previous_layout, None);
    desktop.select(visit.destination);
    desktop.place(slot(1), Page(8));
    let followed = desktop.navigate(Page(8), Navigation::Follow(window)).unwrap();
    assert_eq!(followed.previous_layout, Some(Page(4)));
    assert_eq!(followed.destination, Page(8));
    desktop.select(followed.destination);
    assert_eq!(desktop.focus(&[slot(1), window], followed.preferred), Some(window));
}

#[test]
fn focus_history_respects_stacking_and_uses_only_visible_page_members() {
    let mut desktop = Desktop::default();
    let order = [slot(3), slot(1), slot(2), slot(0)];
    desktop.place(slot(3), Page(8));
    desktop.reveal(slot(0));
    assert_eq!(desktop.members(&order).collect::<Vec<_>>(), order[1..]);
    assert_eq!(desktop.focus(&order, None), Some(slot(0)));
    assert_eq!(desktop.focus(&order[..3], None), Some(slot(1)));
    assert_eq!(desktop.focus(&order, Some(slot(2))), Some(slot(2)));
    assert_eq!(desktop.focus(&order, Some(slot(3))), Some(slot(0)));
    assert_eq!(desktop.focus(&order, Some(slot(99))), Some(slot(0)));
    desktop.forget(slot(0));
    assert_eq!(desktop.focus(&order, None), Some(slot(1)));
}

#[test]
fn maximize_restoration_is_page_local_and_consumed_even_on_a_different_focus() {
    let mut desktop = Desktop::default();
    let window = slot(1);
    desktop.reveal(window);
    desktop.remember_maximized(window, None, false, false);
    desktop.select(Page(4));
    desktop.remember_maximized(window, None, false, false);
    assert!(!desktop.restore_maximized(Some(window)));
    desktop.select(Page(1));
    assert!(desktop.restore_maximized(Some(window)));
    assert!(!desktop.restore_maximized(Some(window)));
    desktop.remember_maximized(window, None, false, false);
    assert!(!desktop.restore_maximized(Some(slot(0))));
    assert!(!desktop.restore_maximized(Some(window)));
    desktop.remember_maximized(window, None, false, false);
    assert!(!desktop.restore_maximized(None));
    assert!(!desktop.restore_maximized(Some(window)));
}

#[test]
fn temporary_and_minimized_windows_do_not_override_normal_maximize_history() {
    let mut desktop = Desktop::default();
    let selected = slot(0);
    let temporary = slot(1);
    desktop.remember_maximized(selected, None, false, false);
    desktop.remember_maximized(temporary, Some(temporary), false, false);
    desktop.remember_maximized(temporary, None, true, false);
    desktop.remember_maximized(temporary, None, false, true);
    assert!(desktop.restore_maximized(Some(selected)));
}
