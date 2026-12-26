//! A single protocol display can contain many independently placed game windows.
//! Assign them when a buffer maps, since toolkit creation order can differ from map order.

mod properties;

use std::{
    collections::{BTreeMap, HashMap},
    ffi::CString,
};

use smithay::{
    desktop::{Window, WindowSurfaceType},
    output::Output,
    reexports::wayland_server::{backend::ClientId, protocol::wl_surface::WlSurface},
    utils::{Logical, Point, Size},
    wayland::seat::WaylandFocus,
};

use crate::{
    clock::{FrameClock, KeyDeadline, Visibility},
    frame::{Dimensions, Frames, PixelOrder},
};

/// The original display always owns view one, even after its window closes.
pub(super) const PRIMARY: ViewId = ViewId(1);

/// A display-local monotonically assigned identity, separate from the opaque host handle.
#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd)]
pub(super) struct ViewId(u64);

impl ViewId {
    /// Value shared with the game's parent / modal relationship table.
    pub(super) const fn number(self) -> u64 {
        self.0
    }
}

/// The frame and input paths share a single translation for each surface tree.
pub(super) struct Layer {
    /// Includes Wayland subsurfaces and any tracked xdg popups.
    pub(super) window: Window,
    /// Surface origin relative to the top left of this frame.
    pub(super) origin: Point<i32, Logical>,
    /// Override-redirect X11 menus have their own absolute position and cannot steal focus.
    popup: bool,
}

/// Ownership of the view as it crosses the game boundary.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Claim {
    /// Newly mapped, awaiting a single take call.
    Waiting,
    /// Host is responsible for polling and releasing this view.
    Held,
    /// Logical monitor stays alive until the last sibling is destroyed.
    Released,
}

/// One-shot requests from client-side decorations. Both can arrive in the same dispatch.
#[derive(Default)]
pub(super) struct Requests {
    /// Client's request to minimize, consumed once by the host.
    pub(super) minimize: bool,
    /// A validated left-button grab on the main surface.
    pub(super) moving: bool,
}

/// The host distinguishes a delayed first frame from a client which has closed.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Progress {
    /// Client can take several dispatches to map its first buffer.
    Starting,
    /// The host has observed at least one usable frame.
    Presented,
    /// Rendering has failed locally and cannot be resumed for this view.
    Failed,
}

/// Work to perform on the next eligible display tick.
#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum FrameRequest {
    /// No surface has committed since the last tick.
    Idle,
    /// Advance clients waiting for a callback without publishing mismatched pixels.
    CallbacksOnly,
    /// Composite the current layers before advancing their clients.
    Repaint,
}

/// One independently paced scene. Children are stored back-to-front.
pub(super) struct View {
    /// Stable toplevel association for modal placement.
    pub(super) parent: Option<ViewId>,
    /// Last size requested by the host. A client may be constrained to a different size.
    pub(super) requested: Dimensions,
    /// Actual, validated canvas including any sub-cell terminal margins.
    pub(super) canvas: Dimensions,
    /// Stacking order used by both renderer and seat.
    pub(super) layers: Vec<Layer>,
    /// The last completed image plus buffer-age history.
    pub(super) frames: Frames,
    /// Direct presentation keeps the last image alive until the outer display releases it.
    pub(super) presenter: crate::presenter::Presenter,
    /// Coalesces all updates between two output ticks.
    pub(super) pending: FrameRequest,
    /// Per-view frame pacing, independent of the other applications on the seat.
    pub(super) clock: FrameClock,
    /// Last host visibility decision.
    pub(super) visibility: Visibility,
    /// Bounded early dispatch for interactive typing.
    pub(super) typing: KeyDeadline,
    /// Pending client-side decoration actions.
    pub(super) requests: Requests,
    /// Permit terminal applications to round down to whole character cells.
    pub(super) terminal_grid: bool,
    /// Native client asked to close this incarnation. A remap cancels the request.
    pub(super) closing: Option<ClientId>,
    /// Ownership of the host-side view handle.
    claim: Claim,
    /// Distinguish a client that has not drawn yet from one that closed.
    progress: Progress,
    /// Increments when the main surface changes, including within one host dispatch.
    revision: u64,
    /// Borrowed strings must survive independent title and application ID reads.
    title: CString,
    /// Most recent application identity reported to the host.
    application_identifier: CString,
}

