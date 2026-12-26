# Landside window manager

The same Rust crate runs inside the [Linux bridge](../linux/bridge/), [native Windows and macOS bridge](../bridge/) and [Windows presenter](../linux/presenter/). The player loads one extension. The offline interactive guide links the same source through the [web manifest](web/Cargo.toml).

[Smithay](../linux/compositor/) handles client protocols, input seats, buffers, popups and frame callbacks on Linux. A monitor in the island can show a hosted client, a Windows capture or a Mac app. The layout engine works with slots, physical rectangles and poses across all three. Godot owns the nodes, widgets, textures, shader draws and event delivery. The platform bridges own operating system calls and the game owns saves.

## Finding a change

| Responsibility | Source |
| --- | --- |
| Open, restore, minimize, fullscreen, maximize, reveal and order | [desktop](src/desktop.rs), [workspaces](src/workspaces.rs) |
| Physical work area, gaps and minimums | [geometry](src/geometry.rs), [grid](src/grid.rs), [tiles](src/tiles.rs) |
| Persistent splits, divider edits and directional neighbors | [dwindle](src/dwindle.rs), [tree](src/dwindle/tree.rs) |
| Column widths, stacks, scrolling and pan gestures | [scrolling](src/scrolling.rs) |
| Saved placement and session identity | [placement](src/placement.rs), [session](src/placement/session.rs), [launch selection](src/placement/session/launch.rs) |
| Desktop commands and focus, drag and button ownership | [commands](src/commands.rs), [input](src/input.rs), [capture](src/input/capture.rs) |
| Frame geometry, grabs, input coordinates and chrome | [interaction](src/interaction.rs) |
| Window and column motion | [motion](src/motion.rs) |
| Host window placement, monitor fallback and Wayland fullscreen requests | [host placement](src/placement/host.rs), [Wayland state](src/placement/host/wayland.rs) |
| Real outputs, companion windows and presentation | [companion](src/companion.rs), [direct](src/direct.rs), [Sway output service](../linux/desktop/outputs/) |
| In-world layout, headset interactions and monitor input | [spatial layout](src/spatial_layout.rs), [spatial gestures](src/spatial_gesture.rs), [surface](src/surface.rs) |
| Framing, camera moves and the transition to a flat panel | [camera](src/surface/camera.rs), [panel](src/surface/panel.rs) |

## Layout and rendering

A slot is valid only inside its live session. The window token distinguishes two clients that reuse the same slot. Layouts follow the computer and workspace. Persistent placement follows the application profile. Switching workspace, changing output or entering a temporary panel keeps those identities intact.

* Read the work area and the current preferences as one layout input. Apply gaps and round the physical edges before issuing client sizes. Avoid reconfiguring a client on every animation sample.
* Configure the client for its destination. Sample the presentation clock once before client dispatch. All rectangles, texture transforms and input targets use that sample, including frames with large texture uploads. An interrupted move starts at the last displayed position and keeps the part of its velocity that is safe in the new direction. A grabbed window follows the pointer immediately.
* While a resizable Wayland client prepares its tile, draw the current buffer into the agreed destination and map input through the same rectangle. A late fullscreen buffer cannot undo a more recent restore. Fit the native image when an app imposes size limits or the request expires.
* Retain neighboring tiles and the island behind an expanding window until its last frame. Suppress input on those background tiles. A reversal releases their input immediately and restores normal layout.
* Keep the physical monitor transform for placement and pointing. A foreground copy can move toward the eye without changing its projected image. The visor panel keeps homogeneous coordinates through clipping, drawing and hit testing. Pressing a client button pauses the visible target until release.
* Read settings through the game's configuration loader. Reduce motion, Instant and a zero duration apply before starting a move.

## References

The [Hyprland Dwindle implementation](https://github.com/hyprwm/Hyprland/blob/27833b41fc76b837337a961d79a34126ba19267d/src/layout/algorithm/tiled/dwindle/DwindleAlgorithm.cpp) informed the persistent split tree. Landside retains hidden branches for the next reveal. Hyprland's [damage tracking](https://github.com/hyprwm/Hyprland/blob/27833b41fc76b837337a961d79a34126ba19267d/src/output/DamageRing.cpp) is useful when reviewing differences between a changed surface and a new output buffer.

The [niri scrolling layout](https://github.com/niri-wm/niri/blob/7ad955d730e45ebe9eb1401e8101018522630cbb/src/layout/scrolling.rs) and [animation implementation](https://github.com/niri-wm/niri/blob/7ad955d730e45ebe9eb1401e8101018522630cbb/src/animation/mod.rs) informed the separation of column geometry, view offset and presentation time. Landside keeps independent widths per column and uses bounded cubic interpolation for window edges.

Smithay's [Anvil](https://github.com/Smithay/smithay/tree/907cdaa774f9d7d62a2767a4de98bd4c6780df12/anvil) and [Smallvil](https://github.com/Smithay/smithay/tree/907cdaa774f9d7d62a2767a4de98bd4c6780df12/smallvil) demonstrate protocol and renderer integration. Landside runs private nested displays and publishes frames to the existing game renderer.

## Verification

From the repository root, run `cargo run --locked --manifest-path scripts/rust-checks/Cargo.toml -- --check` for [bclippy](../../scripts/rust-checks/Cargo.toml) naming diagnostics and bridge formatting. Run the following checks from this directory with Rust 1.94 or newer.

```sh
cargo fmt --all -- --check
cargo clippy --locked --all-targets --all-features -- -D warnings -D clippy::pedantic -D missing_docs -D clippy::missing_docs_in_private_items
cargo test --locked --all-targets --all-features
cargo test --locked --doc
RUSTDOCFLAGS="-D warnings" cargo doc --locked --no-deps --document-private-items
```

The [test guide](../../tests/README.md) covers the staged player, real application fixtures and paired benchmark commands. Use an unchanged checkout for the reference build and two distinct build directories. Preserve the JSON report with its artifact hashes when comparing runs. A layout duration, a changed compositor poll and a rendered frame interval measure different parts of the path.
