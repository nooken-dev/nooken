//! Cross-layout policy tests using the same tree, grid and scrolling engines as the desktop.

use godot::builtin::{RealConv, Rect2, Vector2, Vector2Axis as Axis, Vector2i, real};

use super::commands::ClientSize;
use super::pointer::{Boundary, Button, Input, ResizePreview};
use super::{Action, Dwindle, Frames, Mode, Preferences, Request, Scrolling, Slot, Tiles, Workspace};

/// Two equal 600-pixel panes around a ten-pixel primary divider.
const ROOM: Rect2 = Rect2::from_components(10.0, 20.0, 1210.0, 810.0);
/// Physical handle at the midpoint of the test desktop.
const HANDLE: Rect2 = Rect2::from_components(610.0, 20.0, 10.0, 810.0);

/// Each fixture has two durable native layouts and one desktop session.
#[derive(Default)]
struct Desktop {
    /// Current selection and per-client preferences.
    tiles: Tiles,
    /// Native split hierarchy.
    tree: Dwindle,
    /// Native scrolling columns.
    strip: Scrolling,
}

impl Desktop {
    /// Borrow the same objects across reflows, just as the Godot adapter does.
    fn selected(&mut self) -> Workspace<'_> {
        Workspace {
            tiles: &mut self.tiles,
            tree: &mut self.tree,
            strip: &mut self.strip,
        }
    }
}

/// Construct a valid fixture slot. Zero is a legitimate client.
fn slot(number: i64) -> Slot {
    Slot::new(number).unwrap()
}

/// A desktop projection with the normal preferred tile dimensions.
fn request(mode: Mode) -> Request {
    Request {
        mode,
        room: ROOM,
        focused: None,
        gap: 10.0,
        minimum: Vector2::new(208.0, 134.0),
        ratio: 0.5,
    }
}

/// A floating client without a pending configure request.
fn client() -> ClientSize {
    ClientSize {
        requested: Vector2i::ZERO,
        original: Vector2i::new(540, 400),
        room: ROOM.size,
    }
}

/// Project a pair of live, visible windows.
fn pair(desk: &mut Workspace<'_>, mode: Mode) {
    let windows = [slot(0), slot(1)];
    desk.calculate(&request(mode), &windows, &windows);
}

/// Dispatch one event with no floating clients in the way.
fn pointer(desk: &mut Workspace<'_>, point: Vector2, event: Input) -> Action {
    desk.pointer(point, event, std::iter::empty())
}

#[test]
fn named_layout_wins_before_legacy_flags_or_an_inherited_default() {
    for mode in [Mode::Dwindle, Mode::Tiled, Mode::Floating, Mode::Niri] {
        assert_eq!(Mode::saved(mode.name(), Some(false)), Some(mode));
    }
    assert_eq!(Mode::saved("unknown", Some(false)), Some(Mode::Floating));
    assert_eq!(Mode::saved("", Some(true)), Some(Mode::Tiled));
    assert_eq!(Mode::saved("", None), None);
    assert_eq!(Mode::saved("obsolete", None), None);
}

#[test]
fn one_window_tiling_and_width_memory_follow_the_session_until_slot_reuse() {
    let mut preferences = Preferences::default();
    let members = [slot(0), slot(5), slot(7)];
    preferences.floating.insert(slot(9));
    assert_eq!(preferences.toggle(slot(5), false, &members), Action::SelectDwindle { tidy: false });
    assert_eq!(preferences.floating, [slot(0), slot(7), slot(9)].into());
    assert_eq!(preferences.toggle(slot(0), true, &members), Action::Refresh { unzoom: true });
    assert_eq!(preferences.toggle(slot(0), true, &members), Action::Unsnap { unzoom_first: false });
    assert_eq!(preferences.width_delta(slot(0), 410.0, true), None);
    assert_eq!(preferences.width_delta(slot(0), 410.0, false), Some(0.0));
    assert_eq!(preferences.width_delta(slot(0), 432.0, false), Some(-22.0));
    preferences.remove(slot(0));
    assert_eq!(preferences.width_delta(slot(0), 432.0, false), None);
    assert_eq!(preferences.floating, [slot(7), slot(9)].into());
}

