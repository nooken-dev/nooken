# Nooken Rust plugin SDK

The `nooken` crate builds Rust guests for Nooken Plugin API 1. Set `api` to `1` and `min_game_version` to the earliest Nooken release that supports the features your plugin uses. The Hello Island example runs on Nooken 0.1.0-beta and later. [Hello Island](https://github.com/nooken-dev/nooken/tree/main/tests/plugins/fixtures/hello)

## Set up a guest crate

Use Rust 1.94 or later and add the target with `rustup target add wasm32-unknown-unknown`. Add these settings to your guest's `Cargo.toml`.

```toml
[lib]
crate-type = ["cdylib"]

[dependencies]
nooken = "0.3"

[profile.release]
opt-level = 3
lto = true
panic = "abort"
strip = true
```

This guest displays a notice when the player enables the plugin. Put it in `src/lib.rs`.

```rust
use nooken::{Event, Input, NoContribution, Plugin, Reply, export_plugin};

struct HelloIsland;

impl Plugin for HelloIsland {
    type Command = NoContribution;
    type Viewer = NoContribution;

    fn on_event(input: Input<'_, NoContribution, NoContribution>) -> Option<Reply> {
        match input.event {
            Event::Enabled => Some(Reply::new().notice("Hello from the island!")),
            _ => None,
        }
    }
}

export_plugin!(HelloIsland);
```

Declare command and viewer IDs with `contribution_ids!` and use `NoContribution` for an unused ID category. `Reply` can combine a notice, a HUD update, a `SoundEffect`, and a `Preview`. Return `None` when there is no reply. Nooken runs each invocation in a fresh instance.

The SDK also provides `Subscription`, `Permission`, `ContributionGroup`, and `WearableSocket`, with Serde names that match `plugin.json`. The manifest declares the actions and capabilities Nooken can grant. The four subscription choices go in its `events` array. [Plugin guide](https://nooken.dev/guides/plugins/)

Build with `cargo build --release --target wasm32-unknown-unknown`. For a guest crate named `hello_island`, copy `target/wasm32-unknown-unknown/release/hello_island.wasm` next to this `plugin.json`.

```json
{
  "id": "example.hello-island",
  "name": "Hello Island",
  "version": "0.1.0",
  "api": 1,
  "min_game_version": "0.1.0-beta",
  "wasm": "hello_island.wasm"
}
```

Zip both files with `plugin.json` at the archive root. In **Settings → Integrations → Plugins**, choose **Install from ZIP…**, then enable the plugin.

Use `FileOpen::sample_prefix` to bound file preview work and `WalkingPath::points` for the complete list of up to 256 sampled points. Use `WalkingPath::endpoints` if you only need the displacement. The host limits each invocation to 500,000 Wasmi fuel units and 16 KiB of JSON in each direction. Wasmi charges translation against that budget when guest code is outside the host cache. Test representative large inputs in Nooken before releasing a guest.

## Saved locations

Use the SDK's `location` types to author a saved Travel destination for Nooken 0.1.0-beta or later. Serialize the `Location` with Serde in your package build and include it in your ZIP as `locations/example.json`. Reference that path from `"locations": ["locations/example.json"]` in `plugin.json`. A data-driven location works with or without a Wasm guest and requires no sensitive permissions.

A package can supply one location with up to four floors. Give each floor a stable ID, name, size, lobby spawn and up to 200 editable stock Builder pieces. Choose a normal room or a waterfront environment. Waterfront floors can declare an elevator destination on another floor of the same location. Nooken owns travel, placement checks and saved furnishings. [Office example](https://github.com/nooken-dev/nooken-plugins/tree/main/plugins/office)

## Managed local companions

On Linux x86-64, Nooken 0.2.4-beta and later can provision a reviewed companion when the player installs its ZIP. Set `setup.companion` to the companion’s registry ID and declare the approved loopback endpoint under `local_service`. The Nooken host registry binds that ID to the publisher’s plugin ID, exact ZIP digest, and executable release. The game starts the verified executable under the player’s account when they enable the plugin and stops it when they disable the plugin.

## Live Builder models

On Nooken 0.2.5-beta or later, a plugin with a managed companion can update an authored Builder model from its approved loopback status response. Declare `live` on up to four entries in `models`. For example, add this model entry to a manifest that already declares its Wasm guest, `loopback_http` permission, and status endpoint.

```json
{
  "id": "kinetic-display",
  "name": "Kinetic Display",
  "asset": "model.glb",
  "live": {
    "parts": ["Arm", "Platform", "Wheel"],
    "preview": { "path": "/geometry", "parent": "Platform" }
  }
}
```

Declare at most 16 unique names of direct GLB parts per model. Names are case-sensitive and contain up to 48 ASCII letters, digits, or underscores, starting with a letter. Return the current part values from the approved status endpoint, keyed by model ID.

```json
{
  "models": {
    "kinetic-display": {
      "active": true,
      "parts": {
        "Arm": { "offset": [0.2, 0, 0], "rotation": [0, 0.1, 0] },
        "Wheel": { "color": "#f05b2a", "visible": true }
      },
      "preview": { "key": "job-1", "offset": [0, 0.04, 0], "size": [0.3, 0.2, 0.3], "progress": 0.42 }
    }
  }
}
```

Position offsets are in metres and rotation offsets are in radians relative to the authored pose. Provide colors as `#RRGGBB` and visibility as a boolean. Omitted values reset to the authored pose. Visible active models update up to four times per second, with interpolation between samples. Set `active` to false when motion stops.

The optional preview uses the fixed path declared in the manifest and sits under the named GLB part. Serve an 8 MiB or smaller GLB with `Content-Type: model/gltf-binary` and `X-Nooken-Preview-Key` matching the snapshot key, or return HTTP 202 while building it. Keys contain 1–64 lowercase ASCII letters, digits, hyphens, or underscores. Supply positive dimensions in metres that fit within the declared parent footprint. The host clips the local Y axis by `progress` in the range 0–1. The live-model status envelope is limited to 16 KiB.

## Develop the SDK

On Nooken 0.1.0-beta, ZIPs can declare `Permission::LoopbackHttp` for a local companion. Match `Event::LocalResponse` to read its status and return `Reply::open_local_page` from the matching player command. `Reply::visitors` renders session-only island visitors from a declared GLB. [Manifest validation](../../game/plugins/host/package.gd)

The first-party plugins and fixtures link this directory as a Cargo path dependency. Run the SDK checks from the Nooken checkout.

```sh
cargo test --locked --manifest-path sdk/rust/Cargo.toml
cargo check --locked --manifest-path sdk/rust/Cargo.toml --target wasm32-unknown-unknown
```

## Release the SDK

Prepare the version on `main` and publish from that commit after the package checks pass. Tag the published commit as `sdk-v<VERSION>`. The SDK is licensed under [MIT](https://github.com/nooken-dev/nooken/blob/main/sdk/rust/LICENSE).

```sh
cargo package --list --locked --manifest-path sdk/rust/Cargo.toml
cargo publish --dry-run --locked --manifest-path sdk/rust/Cargo.toml
cargo publish --locked --manifest-path sdk/rust/Cargo.toml
```
