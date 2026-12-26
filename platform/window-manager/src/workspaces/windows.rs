//! Native toplevel relationships, deferred focus and initial placement.
//!
//! The bridge identifies clients by token. A screen slot is reusable, so each
//! decision resolves its token against the current feed before dispatch.

use std::collections::{BTreeSet, VecDeque};

use godot::builtin::{Rect2, Transform3D, Vector2, Vector3, real};

use super::Slot;

mod bindings;

#[cfg(test)]
mod tests;

/// An opener can remain attached to a minimized screen or disappear before its child binds.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Visibility {
    /// Still attached and eligible for focus.
    Visible,
    /// Can be restored explicitly through its parent, but cannot take focus on its own.
    Suspended,
    /// A stale entry can still supply the opener of a recently closed child.
    Ended,
}

/// The subset of live feed metadata needed to resolve one operation.
struct Client<Token> {
    /// Reusable local screen number.
    slot: Slot,
    /// Stable token from the host bridge.
    token: Token,
    /// Window that launched this one, if known.
    opener: Option<Token>,
    /// A modal claims its parent's focus. Ordinary transients remain independent.
    modal_parent: Option<Token>,
    /// Current availability, including a suspended modal that can be restored.
    visibility: Visibility,
}

/// Preserve feed insertion order when several modals share a parent.
struct Clients<Token>(Vec<Client<Token>>);

impl<Token: Eq> Clients<Token> {
    /// Resolve a token without accidentally selecting a closed opener's recycled slot.
    fn active(&self, token: &Token) -> Option<&Client<Token>> {
        self.0
            .iter()
            .find(|client| client.token == *token && client.visibility != Visibility::Ended)
    }

    /// Follow the newest live modal at each level, terminating even on a cyclic parent chain.
    fn focus_target(&self, slot: Slot) -> Slot {
        let mut visited = BTreeSet::new();
        let mut target = slot;
        while visited.insert(target) {
            let Some(parent) = self
                .0
                .iter()
                .find(|client| client.slot == target && client.visibility != Visibility::Ended)
            else {
                break;
            };
            let Some(modal) = self
                .0
                .iter()
                .rev()
                .find(|client| client.modal_parent.as_ref() == Some(&parent.token) && client.visibility != Visibility::Ended)
            else {
                break;
            };
            target = modal.slot;
        }
        target
    }

    /// Restore only an eligible opener on the active workspace after closing or minimizing a child.
    fn restore_after(&self, slot: Slot, remaining: &[Slot]) -> Option<Slot> {
        let child = self.0.iter().find(|client| client.slot == slot)?;
        let opener = self.active(child.opener.as_ref()?)?;
        (opener.slot != slot && opener.visibility == Visibility::Visible && remaining.contains(&opener.slot)).then_some(opener.slot)
    }
}

/// Toplevel placement requested by the host.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Kind {
    /// An independent application window.
    Regular,
    /// A parent-relative dialog, always floating.
    Transient,
    /// An independent video or document picture when no companion displays are active.
    Picture,
}

/// One arrival awaiting a free screen and the end of the current input gesture.
struct Arrival<Token> {
    /// Unbound host toplevel.
    token: Token,
    /// The source may have closed or moved since this event was received.
    opener: Token,
    /// The placement requested before considering connected displays.
    kind: Kind,
}

/// Focus context sampled again before each bind.
#[derive(Clone, Copy)]
enum Interaction {
    /// Preserve an in-progress button grab, editor, picker or file chooser.
    Busy,
    /// Bind the window without taking focus from a menu or another activity.
    Background,
    /// Only a window opened by the selected client may take focus.
    Using(Slot),
}

/// A proposed placement borrows its queued token until a scene slot is available.
struct Placement<'queue, Token> {
    /// Idempotent identifier for reserving the head of the queue.
    token: &'queue Token,
    /// Owner whose workspace, area and output should be inherited.
    origin: Option<Slot>,
    /// Effective presentation after checking companion displays.
    kind: Kind,
    /// Whether binding may transfer focus.
    focus: bool,
}

