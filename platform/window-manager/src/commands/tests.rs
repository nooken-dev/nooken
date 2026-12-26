//! Desktop command tests.

use super::{Slot, order};

mod keyboard;
mod pointer;

#[test]
fn dock_order_wraps_and_stale_selections_restart_at_the_requested_end() {
    let windows: Vec<_> = [8, 1, 3].into_iter().filter_map(Slot::new).collect();
    assert_eq!(order::cycle(&windows, Slot::new(3), 1), Slot::new(8));
    assert_eq!(order::cycle(&windows, Slot::new(8), -1), Slot::new(3));
    assert_eq!(order::cycle(&windows, None, 1), Slot::new(8));
    assert_eq!(order::cycle(&windows, Slot::new(20), -1), Slot::new(3));
    assert_eq!(order::cycle(&[], None, 1), None);
}

#[test]
fn arbitrary_steps_do_not_overflow_or_drop_the_first_slot() {
    let windows: Vec<_> = [0, 8, 3].into_iter().filter_map(Slot::new).collect();
    for selected in &windows {
        for step in [i64::MIN, -300, -1, 0, 1, 300, i64::MAX] {
            let start = i128::try_from(windows.iter().position(|slot| selected == slot).unwrap()).unwrap();
            let expected = usize::try_from((start + i128::from(step)).rem_euclid(3)).unwrap();
            assert_eq!(order::cycle(&windows, Some(*selected), step), Some(windows[expected]));
        }
    }
}

#[test]
fn world_focus_preserves_the_current_screen_and_forgets_stale_connections() {
    let windows: Vec<_> = [9, 0, 3].into_iter().filter_map(Slot::new).collect();
    assert_eq!(order::front(&windows, Slot::new(0)), Slot::new(0));
    assert_eq!(order::front(&windows, Slot::new(8)), Slot::new(9));
    assert_eq!(order::front(&windows, None), Slot::new(9));
    assert_eq!(order::front(&[], Slot::new(8)), None);
}

#[test]
fn layouts_follow_picker_order_in_both_directions_even_after_removal() {
    let choices = ["dwindle", "floating", "tiled", "niri"];
    assert_eq!(order::layout(&choices, &"niri", 1), Some(&"dwindle"));
    assert_eq!(order::layout(&choices, &"dwindle", -1), Some(&"niri"));
    assert_eq!(order::layout(&choices, &"removed", -1), Some(&"tiled"));
    assert_eq!(order::layout(&choices, &"removed", 1), Some(&"dwindle"));
    assert_eq!(order::layout(&[], &"removed", 1), None);
}