impl View {
    /// A new empty view allocates no pixel storage until the first mapped buffer.
    fn new(dimensions: Dimensions, order: PixelOrder, claim: Claim) -> Self {
        Self {
            parent: None,
            requested: dimensions,
            canvas: dimensions,
            layers: Vec::new(),
            frames: Frames::new(order),
            presenter: crate::presenter::Presenter::default(),
            pending: FrameRequest::Idle,
            clock: FrameClock::default(),
            visibility: Visibility::Covered,
            typing: KeyDeadline::default(),
            requests: Requests::default(),
            terminal_grid: false,
            closing: None,
            claim,
            progress: Progress::Starting,
            revision: 0,
            title: CString::default(),
            application_identifier: CString::default(),
        }
    }

    /// The bottom non-menu surface determines the canvas and application identity.
    pub(super) fn main(&self) -> Option<&Window> {
        self.layers.iter().find(|layer| !layer.popup).map(|layer| &layer.window)
    }

    /// Keyboard input and close requests go to the topmost application window.
    pub(super) fn top(&self) -> Option<&Window> {
        self.layers.iter().rev().find(|layer| !layer.popup).map(|layer| &layer.window)
    }

    /// Zero is the externally visible value throughout an unmapped interval.
    pub(super) fn generation(&self) -> u64 {
        if self.main().is_some() { self.revision } else { 0 }
    }

    /// Prevent further painting after a fatal allocation, protocol or renderer failure.
    pub(super) fn fail(&mut self) {
        self.progress = Progress::Failed;
    }

    /// Other views remain usable when this one's backing storage fails.
    pub(super) fn failed(&self) -> bool {
        self.progress == Progress::Failed
    }

    /// Report readiness only after the first usable image. Keep servicing remaps after -1.
    pub(super) fn status(&mut self) -> i32 {
        if self.failed() || (self.progress == Progress::Presented && self.main().is_none()) {
            return -1;
        }
        if self.main().is_none() || self.frames.current().is_none() {
            return 0;
        }
        self.progress = Progress::Presented;
        1
    }

    /// Translate a host-local point into the exact surface tree used for painting.
    pub(super) fn under(&self, point: Point<f64, Logical>) -> Option<(WlSurface, Point<f64, Logical>)> {
        self.layers.iter().rev().find_map(|layer| {
            layer
                .window
                .surface_under(point - layer.origin.to_f64(), WindowSurfaceType::ALL)
                .map(|(surface, offset)| (surface, (offset + layer.origin).to_f64()))
        })
    }

    /// Retain the current complete frame if an xdg configure is acknowledged on an old buffer.
    fn layout(&mut self) {
        let Some(main) = self.main() else {
            self.frames.clear();
            self.pending = FrameRequest::Idle;
            return;
        };
        let geometry = main.geometry();
        if self.frames.current().is_some() && properties::awaiting_buffer(main, self.requested) {
            // Chromium may wait for wl_surface.frame before submitting the
            // replacement buffer. Holding the callback here deadlocks resize.
            self.pending = FrameRequest::CallbacksOnly;
            return;
        }
        let Some(actual) = Dimensions::from_logical(geometry.size) else {
            self.fail();
            return;
        };
        let canvas = canvas_size(self.requested, actual, self.terminal_grid);
        if self.canvas != canvas {
            self.clock = FrameClock::default();
            self.canvas = canvas;
        }
        let size: Size<i32, Logical> = canvas.size();
        for layer in &mut self.layers {
            #[cfg(feature = "xwayland")]
            if layer.popup
                && let Some(surface) = layer.window.x11_surface()
            {
                layer.origin = surface.last_configure().loc;
                continue;
            }
            let geometry = layer.window.geometry();
            let left = ((size.w - geometry.size.w) / 2).max(0);
            let top = ((size.h - geometry.size.h) / 2).max(0);
            layer.origin = (left.saturating_sub(geometry.loc.x), top.saturating_sub(geometry.loc.y)).into();
        }
        self.pending = FrameRequest::Repaint;
    }

    /// Remove a layer, invalidating any pending action against a retired primary.
    fn unmap(&mut self, window: &Window) -> bool {
        let Some(index) = self.layers.iter().position(|layer| &layer.window == window) else {
            return false;
        };
        let primary = self.main() == Some(window);
        self.layers.remove(index);
        if primary {
            self.presenter.retire();
            self.revision += 1;
            self.requests.moving = false;
            self.requests.minimize = false;
            self.clock = FrameClock::default();
            self.typing.cancel();
        }
        self.layout();
        true
    }
}

/// Cell rounding may pad by less than 32 by 48 pixels, never scale the font.
fn canvas_size(requested: Dimensions, actual: Dimensions, terminal: bool) -> Dimensions {
    let target: Size<i32, Logical> = requested.size();
    let client: Size<i32, Logical> = actual.size();
    if terminal && (0..32).contains(&(target.w - client.w)) && (0..48).contains(&(target.h - client.h)) {
        requested
    } else {
        actual
    }
}