#[test]
fn title_drops_respect_live_stacking_order_floating_exceptions_and_strip_clipping() {
    let mut settings = Preferences::default();
    settings.floating.insert(slot(6));
    let frames = [(slot(6), ROOM), (slot(1), ROOM), (slot(4), HANDLE), (slot(2), ROOM)];
    let hit = |point, clip| settings.drop_target(slot(1), point, clip, frames);
    assert_eq!(hit(HANDLE.center(), None), Some(slot(4)));
    assert_eq!(hit(ROOM.position, None), Some(slot(2)));
    assert_eq!(hit(ROOM.position, Some(HANDLE)), None);
    assert_eq!(hit(HANDLE.end(), Some(HANDLE)), None);
    assert_eq!(hit(Vector2::new(f32::NAN, 100.0), None), None);
}

#[test]
fn minimization_and_floating_restore_each_native_layout_in_live_order() {
    let live = [slot(0), slot(5), slot(2), slot(9)];
    for mode in [Mode::Dwindle, Mode::Tiled, Mode::Niri, Mode::Floating] {
        let mut desktop = Desktop::default();
        let mut desk = desktop.selected();
        let layout = request(mode);
        desk.calculate(&layout, &live, &live);
        let initial = desk.frames().entries.clone();
        desk.tiles.preferences.floating.insert(slot(2));
        desk.calculate(&layout, &live, &[slot(9), slot(2), slot(0)]);
        let active: Vec<_> = desk.frames().entries.iter().map(|(slot, _)| *slot).collect();
        if mode == Mode::Floating {
            assert_eq!(active, []);
        } else {
            assert_eq!(active, [slot(0), slot(9)]);
        }
        assert_eq!(desk.boundaries().count(), usize::from(matches!(mode, Mode::Dwindle | Mode::Tiled)));
        desk.tiles.preferences.floating.clear();
        desk.calculate(&layout, &live, &live);
        assert_eq!(desk.frames().entries, initial);
        desk.calculate(
            &Request {
                room: Rect2::default(),
                ..layout
            },
            &live,
            &live,
        );
        assert_eq!(desk.frames().entries, []);
        assert_eq!(desk.boundaries().count(), 0);
    }
}

#[test]
fn split_guides_do_not_reconfigure_clients_until_the_initiating_button_is_released() {
    for mode in [Mode::Dwindle, Mode::Tiled] {
        let mut desktop = Desktop::default();
        let mut desk = desktop.selected();
        pair(&mut desk, mode);
        let initial = desk.frames().entries.clone();
        let press = HANDLE.center() - Vector2::new(3.0, 0.0);
        let release = press + Vector2::new(120.0, 0.0);
        let expected = Rect2::from_components(730.0, 20.0, 10.0, 810.0);
        assert!(desk.accepts(press));
        assert!(!desk.accepts(HANDLE.end()));
        assert_eq!(desk.pointer(press, Input::Press, [HANDLE].into_iter()), Action::Ignore);
        assert_eq!(pointer(&mut desk, press, Input::Motion), Action::Consume);
        assert_eq!(pointer(&mut desk, press, Input::Press), Action::Capture);
        assert!(desk.accepts(release));
        assert_eq!(pointer(&mut desk, press, Input::Motion), Action::Guide(HANDLE));
        for _ in 0..10 {
            assert_eq!(pointer(&mut desk, release, Input::Motion), Action::Guide(expected));
        }
        assert_eq!(pointer(&mut desk, release, Input::Release(Button::Right)), Action::Guide(expected));
        assert_eq!(desk.frames().entries, initial);
        assert_eq!(
            pointer(&mut desk, release, Input::Release(Button::Left)),
            Action::Save {
                ratio: 0.6,
                animate: false
            }
        );
        assert_eq!(pointer(&mut desk, release, Input::Release(Button::Left)), Action::Ignore);
        let windows = [slot(0), slot(1)];
        desk.calculate(
            &Request {
                ratio: 0.6,
                ..request(mode)
            },
            &windows,
            &windows,
        );
        assert_eq!(
            desk.frames().bounds(slot(0)).unwrap().end(),
            expected.position + Vector2::new(0.0, 810.0)
        );
        assert_eq!(
            pointer(&mut desk, expected.center(), Input::Reset),
            Action::Save { ratio: 0.5, animate: true }
        );
    }
}

