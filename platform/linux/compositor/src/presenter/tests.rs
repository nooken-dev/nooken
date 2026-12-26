//! Isolated end-to-end tests. Both sides of the socket use real Wayland protocol requests.

mod engine;
mod server;

use std::{fs::File, io::ErrorKind, os::unix::fs::FileExt, ptr, rc::Rc};

use wayland_backend::client::WaylandError;
use wayland_client::Connection;

use super::{Damage, Dimensions, Pixels, Presenter, damage_for};
use crate::frame::PixelOrder;
use engine::Engine;

/// Deliberately odd dimensions exercise the exact packed stride on both sides.
const WIDTH: i32 = 37;
/// Number of complete scanlines.
const HEIGHT: i32 = 19;

/// Deterministic pressure without relying on an OS-specific socket buffer size.
#[derive(Default)]
pub(super) struct Writes {
    /// Remaining simulated EAGAIN responses.
    blocked: usize,
    /// Number of attempts, including cursor-only flushes.
    count: usize,
    /// Unrecoverable disconnect.
    failed: bool,
}

impl Writes {
    /// All successful writes go to the real connection.
    pub(super) fn flush(&mut self, connection: &Connection) -> Result<(), WaylandError> {
        self.count += 1;
        if self.failed {
            return Err(WaylandError::Io(ErrorKind::BrokenPipe.into()));
        }
        if self.blocked > 0 {
            self.blocked -= 1;
            return Err(WaylandError::Io(ErrorKind::WouldBlock.into()));
        }
        connection.flush()
    }
}

/// Test frames use the real sealed-size memory allocation with a distinct pattern in every pixel.
fn image(serial: u64, pixel: u32) -> Rc<Pixels> {
    let mut frame = Pixels::allocate(Dimensions::new(WIDTH, HEIGHT).unwrap(), PixelOrder::Bgra).unwrap();
    let file = File::from(frame.file.try_clone().unwrap());
    let bytes: Vec<_> = (0..(WIDTH * HEIGHT).cast_unsigned())
        .flat_map(|index| (pixel + index).to_ne_bytes())
        .collect();
    file.write_all_at(&bytes, 0).unwrap();
    frame.serial = serial;
    Rc::new(frame)
}

/// Full output damage for first activation and skipped serials.
fn full() -> Damage {
    Damage::from_size((WIDTH, HEIGHT).into())
}

/// Physical damage for a consecutive frame.
fn partial() -> Damage {
    Damage::new((2, 3).into(), (14, 6).into())
}

#[test]
fn the_private_queue_never_dispatches_the_engine_and_retries_static_cursor_writes() {
    let mut engine = Engine::new(4, true);
    let mut presenter = Presenter::default();
    let first = image(1, 0xff11_0000);
    let second = image(2, 0xff22_0000);
    engine.mark();
    assert_eq!(engine.submit(&mut presenter, &first), 1);
    assert_eq!(engine.delivered(), 0);
    assert_eq!(engine.submit(&mut presenter, &first), 0);
    assert_eq!(presenter.host.as_ref().unwrap().writes.count, 2);
    assert_eq!(engine.delivered(), 0);
    engine.check(&first, 0xff11_0000, full());
    assert_eq!(engine.delivered(), 1);
    assert_eq!(engine.bindings(), 1);

    presenter.host.as_mut().unwrap().writes.blocked = 1;
    assert_eq!(engine.submit(&mut presenter, &second), 1);
    assert_eq!(presenter.host.as_ref().unwrap().blocked, 1);
    presenter.poll();
    assert_eq!(engine.submit(&mut presenter, &second), 0);
    assert_eq!(presenter.host.as_ref().unwrap().writes.count, 5);
    engine.check(&second, 0xff22_0000, partial());
    presenter.retire();
}

