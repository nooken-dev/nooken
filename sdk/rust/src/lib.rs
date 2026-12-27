//! Write a Nooked WebAssembly plugin using typed events and replies.
//!
//! Implement [`Plugin`] and call [`export_plugin!`] once in your `cdylib`.
//! Build for `wasm32-unknown-unknown` and list the Wasm file in `plugin.json`.
//! For example, this plugin handles a `hello` command and requests a notice.
//!
//! ```rust
//! use nooken_plugin_sdk::{Event, Input, NoContribution, Plugin, Reply, contribution_ids, export_plugin};
//!
//! contribution_ids! {
//!     enum Command { Hello = "hello" }
//! }
//!
//! struct HelloIsland;
//!
//! impl Plugin for HelloIsland {
//!     type Command = Command;
//!     type Viewer = NoContribution;
//!
//!     fn on_event(input: Input<'_, Command, NoContribution>) -> Option<Reply> {
//!         match input.event {
//!             Event::Command(Command::Hello) => Some(Reply::new().notice("Hello from the island!")),
//!             _ => None,
//!         }
//!     }
//! }
//!
//! export_plugin!(HelloIsland);
//! ```

#![deny(missing_docs)]

mod builder;
mod event;
pub mod location;
mod manifest;
mod reply;
#[cfg(any(target_arch = "wasm32", test))]
mod transport;

pub use builder::{BuilderCollection, BuilderLayout, BuilderPiece};
pub use event::{Area, Event, FileOpen, FileSample, FileSampleError, Input, Metrics, Point, WalkingPath};
pub use manifest::{ContributionGroup, Permission, Subscription, WearableSocket};
pub use reply::{Preview, Reply, SoundEffect, Visitor, VisitorState};

/// The value of `api` in a plugin manifest or a host event packet.
pub const API: u32 = 1;

/// The author-defined ID of a command or file viewer in the plugin manifest.
pub trait ContributionId: Sized {
    /// Resolve the exact manifest ID. Return `None` for an undeclared ID.
    fn from_id(identifier: &str) -> Option<Self>;

    /// Return the stable manifest ID associated with this value.
    fn as_id(&self) -> &'static str;
}

/// An empty ID set for plugins without commands or without file viewers.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum NoContribution {}

impl ContributionId for NoContribution {
    fn from_id(_: &str) -> Option<Self> {
        None
    }

    fn as_id(&self) -> &'static str {
        match *self {}
    }
}

/// A guest plugin that handles one event per fresh Wasm instance.
pub trait Plugin {
    /// Stable command IDs from this plugin's manifest.
    type Command: ContributionId;

    /// Stable file viewer IDs from this plugin's manifest.
    type Viewer: ContributionId;

    /// Handle one event and optionally return effects to Nooked.
    fn on_event(input: Input<'_, Self::Command, Self::Viewer>) -> Option<Reply>;
}

/// Define a manifest-ID enum with a stable, explicit string for each variant.
///
/// IDs must start with a lowercase ASCII letter, contain only lowercase
/// letters, digits, hyphens and underscores, and be at most 40 bytes long.
///
/// ```compile_fail
/// use nooken_plugin_sdk::contribution_ids;
///
/// contribution_ids! {
///     enum Command { Invalid = "a space" }
/// }
/// ```
#[macro_export]
macro_rules! contribution_ids {
    ($(#[$enum_meta:meta])* $visibility:vis enum $name:ident {
        $($(#[$variant_meta:meta])* $variant:ident = $identifier:literal),+ $(,)?
    }) => {
        $(#[$enum_meta])*
        #[derive(Clone, Copy, Debug, Eq, PartialEq)]
        $visibility enum $name {
            $($(#[$variant_meta])* $variant),+
        }

        const _: () = {
            $(assert!($crate::__private::valid_id($identifier), "invalid Nooked contribution ID");)+
        };

        impl $crate::ContributionId for $name {
            #[deny(unreachable_patterns)]
            fn from_id(identifier: &str) -> Option<Self> {
                match identifier {
                    $($identifier => Some(Self::$variant),)+
                    _ => None,
                }
            }

            fn as_id(&self) -> &'static str {
                match self {
                    $(Self::$variant => $identifier),+
                }
            }
        }
    };
}

/// Export a plugin type's Wasm entry points. Invoke once per guest crate.
#[macro_export]
macro_rules! export_plugin {
    ($plugin:ty $(,)?) => {
        const _: fn() = {
            fn check_plugin<Implementation: $crate::Plugin>() {}
            check_plugin::<$plugin>
        };

        #[cfg(target_arch = "wasm32")]
        const _: () = {
            #[unsafe(no_mangle)]
            extern "C" fn nooken_alloc(length: u32) -> u32 {
                $crate::__private::allocate(length)
            }

            #[unsafe(no_mangle)]
            unsafe extern "C" fn nooken_event(address: u32, length: u32) -> u64 {
                // SAFETY: Nooked invokes a fresh, single-threaded guest after filling its input buffer.
                unsafe { $crate::__private::invoke::<$plugin>(address, length) }
            }
        };
    };
}

/// Implementation details used by the exported macros.
#[doc(hidden)]
pub mod __private {
    #[cfg(target_arch = "wasm32")]
    pub use crate::transport::{allocate, invoke};

    /// Check the installer's contribution ID grammar during macro expansion.
    #[must_use]
    pub const fn valid_id(identifier: &str) -> bool {
        let bytes = identifier.as_bytes();
        if bytes.is_empty() || bytes.len() > 40 || !bytes[0].is_ascii_lowercase() {
            return false;
        }
        let mut index = 1;
        while index < bytes.len() {
            let character = bytes[index];
            if !(character.is_ascii_lowercase() || character.is_ascii_digit() || character == b'-' || character == b'_') {
                return false;
            }
            index += 1;
        }
        true
    }
}