#[test]
fn live_split_preview_matches_release_without_replacing_the_committed_layout() {
    let windows = [slot(0), slot(1), slot(2)];
    for mode in [Mode::Dwindle, Mode::Tiled] {
        let mut desktop = Desktop::default();
        let mut desk = desktop.selected();
        let layout = request(mode);
        desk.calculate(&layout, &windows, &windows);
        let initial = desk.frames().entries.clone();
        let (axis, press, affected) = match desk.boundaries().last().unwrap() {
            Boundary::Grid(divider, area) => (divider.axis, divider.handle.center(), area.room),
            Boundary::Split(divider) => (divider.axis, divider.handle.center(), divider.area),
        };
        let mut moved = press;
        moved[axis] -= 10_000.0;

        assert_eq!(pointer(&mut desk, press, Input::Press), Action::Capture);
        let geometry = |desk: &Workspace<'_>| match desk.resize_preview(moved, 0.0).unwrap() {
            ResizePreview::Split(projection) => (projection.frames, projection.dividers.last().unwrap().handle),
            ResizePreview::Grid(frames, divider, _) => (frames, divider.handle),
            ResizePreview::Column(..) => panic!("expected split geometry"),
        };
        let (preview, handle) = geometry(&desk);
        assert_ne!(preview.entries, initial);
        for &(window, frame) in &initial {
            if !affected.encloses(frame) {
                assert_eq!(preview.bounds(window), Some(frame));
            }
        }
        assert_eq!(desk.frames().entries, initial);
        desk.tiles.drag = None;
        assert!(desk.resize_preview(moved, 0.0).is_none());
        assert_eq!(desk.frames().entries, initial);

        assert_eq!(pointer(&mut desk, press, Input::Press), Action::Capture);
        let Action::Save { ratio, animate: false } = pointer(&mut desk, moved, Input::Release(Button::Left)) else {
            panic!("expected a final split ratio");
        };
        desk.calculate(&Request { ratio, ..layout }, &windows, &windows);
        assert_eq!(desk.frames().entries, preview.entries);
        let committed = match desk.boundaries().last().unwrap() {
            Boundary::Grid(divider, _) => divider.handle,
            Boundary::Split(divider) => divider.handle,
        };
        assert_eq!(committed, handle);
    }
}

#[test]
fn live_column_width_moves_the_whole_stack_and_preserves_later_widths() {
    let windows = [slot(0), slot(1), slot(2), slot(3)];
    let mut desktop = Desktop::default();
    let mut desk = desktop.selected();
    let layout = Request {
        focused: Some(slot(1)),
        ..request(Mode::Niri)
    };
    desk.calculate(&layout, &windows, &windows);
    assert!(desk.strip.toggle_stack(slot(2)));
    desk.calculate(&layout, &windows, &windows);
    let initial = desk.frames().entries.clone();
    let first = desk.frames().bounds(slot(1)).unwrap();
    let second = desk.frames().bounds(slot(2)).unwrap();
    let later = desk.frames().bounds(slot(3)).unwrap();
    let press = first.position + Vector2::new(9.0, 10.0);
    let moved = press - Vector2::new(140.0, 0.0);
    assert!(desk.begin_size(slot(1), press, first));
    let Some(ResizePreview::Column(preview, offset)) = desk.resize_preview(moved, 0.0) else {
        panic!("expected an anchored strip");
    };
    let growth = Vector2::new(140.0, 0.0);
    assert!((offset - 140.0).abs() <= f64::EPSILON);
    assert_eq!(preview.bounds(slot(1)).unwrap().size, first.size + growth);
    assert_eq!(preview.bounds(slot(2)).unwrap().size, second.size + growth);
    let shifted = preview.bounds(slot(3)).unwrap();
    assert_eq!(shifted.size, later.size);
    assert_eq!(shifted.position, later.position + growth);
    assert_eq!(desk.frames().entries, initial);
    assert_eq!(pointer(&mut desk, moved, Input::Release(Button::Right)), Action::CommitColumn);
    desk.calculate(&layout, &windows, &windows);
    assert_eq!(desk.frames().entries, preview.entries);
}

