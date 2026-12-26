//! Local workspaces and window presentation for one companion display.
//!
//! Moving a window transfers its scene node and live client. The destination
//! creates a fresh local placement without inheriting the source monitor's grab.

use std::collections::BTreeSet;

use godot::builtin::{Rect2, Vector2};

use super::desktop::projection;
use super::geometry::{Slot, WorkArea, pixel_area};
use super::workspaces::Page;
use input::Seat;

mod bindings;
mod displays;
mod input;

#[cfg(test)]
mod tests;

/// Presentation override for the current page.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Zoom {
    /// Keep the dock and configured margins visible.
    Maximized(Slot),
    /// Cover the camera and fill the entire output.
    Fullscreen(Slot),
}

impl Zoom {
    /// Both overrides select exactly one window.
    fn slot(self) -> Slot {
        match self {
            Self::Maximized(slot) | Self::Fullscreen(slot) => slot,
        }
    }
}

/// Per-output data that cannot be transferred with the client.
struct Hosted {
    /// Local client connection.
    slot: Slot,
    /// Workspace on this output, independent of the primary computer's page.
    page: Page,
    /// Snap relative to the available room, retained across resolution changes.
    edge: Option<Vector2>,
    /// Last buffer sequence actually submitted to this display.
    frame: Option<i64>,
}

/// A companion display owns local membership, presentation and input capture.
struct Companion {
    /// Preserve insertion order for dock tasks and replacement focus.
    windows: Vec<Hosted>,
    /// An empty active page is still reachable by its workspace shortcut.
    page: Page,
    /// At most one presentation override can cover a page.
    zoom: Option<Zoom>,
    /// A single seat arbitrates grabs, shortcut ownership and native delivery.
    seat: Seat,
}

impl Default for Companion {
    fn default() -> Self {
        Self {
            windows: Vec::new(),
            page: Page::FIRST,
            zoom: None,
            seat: Seat::default(),
        }
    }
}

impl Companion {
    /// A returning client joins the destination's current workspace.
    fn attach(&mut self, slot: Slot) {
        if self.window(slot).is_none() {
            self.windows.push(Hosted {
                slot,
                page: self.page,
                edge: None,
                frame: None,
            });
        }
    }

    /// A disappearing or transferred slot cannot leave an invisible fullscreen overlay or grab.
    fn detach(&mut self, slot: Slot) {
        self.windows.retain(|window| window.slot != slot);
        self.unzoom(slot);
        if self.seat.grabbed() == Some(slot) {
            self.seat.release();
        }
    }

    /// Look up local membership without relying on a saved desktop profile.
    fn window(&self, slot: Slot) -> Option<&Hosted> {
        self.windows.iter().find(|window| window.slot == slot)
    }

    /// Dock task order includes minimized clients on the current page.
    fn members(&self) -> impl Iterator<Item = Slot> {
        self.windows
            .iter()
            .filter(|window| window.page == self.page)
            .map(|window| window.slot)
    }

    /// Companion shortcuts use the same dock order as the primary desktop.
    fn cycle_window(&self, selected: Option<Slot>, step: i64) -> Option<Slot> {
        crate::commands::cycle(&self.members().collect::<Vec<_>>(), selected, step)
    }

    /// Show each occupied page once, plus the selected page even if it is empty.
    fn pages(&self) -> BTreeSet<Page> {
        self.windows.iter().map(|window| window.page).chain([self.page]).collect()
    }

    /// Both exposed clients and temporary background textures must belong to this page.
    fn on_page(&self, slot: Slot, hidden: bool) -> bool {
        !hidden && self.window(slot).is_some_and(|window| window.page == self.page)
    }

    /// Only exposed clients can receive input and request new frames.
    fn shows(&self, slot: Slot, hidden: bool) -> bool {
        self.zoom.is_none_or(|zoom| zoom.slot() == slot) && self.on_page(slot, hidden)
    }

    /// The last displayed texture may remain under an expanding sibling on this page.
    fn behind_zoom(&self, slot: Slot, hidden: bool) -> bool {
        self.zoom.is_some_and(|zoom| zoom.slot() != slot) && self.on_page(slot, hidden)
    }