/// A protocol role can be alive without a buffer, e.g. while hidden in a system tray.
struct Role {
    /// Preserves the Smithay window object across unmap/remap.
    window: Window,
    /// The last scene this window belonged to.
    owner: ViewId,
    /// X11 override-redirect surface, attached to the focused parent scene.
    popup: bool,
}

/// All views share the private client socket, protocol seat and advertised output.
pub(super) struct Views {
    /// Stable delivery order for successive calls to take.
    entries: BTreeMap<ViewId, View>,
    /// Indexed by protocol identity including the Wayland client.
    roles: HashMap<WlSurface, Role>,
    /// Next unused local identity.
    next: u64,
    /// Requested launch dimensions, preserved if the initial window closes.
    initial: Dimensions,
    /// Color layout for all view buffers of this display.
    pub(super) order: PixelOrder,
    /// Independent windows are opt-in for legacy embedders.
    pub(super) split: bool,
    /// At most one view can receive keyboard or button input.
    pub(super) active: Option<ViewId>,
    /// Passive hover is separate from keyboard focus.
    pub(super) hover: Option<ViewId>,
    /// Allow oversized non-transient legacy clients on explicitly opted-in displays.
    pub(super) ignore_maximum: bool,
}

impl Views {
    /// Start with a single host-owned logical monitor.
    pub(super) fn new(dimensions: Dimensions, order: PixelOrder) -> Self {
        Self {
            entries: BTreeMap::from([(PRIMARY, View::new(dimensions, order, Claim::Held))]),
            roles: HashMap::new(),
            next: 2,
            initial: dimensions,
            order,
            split: false,
            active: None,
            hover: None,
            ignore_maximum: false,
        }
    }

    /// Resolve a host handle to a live scene.
    pub(super) fn get(&self, identifier: ViewId) -> Option<&View> {
        self.entries.get(&identifier)
    }

    /// Resolve a host handle for an operation on that scene.
    pub(super) fn get_mut(&mut self, identifier: ViewId) -> Option<&mut View> {
        self.entries.get_mut(&identifier)
    }

    /// Return the next unclaimed scene exactly once, in map order.
    pub(super) fn take(&mut self) -> Option<(ViewId, Option<ViewId>, Dimensions)> {
        let (identifier, view) = self
            .entries
            .iter_mut()
            .find(|(_, view)| view.claim == Claim::Waiting && !view.failed() && view.main().is_some())?;
        view.claim = Claim::Held;
        Some((*identifier, view.parent, view.canvas))
    }

    /// Retire the host handle. Live role objects may still remap as new windows.
    pub(super) fn release(&mut self, identifier: ViewId) {
        if let Some(view) = self.get_mut(identifier) {
            view.claim = Claim::Released;
            view.presenter.retire();
            view.visibility = Visibility::Covered;
            view.requests.minimize = false;
            view.requests.moving = false;
        }
        self.collect();
    }

    /// Free empty scenes after a client destroyed its role, including untaken transients.
    fn collect(&mut self) {
        self.entries.retain(|identifier, view| {
            *identifier == PRIMARY || view.claim == Claim::Held || self.roles.values().any(|role| role.owner == *identifier)
        });
    }

    /// Register a protocol role without consuming a host window until the first map.
    pub(super) fn register(&mut self, surface: WlSurface, window: Window, popup: bool) {
        self.roles.insert(
            surface,
            Role {
                owner: PRIMARY,
                window,
                popup,
            },
        );
    }

    /// Find a role's scene including a temporarily unmapped role.
    pub(super) fn owner(&self, surface: &WlSurface) -> Option<ViewId> {
        self.roles.get(surface).map(|role| role.owner)
    }

    /// Return the registered window for the root of a surface tree.
    pub(super) fn window(&self, surface: &WlSurface) -> Option<&Window> {
        self.roles.get(surface).map(|role| &role.window)
    }

    /// X11 can clear its Wayland pointer before the unmap event reaches the compositor.
    #[cfg(feature = "xwayland")]
    pub(super) fn x11_root(&self, window: &smithay::xwayland::X11Surface) -> Option<WlSurface> {
        self.roles
            .iter()
            .find_map(|(surface, role)| (role.window.x11_surface() == Some(window)).then(|| surface.clone()))
    }

    /// Find the scene containing a parent supplied by either protocol.
    fn parent(&self, window: &Window) -> Option<ViewId> {
        if let Some(toplevel) = window.toplevel() {
            return self.owner(&toplevel.parent()?);
        }
        #[cfg(feature = "xwayland")]
        if let Some(parent) = window.x11_surface().and_then(smithay::xwayland::X11Surface::is_transient_for) {
            return self
                .roles
                .values()
                .find(|role| role.window.x11_surface().is_some_and(|surface| surface.window_id() == parent))
                .map(|role| role.owner);
        }
        None
    }

