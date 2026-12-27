# Native plugin QA guest

The plugin suite installs this Rust SDK guest alongside the models and manifests it creates in the test profile. Rebuild the tracked fixture when changing the guest or the SDK.

```sh
rustup target add wasm32-unknown-unknown
cargo build --locked --release --manifest-path tests/plugins/fixtures/qa/Cargo.toml \
  --target wasm32-unknown-unknown --target-dir target/plugins/qa
cp target/plugins/qa/wasm32-unknown-unknown/release/nooken_plugin_qa.wasm \
  tests/game/fixtures/plugin_qa.wasm
```