/// A recently released drag can place a new independent window at the pointer.
struct Release<Token> {
    /// Forget this point when the source slot is recycled.
    source: Slot,
    /// Only a child of the releasing application may consume the point.
    token: Token,
    /// Pointer position in logical pixels when the button was released.
    point: Vector2,
    /// Monotonic clock sample in milliseconds.
    when: i64,
}

/// Display snapshot for the first frame of a floating window.
#[derive(Clone, Copy)]
struct Floating {
    /// New client bounds, in physical pixels.
    frame: Rect2,
    /// Last presented opener frame, or an empty rectangle when no opener is visible.
    owner: Rect2,
    /// Physical pixels per logical pixel on each axis.
    density: Vector2,
    /// Position in the stack when there is no opener.
    order: i64,
}

/// Pending work for all native windows of a session. Godot retains only the resulting scene nodes.
#[derive(Default)]
struct NativeWindows<Token> {
    /// Arrivals are drained in host order, allowing a child to immediately open another child.
    pending: VecDeque<Arrival<Token>>,
    /// At most one pending release can supply an initial position.
    release: Option<Release<Token>>,
}

impl<Token: Eq> NativeWindows<Token> {
    /// Suppress repeated delivery of a host event while a gesture holds focus.
    fn arrive(&mut self, arrival: Arrival<Token>) {
        if !self.pending.iter().any(|waiting| waiting.token == arrival.token) {
            self.pending.push_back(arrival);
        }
    }

    /// Recompute placement after every delay, including periods with no spare screen slots.
    fn next_window(&mut self, clients: &Clients<Token>, interaction: Interaction, companions: bool) -> Option<Placement<'_, Token>> {
        if matches!(interaction, Interaction::Busy) {
            return None;
        }
        while self
            .pending
            .front()
            .is_some_and(|arrival| clients.0.iter().any(|client| client.token == arrival.token))
        {
            self.pending.pop_front();
        }
        let arrival = self.pending.front()?;
        let origin = clients.active(&arrival.opener);
        let focus = matches!((interaction, origin), (Interaction::Using(selected), Some(client))
            if selected == client.slot && client.visibility == Visibility::Visible);
        let kind = match arrival.kind {
            Kind::Picture if companions => Kind::Regular,
            other => other,
        };
        Some(Placement {
            token: &arrival.token,
            origin: origin.map(|client| client.slot),
            kind,
            focus,
        })
    }

    /// Reserve once a screen is free. A subsequent failed bind means the app withdrew its window.
    fn reserve(&mut self, token: &Token) -> bool {
        self.pending.pop_front_if(|arrival| &arrival.token == token).is_some()
    }

    /// Cancel a pending point before a new application acquires the same local slot.
    fn forget(&mut self, slot: Slot) {
        self.release.take_if(|release| release.source == slot);
    }

    /// A drop on an existing window consumes the gesture, even if the target has since closed.
    fn focus_drop(&mut self, source: Option<Slot>, selected: Option<Slot>, token: &Token, target: Option<&Token>) -> bool {
        self.release = None;
        source.is_some() && source == selected && target == Some(token)
    }

    /// Place a floating child against the currently presented owner frame, in physical pixels.
    fn first_offset(&mut self, floating: Floating, opener: Option<&Token>, transient: bool, now: i64) -> Vector2 {
        let Floating {
            frame,
            owner,
            density,
            order,
        } = floating;
        let cascade = Vector2::new(52.0, 46.0) * density;
        if !owner.has_area() || opener.is_none() {
            let index = u8::try_from(order.max(0) % 6).unwrap_or_default();
            let direction = if index.is_multiple_of(2) { -1.0 } else { 1.0 };
            return cascade * (direction * real::from(index));
        }
        let centered = owner.center() - frame.center();
        if transient {
            return centered;
        }
        if let Some(release) = self.release.take_if(|release| Some(&release.token) == opener)
            && now >= release.when
            && now.abs_diff(release.when) < 1600
        {
            let anchor = Vector2::new((frame.size.x * 0.3).min(155.0), 15.0);
            return release.point * density - anchor - frame.position;
        }
        centered + cascade
    }
}

/// Keep the new spatial screen aligned with its opener's local horizontal axis.
fn beside(frame: Transform3D, width: real) -> Transform3D {
    frame.translated_local(Vector3::new(width.max(2.0) + 0.22, 0.0, 0.0))
}