    /// Reuse the original scene if free. Additional toplevels get their own image and clock.
    fn assign(&mut self, previous: ViewId, parent: Option<ViewId>, popup: bool, dimensions: Dimensions) -> ViewId {
        if !self.split {
            return PRIMARY;
        }
        if popup {
            return parent.or(self.active).unwrap_or(PRIMARY);
        }
        if self
            .get(previous)
            .is_some_and(|view| view.main().is_none() && view.claim != Claim::Released)
        {
            return previous;
        }
        let identifier = ViewId(self.next);
        self.next += 1;
        let mut view = View::new(dimensions, self.order, Claim::Waiting);
        view.terminal_grid = self.get(PRIMARY).is_some_and(|primary| primary.terminal_grid);
        self.entries.insert(identifier, view);
        identifier
    }

    /// Apply a root commit and return whether the focus or stacking order changed.
    pub(super) fn commit(&mut self, surface: &WlSurface, mapped: bool, output: &Output) -> bool {
        let Some(role) = self.roles.get(surface) else { return false };
        let previous = role.owner;
        let window = role.window.clone();
        let popup = role.popup;
        if !mapped {
            let removed = self.get_mut(previous).is_some_and(|view| view.unmap(&window));
            if removed {
                output.leave(surface);
            }
            return removed;
        }
        window.on_commit();
        if let Some(view) = self.get_mut(previous)
            && view.layers.iter().any(|layer| layer.window == window)
        {
            view.layout();
            return false;
        }
        let parent = self.parent(&window);
        let dimensions = Dimensions::from_logical(window.geometry().size).unwrap_or(self.initial);
        let assigned = self.assign(previous, parent, popup, dimensions);
        if let Some(role) = self.roles.get_mut(surface) {
            role.owner = assigned;
        }
        let Some(view) = self.get_mut(assigned) else { return false };
        if !popup && view.main().is_none() {
            view.revision += 1;
            view.closing = None;
            view.parent = parent.filter(|identifier| *identifier != assigned);
        }
        output.enter(surface);
        view.layers.push(Layer {
            window,
            origin: Point::default(),
            popup,
        });
        view.layout();
        true
    }

    /// Destroy a role, distinguishing destruction from a temporary null-buffer commit.
    pub(super) fn destroy(&mut self, surface: &WlSurface, output: &Output) -> bool {
        let removed = self.commit(surface, false, output);
        self.roles.remove(surface);
        self.collect();
        removed
    }

    /// A popup or child surface changed without a main-surface commit.
    pub(super) fn damage(&mut self, surface: &WlSurface) {
        if let Some(identifier) = self.owner(surface)
            && let Some(view) = self.get_mut(identifier)
        {
            view.layout();
        }
    }

    /// Expose the active keyboard target for this display.
    pub(super) fn keyboard_target(&self) -> Option<WlSurface> {
        self.get(self.active?)?.top()?.wl_surface().map(std::borrow::Cow::into_owned)
    }

    /// Activate only the uppermost managed surface of the active scene.
    pub(super) fn activate(&self) {
        for (identifier, view) in &self.entries {
            for layer in view.layers.iter().filter(|layer| !layer.popup) {
                let active = self.active == Some(*identifier) && view.top() == Some(&layer.window);
                if layer.window.set_activated(active)
                    && let Some(toplevel) = layer.window.toplevel()
                {
                    toplevel.send_pending_configure();
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn grid_rounding_only_pads_a_positive_sub_cell_difference() {
        let requested = Dimensions::new(800, 600).unwrap();
        for (width, height, padded) in [(769, 553, true), (768, 575, false), (780, 552, false), (801, 600, false)] {
            let actual = Dimensions::new(width, height).unwrap();
            assert_eq!(canvas_size(requested, actual, true), if padded { requested } else { actual });
            assert_eq!(canvas_size(requested, actual, false), actual);
        }
    }

    #[test]
    fn released_primary_never_steals_a_new_window() {
        let size = Dimensions::new(800, 600).unwrap();
        let mut views = Views::new(size, PixelOrder::Rgba);
        views.split = true;
        views.release(PRIMARY);
        let first = views.assign(PRIMARY, None, false, size);
        assert_ne!(first, PRIMARY);
        assert_eq!(views.assign(PRIMARY, Some(first), true, size), first);
        assert!(views.take().is_none());
    }
}
