//! Stateful split regressions at the physical-pixel boundary.

use godot::builtin::{Rect2, Vector2, Vector2Axis as Axis};

use super::super::geometry::Slot;
use super::{Dwindle, Edge, neighbor};

/// Odd client dimensions around a ten-pixel divider.
const ROOM: Rect2 = Rect2::from_components(11.0, 15.0, 1581.0, 879.0);
/// Exact halves of 600 by 400 after two splits.
const WIDE: Rect2 = Rect2::from_components(10.0, 20.0, 1210.0, 810.0);
/// Stock preferred client dimensions.
const MINIMUM: Vector2 = Vector2::new(208.0, 134.0);

/// Construct a known local slot in the test fixture.
fn slot(number: i64) -> Slot {
    Slot::new(number).unwrap()
}

#[test]
fn hidden_slots_reserve_their_branch_even_if_omitted_from_the_live_list() {
    let mut tree = Dwindle::default();
    let windows = [slot(7), slot(2), slot(5)];
    tree.layout(ROOM, &windows, None, 10.0, &[], MINIMUM);
    let original = tree.projection.frames.entries.clone();
    let first = tree.projection.dividers[0].identifier;
    let inner = tree.projection.dividers[1].identifier;
    tree.layout(ROOM, &windows[1..], Some(slot(5)), 10.0, &[slot(7)], MINIMUM);
    assert_eq!(tree.projection.dividers.len(), 1);
    assert_eq!(tree.projection.dividers[0].identifier, inner);
    assert!(!tree.drag(first, Vector2::ZERO));
    tree.layout(ROOM, &windows, None, 10.0, &[], MINIMUM);
    assert_eq!(tree.projection.frames.entries, original);
    assert_eq!(tree.projection.dividers[0].identifier, first);
}

#[test]
fn temporary_minimum_does_not_overwrite_a_dragged_preference() {
    let mut tree = Dwindle::default();
    let windows = [slot(1), slot(4)];
    tree.layout(WIDE, &windows, None, 10.0, &[], MINIMUM);
    let handle = tree.projection.dividers[0].identifier;
    assert!(tree.drag(handle, Vector2::new(735.0, 0.0)));
    tree.layout(Rect2::from_components(0.0, 0.0, 428.0, 380.0), &windows, None, 10.0, &[], MINIMUM);
    let constrained = tree.projection.dividers[0].handle.center();
    assert!(!tree.drag(handle, constrained));
    tree.layout(WIDE, &windows, None, 10.0, &[], MINIMUM);
    assert_eq!(
        tree.projection.frames.bounds(slot(1)),
        Some(Rect2::from_components(10.0, 20.0, 720.0, 810.0))
    );
}

#[test]
fn a_hidden_insertion_preserves_the_next_split_override() {
    let mut tree = Dwindle {
        next_axis: Some(Axis::Y),
        ..Default::default()
    };
    let windows = [slot(1), slot(3), slot(7)];
    tree.layout(WIDE, &windows[..2], Some(slot(1)), 10.0, &[slot(3)], MINIMUM);
    assert_eq!(tree.next_axis, Some(Axis::Y));
    tree.layout(WIDE, &windows, Some(slot(7)), 10.0, &[slot(3)], MINIMUM);
    assert_eq!(tree.next_axis, None);
    assert_eq!(tree.projection.dividers[0].axis, Axis::Y);
}

#[test]
fn outer_edge_resize_moves_the_matching_ancestor_before_a_nearer_opposite_edge() {
    let mut tree = Dwindle::default();
    let windows = [slot(1), slot(2), slot(3)];
    tree.layout(WIDE, &windows[..2], None, 10.0, &[], MINIMUM);
    tree.next_axis = Some(Axis::X);
    tree.layout(WIDE, &windows, Some(slot(2)), 10.0, &[], MINIMUM);
    assert!(tree.resize(slot(2), Axis::X, Some(Edge::Leading), 20.0));
    tree.layout(WIDE, &windows, None, 10.0, &[], MINIMUM);
    assert_eq!(
        tree.projection.frames.bounds(slot(1)),
        Some(Rect2::from_components(10.0, 20.0, 580.0, 810.0))
    );
    assert_eq!(
        tree.projection.frames.bounds(slot(2)),
        Some(Rect2::from_components(600.0, 20.0, 305.0, 810.0))
    );
}

#[test]
fn clearing_retires_handles_even_when_slots_are_reused() {
    let mut tree = Dwindle::default();
    let windows = [slot(1), slot(2)];
    tree.layout(WIDE, &windows, None, 10.0, &[], MINIMUM);
    let retired = tree.projection.dividers[0].identifier;
    tree.clear();
    tree.layout(WIDE, &windows, None, 10.0, &[], MINIMUM);
    assert!(!tree.drag(retired, Vector2::ZERO));
    assert_ne!(tree.projection.dividers[0].identifier, retired);
}

#[test]
fn all_hidden_windows_and_an_empty_viewport_release_hit_targets() {
    let mut tree = Dwindle::default();
    let windows = [slot(1), slot(2), slot(4)];
    tree.layout(WIDE, &windows, None, 10.0, &[], MINIMUM);
    let original = tree.projection.frames.entries.clone();
    tree.layout(WIDE, &windows, None, 10.0, &windows, MINIMUM);
    assert!(tree.projection.frames.entries.is_empty() && tree.projection.dividers.is_empty());
    tree.layout(Rect2::default(), &windows, None, 10.0, &[], MINIMUM);
    assert!(!tree.swap(slot(2), slot(4)));
    tree.layout(WIDE, &windows, None, 10.0, &[], MINIMUM);
    assert_eq!(tree.projection.frames.entries, original);
}

#[test]
fn aligned_edges_outrank_nearer_diagonals_for_keyboard_focus() {
    let mut tree = Dwindle::default();
    tree.projection.frames.entries = vec![
        (slot(4), Rect2::from_components(0.0, 0.0, 100.0, 100.0)),
        (slot(6), Rect2::from_components(110.0, 110.0, 40.0, 40.0)),
        (slot(7), Rect2::from_components(180.0, 40.0, 120.0, 100.0)),
    ];
    assert_eq!(neighbor(&tree.projection.frames, slot(4), Vector2::RIGHT), Some(slot(7)));
    assert_eq!(neighbor(&tree.projection.frames, slot(4), Vector2::DOWN), Some(slot(6)));
    assert_eq!(neighbor(&tree.projection.frames, slot(4), Vector2::ZERO), None);
}

#[test]
fn deep_splits_share_space_and_leave_a_keyboard_adjustment_on_each_axis() {
    let room = Rect2::from_components(-25.0, -90.0, 980.0, 540.0);
    let windows: Vec<_> = (0..10).map(slot).collect();
    for axis in [Axis::X, Axis::Y] {
        let mut tree = Dwindle::default();
        for (index, &window) in windows.iter().enumerate() {
            tree.next_axis = Some(axis);
            tree.layout(room, &windows[..=index], Some(window), 12.0, &[], MINIMUM);
        }
        let before = tree.projection.frames.bounds(slot(9)).unwrap();
        assert!(tree.resize(slot(9), axis, None, 5.0));
        tree.layout(room, &windows, Some(slot(9)), 12.0, &[], MINIMUM);
        let after = tree.projection.frames.bounds(slot(9)).unwrap();
        let mut expected = before.size;
        expected[axis] += 5.0;
        assert_eq!(after.size, expected);
        assert!(
            tree.projection
                .frames
                .entries
                .iter()
                .all(|(_, frame)| room.encloses(*frame) && frame.has_area())
        );
    }
}
