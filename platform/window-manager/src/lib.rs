//! Desktop window management shared by the Landside Godot bridges.

mod commands;
mod companion;
mod desktop;
mod direct;
mod dwindle;
mod geometry;
mod grid;
mod input;
mod interaction;
mod motion;
mod placement;
mod scrolling;
mod spatial_gesture;
mod spatial_layout;
mod surface;
mod tiles;
mod workspaces;

/// Entry point for the offline guide's threadless Godot web export.
/// Native players already register these classes through their platform bridge.
#[cfg(target_family = "wasm")]
mod web {
    use godot::prelude::{ExtensionLibrary, gdextension};

    /// Only the window manager is linked. No host services are available in the guide.
    struct WindowManager;

    // SAFETY: The guide runs on Godot's main thread and uses the engine's default
    // extension initialization. No static state holds engine handles after shutdown.
    #[gdextension]
    unsafe impl ExtensionLibrary for WindowManager {}
}
