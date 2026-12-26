//! Retain dock order for app cycling and the layout picker's order for layout cycling.

use super::Slot;

/// Wrap a step without overflowing on a large negative input.
fn wrapped(length: usize, current: usize, step: i64) -> Option<usize> {
    let length = i64::try_from(length).ok().filter(|length| *length > 0)?;
    let offset = step.rem_euclid(length);
    let current = i64::try_from(current).ok()?;
    let remaining = length - current;
    usize::try_from(if offset >= remaining {
        offset - remaining
    } else {
        current + offset
    })
    .ok()
}

/// A stale or absent selection starts at the first window going forward, or at the last in reverse.
pub(crate) fn cycle(order: &[Slot], selected: Option<Slot>, step: i64) -> Option<Slot> {
    let Some(index) = order.iter().position(|slot| Some(*slot) == selected) else {
        return if step < 0 { order.last() } else { order.first() }.copied();
    };
    order.get(wrapped(order.len(), index, step)?).copied()
}

/// Missing layouts retain the original picker convention of a virtual index just before zero.
pub(super) fn layout<'a, Name: Eq>(order: &'a [Name], selected: &Name, step: i64) -> Option<&'a Name> {
    let index = order
        .iter()
        .position(|name| name == selected)
        .or_else(|| order.len().checked_sub(1))?;
    order.get(wrapped(order.len(), index, step)?)
}

/// World-space navigation starts at the last frontmost local screen, if it still exists.
pub(super) fn front(order: &[Slot], selected: Option<Slot>) -> Option<Slot> {
    selected.filter(|slot| order.contains(slot)).or_else(|| order.first().copied())
}
