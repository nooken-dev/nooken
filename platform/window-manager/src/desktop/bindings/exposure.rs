//! Read scene visibility without invoking script callbacks during a native borrow.

use godot::builtin::{Array, GString, VarDictionary};
use godot::classes::CanvasItem;
use godot::prelude::{Gd, godot_api};

use super::LandsideDesktop;
use crate::desktop::exposure::{Client, Destination, FocusEffect};

/// Borrow the current scene handles for exactly one compositor pump.
struct Surfaces {
    /// Local application windows, including those hidden by the current projection.
    views: VarDictionary,
    /// The native picture windows manage their own redraws.
    pictures: VarDictionary,
    /// Texture uploads delivered since each client was last suspended.
    images: VarDictionary,
    /// Only attached companion clients have a key, even if their viewport is hidden.
    companions: VarDictionary,
}

impl Surfaces {
    /// An explicit viewport takes precedence over the main desktop and world copies.
    fn destination(&self, identifier: i64, showing: bool, focus: bool) -> Destination {
        if let Some(visible) = self.companions.get(identifier) {
            return Destination::Companion {
                visible: visible.try_to::<bool>().unwrap_or(true),
            };
        }
        if !showing && !focus {
            return Destination::World;
        }
        if self.pictures.contains_key(identifier) {
            return Destination::Picture;
        }
        let visible = showing
            && self
                .views
                .get(identifier)
                .and_then(|value| value.try_to::<Gd<CanvasItem>>().ok())
                .is_some_and(|view| view.is_visible());
        Destination::Local {
            visible,
            initialized: self.images.contains_key(identifier),
        }
    }
}

/// Missing positive observations conservatively require a full reflow.
fn observed(state: &VarDictionary, key: &str) -> bool {
    state.get(key).and_then(|value| value.try_to::<bool>().ok()) == Some(true)
}

#[godot_api(secondary)]
impl LandsideDesktop {
    /// The client map retains insertion order. Hidden clients still receive input and frame callbacks.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot passes shared dictionary handles by value")]
    fn covered_slots(
        showing: bool,
        focus: bool,
        clients: VarDictionary,
        views: VarDictionary,
        pictures: VarDictionary,
        images: VarDictionary,
        companions: VarDictionary,
    ) -> Array<i64> {
        if !showing && !focus && companions.is_empty() {
            return Array::new();
        }
        let surfaces = Surfaces {
            views,
            pictures,
            images,
            companions,
        };
        clients
            .keys_shared()
            .filter_map(|key| key.try_to::<i64>().ok())
            .filter(|&identifier| surfaces.destination(identifier, showing, focus).covered(focus))
            .collect()
    }

    /// Decide whether to animate, rebuild or simply raise the current floating window.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot passes scene observations by value")]
    fn focus_effect(&self, identifier: i64, token: GString, mode: i64, state: VarDictionary) -> FocusEffect {
        let same_desktop = mode == 0 && observed(&state, "showing") && observed(&state, "same_owner");
        let client = if same_desktop
            && observed(&state, "floating")
            && observed(&state, "same_page")
            && observed(&state, "visible")
            && !observed(&state, "minimized")
            && !observed(&state, "palette")
            && !observed(&state, "dragging")
            && self.tokens.get(identifier).is_some_and(|existing| existing == token)
        {
            Client::Reusable
        } else {
            Client::Remap
        };
        self.mode.focus_effect(same_desktop, client)
    }
}