#[test]
fn a_resize_during_scroll_uses_the_visible_sample_before_full_reveal() {
    let windows = [slot(0), slot(1), slot(2)];
    let mut desktop = Desktop::default();
    let mut desk = desktop.selected();
    let layout = Request {
        focused: Some(slot(1)),
        ..request(Mode::Niri)
    };
    desk.calculate(&layout, &windows, &windows);
    assert!(desk.strip.resize(slot(1), Axis::X, 140.0));
    desk.calculate(&layout, &windows, &windows);

    let mut presented = desk.frames().bounds(slot(1)).unwrap();
    let sample = 1.0;
    presented.position.x -= real::from_f64(sample);
    assert!(presented.end().x > ROOM.end().x);
    let press = presented.position + Vector2::new(9.0, 10.0);
    assert!(desk.begin_size(slot(1), press, presented));
    let Some(ResizePreview::Column(preview, offset)) = desk.resize_preview(press + Vector2::LEFT, sample) else {
        panic!("expected an anchored strip");
    };
    assert!((offset - (sample + 1.0)).abs() <= f64::EPSILON);
    let after = preview.bounds(slot(1)).unwrap();
    assert_eq!(after.end() - Vector2::new(real::from_f64(offset), 0.0), presented.end());
}

#[test]
fn modifier_drag_uses_the_nearest_ancestor_and_reflow_retires_old_capture() {
    let mut desktop = Desktop::default();
    let mut desk = desktop.selected();
    let windows = [slot(0), slot(1), slot(2)];
    desk.calculate(&request(Mode::Dwindle), &windows, &windows);
    let point = Vector2::new(1050.0, 385.0);
    let motion = point + Vector2::new(200.0, -65.0);
    assert!(desk.begin_size(slot(1), point, Rect2::default()));
    let guide = Action::Guide(Rect2::from_components(620.0, 355.0, 600.0, 10.0));
    assert_eq!(pointer(&mut desk, motion, Input::Release(Button::Left)), guide);
    assert_eq!(
        pointer(&mut desk, motion, Input::Release(Button::Right)),
        Action::Save {
            ratio: 0.5,
            animate: false
        }
    );
    desk.calculate(&request(Mode::Dwindle), &windows, &windows);
    assert_eq!(desk.tree.projection.dividers[1].handle.position, Vector2::new(620.0, 355.0));
    assert!(desk.begin_size(slot(0), Vector2::new(602.0, 354.0), Rect2::default()));
    let moved = Vector2::new(632.0, 450.0);
    assert_eq!(
        pointer(&mut desk, moved, Input::Motion),
        Action::Guide(Rect2::from_components(640.0, 20.0, 10.0, 810.0))
    );
    desk.tiles.hide_dividers();
    assert!(!desk.accepts(HANDLE.center()));
    assert_eq!(pointer(&mut desk, moved, Input::Release(Button::Right)), Action::Ignore);
    assert!(!desk.begin_size(slot(0), point, Rect2::default()));
    // The lower pane's center is now closer to the left pane's center.
    assert_eq!(
        desk.direction(slot(0), Vector2::RIGHT, false, false, Frames::default()),
        Action::Focus(slot(2))
    );
}

#[test]
fn guide_and_commit_use_the_same_descendant_minimum_at_either_limit() {
    for displacement in [-10000.0, 10000.0] {
        let mut desktop = Desktop::default();
        let mut desk = desktop.selected();
        pair(&mut desk, Mode::Dwindle);
        let point = HANDLE.center() + Vector2::new(displacement, 0.0);
        assert_eq!(pointer(&mut desk, HANDLE.center(), Input::Press), Action::Capture);
        let Action::Guide(preview) = pointer(&mut desk, point, Input::Motion) else {
            panic!("expected the clamped guide");
        };
        assert!(matches!(
            pointer(&mut desk, point, Input::Release(Button::Left)),
            Action::Save { animate: false, .. }
        ));
        pair(&mut desk, Mode::Dwindle);
        assert_eq!(desk.tree.projection.dividers[0].handle, preview);
        assert!(desk.frames().entries.iter().all(|(_, frame)| frame.size.x >= 208.0));
    }
}