#[test]
fn two_outstanding_loans_skip_work_reuse_proxies_and_retire_in_reverse_order() {
    let mut engine = Engine::new(4, true);
    let mut presenter = Presenter::default();
    let mut first = image(1, 0xff11_0000);
    let mut second = image(2, 0xff22_0000);
    let mut third = image(3, 0xff33_0000);
    assert_eq!(engine.submit(&mut presenter, &first), 1);
    let original = engine.check(&first, 0xff11_0000, full());
    assert_eq!(engine.submit(&mut presenter, &second), 1);
    let next = engine.check(&second, 0xff22_0000, partial());
    assert_eq!(engine.submit(&mut presenter, &third), 0);
    assert_eq!(Rc::strong_count(&third), 1);
    engine.idle();

    engine.release(&original, &first);
    Rc::get_mut(&mut third).unwrap().serial = 4;
    assert_eq!(engine.submit(&mut presenter, &third), 1);
    let skipped = engine.check(&third, 0xff33_0000, full());
    assert_eq!(Rc::strong_count(&first), 1);
    assert_eq!(Rc::strong_count(&second), 2);
    engine.release(&next, &second);
    presenter.poll();
    assert_eq!(Rc::strong_count(&second), 1);
    Rc::get_mut(&mut first).unwrap().serial = 5;
    assert_eq!(engine.submit(&mut presenter, &first), 1);
    let reused = engine.check(&first, 0xff11_0000, partial());
    assert_eq!(original.buffer, reused.buffer);

    Rc::get_mut(&mut second).unwrap().serial = 6;
    for _ in 0..5 {
        assert_eq!(engine.submit(&mut presenter, &second), 0);
    }
    assert_eq!(engine.submit(&mut presenter, &second), -1);
    presenter.retire();
    assert_eq!(Rc::strong_count(&second), 1);
    engine.release(&reused, &first);
    presenter.poll();
    assert_eq!(Rc::strong_count(&first), 1);
    assert_eq!(Rc::strong_count(&third), 2);
    assert_eq!(engine.submit(&mut presenter, &second), -1);
    engine.release(&skipped, &third);
    presenter.poll();
    assert_eq!(Rc::strong_count(&third), 1);
    assert_eq!(engine.submit(&mut presenter, &first), 1);
    let restarted = engine.check(&first, 0xff11_0000, full());
    engine.release(&restarted, &first);
    presenter.retire();
    assert_eq!(Rc::strong_count(&first), 1);
    assert_eq!(engine.bindings(), 1);
}

#[test]
fn persistent_backpressure_blocks_new_commits_and_shutdown_releases_each_loan_once() {
    let mut engine = Engine::new(4, true);
    let mut presenter = Presenter::default();
    let first = image(5, 0xff11_0000);
    let second = image(6, 0xff22_0000);
    let third = image(7, 0xff33_0000);
    assert_eq!(engine.submit(&mut presenter, &first), 1);
    let original = engine.check(&first, 0xff11_0000, full());
    engine.release(&original, &first);
    presenter.retire();

    presenter.host.as_mut().unwrap().writes.blocked = 6;
    assert_eq!(engine.submit(&mut presenter, &second), 1);
    assert_eq!(engine.submit(&mut presenter, &third), 0);
    for _ in 0..5 {
        presenter.poll();
    }
    assert_eq!(presenter.host.as_ref().unwrap().writes.blocked, 0);
    assert_eq!(engine.submit(&mut presenter, &third), -1);
    assert_eq!(Rc::strong_count(&third), 1);
    presenter.retire();
    let blocked = engine.check(&second, 0xff22_0000, full());
    engine.release(&blocked, &second);
    presenter.poll();
    assert_eq!(engine.submit(&mut presenter, &second), 1);
    let restarted = engine.check(&second, 0xff22_0000, full());
    assert_eq!(engine.bindings(), 1);
    assert_eq!(engine.submit(&mut presenter, &third), 1);
    engine.check(&third, 0xff33_0000, partial());

    engine.release(&restarted, &second);
    let references = [Rc::downgrade(&first), Rc::downgrade(&second), Rc::downgrade(&third)];
    drop((first, second, third));
    assert_eq!(references.each_ref().map(std::rc::Weak::strong_count), [0, 1, 1]);
    drop(presenter);
    assert_eq!(references.each_ref().map(std::rc::Weak::strong_count), [0, 0, 0]);
    engine.idle();
}