    /// Maximizing leaves space for the dock. Fullscreen covers the island only after settling.
    fn covers_camera(&self, moving: bool) -> bool {
        !moving && matches!(self.zoom, Some(Zoom::Fullscreen(_)))
    }

    /// Avoid resubmitting an unchanged client. Texture or crop replacement overrides the sequence.
    fn needs_frame(&mut self, slot: Slot, frame: i64, replaced: bool) -> bool {
        let Some(window) = self.windows.iter_mut().find(|window| window.slot == slot) else {
            return false;
        };
        let previous = window.frame.replace(frame);
        replaced || previous != Some(frame)
    }

    /// Change pages with an optional move. A selection from another monitor cannot be moved here.
    fn choose_page(&mut self, destination: Page, moving: Option<Slot>) -> bool {
        if let Some(slot) = moving
            && let Some(window) = self.windows.iter_mut().find(|window| window.slot == slot)
        {
            window.page = destination;
        }
        if self.page == destination {
            return false;
        }
        self.zoom = None;
        self.page = destination;
        true
    }

    /// Reveal a local client after the feed successfully resumes it.
    fn focus(&mut self, slot: Slot) -> bool {
        let Some(window) = self.window(slot) else {
            return false;
        };
        self.page = window.page;
        if self.zoom.is_some_and(|zoom| zoom.slot() != slot) {
            self.zoom = None;
        }
        true
    }

    /// Toggle the requested mode. A modal focus redirect cannot zoom its blocked parent.
    fn toggle(&mut self, slot: Slot, focused: Option<Slot>, fullscreen: bool) -> bool {
        if Some(slot) != focused || !self.shows(slot, false) {
            return false;
        }
        let mode = if fullscreen {
            Zoom::Fullscreen(slot)
        } else {
            Zoom::Maximized(slot)
        };
        self.zoom = (self.zoom != Some(mode)).then_some(mode);
        true
    }

    /// Focus changes, minimizing and moving to another monitor retire exclusive presentation.
    fn unzoom(&mut self, slot: Slot) {
        self.zoom.take_if(|zoom| zoom.slot() == slot);
    }

    /// Explicit movement or resizing returns a detached window to free positioning.
    fn unsnap(&mut self, slot: Slot) {
        self.unzoom(slot);
        if let Some(window) = self.windows.iter_mut().find(|window| window.slot == slot) {
            window.edge = None;
        }
    }

    /// A title drag restores the original floating frame before applying pointer displacement.
    fn can_restore(&self, slot: Slot) -> bool {
        self.zoom.is_some_and(|zoom| zoom.slot() == slot) || self.window(slot).is_some_and(|window| window.edge.is_some())
    }

    /// A top-edge drop maximizes. Other edges retain a proportional anchor for later resizes.
    fn pin(&mut self, slot: Slot, room: Rect2, selected: Rect2) -> bool {
        let Some(room) = pixel_area(room) else {
            return false;
        };
        if !self.shows(slot, false) || !selected.has_area() || !selected.is_finite() || !room.encloses(selected) {
            return false;
        }
        if selected == room {
            self.zoom = Some(Zoom::Maximized(slot));
        } else if let Some(window) = self.windows.iter_mut().find(|window| window.slot == slot) {
            self.zoom = None;
            window.edge = projection::anchor(room, selected);
        }
        true
    }

    /// Resolve the frame from current metrics. Free windows use their node's saved floating position.
    fn frame(&self, slot: Slot, area: &WorkArea, viewport: Vector2) -> Option<Rect2> {
        let window = self.window(slot)?;
        match self.zoom {
            Some(Zoom::Fullscreen(front)) if front == slot => Some(Rect2::new(Vector2::ZERO, viewport)),
            Some(Zoom::Maximized(front)) if front == slot => Some(area.room),
            _ => projection::snapped(area, window.edge?),
        }
    }
}

/// Use the same split, gutter and minimum-size policy as the primary desktop.
fn snap(area: &WorkArea, point: Vector2, distance: f64, density: f64) -> Option<Rect2> {
    if !point.is_finite() || !density.is_finite() || density <= 0.0 {
        return None;
    }
    let point = point.clamp(area.room.position, area.room.end());
    let radius = (distance * (2.0 / 3.0)).max(distance * density);
    area.snap(point, radius)
}
