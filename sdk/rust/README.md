# Nooken Rust plugin SDK

The SDK builds Rust guests for the Nooken Plugin API on Nooken 1.6.1 or later. Set `api: 1` in your manifest and start with Hello Island or Field Kit. [Hello Island](https://github.com/nooken-dev/nooken/tree/main/tests/plugins/fixtures/hello) · [Field Kit template](https://github.com/nooken-dev/plugin-template)

## Set up a guest crate

Use Rust 1.94 or later, set the library's crate type to `cdylib`, and add the target with `rustup target add wasm32-unknown-unknown`. Use these Cargo settings for the guest. Give Git access to the private Nooken repository. For an SSH agent or Git credential helper, use Cargo's `net.git-fetch-with-cli = true` setting.

```toml
[lib]
crate-type = ["cdylib"]

[dependencies]
nooken-plugin-sdk = { git = "https://github.com/nooken-dev/nooken.git", tag = "plugin-sdk-v0.2.0" }

[profile.release]
opt-level = 3
lto = true
panic = "abort"
strip = true
```

Implement `Plugin::on_event` and invoke `export_plugin!` once per guest. Match on `Event` for activation, commands, file previews, area changes, item interactions, interval ticks, and walking drags. Declare your manifest's stable IDs with `contribution_ids!` and use `NoContribution` for an unused ID category. `Reply` can combine a notice, a HUD update, a `SoundEffect`, and a `Preview`. Return `None` when there is no reply. Nooken runs each invocation in a fresh instance.

The SDK also provides `Subscription`, `Permission`, `ContributionGroup`, and `WearableSocket`, with Serde names that match `plugin.json`. The manifest declares the actions and capabilities Nooken can grant. The four subscription choices go in its `events` array. [Manifest and event reference](https://github.com/nooken-dev/nooken/blob/main/docs/Plugins.md)

Build with `cargo build --release --target wasm32-unknown-unknown`. Put the Wasm binary, `plugin.json`, and referenced assets in a ZIP with the manifest at its root. In **Settings → Integrations → Plugins**, choose **Install from ZIP…** and review the permissions.

Use `FileOpen::sample_prefix` to bound file preview work and `WalkingPath::points` for the complete list of up to 256 sampled points. Use `WalkingPath::endpoints` if you only need the displacement. The host limits each invocation to 500,000 Wasmi fuel units and 16 KiB of JSON in each direction. Wasmi charges translation against that budget when guest code is outside the host cache. Test representative large inputs in Nooken before releasing a guest.

## Saved locations

Use the SDK's `location` types to author a saved Travel destination for Nooken 1.8.0 or later. Serialize the `Location` with Serde in your package build and include it in your ZIP as `locations/example.json`. Reference that path from `"locations": ["locations/example.json"]` in `plugin.json`. A data-driven location works with or without a Wasm guest and requires no sensitive permissions.

A package can supply one location with up to four floors. Give each floor a stable ID, name, size, lobby spawn and up to 200 editable stock Builder pieces. Choose a normal room or a waterfront environment. Waterfront floors can declare an elevator destination on another floor of the same location. Nooken owns travel, placement checks and saved furnishings. [Office example](https://github.com/nooken-dev/nooken/tree/main/plugins/office)

## Develop the SDK

On Nooken 1.7.1, ZIPs can declare `Permission::LoopbackHttp` for a local companion. Match `Event::LocalResponse` to read its status and return `Reply::open_local_page` from the matching player command. `Reply::visitors` renders session-only island visitors from a declared GLB. [Local companion and visitor manifest](../../docs/Plugins.md#loopback-services-and-visitors)

Run `cargo test --locked --manifest-path sdk/rust/Cargo.toml` from the Nooken checkout. The Hello Island crate links this directory as a Cargo path dependency so it can exercise local SDK changes.

SDK release tags point to a split of this directory. Cargo can fetch the tagged crate without bringing down the game assets. After updating the SDK version and committing it on `main`, generate a split and push a new version tag. Use the previous tags as immutable dependency versions.

```sh
sdk_commit=$(git subtree split --prefix=sdk/rust)
git tag plugin-sdk-v0.3.0 "$sdk_commit"
git push origin refs/tags/plugin-sdk-v0.3.0
```