#[test]
fn a_missing_global_invalid_pointer_or_broken_socket_falls_back_safely() {
    let mut engine = Engine::new(4, false);
    let mut presenter = Presenter::default();
    let first = image(1, 0xff11_0000);
    // SAFETY: Null handles are rejected before any foreign object access.
    assert_eq!(
        unsafe { presenter.submit(ptr::null_mut(), ptr::null_mut(), first.clone(), None) },
        -1
    );
    assert_eq!(engine.submit(&mut presenter, &first), -1);
    assert_eq!(Rc::strong_count(&first), 1);
    presenter.retire();
    presenter.poll();
    engine.idle();

    let mut working = Engine::new(4, true);
    let mut active = Presenter::default();
    assert_eq!(working.submit(&mut active, &first), 1);
    working.check(&first, 0xff11_0000, full());
    assert_eq!(engine.submit(&mut active, &first), -1);
    active.host.as_mut().unwrap().writes.failed = true;
    assert_eq!(working.submit(&mut active, &first), -1);
    active.retire();
    assert_eq!(working.submit(&mut active, &first), -1);
    assert_eq!(Rc::strong_count(&first), 2);
    drop(active);
    assert_eq!(Rc::strong_count(&first), 1);
}

#[test]
fn older_surfaces_receive_full_surface_damage_on_every_commit() {
    let mut engine = Engine::new(3, true);
    let mut presenter = Presenter::default();
    for serial in 1..=2 {
        let frame = image(serial, 0xff11_0000);
        assert_eq!(engine.submit(&mut presenter, &frame), 1);
        engine.check(&frame, 0xff11_0000, full());
    }
}

#[test]
fn size_changes_or_incomplete_files_cannot_be_attached_to_an_active_surface() {
    let mut engine = Engine::new(4, true);
    let mut presenter = Presenter::default();
    let first = image(1, 0xff11_0000);
    assert_eq!(engine.submit(&mut presenter, &first), 1);
    let original = engine.check(&first, 0xff11_0000, full());
    let mut resized = Pixels::allocate(Dimensions::new(WIDTH + 1, HEIGHT).unwrap(), PixelOrder::Bgra).unwrap();
    resized.serial = 2;
    assert_eq!(engine.submit(&mut presenter, &Rc::new(resized)), -1);
    let mut incomplete = image(2, 0xff33_0000);
    Rc::get_mut(&mut incomplete).unwrap().file = tempfile::tempfile().unwrap().into();
    assert_eq!(engine.submit(&mut presenter, &incomplete), -1);
    assert_eq!(Rc::strong_count(&incomplete), 1);
    engine.release(&original, &first);
    presenter.retire();
    assert_eq!(Rc::strong_count(&first), 1);
}

#[test]
fn buffer_cache_eviction_skips_a_held_loan() {
    let mut engine = Engine::new(4, true);
    let mut presenter = Presenter::default();
    let first = image(1, 0xff11_0000);
    assert_eq!(engine.submit(&mut presenter, &first), 1);
    let held = engine.check(&first, 0xff11_0000, full());
    for serial in 2..=12 {
        let frame = image(serial, 0xff22_0000);
        assert_eq!(engine.submit(&mut presenter, &frame), 1);
        let current = engine.check(&frame, 0xff22_0000, partial());
        engine.release(&current, &frame);
        presenter.poll();
        assert_eq!(Rc::strong_count(&frame), 1);
        assert_eq!(Rc::strong_count(&first), 2);
    }
    engine.release(&held, &first);
    presenter.retire();
    assert_eq!(Rc::strong_count(&first), 1);
}

#[test]
fn invalid_or_missing_damage_never_underpaints() {
    for damage in [None, Some(Damage::zero()), Some(Damage::new((i32::MAX, 0).into(), (10, 12).into()))] {
        assert_eq!(damage_for(full(), 1, 2, damage), full());
    }
    assert_eq!(damage_for(full(), u64::MAX, 0, Some(partial())), full());
    assert_eq!(damage_for(full(), 1, 2, Some(partial())), partial());
}