#[test]
fn a_column_drag_uses_the_presented_frame_and_clips_the_guide() {
    let mut desktop = Desktop::default();
    let mut desk = desktop.selected();
    pair(&mut desk, Mode::Niri);
    let presented = Rect2::from_components(-180.0, 20.0, 600.0, 810.0);
    let press = Vector2::new(90.0, 400.0);
    let end = Vector2::new(30.0, 400.0);
    assert!(desk.begin_size(slot(0), press, presented));
    let expected = Action::Guide(Rect2::from_components(10.0, 20.0, 470.0, 810.0));
    assert_eq!(pointer(&mut desk, end, Input::Motion), expected);
    assert_eq!(pointer(&mut desk, end, Input::Release(Button::Left)), expected);
    assert_eq!(desk.frames().bounds(slot(0)).unwrap().size, Vector2::new(600.0, 810.0));
    assert_eq!(pointer(&mut desk, end, Input::Release(Button::Right)), Action::CommitColumn);
    pair(&mut desk, Mode::Niri);
    assert_eq!(desk.frames().bounds(slot(0)).unwrap().size, Vector2::new(660.0, 810.0));
    assert_eq!(desk.frames().bounds(slot(1)).unwrap().size, Vector2::new(600.0, 810.0));
}

#[test]
fn grid_keyboard_resize_and_swap_are_relative_to_the_selected_pane() {
    let mut desktop = Desktop::default();
    let mut desk = desktop.selected();
    pair(&mut desk, Mode::Tiled);
    assert_eq!(
        desk.resize(slot(0), Axis::X, 120.0, client()),
        Action::Save { ratio: 0.6, animate: true }
    );
    assert_eq!(
        desk.resize(slot(1), Axis::X, 120.0, client()),
        Action::Save { ratio: 0.4, animate: true }
    );
    assert_eq!(desk.resize(slot(1), Axis::Y, 120.0, client()), Action::Ignore);
    assert_eq!(desk.swap(slot(0), slot(0), false), Action::Ignore);
    assert_eq!(desk.swap(slot(0), slot(9), false), Action::Ignore);
    assert_eq!(
        desk.direction(slot(0), Vector2::RIGHT, true, false, Frames::default()),
        Action::Reorder {
            first: slot(0),
            second: slot(1),
            unzoom: true
        }
    );
    assert_eq!(
        desk.swap(slot(1), slot(0), false),
        Action::Reorder {
            first: slot(1),
            second: slot(0),
            unzoom: false
        }
    );
    let windows = [slot(0), slot(1), slot(2), slot(3)];
    desk.calculate(&request(Mode::Tiled), &windows, &windows);
    assert_eq!(desk.resize(slot(0), Axis::X, 120.0, client()), Action::Ignore);
}

#[test]
fn floating_move_and_resize_restore_the_client_before_using_its_bounds() {
    let mut desktop = Desktop::default();
    let mut desk = desktop.selected();
    pair(&mut desk, Mode::Floating);
    assert_eq!(
        desk.tiles.prepare_resize(slot(0), true, true),
        Action::Unsnap { unzoom_first: true }
    );
    assert_eq!(
        desk.tiles.prepare_resize(slot(0), false, true),
        Action::Unsnap { unzoom_first: false }
    );
    assert_eq!(desk.tiles.prepare_resize(slot(0), true, false), Action::Refresh { unzoom: true });
    assert_eq!(
        desk.direction(slot(0), Vector2::LEFT, true, true, Frames::default()),
        Action::Move {
            delta: Vector2::new(-64.0, 0.0),
            release: true
        }
    );
    assert_eq!(
        desk.resize(slot(0), Axis::X, -500.0, client()),
        Action::Size(Vector2i::new(128, 400))
    );
    assert_eq!(
        desk.resize(slot(0), Axis::Y, 1024.0, client()),
        Action::Size(Vector2i::new(540, 810))
    );
    let requested = ClientSize {
        requested: Vector2i::new(390, 512),
        ..client()
    };
    assert_eq!(
        desk.resize(slot(0), Axis::X, 13.5, requested),
        Action::Size(Vector2i::new(404, 512))
    );
    assert_eq!(desk.resize(slot(0), Axis::X, f64::NAN, client()), Action::Ignore);
    let unavailable = ClientSize {
        original: Vector2i::ZERO,
        ..client()
    };
    assert_eq!(desk.resize(slot(0), Axis::X, 20.0, unavailable), Action::Ignore);
}

