//! Reconcile desktop membership, presentation and focus before touching the scene.
//!
//! A fullscreen or compact conversation borrows the viewport. It never removes
//! the other windows from their layout or rewrites their saved floating geometry.

mod bindings;
mod exposure;
pub(super) mod projection;

use godot::builtin::{Rect2, Vector2};

use super::geometry::Slot;

/// A panel remains centered and keeps its floating backup through both overrides.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum PanelExtent {
    /// The original tile or floating size.
    Original,
    /// Fill the desktop work area.
    Maximized,
    /// Occupy the entire display until the user restores the panel.
    Fullscreen,
}

/// A single active presentation replaces the independent zoom, fullscreen and panel flags.
#[derive(Default, Clone, Copy, Debug, PartialEq, Eq)]
enum Presentation {
    /// The page's normal layout and floating windows.
    #[default]
    Desktop,
    /// A single spatial panel retains its existing tiled or floating frame.
    Panel(Slot, PanelExtent),
    /// A maximized application respects the dock and layout margins.
    Maximized(Slot),
    /// A temporary single conversation uses the configured centered fraction.
    Conversation(Slot),
    /// A borderless view can return to a compact conversation.
    Fullscreen {
        /// The only client eligible for direct presentation.
        slot: Slot,
        /// An agent opened on its own before entering fullscreen.
        conversation: bool,
    },
}

impl Presentation {
    /// Return the single visible slot, or the whole page if no override is active.
    fn exclusive(self) -> Option<Slot> {
        match self {
            Self::Desktop => None,
            Self::Panel(slot, _) | Self::Maximized(slot) | Self::Conversation(slot) | Self::Fullscreen { slot, .. } => Some(slot),
        }
    }

    /// The previous page is a backdrop only when expanding an ordinary window.
    /// Spatial panels and agent conversations are single-client surfaces.
    fn expands_over_page(self) -> bool {
        matches!(self, Self::Maximized(_) | Self::Fullscreen { conversation: false, .. })
    }

    /// The host may stop drawing the world once the borderless window covers it.
    fn covers_world(self, moving: bool) -> bool {
        !moving && self.fullscreen_slot().is_some()
    }

    /// A maximized frame owns its destination size. A panel retains the ordinary size.
    fn maximized(self) -> Option<Slot> {
        match self {
            Self::Desktop | Self::Panel(_, PanelExtent::Original) => None,
            _ => self.exclusive(),
        }
    }

    /// A panel's centered geometry never becomes its saved floating position.
    fn panel(self) -> Option<Slot> {
        if let Self::Panel(slot, _) = self { Some(slot) } else { None }
    }

    /// Return the slot eligible for the direct presenter.
    fn fullscreen_slot(self) -> Option<Slot> {
        match self {
            Self::Fullscreen { slot, .. } | Self::Panel(slot, PanelExtent::Fullscreen) => Some(slot),
            _ => None,
        }
    }

    /// Apply a zoom without changing the role of the selected spatial panel.
    fn set_maximized(&mut self, selection: Option<Slot>) {
        *self = match selection {
            Some(slot) if self.panel() == Some(slot) => Self::Panel(slot, PanelExtent::Maximized),
            Some(slot) => Self::Maximized(slot),
            None => self.panel().map_or(Self::Desktop, |slot| Self::Panel(slot, PanelExtent::Original)),
        };
    }

    /// Expand compact conversations first. Other maximized views return to their original extent.
    fn zoom(&mut self, slot: Slot, compact: bool) {
        self.set_maximized((compact || self.maximized() != Some(slot)).then_some(slot));
    }

    /// Preserve the return role when the host explicitly enters or leaves fullscreen.
    fn set_fullscreen(&mut self, selection: Option<Slot>) {
        match selection {
            Some(slot) if self.panel() == Some(slot) => *self = Self::Panel(slot, PanelExtent::Fullscreen),
            Some(slot) => {
                *self = Self::Fullscreen {
                    slot,
                    conversation: self.conversation() == Some(slot),
                }
            }
            None if self.fullscreen_slot().is_some() => {
                *self = if let Some(slot) = self.conversation() {
                    Self::Conversation(slot)
                } else if let Some(slot) = self.panel() {
                    Self::Panel(slot, PanelExtent::Original)
                } else {
                    Self::Desktop
                };
            }
            None => {}
        }
    }

    /// Keep the agent association across a fullscreen round trip.
    fn conversation(self) -> Option<Slot> {
        match self {
            Self::Conversation(slot) | Self::Fullscreen { slot, conversation: true } => Some(slot),
            _ => None,
        }
    }

    /// Drop stale overrides on a page switch, close or minimize.
    fn reconcile(&mut self, members: &[Slot]) {
        if self.exclusive().is_some_and(|slot| !members.contains(&slot)) {
            *self = Self::Desktop;
        }
    }

    /// Reopening the focused client must not silently exit its current display mode.
    fn reveal(&mut self, slot: Slot, restore: bool) {
        if self.panel() == Some(slot) {
            // Opening the ordinary desk ends panel centering even on the same client.
            *self = if self.fullscreen_slot().is_some() {
                Self::Fullscreen { slot, conversation: false }
            } else if self.maximized().is_some() || restore {
                Self::Maximized(slot)
            } else {
                Self::Desktop
            };
        } else if self.maximized() != Some(slot) {
            *self = if restore { Self::Maximized(slot) } else { Self::Desktop };
        }
    }

    /// Switch between a normal frame and a single full-output client.
    fn fullscreen(&mut self, slot: Slot, is_agent: bool) {
        if self.conversation() == Some(slot) && !is_agent {
            *self = if self.fullscreen_slot().is_some() {
                Self::Fullscreen { slot, conversation: false }
            } else {
                Self::Desktop
            };
        }
        self.set_fullscreen((self.fullscreen_slot() != Some(slot)).then_some(slot));
    }

    /// Starting a floating drag restores the original client geometry first.
    fn release(&mut self, slot: Slot) -> bool {
        if self.exclusive() != Some(slot) {
            return false;
        }
        let direct = self.fullscreen_slot().is_some();
        *self = Self::Desktop;
        direct
    }
}

/// Choose a focused client without reviving hidden or detached entries.
fn preferred(members: &[Slot], preferences: impl IntoIterator<Item = Slot>) -> Option<Slot> {
    preferences
        .into_iter()
        .find(|slot| members.contains(slot))
        .or_else(|| members.first().copied())
}

/// An explicit request may use the pending monitor. Automatic allocation leaves it alone.
fn available(empty: &[Slot], local: &[Slot], preferred: Option<Slot>, pending: Option<Slot>) -> Option<Slot> {
    preferred.filter(|slot| empty.contains(slot)).or_else(|| {
        local
            .iter()
            .chain(empty)
            .copied()
            .find(|slot| Some(*slot) != pending && empty.contains(slot))
    })
}

/// Derive the physical work area after the top or bottom dock reserves its pixels.
pub(super) fn room(viewport: Vector2, margin: f32, dock: f32, top: bool) -> Rect2 {
    let inset = Vector2::ONE * margin;
    let reserved = Vector2::DOWN * dock.ceil();
    let origin = if top { inset + reserved } else { inset };
    Rect2::new(origin, (viewport - inset * 2.0 - reserved).coord_max(Vector2::new(160.0, 120.0)))
}

#[cfg(test)]
mod tests;
