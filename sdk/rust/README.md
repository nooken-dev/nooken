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

The SDK also provides `Subscription`, `Permission`, `ContributionGroup`, and `WearableSocket`, with Serde names that match `plugin.json`. The manifest declares the actions and capabilities Nooken can grant. The four subscription choices go in its `events` array. [Manifest and event reference](https://github.com/nooken-dev/nooken/blob/main/docs/Plugins.md)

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

## Develop the SDK

On Nooken 0.1.0-beta, ZIPs can declare `Permission::LoopbackHttp` for a local companion. Match `Event::LocalResponse` to read its status and return `Reply::open_local_page` from the matching player command. `Reply::visitors` renders session-only island visitors from a declared GLB. [Local companion and visitor manifest](https://github.com/nooken-dev/nooken/blob/main/docs/Plugins.md#loopback-services-and-visitors)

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
