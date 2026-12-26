//! Desktop command selection, physical key ownership and directional navigation.
//!
//! Godot resolves user bindings into their stock chords before dispatch. The
//! seat retains physical keys so replacing a binding or switching windows in
//! the middle of a press cannot leak a release into the newly focused client.

use std::collections::BTreeSet;

use godot::global::{Key, KeyLocation, KeyModifierMask as Mask, MouseButton};
use godot::obj::{EngineBitfield, EngineEnum};

use super::geometry::Slot;
use super::workspaces::Page;

mod bindings;
mod keyboard;
mod order;
mod pointer;

pub(super) use order::cycle;

#[cfg(test)]
mod tests;

/// Physical state shared by the stock and configurable shortcut paths.
#[derive(Default)]
struct Commands {
    /// A claimed press owns the corresponding release even after a menu opens.
    claimed: BTreeSet<i64>,
    /// Left Alt may substitute for Super in combination with Control.
    left_alt: bool,
    /// Right Alt belongs to text input, including layouts that synthesize Control.
    right_alt: bool,
    /// A desktop drag may finish after the user has released the modifier.
    mouse: Option<MouseButton>,
}

impl Commands {
    /// Key location is reliable on the Alt event itself, not on later printable keys.
    fn track_alt(&mut self, physical: i64, location: KeyLocation, pressed: bool) {
        if physical == i64::from(Key::ALT.ord()) {
            if location == KeyLocation::RIGHT {
                self.right_alt = pressed;
            } else {
                self.left_alt = pressed;
            }
        }
    }

    /// A printable Control+Alt event without a physical left Alt press is usually `AltGr`.
    fn altgr(&self, chord: Chord, unicode: i64) -> bool {
        chord.has(Mask::ALT) && chord.has(Mask::CTRL) && (self.right_alt || (unicode >= 32 && !self.left_alt && chord.key != Key::SPACE))
    }

    /// Stock `WSLg` shortcuts only recognize the configured alternative on left Alt.
    fn prefix(&self, modifiers: Mask, alternate: bool) -> bool {
        modifiers.is_set(Mask::META) || (alternate && modifiers.is_set(Mask::CTRL) && modifiers.is_set(Mask::ALT) && !self.right_alt)
    }

    /// Held letters must never repeat into a window opened by their first press.
    fn repeated_letter(&self, physical: i64) -> bool {
        (i64::from(Key::A.ord())..=i64::from(Key::Z.ord())).contains(&physical) && self.claimed.contains(&physical)
    }

    /// Unclaimed stock repeats can still reach the client. A claimed press keeps the prefix requirement.
    fn suppress_stock_repeat(&self, physical: i64, prefix: bool) -> bool {
        self.claimed.contains(&physical) && (!prefix || !Chord::decode(physical).repeatable())
    }

    /// A remapped shortcut repeats according to its original action and physical press.
    fn suppress_bound_repeat(&self, physical: i64, canonical: Chord) -> bool {
        !self.claimed.contains(&physical) || !canonical.repeatable()
    }
}

/// A single Godot key plus its logical modifiers, independent of the physical binding.
#[derive(Clone, Copy)]
struct Chord {
    /// Canonical key for custom shortcuts, or the translated key for stock shortcuts.
    key: Key,
    /// Flags as delivered by Godot. Layout-dependent characters may be absent from the Key enum.
    modifiers: Mask,
}

impl Chord {
    /// Unknown Unicode keys never become desktop commands.
    fn decode(code: i64) -> Self {
        let code = u64::try_from(code).unwrap_or_default();
        let key = i32::try_from(code & Mask::CODE_MASK.ord())
            .ok()
            .and_then(Key::try_from_ord)
            .unwrap_or(Key::UNKNOWN);
        Self {
            key,
            modifiers: Mask::try_from_ord(code & Mask::MODIFIER_MASK.ord()).unwrap_or_default(),
        }
    }

    /// Inspect one keyboard modifier.
    fn has(self, modifier: Mask) -> bool {
        self.modifiers.is_set(modifier)
    }

    /// Resize and direction keys are the only stock commands that accept autorepeat.
    fn repeatable(self) -> bool {
        matches!(self.key, Key::MINUS | Key::EQUAL | Key::LEFT | Key::RIGHT | Key::UP | Key::DOWN)
    }
}