#[test]
fn focus_may_reach_a_floating_client_but_an_exchange_uses_only_tiles() {
    let mut desktop = Desktop::default();
    let mut desk = desktop.selected();
    pair(&mut desk, Mode::Dwindle);
    let extras = || Frames {
        entries: vec![
            (slot(0), ROOM),
            (slot(1), ROOM),
            (slot(2), Rect2::from_components(400.0, 20.0, 130.0, 200.0)),
        ],
    };
    assert_eq!(
        desk.direction(slot(0), Vector2::RIGHT, false, false, extras()),
        Action::Focus(slot(2))
    );
    assert_eq!(
        desk.direction(slot(0), Vector2::RIGHT, true, false, extras()),
        Action::Refresh { unzoom: true }
    );
    pair(&mut desk, Mode::Dwindle);
    assert_eq!(desk.frames().entries[0].0, slot(1));
    assert_eq!(desk.direction(slot(0), Vector2::RIGHT, true, false, extras()), Action::Ignore);
    assert_eq!(
        desk.resize(slot(1), Axis::X, 120.0, client()),
        Action::Save { ratio: 0.6, animate: true }
    );
}

#[test]
fn flip_materializes_the_tree_or_toggles_a_stack_in_place() {
    let mut desktop = Desktop::default();
    let mut desk = desktop.selected();
    for mode in [Mode::Tiled, Mode::Floating] {
        pair(&mut desk, mode);
        assert_eq!(desk.tiles.prepare_flip(slot(0), false), Action::SelectDwindle { tidy: true });
    }
    desk.tiles.preferences.floating.insert(slot(1));
    pair(&mut desk, Mode::Dwindle);
    assert_eq!(desk.tiles.prepare_flip(slot(1), false), Action::Refresh { unzoom: true });
    assert!(desk.tiles.tiled(slot(1)));
    pair(&mut desk, Mode::Dwindle);
    assert_eq!(desk.flip(slot(1)), Action::Refresh { unzoom: false });
    pair(&mut desk, Mode::Dwindle);
    assert_eq!(desk.tree.projection.dividers[0].axis, Axis::Y);
    pair(&mut desk, Mode::Niri);
    assert_eq!(desk.tiles.prepare_flip(slot(0), true), Action::Ignore);
    assert_eq!(desk.flip(slot(1)), Action::Refresh { unzoom: true });
    pair(&mut desk, Mode::Niri);
    assert_eq!(
        desk.direction(slot(1), Vector2::UP, false, false, Frames::default()),
        Action::Focus(slot(0))
    );
    assert_eq!(desk.resize(slot(1), Axis::Y, 26.0, client()), Action::Refresh { unzoom: false });
    assert_eq!(desk.flip(slot(1)), Action::Refresh { unzoom: true });
    pair(&mut desk, Mode::Niri);
    assert_eq!(
        desk.direction(slot(1), Vector2::UP, false, false, Frames::default()),
        Action::Ignore
    );
}

#[test]
fn horizontal_stepping_moves_the_whole_column_and_vertical_stepping_only_one_row() {
    let mut desktop = Desktop::default();
    let mut desk = desktop.selected();
    let windows = [slot(0), slot(1), slot(2)];
    let layout = request(Mode::Niri);
    desk.calculate(&layout, &windows, &windows);
    assert_eq!(desk.flip(slot(2)), Action::Refresh { unzoom: true });
    desk.calculate(&layout, &windows, &windows);
    assert_eq!(
        desk.direction(slot(2), Vector2::LEFT, true, false, Frames::default()),
        Action::Refresh { unzoom: true }
    );
    desk.calculate(&layout, &windows, &windows);
    assert_eq!(desk.frames().entries[0].0, slot(1));
    assert_eq!(desk.frames().entries[1].0, slot(2));
    assert_eq!(
        desk.direction(slot(2), Vector2::UP, true, false, Frames::default()),
        Action::Refresh { unzoom: true }
    );
    desk.calculate(&layout, &windows, &windows);
    assert_eq!(desk.frames().entries[0].0, slot(2));
    assert_eq!(desk.frames().entries[1].0, slot(1));
    assert_eq!(desk.frames().entries[2].0, slot(0));
}
