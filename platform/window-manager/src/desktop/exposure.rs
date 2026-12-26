//! Decisions that depend on both workspace membership and the last frame shown.

use godot::builtin::GString;
use godot::prelude::GodotConvert;

use super::Presentation;

/// A feed has exactly one visible destination, even while its client buffer is shared.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Destination {
    /// A client can be visible on a physical monitor in the 3D world.
    World,
    /// The picture window has its own native viewport.
    Picture,
    /// A companion is responsible for the window, regardless of local presentation.
    Companion {
        /// Both the companion and the app on its current page are visible.
        visible: bool,
    },
    /// A client has a window in the local desktop.
    Local {
        /// The current projection includes this slot.
        visible: bool,
        /// A texture has been received since the last release.
        initialized: bool,
    },
}

impl Destination {
    /// Throttle hidden feeds, retaining first-frame delivery unless Focus has suspended the world.
    pub(super) fn covered(self, focus: bool) -> bool {
        match self {
            Self::World | Self::Picture => false,
            Self::Companion { visible } => !visible,
            Self::Local { visible, initialized } => !visible && (initialized || focus),
        }
    }
}

/// A view can be reused only while the same client occupies its visible slot.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Client {
    /// An already visible floating client on this page.
    Reusable,
    /// A newly mapped, restored, tiled or replaced client.
    Remap,
}

/// How to apply the focus change after committing page and presentation state.
#[derive(Clone, Copy, Debug, PartialEq, Eq, GodotConvert)]
#[godot(via = GString)]
pub(super) enum FocusEffect {
    /// Another computer or presentation took the viewport.
    Reflow,
    /// Move visible clients from their current positions.
    Animate,
    /// Move only the selected floating view to the top of the stack.
    Raise,
}

impl Presentation {
    /// Resolve the focus effect before opening a page invalidates the previous selection.
    pub(super) fn focus_effect(self, same_desktop: bool, client: Client) -> FocusEffect {
        if !same_desktop {
            FocusEffect::Reflow
        } else if self == Self::Desktop && client == Client::Reusable {
            FocusEffect::Raise
        } else {
            FocusEffect::Animate
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::geometry::Slot;

    /// Local culling must preserve the initial upload and never hide an independent viewport.
    #[test]
    fn only_hidden_clients_can_be_throttled() {
        for focus in [false, true] {
            assert!(!Destination::World.covered(focus));
            assert!(!Destination::Picture.covered(focus));
            assert!(!Destination::Companion { visible: true }.covered(focus));
            assert!(Destination::Companion { visible: false }.covered(focus));
            for initialized in [false, true] {
                assert!(
                    !Destination::Local {
                        visible: true,
                        initialized
                    }
                    .covered(focus)
                );
                assert_eq!(
                    Destination::Local {
                        visible: false,
                        initialized
                    }
                    .covered(focus),
                    focus || initialized
                );
            }
        }
    }

    /// A temporary override or a changed owner invalidates the cheap raise path.
    #[test]
    fn raising_requires_an_ordinary_desktop_and_the_same_process() -> Result<(), &'static str> {
        let slot = Slot::new(1).ok_or("slot one is valid")?;
        assert_eq!(Presentation::Desktop.focus_effect(true, Client::Reusable), FocusEffect::Raise);
        assert_eq!(Presentation::Desktop.focus_effect(true, Client::Remap), FocusEffect::Animate);
        assert_eq!(
            Presentation::Maximized(slot).focus_effect(true, Client::Reusable),
            FocusEffect::Animate
        );
        assert_eq!(Presentation::Desktop.focus_effect(false, Client::Reusable), FocusEffect::Reflow);
        Ok(())
    }
}
